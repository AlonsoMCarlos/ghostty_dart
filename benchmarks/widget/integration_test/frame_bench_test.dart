// Frame-time benchmark of the terminal widgets (ADR 0011 targets).
//
// Run it with `mise run bench:widget` (flutter drive --profile on a real
// display; benchmarks/README.md). Every scenario × widget pair runs in
// several passes, the widget order rotating per pass. Each run is traced
// with `traceTimeline` and summarised right away, here in the app: only
// the summary goes to test_driver/perf_driver.dart, which writes
// build/widget_bench.md, and the full timeline goes to a file and is
// dropped before the next run. (Sending every timeline to the driver at
// the end held all of them in memory at once, in both processes; a
// 90-timeline run was killed for low memory on 2026-11-10.)
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_widget_benchmarks/src/frame_streams.dart';
import 'package:ghostty_dart_widget_benchmarks/src/proc_stats.dart';
import 'package:ghostty_dart_widget_benchmarks/src/report.dart';
import 'package:ghostty_dart_widget_benchmarks/src/subjects.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Frames measured per run (`--dart-define=BENCH_FRAMES=n`).
const _frames = int.fromEnvironment('BENCH_FRAMES', defaultValue: 300);

/// Passes over every pair (`--dart-define=BENCH_PASSES=n`).
const _passes = int.fromEnvironment('BENCH_PASSES', defaultValue: 3);

/// The renderer the mise task asked for (`impeller` or `skia`); the driver
/// checks it against the timeline.
const _renderer = String.fromEnvironment('BENCH_RENDERER');

/// Untraced frames before each run, from the same stream as the measured
/// frames: four cycles of the full-screen scenario, so every measured
/// screen has been drawn before.
const _warmUpFrames = fullScreenCycle * 4;

/// Where each run's full timeline is written as
/// `<key>.timeline.json` (`--dart-define=BENCH_OUT_DIR`; the mise task
/// points it at `build/`). Not written when empty.
const _outDir = String.fromEnvironment('BENCH_OUT_DIR');

/// Directory with the JetBrains Mono TTFs (`--dart-define=BENCH_FONT_DIR`;
/// the mise task points it at ghostty_dart_flutter's pinned test fonts).
const _fontDir = String.fromEnvironment('BENCH_FONT_DIR');

const _fontFamily = 'JetBrains Mono';

/// Font size in logical px (`--dart-define=BENCH_FONT_SIZE`, default 12).
/// Smaller only where the display cannot hold the 200 x 60 grid at 12 px,
/// such as GitHub's 1024 x 768 macOS runners: the cell count, and so the
/// per-cell work, stays the same.
final _fontSize = double.parse(
  const String.fromEnvironment('BENCH_FONT_SIZE', defaultValue: '12'),
);
final _style = TextStyle(fontFamily: _fontFamily, fontSize: _fontSize);

