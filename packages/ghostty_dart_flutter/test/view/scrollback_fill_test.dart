// VtTerminalView.fillWithScrollback: what a view taller than the grid shows
// must be what the terminal shows once it is resized to that height.

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

import '../support/fonts.dart';
import 'view_harness.dart';

const _dpr = 2.625;
const _boundary = ValueKey('boundary');

/// A 20 x 5 terminal in a view as tall as [show] says.
final class _Harness {
  _Harness(this.tester, this.view);

  final WidgetTester tester;
  final ViewHarness view;

  VtTerminalController get controller => view.controller;
  double get cell => view.viewKey.currentState!.cellSize.height;

  /// The space above the grid, in cells.
  double get rowsAbove => view.render.geometry.gridRect.top / cell;

  /// Shows the view [rows] cells tall, plus [extra] device pixels.
  Future<void> show(
    double rows, {
    int extra = 0,
    bool fill = true,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    Widget sized(double? height) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _boundary,
          child: SizedBox(
            width: 304,
            height: height,
            child: VtTerminalView(
              key: view.viewKey,
              controller: controller,
              textStyle: const TextStyle(
                fontFamily: jetBrainsMonoFamily,
                fontSize: 13,
              ),
              padding: padding,
              autoResize: false,
              fillWithScrollback: fill,
            ),
          ),
        ),
      ),
    );
    if (view.viewKey.currentState == null) await tester.pumpWidget(sized(50));
    await tester.pumpWidget(sized(rows * cell + extra / _dpr));
  }

  void lines(int count, {int from = 0}) {
    for (var i = from; i < from + count; i++) {
      controller.write(
        '${i == 0 ? '' : '\r\n'}\x1b[3${i % 7 + 1}mline $i\x1b[0m '
        '\x1b[1;4${(i + 3) % 7 + 1}mbold\x1b[0m 中文',
      );
    }
  }

  Future<Uint8List> pixels() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_boundary),
    );
    final data = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _dpr);
      try {
        return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        image.dispose();
      }
    });
    return data!.buffer.asUint8List();
  }

  /// Resizes the terminal to the whole rows that fit in [rows] and expects
  /// the same picture.
  Future<void> expectNoJump(int rows) async {
    final before = await pixels();
    controller.resize(20, rows);
    await tester.pump();
    expect(view.render.geometry.rows, rows);
    expect(await pixels(), orderedEquals(before));
  }
}

Future<_Harness> _pump(WidgetTester tester) async {
  tester.view
    ..devicePixelRatio = _dpr
    ..physicalSize = const Size(400, 800) * _dpr;
  addTearDown(tester.view.reset);
  final view = createViewHarness(tester, cols: 20);
  view.controller.resize(20, 5);
  view.resizes.clear();
  return _Harness(tester, view);
}

