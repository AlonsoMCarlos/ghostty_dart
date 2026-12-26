// Host side of `mise run test:android` (tool/test_android.sh): what the
// widget tests cannot show, because they send synthetic pointers to a
// renderer without a device. Here Android delivers the touches, opens its own
// keyboard and rotates the screen.
//
// The tests share one app and run in order.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

/// What touch_app.dart reports; lengths in device pixels.
extension type _State(Map<String, dynamic> json) {
  double get width => json['width'] as double;
  double get height => json['height'] as double;
  double get keyboard => json['keyboard'] as double;
  int get cols => json['cols'] as int;
  int get rows => json['rows'] as int;
  int get offset => json['offset'] as int;
  bool get atBottom => json['atBottom'] as bool;
  String? get selected => json['selected'] as String?;
  String get typed => json['typed'] as String;
  String? get lifecycle => json['lifecycle'] as String?;

  List<List<double>> get handles => [
    for (final rect in json['handles'] as List<dynamic>)
      (rect as List<dynamic>).cast<double>(),
  ];

  List<double> get _cell => (json['cell'] as List<dynamic>).cast<double>();
  double get cellWidth => _cell[2] - _cell[0];
  double get cellHeight => _cell[3] - _cell[1];

  /// The centre of a cell of the viewport.
  (double, double) at(int col, int row) =>
      (_cell[0] + (col + 0.5) * cellWidth, _cell[1] + (row + 0.5) * cellHeight);
}

final _adb = Platform.environment['ADB']!;
final _serial = Platform.environment['ANDROID_SERIAL']!;
final _shots = Platform.environment['SHOTS']!;

late FlutterDriver _app;

/// What [command] prints on the device, or null if adb lost it. On API 24 adb
/// now and then ends with code 255 and no error, after the whole output or
/// after none, so the command itself says how it ended.
Future<String?> _shell(String command) async {
  final result = await Process.run(_adb, [
    '-s',
    _serial,
    'shell',
    '$command; echo "exit=\$?"',
  ]);
  final output = result.stdout as String;
  final exit = RegExp(r'exit=(\d+)\s*$').firstMatch(output)?.group(1);
  if (exit == '0') return output;
  if (exit == null && result.exitCode == 255) return null;
  fail('$command: $output${result.stderr}');
}

