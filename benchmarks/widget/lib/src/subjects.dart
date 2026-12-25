/// The terminal widgets the frame benchmarks compare, behind one
/// interface: ghostty_dart_flutter on both text paths (ADR 0012), xterm
/// 4.0.0 and xterm2 5.6.0.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:xterm/xterm.dart' as xterm;
import 'package:xterm2/xterm.dart' as xterm2;

import 'frame_streams.dart';

/// A terminal widget under test, fixed at one [BenchGrid].
abstract interface class BenchSubject {
  /// The name used in reports and report keys.
  String get name;

  /// The widget, sized to hold the whole grid. [zoom] is the scale an
  /// ancestor shows it at; only ghostty_dart_flutter can use it.
  Widget build(TextStyle style, double devicePixelRatio, {double zoom = 1});

  /// Feeds program output. The xterm engines take text, so their bytes are
  /// UTF-8 decoded here; this runs between frames, not inside one, so it
  /// is not part of the frame times.
  void write(Uint8List bytes);

  /// The text of visible [row] (0-based), trailing blanks removed: the
  /// harness checks that every widget shows the same screen.
  String rowText(int row);

  /// Releases the terminal.
  void dispose();
}

/// Every subject on the desktop grid, in report order.
List<BenchSubject Function()> get allSubjects => subjectsOn(desktopGrid);

/// Every subject on [grid], in report order.
List<BenchSubject Function()> subjectsOn(BenchGrid grid) => [
  () => GhosttySubject(grid: grid),
  () => GhosttySubject(grid: grid, textRendering: VtTextRendering.paragraphs),
  () => XtermSubject(grid: grid),
  () => Xterm2Subject(grid: grid),
];

/// The grid's size in logical pixels for [style] by the measurement
/// ghostty_dart_flutter uses (device-pixel-aligned cells).
Size ghosttyGridSize(
  TextStyle style,
  double devicePixelRatio, {
  BenchGrid grid = desktopGrid,
}) {
  final metrics = VtCellMetrics.measure(
    style,
    devicePixelRatio: devicePixelRatio,
  );
  return Size(
    metrics.widthPx * grid.cols / devicePixelRatio,
    metrics.heightPx * grid.rows / devicePixelRatio,
  );
}

/// The grid's size for the xterm painters: they measure a monospace cell
/// from the font's advance and line height without pixel alignment. A
/// little slack keeps the last row and column inside the viewport, so they
/// are painted.
Size _xtermGridSize(TextStyle style, BenchGrid grid) {
  final painter = TextPainter(
    text: TextSpan(text: 'M' * 100, style: style.copyWith(height: 1)),
    textDirection: TextDirection.ltr,
  )..layout();
  final size = Size(
    painter.width / 100 * grid.cols * 1.02 + 2,
    painter.height * grid.rows * 1.02 + 2,
  );
  painter.dispose();
  return size;
}

/// ghostty_dart_flutter's `VtTerminalView`, drawing text with
/// [textRendering].
final class GhosttySubject implements BenchSubject {
  /// Creates the controller for [grid].
  GhosttySubject({
    this.grid = desktopGrid,
    this.textRendering = VtTextRendering.atlas,
    this.floodPacing = VtFloodPacing.smooth,
  });

  /// The screen's size in cells.
  final BenchGrid grid;

  /// The text path (the view's default is the atlas).
  final VtTextRendering textRendering;

  /// How often the view paints while output floods it (the view's
  /// default is [VtFloodPacing.smooth]).
  final VtFloodPacing floodPacing;

  late final _controller = VtTerminalController(
    cols: grid.cols,
    rows: grid.rows,
  );

  @override
  String get name => switch (textRendering) {
    VtTextRendering.atlas => 'ghostty_dart_flutter',
    VtTextRendering.paragraphs => 'ghostty_dart_flutter (paragraphs)',
  };

  @override
  Widget build(TextStyle style, double devicePixelRatio, {double zoom = 1}) {
    final size = ghosttyGridSize(style, devicePixelRatio, grid: grid);
    return SizedBox.fromSize(
      size: size,
      child: VtTerminalView(
        controller: _controller,
        textStyle: style,
        textRendering: textRendering,
        floodPacing: floodPacing,
        zoom: zoom,
      ),
    );
  }

  @override
  void write(Uint8List bytes) => _controller.writeBytes(bytes);

  @override
  String rowText(int row) {
    final formatter = TerminalFormatter(_controller.terminal);
    try {
      final lines = formatter.formatText().split('\n');
      return row < lines.length ? lines[row].trimRight() : '';
    } finally {
      formatter.dispose();
    }
  }

  @override
  void dispose() => _controller.dispose();
}

/// xterm 4.0.0's `TerminalView`.
final class XtermSubject implements BenchSubject {
  /// Creates the terminal for [grid].
  XtermSubject({this.grid = desktopGrid}) {
    _terminal.resize(grid.cols, grid.rows);
  }

  /// The screen's size in cells.
  final BenchGrid grid;

  final _terminal = xterm.Terminal(maxLines: 1000);

  @override
  String get name => 'xterm 4.0.0';

  @override
  Widget build(TextStyle style, double devicePixelRatio, {double zoom = 1}) =>
      SizedBox.fromSize(
        size: _xtermGridSize(style, grid),
        child: xterm.TerminalView(
          _terminal,
          textStyle: xterm.TerminalStyle.fromTextStyle(
            style.copyWith(height: 1),
          ),
          autoResize: false,
          hardwareKeyboardOnly: true,
        ),
      );

  @override
  void write(Uint8List bytes) =>
      _terminal.write(utf8.decode(bytes, allowMalformed: true));

  @override
  String rowText(int row) => _terminal.buffer.lines[row].getText().trimRight();

  @override
  void dispose() {}
}

/// xterm2 5.6.0's `TerminalView`.
final class Xterm2Subject implements BenchSubject {
  /// Creates the terminal for [grid].
  Xterm2Subject({this.grid = desktopGrid}) {
    _terminal.resize(grid.cols, grid.rows);
  }

  /// The screen's size in cells.
  final BenchGrid grid;

  final _terminal = xterm2.Terminal(maxLines: 1000);

  @override
  String get name => 'xterm2 5.6.0';

  @override
  Widget build(TextStyle style, double devicePixelRatio, {double zoom = 1}) =>
      SizedBox.fromSize(
        size: _xtermGridSize(style, grid),
        child: xterm2.TerminalView(
          _terminal,
          textStyle: xterm2.TerminalStyle.fromTextStyle(
            style.copyWith(height: 1),
          ),
          autoResize: false,
          hardwareKeyboardOnly: true,
          cursorBlink: false,
        ),
      );

  @override
  void write(Uint8List bytes) =>
      _terminal.write(utf8.decode(bytes, allowMalformed: true));

  @override
  String rowText(int row) => _terminal.buffer.lines[row].getText().trimRight();

  @override
  void dispose() => _terminal.dispose();
}
