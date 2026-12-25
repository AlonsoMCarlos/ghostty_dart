// The members of xterm2 5.6.0 that Terminal has beyond xterm 4.0.0
// (ADR 0016), except the clipboard's (clipboard_test.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_xterm/core.dart';

void main() {
  late Terminal terminal;
  final output = <String>[];

  setUp(() {
    output.clear();
    terminal = Terminal(onOutput: output.add);
  });
  tearDown(() => terminal.dispose());

  void osc(String text) => terminal.write('\x1b]$text\x1b\\');

  group('callbacks', () {
    test('onCurrentDirectoryChange', () {
      final uris = <String>[];
      terminal.onCurrentDirectoryChange = uris.add;

      osc('7;file://host/tmp');
      osc('9;9;/var');

      expect(uris, ['file://host/tmp', '/var']);
    });

    test('onNotification', () {
      final notifications = <(String, String)>[];
      terminal.onNotification = (title, body) =>
          notifications.add((title, body));

      osc('9;done');
      osc('777;notify;Build;done');

      expect(notifications, [('', 'done'), ('Build', 'done')]);
    });

    test('onProgressReport', () {
      final reports = <(TerminalProgressState, int?)>[];
      terminal.onProgressReport = (report) =>
          reports.add((report.state, report.progress));

      for (final state in ['1;50', '2;60', '3', '4;70', '0']) {
        osc('9;4;$state');
      }

      expect(reports.map((report) => report.$1), [
        TerminalProgressState.set,
        TerminalProgressState.error,
        TerminalProgressState.indeterminate,
        TerminalProgressState.pause,
        TerminalProgressState.remove,
      ]);
      expect(reports.first.$2, 50);
    });

    test('onMouseShapeChange gives the CSS name of each new shape', () {
      final shapes = <String>[];
      terminal.onMouseShapeChange = shapes.add;

      osc('22;pointer');
      osc('22;pointer');
      osc('22;nesw-resize');
      osc('22;default');

      expect(shapes, ['pointer', 'nesw-resize', 'default']);
    });

    test('a shape from before the callback was set is not news', () {
      final shapes = <String>[];
      osc('22;pointer');
      terminal
        ..onMouseShapeChange = shapes.add
        ..write('x');
      expect(shapes, isEmpty);

      osc('22;text');
      expect(shapes, ['text']);
    });

    test('they keep the order of the program', () {
      final log = <String>[];
      terminal
        ..onCurrentDirectoryChange = log.add
        ..onBell = (() => log.add('bell'))
        ..onTitleChange = log.add
        ..onNotification = ((_, body) => log.add(body))
        ..write(
          '\x1b]7;pwd\x07\x07\x1b]9;one\x07\x1b]2;title\x07\x1b]9;two\x07',
        );

      expect(log, ['pwd', 'bell', 'one', 'title', 'two']);
    });

    test('one that throws does not hold back the others', () {
      final log = <String>[];
      terminal
        ..onBell = (() => throw StateError('bell'))
        ..onTitleChange = ((_) => throw ArgumentError('title'))
        ..onNotification = ((_, body) => log.add(body))
        ..write('old');
      expect(terminal.lines[0].toString(), 'old');

      expect(
        () => terminal.write(
          '\rnew\x07\x1b]2;x\x07\x1b]9;done\x07\x1b]133;A\x07',
        ),
        throwsStateError,
      );

      expect(terminal.lines[0].toString(), 'new');
      expect(log, ['done']);
      expect(
        terminal.semanticPromptState.content,
        TerminalSemanticPromptContent.prompt,
      );
    });

    test('a query may not write, and spoils nothing if it tries', () {
      final log = <String>[];
      Object? error;
      terminal
        ..onBell = (() => log.add('bell'))
        ..onEnquiry = () {
          try {
            terminal.write('x');
          } on StateError catch (e) {
            error = e;
          }
          log.add('enquiry');
          return null;
        }
        ..write('\x07\x05');

      expect(error, isNotNull);
      expect(log, ['enquiry', 'bell']);
    });

    test('they run after the write, so they can use the terminal', () {
      terminal.onCurrentDirectoryChange = (uri) => terminal.write('[$uri]');

      terminal.write('a\x1b]7;x\x1b\\b');

      expect(terminal.buffer.lines[0].getText(), startsWith('ab[x]'));
    });

    test('onXtVersionQuery and onEnquiry answer the program', () {
      terminal.write('\x05\x1b[>q');
      expect(output.single, contains('libghostty'));

      output.clear();
      terminal
        ..onEnquiry = (() => 'me')
        ..onXtVersionQuery = (() => 'app 1.0')
        ..write('\x05\x1b[>q');
      expect(output, ['me', '\x1bP>|app 1.0\x1b\\']);
    });

    test('the colour scheme is answered, and reported if asked', () {
      terminal
        ..write('\x1b[?996n')
        ..reportColorSchemeChange();
      expect(output, isEmpty);

      terminal
        ..onColorSchemeQuery = (() => TerminalColorScheme.light)
        ..write('\x1b[?996n');
      expect(output, ['\x1b[?997;2n']);

      terminal.reportColorSchemeChange();
      expect(output, hasLength(1), reason: 'the program did not ask');

      terminal
        ..onColorSchemeQuery = (() => TerminalColorScheme.dark)
        ..write('\x1b[?2031h')
        ..reportColorSchemeChange();
      expect(output.last, '\x1b[?997;1n');
    });
  });

  group('shell integration', () {
    test('onSemanticPrompt follows a command', () {
      final states = <TerminalSemanticPromptState>[];
      terminal.onSemanticPrompt = (state) {
        expect(terminal.semanticPromptState, same(state));
        states.add(state);
      };

      osc('133;A');
      osc('133;B');
      osc('133;C;cmdline_url=ls');
      osc('133;D;3');
      osc('133;A;k=s');

      expect(states.map((state) => state.content), [
        TerminalSemanticPromptContent.prompt,
        TerminalSemanticPromptContent.input,
        TerminalSemanticPromptContent.output,
        TerminalSemanticPromptContent.output,
        TerminalSemanticPromptContent.prompt,
      ]);
      expect(states.map((state) => state.lastCommandExitCode), [
        null,
        null,
        null,
        3,
        3,
      ]);
      expect(states[0].promptKind, TerminalSemanticPromptKind.initial);
      expect(states[1].promptKind, isNull);
      expect(states[2].commandLine, 'ls');
      expect(states[4].promptKind, TerminalSemanticPromptKind.secondary);
    });

    test('finds the lines where a prompt starts', () {
      for (var i = 0; i < 40; i++) {
        terminal.write('\x1b]133;A\x07\$ \x1b]133;B\x07ls\r\n');
        terminal.write('\x1b]133;C\x07out\r\n\x1b]133;D\x07');
      }

      expect(terminal.buffer.scrollBack, greaterThan(0));
      expect(terminal.isSemanticPromptLine(4), isTrue);
      expect(terminal.isSemanticPromptLine(5), isFalse);
      expect(terminal.semanticPromptLineBefore(4), 2);
      expect(terminal.semanticPromptLineAfter(4), 6);
      expect(terminal.semanticPromptLineBefore(0), isNull);
      expect(terminal.semanticPromptLineBefore(100000), 78);
      expect(terminal.semanticPromptLineAfter(78), isNull);
      expect(terminal.isSemanticPromptLine(-1), isFalse);
      expect(terminal.isSemanticPromptLine(100000), isFalse);
    });
  });

  test('a reset forgets the prompt', () {
    TerminalSemanticPromptContent content() =>
        terminal.semanticPromptState.content;

    for (final reset in [
      () => terminal.write('\x1bc'),
      terminal.reset,
      terminal.softReset,
    ]) {
      osc('133;A');
      expect(content(), TerminalSemanticPromptContent.prompt);
      reset();
      expect(content(), TerminalSemanticPromptContent.output);
    }
  });

  test('hyperlinkAt', () {
    osc('8;;https://example.com');
    terminal.write('ab');
    osc('8;;');
    terminal.write('c');

    expect(terminal.hyperlinkAt(const CellOffset(1, 0)), 'https://example.com');
    expect(terminal.hyperlinkAt(const CellOffset(2, 0)), isNull);
    expect(terminal.hyperlinkAt(const CellOffset(-1, 0)), isNull);
    expect(terminal.hyperlinkAt(const CellOffset(0, 9999)), isNull);
  });

  test('modes follow the program', () {
    final modes = <int, bool Function()>{
      45: () => terminal.reverseWrapMode,
      67: () => terminal.backarrowKeyMode,
      1035: () => terminal.ignoreKeypadWithNumLockMode,
      1036: () => terminal.altEscPrefixMode,
      1039: () => terminal.altSendsEscapeMode,
      1045: () => terminal.reverseWrapExtendedMode,
      2026: () => terminal.synchronizedUpdateMode,
      2027: () => terminal.graphemeClusterMode,
      2031: () => terminal.reportColorSchemeMode,
      2048: () => terminal.inBandSizeReportMode,
    };
    for (final MapEntry(key: mode, value: isSet) in modes.entries) {
      terminal.write('\x1b[?${mode}l');
      expect(isSet(), isFalse, reason: '$mode reset');
      terminal.write('\x1b[?${mode}h');
      expect(isSet(), isTrue, reason: '$mode set');
      terminal.write('\x1b[?${mode}l');
    }

    expect(terminal.mouseShiftCaptureMode, isFalse);
    terminal.write('\x1b[>1s');
    expect(terminal.mouseShiftCaptureMode, isTrue);

    expect(terminal.kittyKeyboardMode, 0);
    terminal.write('\x1b[>5u');
    expect(terminal.kittyKeyboardMode, 5);
  });

  test('colour overrides are what the program changed', () {
    expect(terminal.foregroundColorOverride, isNull);
    expect(terminal.backgroundColorOverride, isNull);
    expect(terminal.cursorColorOverride, isNull);
    expect(terminal.indexedColorOverrides, isEmpty);

    osc('10;#010203');
    osc('11;#040506');
    osc('12;#070809');
    osc('4;1;#0a0b0c');

    expect(terminal.foregroundColorOverride, 0x010203);
    expect(terminal.backgroundColorOverride, 0x040506);
    expect(terminal.cursorColorOverride, 0x070809);
    final entry = terminal.indexedColorOverrides.single;
    expect((entry.key, entry.value), (1, 0x0a0b0c));

    osc('110');
    osc('104');
    expect(terminal.foregroundColorOverride, isNull);
    expect(terminal.indexedColorOverrides, isEmpty);
  });

  test('clear, softReset and reset', () {
    var notified = 0;
    terminal
      ..write('${'line\r\n' * 40}\x1b[1mtext\x1b[?2004h')
      ..addListener(() => notified++)
      ..clear();
    expect(terminal.buffer.scrollBack, 0);
    expect(terminal.buffer.getText().trim(), isEmpty);
    expect(terminal.bracketedPasteMode, isTrue);
    expect(notified, 1);

    terminal
      ..write('kept')
      ..softReset();
    expect(terminal.cursor.isBold, isFalse);
    expect(terminal.buffer.getText(), contains('kept'));

    terminal.reset();
    expect(terminal.bracketedPasteMode, isFalse);
    expect(terminal.buffer.getText().trim(), isEmpty);

    terminal
      ..clearListeners()
      ..write('x');
    expect(notified, 2);
  });

  test('focusInput reports the focus only if the program asked', () {
    terminal.focusInput(true);
    expect(output, isEmpty);

    terminal
      ..write('\x1b[?1004h')
      ..focusInput(true)
      ..focusInput(false);
    expect(output, ['\x1b[I', '\x1b[O']);
  });

  group('input', () {
    test('keyOutput tells what keyInput would send', () {
      expect(terminal.keyOutput(TerminalKey.arrowUp), '\x1b[A');
      expect(output, isEmpty);

      terminal.inputHandler = null;
      expect(terminal.keyOutput(TerminalKey.arrowUp), isNull);
    });

    test('a custom handler gets the new fields', () {
      final handler = _RecordingInputHandler();
      terminal
        ..inputHandler = handler
        ..keyInput(
          TerminalKey.keyA,
          superKey: true,
          capsLock: true,
          numLock: true,
          type: TerminalKeyEventType.release,
          text: 'a',
        );

      final event = handler.event!.copyWith(shift: true);
      expect(event.superKey && event.capsLock && event.numLock, isTrue);
      expect(event.type, TerminalKeyEventType.release);
      expect(event.text, 'a');
    });

    test('mouseInput reports motion and modifiers', () {
      bool move(TerminalMouseModifiers modifiers) => terminal.mouseInput(
        TerminalMouseButton.left,
        TerminalMouseButtonState.down,
        const CellOffset(1, 2),
        motion: true,
        modifiers: modifiers,
      );
      const all = TerminalMouseModifiers(shift: true, alt: true, control: true);

      terminal.write('\x1b[?1000h\x1b[?1006h');
      expect(move(TerminalMouseModifiers.none), isFalse);

      terminal.write('\x1b[?1002h');
      expect(move(TerminalMouseModifiers.none), isTrue);
      expect(move(all), isTrue);
      expect(output, ['\x1b[<32;2;3M', '\x1b[<60;2;3M']);
    });
  });
}

final class _RecordingInputHandler implements TerminalInputHandler {
  TerminalKeyboardEvent? event;

  @override
  String? call(TerminalKeyboardEvent event) {
    this.event = event;
    return null;
  }
}
