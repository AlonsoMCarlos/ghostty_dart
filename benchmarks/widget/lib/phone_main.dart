/// The frame benchmark on a phone: the streams and widgets of
/// `integration_test/frame_bench_test.dart`, for a phone-sized grid and for
/// the desktop's 200 × 60 grid zoomed to fit (`mise run bench:phone`,
/// benchmarks/README.md).
///
/// It runs alone, without `flutter drive`, because that finds the app
/// through log lines that some phones drop; so it reads `FrameTiming`, not a
/// timeline, and writes its report to the log.
library;

import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/frame_streams.dart';
import 'src/phone_report.dart';
import 'src/subjects.dart';

const _updates = int.fromEnvironment('BENCH_UPDATES', defaultValue: 120);
const _passes = int.fromEnvironment('BENCH_PASSES', defaultValue: 3);
const _fontDir = String.fromEnvironment('BENCH_FONT_DIR');

/// Output arrives 60 times a second, whatever the display's refresh rate:
/// ghostty_dart_flutter paints a flood at most that often, so at 120 Hz
/// every second frame would be an empty one and halve its average.
const _updatePeriod = Duration(microseconds: 1000000 ~/ 60);

const _warmUp = fullScreenCycle * 4;

const _style = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12);

final _logWrite = DynamicLibrary.open('liblog.so')
    .lookupFunction<
      Int32 Function(Int32, Pointer<Utf8>, Pointer<Utf8>),
      int Function(int, Pointer<Utf8>, Pointer<Utf8>)
    >('__android_log_write');

/// Logs [line] as an error: Honor and Huawei phones drop anything below.
void _log(String line) => using((arena) {
  const error = 6;
  _logWrite(
    error,
    'GhosttyBench'.toNativeUtf8(allocator: arena),
    line.toNativeUtf8(allocator: arena),
  );
});

final _screen = ValueNotifier<Widget>(const SizedBox());

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ColoredBox(
        color: const Color(0xFF000000),
        child: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: _screen,
            builder: (_, screen, _) => screen,
          ),
        ),
      ),
    ),
  );
  _log('BEGIN');
  try {
    await _loadFont();
    await _nextFrame();
    (await _measureAll()).split('\n').forEach(_log);
  } on Object catch (e, s) {
    _log('FAILED $e\n$s');
  }
  _log('DONE');
}

Future<void> _loadFont() async {
  final loader = FontLoader(_style.fontFamily!);
  for (final face in const ['Regular', 'Bold', 'Italic', 'BoldItalic']) {
    final bytes = File('$_fontDir/JetBrainsMono-$face.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _nextFrame() {
  SchedulerBinding.instance.scheduleForcedFrame();
  return SchedulerBinding.instance.endOfFrame;
}

Future<String> _measureAll() async {
  final view = ui.PlatformDispatcher.instance.views.first;
  // Android's first frames have no size yet: everything would be fitted
  // into nothing, and nothing painted.
  while (view.physicalSize.isEmpty) {
    await _nextFrame();
  }
  final dpr = view.devicePixelRatio;
  final width = view.physicalSize.width / dpr;
  final runs = <PhoneRun>[];
  for (var pass = 0; pass < _passes; pass++) {
    for (final grid in const [phoneGrid, desktopGrid]) {
      final gridWidth = ghosttyGridSize(_style, dpr, grid: grid).width;
      final scale = gridWidth > width ? width / gridWidth : 1.0;
      final subjects = <BenchSubject Function()>[
        () => GhosttySubject(grid: grid),
        () => XtermSubject(grid: grid),
        () => Xterm2Subject(grid: grid),
      ];
      for (final scenario in Scenario.values) {
        for (var i = 0; i < subjects.length; i++) {
          final subject = subjects[(i + pass) % subjects.length]();
          runs.add(await _measure(subject, scenario, grid, dpr, scale));
          _log('RAN ${runs.length} ${scenario.label} ${subject.name}');
        }
      }
    }
  }
  return phoneReport(
    runs,
    environment: {
      'Dart': Platform.version.split(' ').first,
      'Renderer': ui.ImageFilter.isShaderFilterSupported ? 'Impeller' : 'Skia',
      'Display':
          '${view.physicalSize.width.round()} × '
          '${view.physicalSize.height.round()} px, device pixel ratio $dpr, '
          'up to ${view.display.refreshRate.round()} Hz',
      'Font': '${_style.fontFamily} ${_style.fontSize} px',
      'Updates per run': '$_updates at 60 a second (+ $_warmUp warm-up)',
      'Passes': '$_passes, widget order rotated per pass',
    },
  );
}

Future<PhoneRun> _measure(
  BenchSubject subject,
  Scenario scenario,
  BenchGrid grid,
  double dpr,
  double scale,
) async {
  _screen.value = Align(
    alignment: Alignment.topLeft,
    child: FittedBox(child: subject.build(_style, dpr, zoom: scale)),
  );
  subject.write(setupBytes(grid: grid));
  await _nextFrame();
  final (:warmUp, :measured) = warmUpAndMeasured(
    scenario,
    warmUp: _warmUp,
    count: _updates,
    grid: grid,
  );
  await _play(subject, warmUp);

  final timings = <ui.FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(timings.addAll);
  final start = Timeline.now;
  final writes = await _play(subject, measured);
  final end = Timeline.now;
  // The engine hands the timings over in batches, 100 ms apart.
  await Future<void>.delayed(const Duration(milliseconds: 500));
  SchedulerBinding.instance.removeTimingsCallback(timings.addAll);

  _screen.value = const SizedBox();
  await _nextFrame();
  subject.dispose();
  final frames = timings.where((t) {
    final built = t.timestampInMicroseconds(ui.FramePhase.buildStart);
    return built >= start && built <= end;
  });
  return PhoneRun(
    grid: '${grid.cols} × ${grid.rows}${scale < 1 ? ', zoomed to fit' : ''}',
    scenario: scenario.label,
    subject: subject.name,
    updates: _updates,
    elapsed: Duration(microseconds: end - start),
    writeTimes: writes,
    buildTimes: [for (final t in frames) t.buildDuration.inMicroseconds],
    rasterTimes: [for (final t in frames) t.rasterDuration.inMicroseconds],
  );
}

/// Writes [updates], each followed by a frame, [_updatePeriod] apart or as
/// fast as the widget can; returns the time of each write.
Future<List<int>> _play(BenchSubject subject, List<Uint8List> updates) async {
  final clock = Stopwatch()..start();
  final writes = <int>[];
  for (final (i, bytes) in updates.indexed) {
    final before = clock.elapsedMicroseconds;
    if (bytes.isNotEmpty) subject.write(bytes);
    writes.add(clock.elapsedMicroseconds - before);
    await _nextFrame();
    final rest = _updatePeriod * (i + 1) - clock.elapsed;
    if (rest > Duration.zero) await Future<void>.delayed(rest);
  }
  return writes;
}
