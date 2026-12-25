// The members of xterm2's TerminalView, TerminalViewState and
// TerminalController that the adapter adds (ADR 0016): custom copy and paste,
// the geometry, the scroll controller and the selection per buffer.

import 'package:flutter/gestures.dart';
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

      terminal.write('\x1b[?1049h');
      await tester.pump();
      expect(scroll.position.maxScrollExtent, 0);

      terminal.write('\x1b[?1049l');
      await tester.pump();
      expect(scroll.offset, 410);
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
}
