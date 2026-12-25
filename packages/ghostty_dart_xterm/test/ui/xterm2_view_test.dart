// The members of xterm2's TerminalView, TerminalViewState and
// TerminalController that the adapter adds (ADR 0016): custom copy and paste,
// the geometry, the scroll controller and the selection per buffer.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_xterm/xterm.dart';
import 'package:material_ui/material_ui.dart';

/// 10 x 10 px cells in the test font.
const _style = TerminalStyle(
  fontFamily: 'FlutterTest',
  fontSize: 10,
  height: 1,
  fontFamilyFallback: [],
);

/// Pumps [view] in a 200 x 100 window (20 x 10 cells without padding).
Future<void> _pump(WidgetTester tester, Widget view) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(200, 100);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
  await tester.pump();
}

/// Terminal lines `0`, `1`, … up to [count], and the cursor on an empty one.
Terminal _terminal([int count = 0]) {
  final terminal = Terminal();
  addTearDown(terminal.dispose);
  _writeLines(terminal, 0, count);
  return terminal;
}

void _writeLines(Terminal terminal, int from, int to) =>
    terminal.write([for (var i = from; i < to; i++) '$i\r\n'].join());

Future<void> _ctrl(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pump();
}

/// Jumps to the start as soon as it has a position with an extent.
class _JumpingController extends ScrollController {
  double? pixelRatio;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    pixelRatio = context.devicePixelRatio;
    return super.createScrollPosition(physics, context, oldPosition);
  }

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    if (position.hasContentDimensions) position.jumpTo(0);
  }
}