/// Waits until what Android shows while an app starts or comes back is gone:
/// a splash screen, or a picture of the app. It covers the app for a while
/// after the first layout, and takes the touches.
Future<void> _uncovered() async {
  final splash = RegExp(
    r'Window\{\S+ \S+ (Splash Screen|SnapshotStartingWindow|Starting) ',
  );
  final watch = Stopwatch()..start();
  while ((await _shell('dumpsys window windows'))?.contains(splash) ?? true) {
    if (watch.elapsed > const Duration(seconds: 20)) {
      fail('the starting window: not gone within 20 s');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

Future<void> _swipe(
  (double, double) from,
  (double, double) to,
  Duration duration,
) => _shell(
  'input swipe ${from.$1.round()} ${from.$2.round()} '
  '${to.$1.round()} ${to.$2.round()} ${duration.inMilliseconds}',
);

Future<void> _tap((double, double) at) =>
    _shell('input tap ${at.$1.round()} ${at.$2.round()}');

Future<_State> _state() async =>
    _State(jsonDecode(await _app.requestData(null)) as Map<String, dynamic>);

/// The state once [ready] holds, which it must within 20 seconds.
Future<_State> _until(String what, bool Function(_State) ready) async {
  final watch = Stopwatch()..start();
  while (true) {
    final state = await _state();
    if (ready(state)) return state;
    if (watch.elapsed > const Duration(seconds: 20)) {
      fail('$what: not within 20 s; ${state.json}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// The state once the viewport and the keyboard have stood still for half a
/// second.
Future<_State> _settled() async {
  var last = await _state();
  while (true) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final state = await _state();
    if (state.offset == last.offset && state.keyboard == last.keyboard) {
      return state;
    }
    last = state;
  }
}

void main() {
  var shot = 0;

  setUpAll(() async {
    _app = await FlutterDriver.connect();
    // Until the first layout the terminal is 80 x 24, and the screen 0 x 0.
    final state = await _until(
      'the first layout',
      (s) => s.width > 0 && s.rows > 24,
    );
    stdout.writeln(state.json);
    await _uncovered();
  });
  tearDown(() async {
    final png = await Process.run(_adb, [
      '-s',
      _serial,
      'exec-out',
      'screencap',
      '-p',
    ], stdoutEncoding: null);
    File('$_shots/${++shot}.png').writeAsBytesSync(png.stdout as List<int>);
  });
  tearDownAll(() => _app.close());

  test('the terminal fills the screen', () async {
    final state = await _settled();
    expect(state.cols * state.cellWidth, closeTo(state.width, state.cellWidth));
    expect(state.atBottom, isTrue);
  });

  test('a slow drag moves the text with the finger, and no further', () async {
    final before = await _state();
    const rows = 6;
    await _swipe(
      before.at(5, 8),
      before.at(5, 8 + rows),
      const Duration(seconds: 4),
    );
    final after = await _settled();
    // The touch slop takes up to a row.
    expect(before.offset - after.offset, inInclusiveRange(rows - 2, rows));
  });

  test('a fling goes on after the finger is lifted', () async {
    const rows = 12;
    final moved = <int>[];
    // A busy machine delivers the last touches late, and for Flutter a finger
    // that stood still for 40 ms did not fling.
    while (moved.length < 5 && !moved.any((n) => n > rows + 5)) {
      final before = await _settled();
      await _swipe(
        before.at(5, 5),
        before.at(5, 5 + rows),
        const Duration(milliseconds: 100),
      );
      moved.add(before.offset - (await _settled()).offset);
    }
    expect(moved.last, greaterThan(rows + 5), reason: 'rows moved: $moved');
  });

  test('a long press selects a word, and its handle extends it', () async {
    final start = await _state();
    // Every line is `line<n> alpha beta gamma`, with three digits here.
    final alpha = start.at(10, 6);
    await _swipe(alpha, alpha, const Duration(milliseconds: 1200));
    final word = await _until('the word', (s) => s.selected != null);
    expect(word.selected, 'alpha');
    expect(word.handles, hasLength(2));

    final [left, top, right, bottom] = word.handles.last;
    final handle = ((left + right) / 2, (top + bottom) / 2);
    await _swipe(handle, (
      handle.$1 + 5 * word.cellWidth,
      handle.$2,
    ), const Duration(milliseconds: 800));
    final more = await _until('the handle', (s) => s.selected != 'alpha');
    expect(more.selected, 'alpha beta');

    // A tap that clears the selection does not open the keyboard.
    await _tap(more.at(10, 20));
    await _until('no selection', (s) => s.selected == null);
    expect((await _settled()).keyboard, 0);
  });

  test('a tap opens the keyboard, and what it types arrives', () async {
    final before = await _state();
    await _tap(before.at(10, 6));
    await _until('the keyboard', (s) => s.keyboard > 0);
    final open = await _settled();
    expect(open.rows, lessThan(before.rows));
    expect(open.cols, before.cols);
    String? editor;
    do {
      editor = await _shell('dumpsys input_method');
    } while (editor == null);
    expect(editor, contains('inputType=${Platform.environment['INPUT_TYPE']}'));

    // The middle of the keyboard is a letter in every layout.
    await _tap((open.width / 2, open.height - open.keyboard / 2));
    final letter = await _until('the letter', (s) => s.typed.isNotEmpty);
    expect(letter.typed, matches(RegExp(r'^[a-z]$', caseSensitive: false)));

    await _shell('input text hola');
    await _until('the text', (s) => s.typed == '${letter.typed}hola');
    await _shell('input keyevent KEYCODE_ENTER');
    await _until('Enter', (s) => s.typed == '${letter.typed}hola\r');

    await _shell('input keyevent KEYCODE_BACK');
    await _until('the grid again', (s) => s.rows == before.rows);
  });

  test('rotation and the background keep the terminal', () async {
    final before = await _state();
    await _shell('settings put system accelerometer_rotation 0');
    await _shell('settings put system user_rotation 1');
    final turned = await _until(
      'landscape',
      (s) => s.width > s.height && s.cols > before.cols,
    );
    expect(turned.rows, lessThan(before.rows));
    await _shell('settings put system user_rotation 0');
    await _until(
      'portrait',
      (s) => s.cols == before.cols && s.rows == before.rows,
    );

    await _shell('input keyevent KEYCODE_HOME');
    await _until('the background', (s) => s.lifecycle == 'paused');
    await _shell('am start -W -n ${Platform.environment['COMPONENT']}');
    await _until('the foreground', (s) => s.lifecycle == 'resumed');
    await _uncovered();
    final row = (await _settled()).at(5, 5);
    final offset = (await _state()).offset;
    await _swipe(row, (
      row.$1,
      row.$2 + 6 * before.cellHeight,
    ), const Duration(milliseconds: 200));
    await _until('a drag after coming back', (s) => s.offset < offset);
  });
}
