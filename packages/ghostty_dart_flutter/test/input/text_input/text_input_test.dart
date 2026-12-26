import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/src/seams/terminal_seams.dart';

import '../keyboard/input_harness.dart';

Map<String, Object?> clientConfig(WidgetTester tester) =>
    tester.testTextInput.setClientArgs!;

void main() {
  group('connection', () {
    testWidgets(
      'opens on focus with the terminal configuration',
      (tester) async {
        // The test engine's languages include Chinese.
        tester.platformDispatcher.localesTestValue = const [Locale('es')];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        final h = await InputHarness.pump(tester);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        final config = clientConfig(tester);
        expect(config['enableDeltaModel'], isTrue);
        expect(config['autocorrect'], isFalse);
        expect(config['enableSuggestions'], isFalse);
        expect(config['enableIMEPersonalizedLearning'], isFalse);
        expect(config['smartDashesType'], '0');
        expect(config['smartQuotesType'], '0');
        expect(config['obscureText'], isFalse);
        expect(config['viewId'], tester.view.viewId);
        expect(
          (config['inputType']! as Map<Object?, Object?>)['name'],
          defaultTargetPlatform == TargetPlatform.android && !kIsWeb
              ? 'TextInputType.visiblePassword'
              : 'TextInputType.text',
        );
        // The sentinel, caret at its end.
        expect(tester.testTextInput.editingState!['text'], '  ');
        expect(tester.testTextInput.editingState!['selectionBase'], 2);
        // Losing focus closes it.
        h.otherNode.requestFocus();
        await tester.pump();
        expect(tester.testTextInput.hasAnyClients, isFalse);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.linux,
      }),
    );

    for (final (locales, keyboardType, name) in [
      (const [Locale('en', 'US'), Locale('ja', 'JP')], null, 'emailAddress'),
      (const [Locale('zh', 'TW')], null, 'emailAddress'),
      (const [Locale('ko')], TextInputType.url, 'url'),
    ]) {
      testWidgets(
        'on Android, $locales and $keyboardType ask for $name',
        (tester) async {
          tester.platformDispatcher.localesTestValue = locales;
          addTearDown(tester.platformDispatcher.clearLocalesTestValue);
          await InputHarness.pump(tester, keyboardType: keyboardType);
          expect(
            clientConfig(tester)['inputType'],
            containsPair('name', 'TextInputType.$name'),
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
        skip: kIsWeb, // The browser's fields compose in every language.
      );
    }

    testWidgets('closeKeyboard and requestKeyboard', (tester) async {
      final h = await InputHarness.pump(tester);
      final state = h.scopeKey.currentState!..closeKeyboard();
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isFalse);
      expect(h.focusNode.hasFocus, isTrue);
      state.requestKeyboard();
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  });

  group('committed text', () {
    testWidgets('an insertion is sent and the state reset', (tester) async {
      final h = await InputHarness.pump(tester);
      await sendDeltas(tester, [delta('  ', 'é', 2, 2)]);
      expect(h.output, ['é']);
      expect(tester.testTextInput.editingState!['text'], '  ');
    });

    testWidgets('whole-value updates work too (no delta support)', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '  ok',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await tester.pump();
      expect(h.output, ['ok']);
    });

    testWidgets('deleting sentinel characters sends one Backspace each', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await sendDeltas(tester, [delta('  ', '', 1, 2)]);
      expect(h.output, ['\x7f']);
      // Samsung's deleteSurroundingText(2).
      await sendDeltas(tester, [delta('  ', '', 0, 2)]);
      expect(h.output, ['\x7f', '\x7f', '\x7f']);
      // DECBKM: Backspace sends BS.
      h.controller.write('\x1b[?67h');
      await sendDeltas(tester, [delta('  ', '', 1, 2)]);
      expect(h.output.last, '\x08');
    });

    testWidgets(
      'a held Backspace on iOS outlasts resets that are late',
      (tester) async {
        final h = await InputHarness.pump(tester);
        var text = tester.testTextInput.editingState!['text'] as String;
        // Two seconds of it, without any of the resets.
        for (var i = 0; i < 16 && text.isNotEmpty; i++) {
          final end = text.length;
          await sendDeltas(tester, [delta(text, '', end - 1, end)]);
          text = text.substring(1);
        }
        expect(h.sent, '\x7f' * 16);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      skip: kIsWeb, // A browser on iOS has its own text input.
    );

    testWidgets(
      'Return on iOS, reported as an action and as text, is one Enter',
      (tester) async {
        final h = await InputHarness.pump(tester);
        // The engine sends the action at once, and the text in a batch with
        // the letters that are still waiting.
        await tester.testTextInput.receiveAction(TextInputAction.newline);
        await sendDeltas(tester, [
          delta('  ', 'ls', 2, 2),
          delta('  ls', '\n', 4, 4),
        ]);
        expect(h.sent, 'ls\r');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      skip: kIsWeb, // A browser on iOS has its own text input.
    );

    testWidgets('a soft-keyboard newline is a carriage return', (tester) async {
      final h = await InputHarness.pump(tester);
      await sendDeltas(tester, [delta('  ', 'ls\n', 2, 2)]);
      expect(h.sent, 'ls\r');
      await tester.testTextInput.receiveAction(TextInputAction.newline);
      await tester.pump();
      expect(h.sent, 'ls\r\r');
    });

    testWidgets('a latched Ctrl turns the next character into a key', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      h.seams.latchedModifiers.value = KeyModifiers.ctrl;
      await sendDeltas(tester, [delta('  ', 'c', 2, 2)]);
      expect(h.output, ['\x03']);
      expect(h.seams.latchedModifiers.value, KeyModifiers.none);
      await sendDeltas(tester, [delta('  ', 'c', 2, 2)]);
      expect(h.output, ['\x03', 'c']);
    });

    testWidgets('readOnly opens no connection', (tester) async {
      await InputHarness.pump(tester, readOnly: true);
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });
  });

  group('composing', () {
    testWidgets('the preedit is drawn at the cursor and committed', (
      tester,
    ) async {
      const style = TextStyle(fontFamily: 'TestMono', fontSize: 14);
      final h = await InputHarness.pump(tester, textStyle: style);
      h.controller.write('abc');
      await tester.pump();
      await sendDeltas(tester, [
        delta('  ', 'に', 2, 2, composingBase: 2, composingExtent: 3),
      ]);
      expect(h.output, isEmpty);
      expect(h.composing, [true]);
      final preedit = find.byKey(
        const ValueKey('ghostty_dart_flutter.composing'),
      );
      expect(preedit, findsOneWidget);
      final text = tester.widget<Text>(preedit);
      expect(text.data, 'に');
      expect(text.style!.fontFamily, 'TestMono');
      expect(text.style!.decoration, TextDecoration.underline);
      // At the cursor cell: column 3, row 0, 10 × 20 cells.
      expect(tester.getTopLeft(preedit), scopeOffset + const Offset(30, 0));
      // While composing, keys belong to the IME.
      expect(await tapKey(tester, LogicalKeyboardKey.enter), isFalse);
      expect(h.output, isEmpty);
      // The IME commits the conversion.
      await sendDeltas(tester, [delta('  に', '日本', 2, 3)]);
      expect(h.output, ['日本']);
      expect(h.composing, [true, false]);
      expect(preedit, findsNothing);
      expect(tester.testTextInput.editingState!['text'], '  ');
    });

    testWidgets('a collapsed composing region commits (Android)', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await sendDeltas(tester, [
        delta('  ', 'hi', 2, 2, composingBase: 2, composingExtent: 4),
      ]);
      expect(h.output, isEmpty);
      await sendDeltas(tester, [delta('  hi', '', -1, -1, caret: 4)]);
      expect(h.output, ['hi']);
      expect(h.composing, [true, false]);
    });

    // Replays what the Windows engine sends while an IME composes a
    // syllable and then commits the conversion.
    //
    // Two Windows behaviours make this the case that caught the bug:
    // a composition **starts** as a non-text update whose composing region is
    // collapsed (there is no preedit to show yet), and every change re-sends
    // the **whole** preedit rather than a delta of it. Writing the editing
    // state back at that point drops the composing region as far as the
    // engine knows, and it then reports the preedit as inserted text with no
    // composing region: the program receives the composition again on every
    // keystroke.
    testWidgets('a Windows composition is not reset while it is open', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      // Every `TextInput.setEditingState` the app sends to the platform, i.e.
      // every time it writes the hidden editing state back.
      List<MethodCall> stateWrites() => tester.testTextInput.log
          .where((call) => call.method == 'TextInput.setEditingState')
          .toList();
      final writesAtAttach = stateWrites().length;

      // Step 1 — the user presses the first key of the syllable and the IME
      // starts composing. The platform reports only the start of a
      // composition: the composing region is collapsed at the caret and no
      // text exists yet, so the text still equals the idle sentinel "  ".
      // Nothing is committed, so the program receives nothing, and the state
      // must not be written back: that write is what tells the engine the
      // composition ended.
      await sendDeltas(tester, [
        delta('  ', '', -1, -1, caret: 2, composingBase: 2, composingExtent: 2),
      ]);
      expect(h.output, isEmpty);
      expect(stateWrites(), hasLength(writesAtAttach));

      // Step 2 — the user types the rest of the syllable. The IME now has a
      // preedit ("に", then "にほ") and reports it inside a composing region;
      // the whole preedit is re-sent on each change. A preedit is not text
      // for the program: still nothing sent, still no write back.
      await sendDeltas(tester, [
        delta('  ', 'に', 2, 2, composingBase: 2, composingExtent: 3),
      ]);
      await sendDeltas(tester, [
        delta('  に', 'ほ', 3, 3, composingBase: 2, composingExtent: 4),
      ]);
      expect(h.output, isEmpty);
      expect(h.composing, [true]);
      expect(stateWrites(), hasLength(writesAtAttach));

      // Step 3 — the user picks the conversion: the preedit becomes 日本 and
      // the composing region is gone. Now the text is the program's, so it is
      // sent once and only now is the state written back — to the sentinel,
      // which Backspace detection needs.
      await sendDeltas(tester, [delta('  にほ', '日本', 2, 4)]);
      expect(h.output, ['日本']);
      expect(h.composing, [true, false]);
      expect(stateWrites(), hasLength(writesAtAttach + 1));
      expect(tester.testTextInput.editingState!['text'], '  ');
    });

    // Japanese and Korean IMEs commit a part with the key that starts the
    // next, inside one composition. The engine (`OnImeComposition` in
    // flutter_window.cc) then sends the result as a preedit and the new
    // preedit as an insertion after it.
    for (final (preedit, result, next) in [
      ('きょう', '今日', 'は'),
      ('가', '가', '나'),
    ]) {
      testWidgets('Windows commits $result and goes on composing $next', (
        tester,
      ) async {
        final h = await InputHarness.pump(tester);
        const start = 2;
        final resultEnd = start + result.length;
        final nextEnd = resultEnd + next.length;
        Future<void> change(
          String oldText,
          String text,
          int from,
          int to, {
          int composing = start,
        }) => sendDeltas(tester, [
          delta(
            oldText,
            text,
            from,
            to,
            composingBase: composing,
            composingExtent: from + text.length,
          ),
        ]);

        await sendDeltas(tester, [
          delta(
            '  ',
            '',
            -1,
            -1,
            caret: 2,
            composingBase: 2,
            composingExtent: 2,
          ),
        ]);
        await change('  ', preedit, start, start);
        expect(h.output, isEmpty);

        await change('  $preedit', result, start, start + preedit.length);
        await change(
          '  $result',
          next,
          resultEnd,
          resultEnd,
          composing: resultEnd,
        );
        expect(h.output, [result]);

        await change(
          '  $result$next',
          next,
          resultEnd,
          nextEnd,
          composing: resultEnd,
        );
        await sendDeltas(tester, [
          delta('  $result$next', '', -1, -1, caret: nextEnd),
        ]);
        expect(h.output, [result, next]);
        expect(tester.testTextInput.editingState!['text'], '  ');
      });
    }
  });

  group('IME rectangles', () {
    testWidgets('caret and composing rects follow the cursor, once per frame', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await tester.pump();
      List<MethodCall> calls(String method) => tester.testTextInput.log
          .where((call) => call.method == method)
          .toList();

      final transform = calls('TextInput.setEditableSizeAndTransform').last;
      final args = transform.arguments as Map<Object?, Object?>;
      final matrix = (args['transform']! as List<Object?>).cast<double>();
      if (kIsWeb) {
        // The browser's text field sits on the cursor, after its sentinel.
        expect(args['width'], h.geometry.viewSize.width + 2 * 10);
        expect(args['height'], 20);
        expect(matrix[12], scopeOffset.dx - 2 * 10);
      } else {
        expect(args['width'], h.geometry.viewSize.width);
        expect(args['height'], h.geometry.viewSize.height);
        expect(matrix[12], scopeOffset.dx);
      }
      expect(matrix[13], scopeOffset.dy);
      Map<Object?, Object?> lastCaret() =>
          calls('TextInput.setCaretRect').last.arguments
              as Map<Object?, Object?>;
      expect(lastCaret(), {'x': 0.0, 'y': 0.0, 'width': 10.0, 'height': 20.0});

      tester.testTextInput.log.clear();
      h.controller
        ..write('ab')
        ..write('\r\ncd');
      await tester.pump();
      await tester.idle(); // the platform messages are delivered async
      expect(calls('TextInput.setCaretRect'), hasLength(1));
      expect(calls('TextInput.setMarkedTextRect'), hasLength(1));
      expect(lastCaret(), {
        'x': 20.0,
        'y': 20.0,
        'width': 10.0,
        'height': 20.0,
      });
      // Nothing moved: nothing sent.
      tester.testTextInput.log.clear();
      h.controller.write('\x1b[m');
      await tester.pump();
      await tester.idle();
      expect(calls('TextInput.setCaretRect'), isEmpty);
    });

    testWidgets('password input sets obscureText', (tester) async {
      final sink = _PasswordSink();
      await InputHarness.pump(tester, text: sink);
      expect(clientConfig(tester)['obscureText'], isFalse);
      sink.password = true;
      await tester.pump();
      expect(clientConfig(tester)['obscureText'], isTrue);
      expect(clientConfig(tester)['enableSuggestions'], isFalse);
    });

    for (final keyboardType in [null, TextInputType.emailAddress]) {
      testWidgets(
        'on Android a password with $keyboardType is typed in a text field',
        (tester) async {
          tester.platformDispatcher.localesTestValue = const [Locale('ja')];
          addTearDown(tester.platformDispatcher.clearLocalesTestValue);
          final sink = _PasswordSink();
          await InputHarness.pump(
            tester,
            text: sink,
            keyboardType: keyboardType,
          );
          sink.password = true;
          await tester.pump();
          expect(
            clientConfig(tester)['inputType'],
            containsPair('name', 'TextInputType.text'),
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
        skip: kIsWeb, // The browser has its own password field.
      );
    }
  });

  group('widget updates', () {
    testWidgets('dispose while composing does not notify', (tester) async {
      final h = await InputHarness.pump(tester);
      await sendDeltas(tester, [
        delta('  ', 'に', 2, 2, composingBase: 2, composingExtent: 3),
      ]);
      expect(h.composing, [true]);
      await tester.pumpWidget(const SizedBox());
      expect(h.composing, [true]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('deleteDetection false idles at an empty text', (tester) async {
      final h = await InputHarness.pump(tester);
      expect(tester.testTextInput.editingState!['text'], '  ');
      await tester.pumpWidget(h.build(deleteDetection: false));
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(tester.testTextInput.editingState!['text'], '');
    });

    testWidgets('keyboardType and keyboardAppearance update the config', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await tester.pumpWidget(
        h.build(
          keyboardType: TextInputType.emailAddress,
          keyboardAppearance: Brightness.dark,
        ),
      );
      await tester.pump();
      final config = clientConfig(tester);
      expect(
        (config['inputType']! as Map<Object?, Object?>)['name'],
        'TextInputType.emailAddress',
      );
      expect(config['keyboardAppearance'], 'Brightness.dark');
    });

    testWidgets('readOnly and hardwareKeyboardOnly close a live connection', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await tester.pumpWidget(h.build(readOnly: true));
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await tester.pumpWidget(h.build());
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await tester.pumpWidget(h.build(hardwareKeyboardOnly: true));
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });

    testWidgets('composingBackgroundColor fills behind the preedit', (
      tester,
    ) async {
      final h = await InputHarness.pump(tester);
      await tester.pumpWidget(
        h.build(composingBackgroundColor: const Color(0xFF123456)),
      );
      await sendDeltas(tester, [
        delta('  ', 'k', 2, 2, composingBase: 2, composingExtent: 3),
      ]);
      final fill = find.ancestor(
        of: find.byKey(const ValueKey('ghostty_dart_flutter.composing')),
        matching: find.byType(ColoredBox),
      );
      expect(tester.widget<ColoredBox>(fill).color, const Color(0xFF123456));
    });
  });
}

/// A text sink whose password heuristic the test controls.
class _PasswordSink extends Fake
    with ChangeNotifier
    implements TerminalTextSink {
  bool _password = false;

  set password(bool value) {
    _password = value;
    notifyListeners();
  }

  @override
  bool get isPasswordInput => _password;

  @override
  bool get isDisposed => false;

  @override
  GridPoint? get cursorViewportCell => const GridPoint.viewport(0, 0);

  @override
  void sendFocus({required bool focused}) {}
}