Future<void> _loadFont() async {
  if (_fontDir.isEmpty) {
    fail('BENCH_FONT_DIR is not set: run `mise run bench:widget`.');
  }
  final loader = FontLoader(_fontFamily);
  for (final face in const ['Regular', 'Bold', 'Italic', 'BoldItalic']) {
    final file = File('$_fontDir/JetBrainsMono-$face.ttf');
    if (!file.existsSync()) fail('missing font file ${file.path}');
    final bytes = file.readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// The CPU other processes may use during a run, in cores
/// (`--dart-define=BENCH_MAX_FOREIGN_CPU=x`; 0: not measured). With a limit
/// every run waits until the machine is that quiet, and a run that was
/// disturbed is thrown away and repeated. Linux only.
final _maxForeignCpu = double.parse(
  const String.fromEnvironment('BENCH_MAX_FOREIGN_CPU', defaultValue: '0'),
);

/// How long the machine must have been quiet before a run starts.
const _quietTime = Duration(seconds: 10);

/// Attempts per run before a disturbed one is kept; the report then shows a
/// load above the limit.
const _maxAttempts = 50;

/// The timeline streams traced: frame phases (`Dart`), engine and raster
/// events (`Embedder`, including the `impeller` category) and `GC`. Not
/// `all`: the `API` stream logs every embedder API call (tens of thousands
/// of `Dart_StringToUTF8` per full-screen run), which costs time inside the
/// measured frames and, in the VM's default ring buffer, evicted the frame
/// events (a 2026-11-10 run lost all of them). The mise task also passes
/// `--endless-trace-buffer`.
const _traceStreams = ['Dart', 'Embedder', 'GC'];

/// Requests a frame even when nothing changed, and waits until it is done.
Future<void> _nextFrame() {
  SchedulerBinding.instance.scheduleForcedFrame();
  return SchedulerBinding.instance.endOfFrame;
}

/// [items] rotated left by [by].
List<T> _rotate<T>(List<T> items, int by) => [
  for (var i = 0; i < items.length; i++) items[(i + by) % items.length],
];

/// Waits until other processes have used less than [_maxForeignCpu] cores
/// for [_quietTime].
Future<void> _untilQuiet() async {
  final foreign = ForeignCpu();
  do {
    foreign.start();
    await Future<void>.delayed(_quietTime);
  } while (foreign.cores() > _maxForeignCpu);
}

/// One run of [scenario] on a new widget from [create]: the setup, the
/// warm-up frames, and the traced frames with the time of each write.
/// `foreignCpu` is what other processes used during the traced frames, in
/// cores (0 when there is no limit).
Future<
  ({Map<String, dynamic> timeline, List<int> writeMicros, double foreignCpu})
>
_measure(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  BenchSubject Function() create,
  Scenario scenario,
  double dpr,
) async {
  final foreign = _maxForeignCpu > 0 ? ForeignCpu() : null;
  if (foreign != null) await _untilQuiet();
  final subject = create();
  try {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Align(
          alignment: Alignment.topLeft,
          child: subject.build(_style, dpr),
        ),
      ),
    );
    subject.write(setupBytes());
    await _nextFrame();

    final (:warmUp, :measured) = warmUpAndMeasured(
      scenario,
      warmUp: _warmUpFrames,
      count: _frames,
    );
    for (final bytes in warmUp) {
      if (bytes.isNotEmpty) subject.write(bytes);
      await _nextFrame();
    }

    final writeMicros = <int>[];
    final stopwatch = Stopwatch();
    var foreignCpu = 0.0;
    final timeline = await binding.traceTimeline(() async {
      foreign?.start();
      for (final bytes in measured) {
        if (bytes.isNotEmpty) {
          stopwatch
            ..reset()
            ..start();
          subject.write(bytes);
          stopwatch.stop();
          writeMicros.add(stopwatch.elapsedMicroseconds);
        }
        await _nextFrame();
      }
      foreignCpu = foreign?.cores() ?? 0;
    }, streams: _traceStreams);
    return (
      timeline: timeline.toJson(),
      writeMicros: writeMicros,
      foreignCpu: foreignCpu,
    );
  } finally {
    await tester.pumpWidget(const SizedBox());
    subject.dispose();
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Frames come from the engine's vsync, as in an app; pump() adds none.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

  final runs = <String, Map<String, Object>>{};
  final environment = <String, String>{};
  var devicePixelRatio = 0.0;
  var repeated = 0;
  var highestForeignCpu = 0.0;

  setUpAll(_loadFont);

  tearDownAll(() {
    binding.reportData ??= <String, dynamic>{};
    binding.reportData!['bench_meta'] = {
      'runs': runs,
      'environment': environment,
      'devicePixelRatio': devicePixelRatio,
      'renderer': _renderer,
    };
  });

  final subjects = [
    for (final create in allSubjects) (create: create, name: _nameOf(create)),
  ];
  for (var pass = 1; pass <= _passes; pass++) {
    for (final scenario in Scenario.values) {
      for (final (:create, :name) in _rotate(subjects, pass - 1)) {
        testWidgets('pass $pass · ${scenario.label} · $name', (tester) async {
          final view = tester.view;
          final dpr = view.devicePixelRatio;
          devicePixelRatio = dpr;
          final logical = view.physicalSize / dpr;
          final grid = ghosttyGridSize(_style, dpr);
          environment
            ..['Grid'] = '$benchCols × $benchRows cells'
            ..['Font'] = '$_fontFamily $_fontSize px'
            ..['Device pixel ratio'] = '$dpr'
            ..['Window (logical px)'] =
                '${logical.width.round()} × ${logical.height.round()}'
            ..['Dart'] = Platform.version.split(' ').first
            ..['OS'] = Platform.operatingSystemVersion
            ..['Frames per run'] = '$_frames (+ $_warmUpFrames warm-up)'
            ..['Passes'] = '$_passes, widget order rotated per pass';
          if (grid.width > logical.width || grid.height > logical.height) {
            fail(
              'the window (${logical.width} × ${logical.height}) cannot '
              'hold the grid (${grid.width} × ${grid.height}); enlarge the '
              'display',
            );
          }

          final key = reportKey(scenario.label, name, pass);
          var run = await _measure(binding, tester, create, scenario, dpr);
          for (
            var attempt = 1;
            run.foreignCpu > _maxForeignCpu && attempt < _maxAttempts;
            attempt++
          ) {
            debugPrint(
              '$key: other processes used '
              '${run.foreignCpu.toStringAsFixed(2)} cores, repeating',
            );
            repeated++;
            run = await _measure(binding, tester, create, scenario, dpr);
          }
          if (_maxForeignCpu > 0) {
            highestForeignCpu = math.max(highestForeignCpu, run.foreignCpu);
            environment['Other processes'] =
                'at most ${highestForeignCpu.toStringAsFixed(2)} cores during '
                'a run (limit $_maxForeignCpu); $repeated disturbed runs '
                'repeated';
          }

          final (:timeline, :writeMicros, foreignCpu: _) = run;
          final renderer = rendererOf([
            for (final event
                in (timeline['traceEvents'] as List<dynamic>? ?? []))
              (event as Map<String, dynamic>).cast<String, Object?>(),
          ]);
          final summary = driver.TimelineSummary.summarize(
            driver.Timeline.fromJson(timeline),
          );
          if (_outDir.isNotEmpty) {
            await summary.writeTimelineToFile(
              key,
              destinationDirectory: _outDir,
            );
          }
          runs[key] = {
            'scenario': scenario.label,
            'subject': name,
            'pass': pass,
            'frames': _frames,
            'writeMicros': writeMicros,
            'renderer': renderer,
            'summary': summary.summaryJson,
          };
        });
      }
    }
  }
}

String _nameOf(BenchSubject Function() create) {
  final subject = create();
  try {
    return subject.name;
  } finally {
    subject.dispose();
  }
}