void main() {
  setUpAll(loadJetBrainsMono);

  testWidgets('shows what the resize will bring, a cut row included', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.lines(30);
    await h.show(9, extra: 11);
    expect(h.view.render.geometry.historyRows, 5);
    expect(h.view.render.debugCachedRows, 10);
    await h.expectNoJump(9);
  });

  testWidgets('with little scrollback the rest stays empty below', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.lines(7);
    await h.show(9);
    expect(h.rowsAbove, closeTo(2, 1e-9));
    await h.expectNoJump(9);
  });

  testWidgets('follows the scrollback while it is shorter than the view', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.lines(5);
    await h.show(8);
    expect(h.view.render.geometry.gridRect.top, 0);
    h.lines(2, from: 5);
    await tester.pump();
    expect(h.rowsAbove, closeTo(2, 1e-9));
    h.lines(20, from: 7);
    await tester.pump();
    expect(h.rowsAbove, closeTo(3, 1e-9));
    await h.expectNoJump(8);
  });

  testWidgets('the alternate screen has nothing above', (tester) async {
    final h = await _pump(tester);
    h.lines(30);
    h.controller.write('\x1b[?1049h\x1b[Halternate');
    await h.show(9);
    final filled = await h.pixels();
    await h.show(9, fill: false);
    expect(await h.pixels(), orderedEquals(filled));
    // Back on the main screen its scrollback is there again.
    await h.show(9);
    h.controller.write('\x1b[?1049l');
    await tester.pump();
    expect(h.view.render.geometry.historyRows, 4);
    await h.expectNoJump(9);
  });

  testWidgets('padding stays empty', (tester) async {
    const padding = EdgeInsets.fromLTRB(4, 8, 4, 8);
    final h = await _pump(tester);
    h.lines(30);
    await h.show(8, extra: 50, padding: padding);
    final width = (304 * _dpr).round();
    final top = (await h.pixels()).sublist(0, width * (8 * _dpr).round() * 4);
    final background = top.sublist(0, 4);
    for (var i = 0; i < top.length; i += 4) {
      expect(top.sublist(i, i + 4), background, reason: 'pixel ${i ~/ 4}');
    }
    expect(h.view.render.geometry.historyRows, 4);
  });

  testWidgets('selections and highlights go on above the grid', (tester) async {
    final h = await _pump(tester);
    h.lines(30);
    await h.show(9);
    final plain = await h.pixels();
    const from = GridPoint.screen(2, 22);
    const to = GridPoint.screen(6, 26);
    h.controller
      ..addHighlight(from, to, color: const Color(0x8000FF00))
      ..addHighlight(
        const GridPoint.screen(0, 21),
        const GridPoint.screen(3, 21),
        color: const Color(0xFFFFFF00),
        textColor: const Color(0xFF000000),
      );
    await tester.pump();
    expect(await h.pixels(), isNot(orderedEquals(plain)));
    await h.expectNoJump(9);
  });

  testWidgets('images go on above the grid', (tester) async {
    final h = await _pump(tester);
    h.controller.resize(20, 5, cellWidthPx: 20, cellHeightPx: 45);
    h.lines(22);
    final pixels = base64.encode([
      for (var i = 0; i < 40 * 90; i++) ...[255, 0, 0],
    ]);
    // Two rows tall, on the last rows; the lines after push it up.
    h.controller.write(
      '\x1b[4;1H\x1b_Ga=T,f=24,s=40,v=90,C=1,q=2;$pixels\x1b\\\x1b[5;1H',
    );
    h.lines(5, from: 22);
    await h.show(9);
    final images = h.view.render.debugImages;
    for (var i = 0; i < 200 && images.debugPendingUploads > 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
    }
    await tester.pump();
    expect(images.debugPlacements.single.viewportRow, lessThan(0));
    final shown = await h.pixels();
    var red = 0;
    for (var i = 0; i < shown.length; i += 4) {
      if (shown[i] == 255 && shown[i + 1] == 0 && shown[i + 2] == 0) red++;
    }
    expect(red, 40 * 90);
    await h.expectNoJump(9);
  }, skip: !libghosttyVtBuildInfo.supports(VtFeature.kittyGraphics));

  testWidgets('a growing view records only the rows that appear', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.lines(30);
    await h.show(5);
    for (var rows = 6; rows <= 9; rows++) {
      final before = h.view.render.debugRowRecordings;
      await h.show(rows.toDouble());
      expect(h.view.render.debugRowRecordings - before, 1, reason: '$rows');
    }
  });

  testWidgets('leaves the terminal alone', (tester) async {
    final h = await _pump(tester);
    h.lines(30);
    await h.show(5);
    final scrollbar = h.controller.scrollbar;
    h.view.takeOutput();
    for (final rows in [6.5, 9.0, 7.25, 5.0]) {
      await h.show(rows);
    }
    expect(h.view.takeOutput(), isEmpty);
    expect(h.view.resizes, isEmpty);
    expect(h.controller.scrollbar, scrollbar);
    expect((h.controller.cols, h.controller.rows), (20, 5));
    expect(h.controller.resizeShift, 0);
  });

  testWidgets('scrolled back it shows the rows above those', (tester) async {
    final h = await _pump(tester);
    h.lines(30);
    await h.show(8);
    h.controller.scrollViewport(const ViewportScroll.top());
    await tester.pump();
    // The grid stays, and there is nothing above the oldest row.
    expect(h.rowsAbove, closeTo(3, 1e-9));
    expect(h.view.render.debugCachedRows, 5);
    h.controller.scrollViewport(const ViewportScroll.delta(2));
    await tester.pump();
    expect(h.view.render.debugCachedRows, 7);
  });

  testWidgets('cells and mouse reports are those of the grid', (tester) async {
    final h = await _pump(tester);
    h.lines(30);
    h.controller.write('\x1b[?1000h\x1b[?1006h');
    await h.show(8, extra: 7);
    final state = h.view.viewKey.currentState!;
    const cell = GridPoint.viewport(3, 2);
    final center = state.globalCellRect(cell).center;
    expect(center.dy, closeTo((3 + 2.5) * h.cell + 7 / _dpr, 0.01));
    expect(state.cellAt(center), cell);
    expect(state.cellAt(const Offset(1, 1)), const GridPoint.viewport(0, 0));
    h.view.takeOutput();
    final mouse = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.up();
    expect(h.view.takeOutput(), startsWith('\x1b[<0;4;3M'));
  });

  testWidgets('does nothing with autoResize', (tester) async {
    setWindow(tester, height: 107);
    final h = createViewHarness(tester);
    await h.pumpView(
      VtTerminalView(
        controller: h.controller,
        textStyle: viewStyle,
        fillWithScrollback: true,
      ),
    );
    h.controller.write('line\r\n' * 40);
    await tester.pump();
    expect(h.render.geometry.gridRect.top, 0);
    expect(h.render.debugCachedRows, 10);
  });
}
