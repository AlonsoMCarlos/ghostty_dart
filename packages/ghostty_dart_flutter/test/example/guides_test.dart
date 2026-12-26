// The code blocks of the guides in doc/ come from example/lib/guides
// (tool/check_excerpts.dart): what the guides say about them is checked here.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

// The examples have no pubspec of their own (they use this package's
// dependencies), so they can only be reached by path.
// ignore_for_file: avoid_relative_lib_imports
import '../../example/lib/guides/appearance.dart' as appearance;
import '../../example/lib/guides/connecting_a_program.dart' as connecting;
import '../../example/lib/guides/getting_started.dart' as started;
import '../../example/lib/guides/images.dart' as images;
import '../../example/lib/guides/keyboard_and_text_input.dart' as keyboard;
import '../../example/lib/guides/performance.dart' as performance;
import '../../example/lib/guides/selection_and_clipboard.dart' as clipboard;
import '../../example/lib/guides/size_and_layout.dart' as layout;
import '../../example/lib/guides/touch_mouse_and_scrolling.dart' as touch;

void main() {
  late VtTerminalController controller;
  late List<int> sent;

  setUp(() {
    sent = [];
    controller = VtTerminalController(onOutput: sent.addAll);
  });
  tearDown(() => controller.dispose());

  String sentText() => utf8.decode(sent);

  Future<void> pump(WidgetTester tester, WidgetBuilder builder) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Builder(builder: builder)),
      ),
    );
    await tester.pump();
  }

  Future<void> focus(WidgetTester tester) async {
    await tester.tap(find.byType(VtTerminalView));
    await tester.pump(kDoubleTapTimeout);
    sent.clear();
  }

  VtTerminalController shown(WidgetTester tester) =>
      tester.widget<VtTerminalView>(find.byType(VtTerminalView)).controller;

  Offset cellAt(WidgetTester tester, int x, int y) => tester
      .state<VtTerminalViewState>(find.byType(VtTerminalView))
      .globalCellRect(GridPoint.viewport(x, y))
      .center;

  group('getting started', () {
    testWidgets('the app shows its greeting and echoes', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: started.TerminalScreen()),
      );
      await tester.pump();
      final terminal = shown(tester)..sendText('abc');
      expect(_text(terminal), 'Hello, terminal!\nabc');
      await tester.pumpWidget(const SizedBox());
      expect(terminal.terminal.isDisposed, isTrue);
    });
  });

  group('connecting a program', () {
    testWidgets('output, input, size and end', (tester) async {
      final program = _FakeProgram();
      await pump(tester, (_) => connecting.ProgramView(program: program));
      final terminal = shown(tester);
      expect(program.size, (terminal.cols, terminal.rows));

      program.controller.add(utf8.encode('\$ '));
      await tester.pump();
      terminal.sendText('ls');
      expect(utf8.decode(program.input), 'ls');

      await program.controller.close();
      await tester.pump();
      expect(_text(terminal), contains('[the program has ended]'));

      await tester.pumpWidget(const SizedBox());
      expect(program.closed, isTrue);
    });

    test('a second client types but does not answer', () {
      final program = _FakeProgram();
      final mirror = connecting.secondClient(program);
      addTearDown(mirror.dispose);
      mirror
        ..write('\x1b[6n')
        ..sendText('x');
      expect(utf8.decode(program.input), 'x');
    });
  });

  group('appearance', () {
    testWidgets('font, cursor and translucent views build', (tester) async {
      for (final build in [
        appearance.font,
        appearance.cursor,
        appearance.translucent,
      ]) {
        await pump(tester, (_) => build(controller));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('themes', (tester) async {
      addTearDown(appearance.controller.dispose);
      expect(appearance.controller.theme, appearance.nord);
      appearance.changeTheme();
      expect(appearance.controller.theme, VtTerminalTheme.defaultTheme);
    });

    testWidgets('the zoom reaches the view when a pinch ends', (tester) async {
      await pump(
        tester,
        (_) => appearance.ZoomableTerminal(controller: controller),
      );
      final center = tester.getCenter(find.byType(VtTerminalView));
      final a = await tester.startGesture(center - const Offset(20, 0));
      final b = await tester.startGesture(center + const Offset(20, 0));
      await tester.pump();
      await a.moveBy(const Offset(-60, 0));
      await b.moveBy(const Offset(60, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      final view = tester.widget<VtTerminalView>(find.byType(VtTerminalView));
      expect(view.zoom, greaterThan(1));
    });
  });

  group('keyboard and text input', () {
    Future<void> chord(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
    }) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    testWidgets('an app shortcut never reaches the program', (tester) async {
      var searches = 0;
      await pump(
        tester,
        (_) => keyboard.appShortcut(controller, () => searches++),
      );
      await focus(tester);
      await chord(tester, LogicalKeyboardKey.keyF, shift: true);
      expect((searches, sentText()), (1, ''));
      await chord(tester, LogicalKeyboardKey.keyF);
      expect((searches, sentText()), (1, '\x06'));
    });

    testWidgets('the shortcut map replaces the default one', (tester) async {
      controller.write('text');
      await pump(tester, (_) => keyboard.copyWithCtrlC(controller));
      await focus(tester);
      await chord(tester, LogicalKeyboardKey.keyA, shift: true);
      expect(controller.selectedText, 'text');
      expect(sentText(), isEmpty);
      await chord(tester, LogicalKeyboardKey.keyA);
      expect(sentText(), '\x01', reason: 'Ctrl+A is still the shell\'s');
    });

    testWidgets('a key hook sends text, or nothing', (tester) async {
      await pump(tester, (_) => keyboard.macros(controller));
      await focus(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      expect(sentText(), 'help\r');
      sent.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      expect(sentText(), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      expect(sentText(), isNotEmpty);
    });

    testWidgets('the toolbar sends keys', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: keyboard.MobileTerminal(controller: controller)),
      );
      await tester.tap(find.text('Esc'));
      expect(sentText(), '\x1b');
    });

    testWidgets('the button opens the soft keyboard', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: keyboard.TerminalWithKeyboardButton(controller: controller),
        ),
      );
      tester.testTextInput.hide();
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
    });

    test('text and keys from code', () {
      keyboard.sendKeys(controller);
      expect(sentText(), 'git status\r');
    });
  });

  group('touch, mouse and scrolling', () {
    testWidgets('a tap on a link opens it, if it is https', (tester) async {
      controller.write(
        '\x1b]8;;https://dart.dev\x1b\\docs\x1b]8;;\x1b\\ '
        '\x1b]8;;file:///etc/passwd\x1b\\file\x1b]8;;\x1b\\',
      );
      final opened = <Uri>[];
      await pump(tester, (_) => touch.links(controller, opened.add));
      await tester.tapAt(cellAt(tester, 1, 0));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(cellAt(tester, 6, 0));
      await tester.pump(kDoubleTapTimeout);
      expect(opened, [Uri.parse('https://dart.dev')]);
    });

    testWidgets('a right click opens the menu', (tester) async {
      controller.write('text');
      await pump(tester, (context) => touch.contextMenu(context, controller));
      await tester.tapAt(
        cellAt(tester, 1, 1),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(controller.selectedText, 'text');
    });

    testWidgets('a filtered program gets the wheel only', (tester) async {
      controller.write('some text\x1b[?1000h\x1b[?1006h');
      await pump(tester, (_) => touch.selectOnly(controller));
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      final at = cellAt(tester, 1, 0);
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.sendEventToBinding(mouse.down(at));
      await tester.sendEventToBinding(mouse.up());
      expect(sentText(), isEmpty);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      expect(sentText(), startsWith('\x1b[<65;'));
    });

    testWidgets('a scroll hook takes the finger, not the wheel', (
      tester,
    ) async {
      controller.write('line\r\n' * 200);
      var rows = 0;
      await pump(
        tester,
        (_) => touch.touchOnlyHistory(controller, (r) => rows += r),
      );
      final bottom = controller.scrollbar.offset;
      await tester.drag(find.byType(VtTerminalView), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(rows, lessThan(0));
      expect(controller.scrollbar.offset, bottom);
    });

    testWidgets('the button counts the lines below', (tester) async {
      controller.write('line\r\n' * 100);
      await pump(tester, (_) => touch.ScrollPosition(controller: controller));
      expect(find.byType(TextButton), findsNothing);
      controller.scrollViewport(const ViewportScroll.delta(-7));
      await tester.pump();
      await tester.tap(find.text('7 lines below'));
      await tester.pump();
      expect(find.byType(TextButton), findsNothing);
    });
  });

  group('selection and clipboard', () {
    String? copied;
    setUp(() {
      copied = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            if (call.method == 'Clipboard.getData') {
              return {'text': 'one\ntwo'};
            }
            return null;
          });
    });

    testWidgets('copies the selection', (tester) async {
      controller
        ..write('copied text')
        ..selectAll();
      await clipboard.copySelection(controller);
      expect(copied, 'copied text');
      expect(controller.selection, isNull);
    });

    testWidgets('asks before an unsafe paste', (tester) async {
      await pump(
        tester,
        (context) => clipboard.confirmPaste(context, controller),
      );
      await focus(tester);
      for (final (answer, expected) in [('Cancel', ''), ('Paste', 'one')]) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.insert);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
        expect(sentText(), startsWith(expected));
        if (expected.isEmpty) expect(sentText(), isEmpty);
      }
    });

    testWidgets('lets the program copy', (tester) async {
      clipboard.allowProgramCopies(controller);
      controller.write('\x1b]52;c;${base64.encode(utf8.encode('yank'))}\x07');
      await tester.pump();
      expect(copied, 'yank');
    });

    test('finds, highlights and clears', () {
      controller.write('an error\r\n${'line\r\n' * 50}another error\r\n');
      final finder = clipboard.TerminalFinder(controller);
      expect(finder.find('error'), 2);
      expect(_text(controller), contains('another error'));
      expect(controller.scrollbar.offset, controller.scrollbar.total - 24);
      expect(controller.highlights, hasLength(2));
      expect(finder.find('nothing'), 0);
      expect(controller.highlights, isEmpty);
    });
  });

  group('size and layout', () {
    testWidgets('a fixed grid keeps its size', (tester) async {
      await pump(tester, (_) => layout.fixedSize(controller));
      expect((controller.cols, controller.rows), (80, 24));
      expect(tester.takeException(), isNull);
    });

    testWidgets('resizes once the soft keyboard has settled', (tester) async {
      controller.write('line\r\n' * 300);
      final sizes = <int>[];
      controller.onResize = (_, rows, _, _) => sizes.add(rows);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> keyboard(double height) async {
        tester.view.viewInsets = FakeViewPadding(bottom: height);
        await tester.pump(const Duration(milliseconds: 16));
        // The cursor's row, the last one, is in sight all the time.
        final view = tester.state<VtTerminalViewState>(
          find.byType(VtTerminalView),
        );
        final bottom = tester.getRect(find.byType(Scaffold)).bottom - height;
        expect(view.globalCursorRect.bottom, lessThanOrEqualTo(bottom));
        expect(
          view.globalCursorRect.bottom,
          greaterThan(bottom - 2 * view.cellSize.height),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: layout.SettledTerminal(controller: controller)),
        ),
      );
      await tester.pump();
      final tall = sizes.single;
      for (final height in [50.0, 120.0, 200.0, 240.0]) {
        await keyboard(height);
      }
      expect(sizes, [tall], reason: 'the keyboard is still opening');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(sizes, [tall, lessThan(tall)]);

      for (final height in [200.0, 120.0, 50.0, 0.0]) {
        await keyboard(height);
      }
      expect(sizes, hasLength(2), reason: 'the keyboard is still closing');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(sizes, [tall, lessThan(tall), tall]);
    });

    testWidgets('the popup is under the cursor', (tester) async {
      controller.write('abc');
      final view = GlobalKey<VtTerminalViewState>();
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Stack(
                children: [
                  VtTerminalView(key: view, controller: controller),
                  layout.CompletionPopup(view: view, child: const Text('x')),
                ],
              );
            },
          ),
        ),
      );
      rebuild(() {});
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('x')),
        view.currentState!.globalCursorRect.bottomLeft,
      );
    });

    testWidgets('hidden tabs keep up with the size', (tester) async {
      final other = VtTerminalController();
      addTearDown(other.dispose);
      await pump(
        tester,
        (_) =>
            layout.TerminalTabs(controllers: [controller, other], current: 0),
      );
      expect((other.cols, other.rows), (controller.cols, controller.rows));
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('images can be turned off', () {
    final none = images.withoutImages();
    addTearDown(none.dispose);
    expect(none.terminal.kittyImageStorageLimit, 0);
  });

  testWidgets('performance options', (tester) async {
    await pump(tester, (_) => performance.thumbnail(controller));
    expect(tester.takeException(), isNull);
    final long = performance.longHistory();
    addTearDown(long.dispose);
    expect(long.terminal.scrollbackMaxLines, 100000);
  });
}

String _text(VtTerminalController controller) =>
    TerminalFormatter(controller.terminal).formatText();

class _FakeProgram implements connecting.Program {
  final controller = StreamController<Uint8List>();
  final input = <int>[];
  (int, int)? size;
  var closed = false;

  @override
  Stream<Uint8List> get output => controller.stream;

  @override
  void write(Uint8List bytes) => input.addAll(bytes);

  @override
  void resize(int columns, int rows) => size = (columns, rows);

  @override
  void close() => closed = true;
}
