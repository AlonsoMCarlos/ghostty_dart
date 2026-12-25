// The clipboard callbacks of xterm2 on Terminal (ADR 0016): what the program
// may write and read, and that a late answer reaches it once.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_xterm/core.dart';

String _base64(String text) => base64.encode(utf8.encode(text));

void main() {
  late List<String> output;
  late Terminal terminal;

  setUp(() {
    output = [];
    terminal = Terminal(onOutput: output.add);
    addTearDown(terminal.dispose);
  });

  group('onClipboardStore', () {
    test('gets the selector and the text of OSC 52', () {
      final stored = <(String, String)>[];
      terminal.onClipboardStore = (selector, text) =>
          stored.add((selector, text));

      terminal
        ..write('\x1b]52;c;${_base64('café')}\x07')
        ..write('\x1b]52;p;${_base64('primary')}\x1b\\')
        ..write('\x1b]52;c;\x07');

      expect(stored, [('c', 'café'), ('s', 'primary'), ('c', '')]);
    });

    test('ignores bytes that are not text', () {
      final stored = <String>[];
      terminal.onClipboardStore = (_, text) => stored.add(text);

      terminal.write('\x1b]52;c;/w==\x07');

      expect(stored, isEmpty);
    });

    test('runs after the write, so it can use the terminal', () {
      terminal.onClipboardStore = (_, text) => terminal.write('[$text]');

      terminal.write('a\x1b]52;c;${_base64('copied')}\x07b');

      expect(terminal.buffer.lines[0].getText(), startsWith('ab[copied]'));
    });
  });

  group('onClipboardQuery', () {
    test('without it, the program gets no answer', () {
      terminal.write('\x1b]52;c;?\x07');

      expect(output, isEmpty);
    });

    test('answers at once, with the terminator the program used', () {
      terminal.onClipboardQuery = (selector) => 'text of $selector';

      terminal
        ..write('\x1b]52;c;?\x07')
        ..write('\x1b]52;p;?\x1b\\');

      expect(output, [
        '\x1b]52;c;${_base64('text of c')}\x07',
        '\x1b]52;p;${_base64('text of s')}\x1b\\',
      ]);
    });

    test('a refusal is an empty clipboard', () {
      terminal.onClipboardQuery = (_) => null;

      terminal.write('\x1b]52;c;?\x07');

      expect(output, ['\x1b]52;c;\x07']);
    });

    test('a late answer is sent once, when it comes', () async {
      final answer = Completer<String?>();
      terminal.onClipboardQuery = (_) => answer.future;

      terminal.write('\x1b]52;c;?\x1b\\\x1b[6n');
      expect(output, ['\x1b[1;1R'], reason: 'the other reply does not wait');

      answer.complete('later ñ');
      await pumpEventQueue();
      expect(output.skip(1), ['\x1b]52;c;${_base64('later ñ')}\x1b\\']);
    });

    test('each read of one write gets its own answer', () async {
      final late = Completer<String?>();
      terminal.onClipboardQuery = (selector) =>
          selector == 'c' ? late.future : 'now';

      terminal.write('\x1b]52;c;?\x07\x1b]52;p;?\x07');
      expect(output, ['\x1b]52;p;${_base64('now')}\x07']);

      late.complete('late');
      await pumpEventQueue();
      expect(output.last, '\x1b]52;c;${_base64('late')}\x07');
      expect(output, hasLength(2));
    });

    test(
      'a late answer waits for its own read, whatever else is asked',
      () async {
        final answers = {'c': Completer<String?>(), 's': Completer<String?>()};
        terminal.onClipboardQuery = (selector) => answers[selector]!.future;

        terminal.write('\x1b[6n\x1b]52;c;?\x07\x1b[5n\x1b]52;p;?\x07');
        expect(output, ['\x1b[1;1R', '\x1b[0n']);

        answers['s']!.complete('second');
        await pumpEventQueue();
        answers['c']!.complete('first');
        await pumpEventQueue();
        expect(output.skip(2), [
          '\x1b]52;p;${_base64('second')}\x07',
          '\x1b]52;c;${_base64('first')}\x07',
        ]);
      },
    );

    test('an answer at once does not take the place of a late one', () async {
      terminal.onClipboardQuery = (selector) =>
          selector == 's' ? 'now' : Future.value('late');

      terminal.write('\x1b]52;p;?\x07\x1b]52;c;?\x07');
      await pumpEventQueue();

      expect(output, [
        '\x1b]52;p;${_base64('now')}\x07',
        '\x1b]52;c;${_base64('late')}\x07',
      ]);
    });

    test('a failed read answers empty and reports the error', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        terminal.onClipboardQuery = (_) async => throw StateError('no access');
        terminal.write('\x1b]52;c;?\x07');
        await pumpEventQueue();
      }, (error, _) => errors.add(error));

      expect(output, ['\x1b]52;c;\x07']);
      expect(errors.single, isStateError);
    });

    test('an answer after dispose goes nowhere', () async {
      final answer = Completer<String?>();
      terminal.onClipboardQuery = (_) => answer.future;
      terminal
        ..write('\x1b]52;c;?\x07')
        ..dispose();

      answer.complete('secret');
      await pumpEventQueue();

      expect(output, isEmpty);
    });

    test('a Kitty read is answered only at once', () async {
      final read = '\x1b]5522;type=read;${_base64('text/plain')}\x1b\\';
      terminal.onClipboardQuery = (_) => 'kitty';
      terminal.write(read);
      expect(output.join(), contains(_base64('kitty')));

      output.clear();
      terminal.onClipboardQuery = (_) async => 'too late';
      terminal.write(read);
      await pumpEventQueue();
      expect(output, ['\x1b]5522;type=read:status=EPERM\x1b\\']);
    });

    test('removing it stops the answers', () {
      terminal
        ..onClipboardQuery = ((_) => 'text')
        ..onClipboardQuery = null
        ..write('\x1b]52;c;?\x07');

      expect(output, isEmpty);
    });
  });

  test('isPasteSafe refuses what could run or escape', () {
    expect(Terminal.isPasteSafe('ls -la\t"año 🙂"'), isTrue);
    expect(Terminal.isPasteSafe(''), isTrue);
    for (final text in [
      'ls\n',
      'ls\r',
      'a\x1b[201~b',
      '\x03',
      '\x7f',
      '\x9b1m',
    ]) {
      expect(Terminal.isPasteSafe(text), isFalse, reason: jsonEncode(text));
    }
  });
}
