/// One thin adapter per terminal engine, so the benchmark loop is identical
/// for all of them.
library;

import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart' as g;

import 'dart_engines.dart';
import 'workloads.dart';

export 'dart_engines.dart' show Engine;

/// Engine ids, in report order.
const engineNames = ['ghostty_dart', 'xterm', 'xterm2_core'];

/// Creates a fresh [benchCols] × [benchRows] engine with [benchScrollback]
/// lines of scrollback.
Engine createEngine(String name) => switch (name) {
  'ghostty_dart' => _Ghostty(),
  'xterm' => XtermEngine(),
  'xterm2_core' => Xterm2Engine(),
  _ => throw ArgumentError.value(name, 'engine'),
};

/// Version string of libghostty-vt and its build options.
String ghosttyBuildDescription() {
  final info = g.libghosttyVtBuildInfo;
  return 'libghostty-vt ${info.version}, optimize=${info.optimizeMode.name}, '
      'simd=${info.simd}';
}

final class _Ghostty implements Engine {
  _Ghostty() {
    _terminal
      // The default byte limit (~one 400 KB page) would make ghostty keep far
      // less history than the others; use the same line limit instead.
      ..scrollbackMaxBytes = null
      ..scrollbackMaxLines = benchScrollback;
  }

  final _terminal = g.VtTerminal(cols: benchCols, rows: benchRows);

  @override
  String get name => 'ghostty_dart';

  @override
  bool get takesBytes => true;

  @override
  void writeBytes(Uint8List bytes) => _terminal.write(bytes);

  @override
  void writeString(String text) => throw UnsupportedError('bytes only');

  @override
  List<String> screen() {
    final state = g.RenderState();
    try {
      state.update(_terminal);
      final rows = <String>[];
      for (final row in state.allRows) {
        final b = StringBuffer();
        var used = 0;
        for (var i = 0; i < row.length; i++) {
          final width = row.widthAt(i);
          if (width.isSpacer) continue;
          if (row.hasTextAt(i)) {
            row.writeTextTo(i, b);
            used = i + (width == g.CellWidth.wide ? 2 : 1);
          } else {
            b.write(' ');
          }
        }
        rows.add(screenRow(b, used));
      }
      return rows;
    } finally {
      state.dispose();
    }
  }

  @override
  void dispose() => _terminal.dispose();
}