void main() {
  group('copy and paste', () {
    late List<MethodCall> clipboard;

    setUp(() {
      clipboard = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('Clipboard.')) clipboard.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
    });

    testWidgets('onPaste replaces the paste and drops the selection', (
      tester,
    ) async {
      final terminal = _terminal(2);
      final controller = TerminalController();
      addTearDown(controller.dispose);
      var pastes = 0;
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          autofocus: true,
          onPaste: () async => pastes++,
        ),
      );
      controller.setSelection(
        terminal.buffer.createAnchor(0, 0),
        terminal.buffer.createAnchor(1, 0),
      );

      await _ctrl(tester, LogicalKeyboardKey.keyV);

      expect(pastes, 1);
      expect(clipboard, isEmpty);
      expect(controller.selection, isNull);
    });

    testWidgets('a read-only view does not paste', (tester) async {
      var pastes = 0;
      await _pump(
        tester,
        TerminalView(
          _terminal(),
          textStyle: _style,
          autofocus: true,
          readOnly: true,
          onPaste: () async => pastes++,
        ),
      );

      await _ctrl(tester, LogicalKeyboardKey.keyV);

      expect(pastes, 0);
    });

    testWidgets('onCopy gets the selected text, not the clipboard', (
      tester,
    ) async {
      final terminal = _terminal()..write('hello world');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      final copied = <String>[];
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          autofocus: true,
          onCopy: (text) async => copied.add(text),
        ),
      );
      await _ctrl(tester, LogicalKeyboardKey.keyC, shift: true);
      expect(copied, isEmpty, reason: 'nothing is selected');

      controller.setSelection(
        terminal.buffer.createAnchor(0, 0),
        terminal.buffer.createAnchor(5, 0),
      );
      await _ctrl(tester, LogicalKeyboardKey.keyC, shift: true);

      expect(copied, ['hello']);
      expect(clipboard, isEmpty);
    });
  });

  group('renderTerminal', () {
    testWidgets('is right in a view that is turned', (tester) async {
      final terminal = _terminal(30);
      final key = GlobalKey<TerminalViewState>();
      await _pump(
        tester,
        RotatedBox(
          quarterTurns: 2,
          child: TerminalView(
            terminal,
            key: key,
            textStyle: _style,
            padding: const EdgeInsets.only(left: 30, top: 10),
          ),
        ),
      );
      final geometry = key.currentState!.renderTerminal;
      final top = terminal.buffer.scrollBack;

      expect(
        geometry.getOffset(CellOffset(2, top + 1)),
        offsetMoreOrLessEquals(const Offset(50, 20)),
      );
      expect(
        geometry.getCellOffset(const Offset(55, 25)),
        CellOffset(2, top + 1),
      );
    });

    testWidgets('converts between cells and positions', (tester) async {
      final terminal = _terminal(30);
      final key = GlobalKey<TerminalViewState>();
      await _pump(
        tester,
        Padding(
          padding: const EdgeInsets.only(left: 30),
          child: TerminalView(
            terminal,
            key: key,
            textStyle: _style,
            padding: const EdgeInsets.all(5),
          ),
        ),
      );
      final cells = key.currentState!.renderTerminal;
      final top = terminal.buffer.scrollBack;

      expect(cells.cellSize, const Size(10, 10));
      expect(cells.getOffset(CellOffset(2, top)), const Offset(25, 5));
      expect(cells.getCellOffset(const Offset(25, 5)), CellOffset(2, top));
      expect(cells.getCellOffset(const Offset(34, 14)), CellOffset(2, top));
      expect(cells.getCellOffset(const Offset(-50, -50)).x, 0);
      expect(cells.globalToLocal(const Offset(55, 5)), const Offset(25, 5));
      expect(cells.localToGlobal(const Offset(25, 5)), const Offset(55, 5));
      expect(
        cells.cursorOffset,
        cells.getOffset(CellOffset(0, terminal.buffer.absoluteCursorY)),
      );
    });
  });

  group('a box taller than the grid', () {
    // The offsets are those of xterm 4.0.0: row * height - scrollOffset, with
    // scrollOffset = max(lines * height - box height, 0).
    Future<TerminalViewGeometry> pumpTall(
      WidgetTester tester,
      int lines,
    ) async {
      final terminal = _terminal()..resize(20, 4);
      _writeLines(terminal, 0, lines);
      final key = GlobalKey<TerminalViewState>();
      await _pump(
        tester,
        SizedBox.expand(
          child: TerminalView(
            terminal,
            key: key,
            textStyle: _style,
            autoResize: false,
          ),
        ),
      );
      expect(terminal.viewHeight, 4);
      return key.currentState!.renderTerminal;
    }

    testWidgets('shows the lines before it', (tester) async {
      final cells = await pumpTall(tester, 30);
      expect(cells.getOffset(const CellOffset(0, 30)), const Offset(0, 90));
      expect(cells.getOffset(const CellOffset(0, 21)), Offset.zero);
      expect(cells.getCellOffset(const Offset(5, 5)), const CellOffset(0, 21));
    });

    testWidgets('starts at the top while there are few', (tester) async {
      final cells = await pumpTall(tester, 6);
      expect(cells.getOffset(const CellOffset(0, 0)), Offset.zero);
      expect(cells.getOffset(const CellOffset(0, 6)), const Offset(0, 60));
    });
  });

  group('scrollController', () {
    late ScrollController scroll;
    late List<ScrollNotification> seen;

    setUp(() {
      scroll = ScrollController();
      addTearDown(scroll.dispose);
      seen = [];
    });

    Future<Terminal> pumpScrolled(WidgetTester tester) async {
      final terminal = _terminal(50);
      await _pump(
        tester,
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            seen.add(notification);
            return false;
          },
          child: TerminalView(
            terminal,
            textStyle: _style,
            scrollController: scroll,
          ),
        ),
      );
      return terminal;
    }

    /// The buffer row at the top of the view.
    int topRow(WidgetTester tester) => tester
        .state<TerminalViewState>(find.byType(TerminalView))
        .renderTerminal
        .getCellOffset(Offset.zero)
        .y;

    testWidgets('starts at the end, with the extent of the scrollback', (
      tester,
    ) async {
      final terminal = await pumpScrolled(tester);

      expect(terminal.buffer.scrollBack, 41);
      expect(scroll.position.maxScrollExtent, 410);
      expect(scroll.offset, 410);
      expect(scroll.position.viewportDimension, 100);
      expect(seen, isEmpty);
    });

    testWidgets('jumpTo and animateTo scroll the terminal', (tester) async {
      await pumpScrolled(tester);

      scroll.jumpTo(100);
      await tester.pump();
      expect(topRow(tester), 10);

      scroll.jumpTo(118);
      await tester.pump();
      await tester.pump();
      expect(topRow(tester), 12);
      expect(scroll.offset, 118, reason: 'the position stays the app\'s');

      final done = scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.linear,
      );
      await tester.pumpAndSettle();
      await done;
      expect(topRow(tester), 0);
    });

    testWidgets('follows the wheel, and says so', (tester) async {
      await pumpScrolled(tester);
      final wheel = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(const Offset(50, 50));

      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -60)));
      await tester.pump();

      expect(topRow(tester), lessThan(41));
      expect(scroll.offset, topRow(tester) * 10);
      expect(seen.whereType<ScrollUpdateNotification>(), hasLength(1));
      expect(seen.last, isA<ScrollEndNotification>());
    });

    testWidgets('output keeps the end or the place, and is not a scroll', (
      tester,
    ) async {
      final terminal = await pumpScrolled(tester);

      _writeLines(terminal, 50, 60);
      await tester.pump();
      expect(scroll.position.maxScrollExtent, 510);
      expect(scroll.offset, 510);

      scroll.jumpTo(200);
      await tester.pump();
      seen.clear();
      _writeLines(terminal, 60, 70);
      await tester.pump();
      expect(scroll.position.maxScrollExtent, 610);
      expect(scroll.offset, 200);
      expect(topRow(tester), 20);
      expect(seen, isEmpty);
    });

    testWidgets('the end is the end, even after output it has not seen', (
      tester,
    ) async {
      final terminal = await pumpScrolled(tester);
      scroll.jumpTo(0);
      await tester.pump();

      _writeLines(terminal, 50, 60);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      await tester.pump();

      expect(topRow(tester), terminal.buffer.scrollBack);
      expect(scroll.offset, scroll.position.maxScrollExtent);
    });

    testWidgets('has nothing to scroll on the alternate screen', (
      tester,
    ) async {
      final terminal = await pumpScrolled(tester);

      scroll.jumpTo(100);
      terminal.write('\x1b[?1049h');
      await tester.pump();
      expect(scroll.position.maxScrollExtent, 0);
      expect(scroll.offset, 0);

      terminal.write('\x1b[?1049l');
      await tester.pump();
      expect(scroll.offset, 100, reason: 'back where the reader was');
    });

    testWidgets('follows a change of the text scale', (tester) async {
      final terminal = await pumpScrolled(tester);
      final view = TerminalView(
        terminal,
        textStyle: _style,
        autoResize: false,
        scrollController: scroll,
      );
      Future<void> scaled(double scale) => _pump(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: view,
        ),
      );
      await scaled(1);
      final extent = scroll.position.maxScrollExtent;

      await scaled(2);

      expect(scroll.position.maxScrollExtent, 2 * extent);
    });

    testWidgets('a controller may read the display and scroll at once', (
      tester,
    ) async {
      final terminal = await pumpScrolled(tester);
      final other = _JumpingController();
      addTearDown(other.dispose);
      TerminalView view(ScrollController controller) => TerminalView(
        terminal,
        textStyle: _style,
        scrollController: controller,
      );

      await _pump(tester, view(scroll));
      await _pump(tester, view(other));
      await tester.pump();

      expect(other.pixelRatio, 1);
      expect(other.offset, 0);
      expect(topRow(tester), 0);

      final first = _JumpingController();
      addTearDown(first.dispose);
      await _pump(tester, const SizedBox());
      await _pump(tester, view(first));
      expect(tester.takeException(), isNull);
      expect(first.pixelRatio, 1);
    });

    testWidgets('can be replaced and removed', (tester) async {
      final terminal = await pumpScrolled(tester);
      final other = ScrollController();
      addTearDown(other.dispose);

      await _pump(
        tester,
        TerminalView(terminal, textStyle: _style, scrollController: other),
      );
      expect(scroll.hasClients, isFalse);
      expect(other.offset, 410);
      other.jumpTo(0);
      await tester.pump();
      expect(topRow(tester), 0);

      await _pump(tester, TerminalView(terminal, textStyle: _style));
      expect(other.hasClients, isFalse);
      expect(topRow(tester), 0);
    });
  });

  group('selectionFor', () {
    testWidgets('is the selection of the buffer on the screen', (tester) async {
      final terminal = _terminal()..write('hello');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        TerminalView(terminal, textStyle: _style, controller: controller),
      );
      controller.setSelection(
        terminal.buffer.createAnchor(0, 0),
        terminal.buffer.createAnchor(5, 0),
      );

      final range = controller.selectionFor(terminal.mainBuffer);
      expect(range, controller.selection);
      expect(terminal.buffer.getText(range), 'hello');
      expect(controller.selectionFor(terminal.altBuffer), isNull);
      expect(controller.selectionFor(_terminal().buffer), isNull);

      terminal.write('\x1b[?1049h');
      await tester.pump();
      expect(controller.selectionFor(terminal.mainBuffer), isNull);
    });

    test('without a view, it goes by the anchors', () {
      final terminal = _terminal(3);
      final controller = TerminalController();
      addTearDown(controller.dispose);
      controller.setSelection(
        terminal.buffer.createAnchor(0, 0),
        terminal.buffer.createAnchor(1, 1),
      );

      expect(controller.selectionFor(terminal.mainBuffer), isNotNull);
      expect(controller.selectionFor(terminal.altBuffer), isNull);
      expect(controller.selectionFor(_terminal(3).buffer), isNull);
    });
  });

  group('search highlights and underlines', () {
    const red = Color(0xFFFF0000);

    /// The pixels of the view, as RGBA.
    Future<ByteData> pixels(WidgetTester tester) async {
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pixels')),
      );
      final data = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data;
      });
      return data!;
    }

    Color colorAt(ByteData data, int x, int y) =>
        Color(0xFF000000 | data.getUint32((y * 200 + x) * 4) >>> 8);

    /// The colours of the middle of the cells of row 0.
    Future<List<Color>> colors(WidgetTester tester, int cells) async {
      final data = await pixels(tester);
      return [for (var x = 0; x < cells; x++) colorAt(data, x * 10 + 5, 5)];
    }

    /// The cells of row 0 with anything red in their middle column.
    Future<List<int>> redCells(WidgetTester tester) async {
      final data = await pixels(tester);
      return [
        for (var x = 0; x < 20; x++)
          if ([
            for (var y = 0; y < 10; y++) y,
          ].any((y) => colorAt(data, x * 10 + 5, y) == red))
            x,
      ];
    }

    Future<void> pump(
      WidgetTester tester,
      Terminal terminal,
      TerminalController controller, {
      TerminalTheme theme = TerminalThemes.defaultTheme,
    }) => _pump(
      tester,
      RepaintBoundary(
        key: const ValueKey('pixels'),
        child: TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          theme: theme,
        ),
      ),
    );

    testWidgets('the matches of a search are shown and follow the text', (
      tester,
    ) async {
      // In the test font every character is a full block.
      final terminal = _terminal()..write('\x1b[?25lab ab ab');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      var changes = 0;
      controller.addListener(() => changes++);
      await pump(tester, terminal, controller);
      const theme = TerminalThemes.defaultTheme;
      final plain = await colors(tester, 8);

      controller.setSearchHighlights(terminal.buffer, [
        for (final match in terminal.search('b a')) match.range,
      ], currentIndex: 1);

      expect(controller.searchHighlights, hasLength(2));
      expect(controller.currentSearchHighlight, 1);
      expect(changes, 1);
      // The blanks show the background, the letters the text colour.
      final shown = await colors(tester, 8);
      expect(shown[0], plain[0]);
      expect(shown[1], theme.searchHitForeground);
      expect(shown[2], theme.searchHitBackground);
      expect(shown[3], theme.searchHitForeground);
      expect(shown[5], theme.searchHitBackgroundCurrent);

      controller.setCurrentSearchHighlight(0);
      expect(controller.currentSearchHighlight, 0);
      final moved = await colors(tester, 8);
      expect(moved[2], theme.searchHitBackgroundCurrent);
      expect(moved[5], theme.searchHitBackground);

      _writeLines(terminal, 0, 3);
      final buffer = terminal.buffer;
      expect(
        controller.searchHighlights.first.rangeFor(buffer)!.begin,
        const CellOffset(1, 0),
      );
      terminal.useAltBuffer();
      expect(
        controller.searchHighlights.first.rangeFor(terminal.buffer),
        isNull,
      );
      terminal.useMainBuffer();

      controller.clearSearchHighlights();
      expect(controller.searchHighlights, isEmpty);
      expect(controller.currentSearchHighlight, -1);
      expect((await colors(tester, 3))[2], plain[2]);
    });

    testWidgets('they take the colours of a new theme', (tester) async {
      final terminal = _terminal()..write('\x1b[?25l a');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      controller.setSearchHighlights(terminal.buffer, [
        BufferRangeLine(const CellOffset(0, 0), const CellOffset(1, 0)),
      ]);
      await pump(tester, terminal, controller);
      expect(
        (await colors(tester, 1)).single,
        TerminalThemes.defaultTheme.searchHitBackgroundCurrent,
      );

      const base = TerminalThemes.whiteOnBlack;
      await pump(
        tester,
        terminal,
        controller,
        theme: TerminalTheme(
          cursor: base.cursor,
          selection: base.selection,
          foreground: base.foreground,
          background: base.background,
          black: base.black,
          white: base.white,
          red: base.red,
          green: base.green,
          yellow: base.yellow,
          blue: base.blue,
          magenta: base.magenta,
          cyan: base.cyan,
          brightBlack: base.brightBlack,
          brightRed: base.brightRed,
          brightGreen: base.brightGreen,
          brightYellow: base.brightYellow,
          brightBlue: base.brightBlue,
          brightMagenta: base.brightMagenta,
          brightCyan: base.brightCyan,
          brightWhite: base.brightWhite,
          searchHitBackground: base.searchHitBackground,
          searchHitBackgroundCurrent: red,
          searchHitForeground: base.searchHitForeground,
        ),
      );
      expect((await colors(tester, 1)).single, red);
    });

    test('ranges outside the buffer are left out', () {
      final terminal = _terminal()..write('ab');
      final controller = TerminalController();
      addTearDown(controller.dispose);

      controller.setSearchHighlights(terminal.buffer, [
        BufferRangeLine(const CellOffset(0, 0), const CellOffset(1, 0)),
        BufferRangeLine(const CellOffset(0, 0), const CellOffset(1, 9999)),
      ], currentIndex: 7);

      expect(controller.searchHighlights, hasLength(1));
      expect(controller.currentSearchHighlight, 0);
    });

    /// Highlights (each its own way) the blanks 0, 2 and 4 of row 0.
    void highlightBlanks(Terminal terminal, TerminalController controller) {
      final buffer = terminal.buffer;
      CellAnchor anchor(int x) => buffer.createAnchor(x, 0);
      controller
        ..highlight(p1: anchor(0), p2: anchor(1), color: red)
        ..underline(p1: anchor(2), p2: anchor(3), color: red)
        ..setSearchHighlights(buffer, [
          BufferRangeLine(const CellOffset(4, 0), const CellOffset(5, 0)),
        ]);
    }

    testWidgets('clearing the terminal clears them', (tester) async {
      final terminal = _terminal()..write('\x1b[?25l');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await pump(tester, terminal, controller);
      final plain = await colors(tester, 5);
      highlightBlanks(terminal, controller);
      final shown = await colors(tester, 5);
      expect(shown[0], isNot(plain[0]));
      expect(shown[4], isNot(plain[4]));

      terminal.clear();

      expect(await colors(tester, 5), plain);
    });

    testWidgets('they stay with their terminal and their screen', (
      tester,
    ) async {
      final terminal = _terminal()..write('\x1b[?25l');
      final other = _terminal()..write('\x1b[?25l');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await pump(tester, terminal, controller);
      final plain = await colors(tester, 5);
      highlightBlanks(terminal, controller);
      final buffer = terminal.buffer;
      controller.setSelection(
        buffer.createAnchor(1, 0),
        buffer.createAnchor(2, 0),
      );
      final shown = await colors(tester, 5);

      await pump(tester, other, controller);
      expect(await colors(tester, 5), plain);
      expect(controller.selection, isNull);
      expect(controller.selectionFor(other.buffer), isNull);

      // Shown again on the other screen, then on their own.
      terminal.useAltBuffer();
      await pump(tester, terminal, controller);
      expect(await colors(tester, 5), plain);
      terminal.useMainBuffer();
      final back = await colors(tester, 5);
      expect((back[0], back[4]), (shown[0], shown[4]));
    });

    testWidgets('one made for the other screen waits for it', (tester) async {
      final terminal = _terminal()..write('\x1b[?25l');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await pump(tester, terminal, controller);
      final plain = await colors(tester, 1);
      final p1 = terminal.buffer.createAnchor(0, 0);
      final p2 = terminal.buffer.createAnchor(1, 0);

      terminal.useAltBuffer();
      controller.highlight(p1: p1, p2: p2, color: red);
      expect(await colors(tester, 1), plain);

      terminal.useMainBuffer();
      expect(await colors(tester, 1), [red]);
    });

    testWidgets('matches can go in the build that brings a new theme', (
      tester,
    ) async {
      final terminal = _terminal()..write('\x1b[?25l');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      Future<void> show(TerminalTheme theme, {bool clear = false}) => _pump(
        tester,
        RepaintBoundary(
          key: const ValueKey('pixels'),
          child: Stack(
            children: [
              TerminalView(
                terminal,
                textStyle: _style,
                controller: controller,
                theme: theme,
              ),
              Builder(
                builder: (_) {
                  if (clear) controller.clearSearchHighlights();
                  return const SizedBox();
                },
              ),
            ],
          ),
        ),
      );
      await show(TerminalThemes.defaultTheme);
      controller.setSearchHighlights(terminal.buffer, [
        BufferRangeLine(const CellOffset(0, 0), const CellOffset(1, 0)),
      ]);

      await show(TerminalThemes.whiteOnBlack, clear: true);

      final [match, blank] = await colors(tester, 2);
      expect(match, blank);
    });

    test('a listener may dispose what was just made', () {
      final terminal = _terminal();
      final controller = TerminalController();
      addTearDown(controller.dispose);
      controller.addListener(() {
        for (final made in [
          ...controller.highlights,
          ...controller.underlines,
        ]) {
          made.dispose();
        }
      });
      CellAnchor anchor(int x) => terminal.buffer.createAnchor(x, 0);

      controller
        ..highlight(p1: anchor(0), p2: anchor(1), color: red)
        ..underline(p1: anchor(0), p2: anchor(1), color: red);

      expect(controller.highlights, isEmpty);
      expect(controller.underlines, isEmpty);
    });

    testWidgets('disposing the controller frees them', (tester) async {
      final terminal = _terminal();
      final controller = TerminalController();
      await pump(tester, terminal, controller);
      final buffer = terminal.buffer;
      final base = buffer.createAnchor(0, 0);
      final extent = buffer.createAnchor(1, 0);
      controller.setSelection(base, extent);
      final p1 = buffer.createAnchor(2, 0);
      final underline = controller.underline(
        p1: p1,
        p2: buffer.createAnchor(3, 0),
        color: red,
      );
      final highlight = controller.highlight(p1: p1, p2: p1, color: red);
      await _pump(tester, const SizedBox());

      controller.dispose();

      expect([base, extent, p1].where((anchor) => anchor.attached), isEmpty);
      expect(underline.disposed && highlight.disposed, isTrue);
      underline.dispose();
      highlight.dispose();
    });

    testWidgets('an underline lasts until it is disposed', (tester) async {
      final terminal = _terminal()..write('\x1b[?25l');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await pump(tester, terminal, controller);
      final p2 = terminal.buffer.createAnchor(4, 0);

      final underline = controller.underline(
        p1: terminal.buffer.createAnchor(0, 0),
        p2: p2,
        color: red,
      );

      expect(controller.underlines, [underline]);
      expect(
        underline.rangeFor(terminal.buffer),
        BufferRangeLine(const CellOffset(0, 0), const CellOffset(4, 0)),
      );
      final shown = await redCells(tester);
      expect(shown, [0, 1, 2, 3]);
      underline.dispose();
      expect(await redCells(tester), isEmpty);
      expect(controller.underlines, isEmpty);
      expect(p2.attached, isFalse);
    });
  });

  group('pointer', () {
    const clicks = '\x1b[?1000h\x1b[?1006h';

    /// The middle of cell ([x], [y]).
    Offset cell(int x, int y) => Offset(x * 10 + 5, y * 10 + 5);

    /// What the program gets from now on.
    List<String> outputOf(Terminal terminal) {
      final output = <String>[];
      terminal.onOutput = output.add;
      return output;
    }

    Future<void> wheel(WidgetTester tester, Offset delta) =>
        tester.sendEventToBinding(
          PointerScrollEvent(position: cell(1, 1), scrollDelta: delta),
        );

    /// The buffer row at the top of the view.
    int firstRow(WidgetTester tester) => tester
        .state<TerminalViewState>(find.byType(TerminalView))
        .renderTerminal
        .getCellOffset(Offset.zero)
        .y;

    testWidgets('onHover and onExit', (tester) async {
      final terminal = _terminal(30);
      final hovers = <CellOffset>[];
      var exits = 0;
      await _pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 100,
            child: TerminalView(
              terminal,
              textStyle: _style,
              onHover: (_, offset) => hovers.add(offset),
              onExit: (_) => exits++,
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(150, 5));
      await mouse.moveTo(cell(2, 1));
      await mouse.moveTo(const Offset(150, 5));

      expect(hovers, [CellOffset(2, terminal.buffer.scrollBack + 1)]);
      expect(exits, 1);
    });

    testWidgets('a link opens with Ctrl and a click, which no program gets', (
      tester,
    ) async {
      final terminal = _terminal()
        ..write('$clicks\x1b]8;;https://a.example/\x07link\x1b]8;;\x07 text');
      final links = <String>[];
      final taps = <CellOffset>[];
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          onHyperlinkTap: links.add,
          onTapUp: (_, offset) => taps.add(offset),
        ),
      );
      final output = outputOf(terminal);
      Future<void> click(int x) =>
          tester.tapAt(cell(x, 0), kind: PointerDeviceKind.mouse);

      await click(1);
      expect(links, isEmpty);
      expect(output.join(), '\x1b[<0;2;1M\x1b[<0;2;1m');
      output.clear();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await click(1);
      expect(links, ['https://a.example/']);
      expect(taps, [const CellOffset(1, 0)]);
      expect(output, isEmpty);

      await click(6);
      expect(links, hasLength(1));
      expect(output.join(), '\x1b[<16;7;1M\x1b[<16;7;1m');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('the mouse shows that a link would open', (tester) async {
      final terminal = _terminal()
        ..write('\x1b]8;;https://a.example/\x07link\x1b]8;;\x07 text');
      await _pump(
        tester,
        TerminalView(terminal, textStyle: _style, onHyperlinkTap: (_) {}),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: cell(1, 0));
      Future<MouseCursor?> cursor() async {
        await tester.pump();
        return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      }

      await mouse.moveTo(cell(2, 0));
      expect(await cursor(), SystemMouseCursors.text);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(await cursor(), SystemMouseCursors.click);
      await mouse.moveTo(cell(7, 0));
      expect(await cursor(), SystemMouseCursors.text);
      await mouse.moveTo(cell(2, 0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(await cursor(), SystemMouseCursors.text);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(await cursor(), SystemMouseCursors.click);
      await _pump(tester, TerminalView(terminal, textStyle: _style));
      expect(await cursor(), SystemMouseCursors.text);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('a link is found, and shows, while the program has the mouse', (
      tester,
    ) async {
      final terminal = _terminal()
        ..write('$clicks\x1b]8;;https://a.example/\x07link\x1b]8;;\x07 text');
      final links = <String>[];
      // Not the ratio of the window: 10 px cells of 20 surface pixels.
      await _pump(
        tester,
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2),
          child: TerminalView(
            terminal,
            textStyle: _style,
            onHyperlinkTap: links.add,
          ),
        ),
      );
      final output = outputOf(terminal);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: cell(3, 0));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await mouse.moveTo(cell(3, 0));
      await tester.pump();

      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
      await mouse.down(cell(3, 0));
      await mouse.up();
      expect(links, ['https://a.example/']);
      expect(output, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('the view stands the mouse after its terminal is disposed', (
      tester,
    ) async {
      final terminal = _terminal();
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          onHover: (_, _) {},
          onHyperlinkTap: (_) {},
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: cell(1, 0));
      await mouse.moveTo(cell(2, 0));

      terminal.dispose();
      await mouse.moveTo(cell(3, 0));
      await tester.sendKeyEvent(LogicalKeyboardKey.controlLeft);

      expect(tester.takeException(), isNull);
    });

    testWidgets('onLongPressStart instead of selecting', (tester) async {
      final terminal = _terminal(30);
      final controller = TerminalController();
      addTearDown(controller.dispose);
      final presses = <CellOffset>[];
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          onLongPressStart: (_, offset) => presses.add(offset),
        ),
      );
      await tester.longPressAt(cell(0, 1));

      expect(presses, [CellOffset(0, terminal.buffer.scrollBack + 1)]);
      expect(controller.selection, isNull);
    });

    testWidgets(
      'dragOverridesMouseReporting selects and still reports clicks',
      (tester) async {
        final terminal = _terminal()..write('hello world$clicks');
        final controller = TerminalController();
        addTearDown(controller.dispose);
        await _pump(
          tester,
          TerminalView(
            terminal,
            textStyle: _style,
            controller: controller,
            dragOverridesMouseReporting: true,
          ),
        );
        final output = outputOf(terminal);

        final mouse = await tester.startGesture(
          cell(0, 0) - const Offset(4, 0),
          kind: PointerDeviceKind.mouse,
        );
        expect(output, isEmpty);
        await mouse.moveTo(cell(4, 0) + const Offset(4, 0));
        await mouse.up();
        expect(output, isEmpty);
        expect(terminal.buffer.getText(controller.selection), 'hello');

        await tester.pump(const Duration(seconds: 1));
        await tester.tapAt(cell(8, 0), kind: PointerDeviceKind.mouse);
        expect(output.join(), '\x1b[<0;9;1M\x1b[<0;9;1m');
      },
    );

    testWidgets('a click after a drag is not the click the drag kept back', (
      tester,
    ) async {
      final terminal = _terminal()..write('hello world$clicks');
      final taps = <CellOffset>[];
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          dragOverridesMouseReporting: true,
          onTapUp: (_, cell) => taps.add(cell),
        ),
      );
      final output = outputOf(terminal);
      final mouse = await tester.startGesture(
        cell(0, 0),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(cell(4, 0));
      await mouse.up();

      terminal.write('\x1b[?1000l');
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(cell(8, 0), kind: PointerDeviceKind.mouse);

      expect(output, isEmpty);
      expect(taps, [const CellOffset(8, 0)]);
    });

    testWidgets('shiftOverridesMouseReporting keeps Shift for the view', (
      tester,
    ) async {
      // XTSHIFTESCAPE: the program wants the mouse with Shift too.
      final terminal = _terminal()..write('hello$clicks\x1b[>1s');
      Future<void> pump({required bool overrides}) => _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          shiftOverridesMouseReporting: overrides,
        ),
      );
      final output = outputOf(terminal);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);

      await pump(overrides: false);
      await tester.tapAt(cell(1, 0), kind: PointerDeviceKind.mouse);
      expect(output, isNotEmpty);
      output.clear();

      await pump(overrides: true);
      await tester.tapAt(cell(1, 0), kind: PointerDeviceKind.mouse);
      expect(output, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    });

    testWidgets('with Shift overridden, a sideways wheel scrolls', (
      tester,
    ) async {
      final terminal = _terminal(50)..write('$clicks\x1b[>1s');
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          shiftOverridesMouseReporting: true,
        ),
      );
      final output = outputOf(terminal);
      final bottom = firstRow(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      // What some systems make of Shift and the wheel.
      await wheel(tester, const Offset(-10, 0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      expect(firstRow(tester), bottom - 1);
      expect(output, isEmpty);
    });

    testWidgets('a program that wants Shift gets a click over a selection', (
      tester,
    ) async {
      final terminal = _terminal()..write('hello$clicks\x1b[>1s');
      final controller = TerminalController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          dragOverridesMouseReporting: true,
        ),
      );
      final output = outputOf(terminal);
      controller.setSelection(
        terminal.buffer.createAnchor(0, 0),
        terminal.buffer.createAnchor(2, 0),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(cell(4, 0), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      expect(output.join(), '\x1b[<4;5;1M\x1b[<4;5;1m');
    });

    testWidgets('mouseWheelSensitivity repeats the reports, not the scroll', (
      tester,
    ) async {
      final terminal = _terminal(50);
      await _pump(
        tester,
        TerminalView(terminal, textStyle: _style, mouseWheelSensitivity: 3),
      );
      final output = outputOf(terminal);
      const up = Offset(0, -10);
      final bottom = firstRow(tester);

      await wheel(tester, up);
      expect(firstRow(tester), bottom - 1);

      terminal.write(clicks);
      await wheel(tester, up);
      expect(output.join(), '\x1b[<64;2;2M' * 3);

      output.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(tester, up);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(output.join(), '\x1b[<80;2;2M' * 3);
    });

    testWidgets('suspended, the program has no part in how much scrolls', (
      tester,
    ) async {
      final terminal = _terminal(50)..write(clicks);
      final controller = TerminalController(suspendPointerInput: true);
      addTearDown(controller.dispose);
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          controller: controller,
          mouseWheelSensitivity: 3,
          touchScrollLinesPerWheelEvent: 3,
        ),
      );
      final output = outputOf(terminal);
      final bottom = firstRow(tester);
      await wheel(tester, const Offset(0, -10));
      expect(firstRow(tester), bottom - 1);

      final finger = await tester.startGesture(cell(1, 1));
      await finger.moveBy(const Offset(0, 50));
      await finger.moveBy(const Offset(0, 20));
      expect(firstRow(tester), lessThan(bottom - 4));
      await finger.cancel();
      expect(output, isEmpty);
    });

    testWidgets('touchScrollLinesPerWheelEvent groups the rows of a finger', (
      tester,
    ) async {
      final terminal = _terminal()..write(clicks);
      await _pump(
        tester,
        TerminalView(
          terminal,
          textStyle: _style,
          touchScrollLinesPerWheelEvent: 3,
        ),
      );
      final output = outputOf(terminal);
      final finger = await tester.startGesture(cell(1, 1));
      await finger.moveBy(const Offset(0, 50));
      await finger.moveBy(const Offset(0, 20));
      expect(output.join(), startsWith('\x1b[<64;'));
      expect('M'.allMatches(output.join()), hasLength(2));
      await finger.cancel();
    });
  });

  test('clipboardTerminalShortcuts and isFingerPointer', () {
    expect(clipboardTerminalShortcuts.values, [
      isA<CopySelectionTextIntent>(),
      isA<PasteTextIntent>(),
      isA<SelectAllTextIntent>(),
    ]);
    expect(isFingerPointer(PointerDeviceKind.stylus), isTrue);
    expect(isFingerPointer(PointerDeviceKind.mouse), isFalse);
    expect(isFingerPointer(null), isFalse);
  });
}
