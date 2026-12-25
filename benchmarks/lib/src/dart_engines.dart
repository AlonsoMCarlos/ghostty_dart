/// The engine interface and the pure-Dart engines. No `dart:ffi` here, so the
/// web benchmark (`web/bench.dart`) uses exactly the same code.
library;

import 'dart:typed_data';

import 'package:xterm/core.dart' as x;
import 'package:xterm2_core/xterm2_core.dart' as x2;

import 'workloads.dart';

/// A terminal engine under test.
abstract interface class Engine {
  /// Engine id: `ghostty_dart`, `xterm` or `xterm2_core`.
  String get name;

  /// Whether the engine's native input is bytes (`true`) or decoded text.
  bool get takesBytes;

  /// Feeds pty bytes (only when [takesBytes]).
  void writeBytes(Uint8List bytes);

  /// Feeds decoded text (only when not [takesBytes]).
  void writeString(String text);

  /// The visible screen, one string per row with trailing blanks trimmed.
  ///
  /// Normalised the same way for every engine: an empty cell is a space and
  /// the trailing half of a wide character is skipped. A non-empty row ends
  /// with ` ⟦n⟧`, the number of columns up to its last character, so two
  /// rows with the same text but a different cell layout (e.g. a grapheme
  /// taking one cell per code point) do not compare equal.
  List<String> screen();

  /// Frees the engine's resources.
  void dispose();
}

/// `package:xterm` 4.0.0.
final class XtermEngine implements Engine {
  XtermEngine() {
    _terminal.resize(benchCols, benchRows);
  }

  // xterm's maxLines counts the visible rows too.
  final _terminal = x.Terminal(maxLines: benchScrollback + benchRows);

  @override
  String get name => 'xterm';

  @override
  bool get takesBytes => false;

  @override
  void writeBytes(Uint8List bytes) => throw UnsupportedError('text only');

  @override
  void writeString(String text) => _terminal.write(text);

  @override
  List<String> screen() {
    final buffer = _terminal.buffer;
    final rows = <String>[];
    for (var y = 0; y < buffer.viewHeight; y++) {
      final line = buffer.lines[buffer.scrollBack + y];
      rows.add(
        _xtermRow(line.length, line.getCodePoint, line.getWidth, (_) => null),
      );
    }
    return rows;
  }

  @override
  void dispose() {}
}

/// `package:xterm2_core`.
final class Xterm2Engine implements Engine {
  Xterm2Engine() {
    _terminal.resize(benchCols, benchRows);
  }

  // Same convention as xterm: maxLines includes the visible rows.
  final _terminal = x2.Terminal(maxLines: benchScrollback + benchRows);

  @override
  String get name => 'xterm2_core';

  @override
  bool get takesBytes => false;

  @override
  void writeBytes(Uint8List bytes) => throw UnsupportedError('text only');

  @override
  void writeString(String text) => _terminal.write(text);

  @override
  List<String> screen() {
    final buffer = _terminal.buffer;
    final rows = <String>[];
    for (var y = 0; y < buffer.viewHeight; y++) {
      final line = buffer.lines[buffer.scrollBack + y];
      rows.add(
        _xtermRow(
          line.length,
          line.getCodePoint,
          line.getWidth,
          line.getCombiningCharacters,
        ),
      );
    }
    return rows;
  }

  @override
  void dispose() => _terminal.dispose();
}

/// Normalises one row of [Engine.screen].
String screenRow(StringBuffer text, int usedColumns) {
  final t = text.toString().trimRight();
  return usedColumns == 0 ? t : '$t ⟦$usedColumns⟧';
}

/// A row of xterm or xterm2_core, which share the same cell layout: a cell
/// holds one code point (0 when empty), and a wide character's second cell
/// is empty.
String _xtermRow(
  int length,
  int Function(int) codePoint,
  int Function(int) width,
  String? Function(int) combining,
) {
  final b = StringBuffer();
  var used = 0;
  for (var i = 0; i < length; i++) {
    final cp = codePoint(i);
    if (cp == 0) {
      if (i > 0 && width(i - 1) == 2 && codePoint(i - 1) != 0) continue;
      b.write(' ');
    } else {
      b.writeCharCode(cp);
      final extra = combining(i);
      if (extra != null) b.write(extra);
      final w = width(i);
      used = i + (w < 1 ? 1 : w);
    }
  }
  return screenRow(b, used);
}
