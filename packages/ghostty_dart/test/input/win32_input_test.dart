import 'dart:convert';

import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:test/test.dart';

import '../support/expect_support.dart';
import '../support/load.dart';
import '../support/terminal_support.dart';

// The expected records are upstream's own test vectors (libghostty-vt 1.1.0,
// src/input/key_encode.zig), taken from real Windows key events. The fields
// are virtual key, scan code, character, down, control key state, repeat.

const _a = VtKeyEvent(key: VtKey.a, text: 'a', unshiftedCodepoint: 0x61);
const _aRecord = 'ESC[65;30;97;1;0;1_';

const _ctrlEnter = VtKeyEvent(key: VtKey.enter, modifiers: KeyModifiers.ctrl);

Future<void> main() async {
  await loadForTest();
  late KeyEncoder encoder;

  setUp(() => encoder = KeyEncoder());
  tearDown(() => encoder.dispose());

  String encode(VtKeyEvent event) => showEscapes(encoder.encode(event));

  group('win32Input', () {
    test('is off by default', () {
      expect(encode(_a), 'a');
    });

    test('sends presses, repeats and releases as key records', () {
      encoder.configure(win32Input: true);
      expect(encode(_a), _aRecord);
      expect(encode(_ctrlEnter), 'ESC[13;28;10;1;8;1_');
      expect(
        encode(_ctrlEnter.copyWith(action: KeyAction.repeat)),
        'ESC[13;28;10;1;8;1_',
      );
      expect(
        encode(_ctrlEnter.copyWith(action: KeyAction.release)),
        'ESC[13;28;10;0;8;1_',
      );
      encoder.configure(win32Input: false);
      expect(encode(_a), 'a');
    });

    test('other options leave it alone', () {
      encoder
        ..configure(win32Input: true)
        ..configure(cursorKeyApplication: true);
      expect(encode(_a), _aRecord);
    });

    test('Kitty flags win over it', () {
      encoder.configure(
        win32Input: true,
        kittyFlags: KittyKeyboardFlags.disambiguate,
      );
      expect(encode(_ctrlEnter), 'ESC[13;5u');
    });

    test('resetOptions turns it off', () {
      encoder
        ..configure(win32Input: true)
        ..resetOptions();
      expect(encode(_a), 'a');
    });

    test('setFromTerminal turns it off, even in mode 9001', () {
      withTerminal(80, 24, (terminal) {
        writeText(terminal, '\x1b[?9001h');
        encoder
          ..configure(win32Input: true)
          ..setFromTerminal(terminal);
        expect(encode(_a), 'a');
      });
    });

    test('the documented choice follows the program', () {
      withTerminal(80, 24, (terminal) {
        String press() {
          encoder
            ..setFromTerminal(terminal)
            ..configure(
              win32Input:
                  terminal.isModeEnabled(TerminalMode.win32Input) &&
                  !terminal.isModifyOtherKeysState2,
            );
          return encode(_ctrlEnter);
        }

        expect(press(), 'ESC[27;5;13~');
        writeText(terminal, '\x1b[?9001h');
        expect(press(), 'ESC[13;28;10;1;8;1_');
        writeText(terminal, '\x1b[>4;2m');
        expect(press(), 'ESC[27;5;13~');
        writeText(terminal, '\x1b[>4m\x1b[>1u');
        expect(press(), 'ESC[13;5u');
      });
    });
  });

  group('Win32KeyData', () {
    setUp(() => encoder.configure(win32Input: true));

    test('replaces what the encoder would work out', () {
      // Ctrl with the "#" key of a German keyboard.
      const event = VtKeyEvent(
        key: VtKey.backslash,
        modifiers: KeyModifiers.ctrl,
        unshiftedCodepoint: 0x23,
      );
      const windows = Win32KeyData(
        virtualKey: 0xBF,
        scanCode: 0x2B,
        unicodeChar: 0x1C,
      );
      expect(encode(event), isNot('ESC[191;43;28;1;8;1_'));
      expect(encode(event.copyWith(win32: windows)), 'ESC[191;43;28;1;8;1_');
    });

    test('each field can be given alone', () {
      expect(
        encode(
          const VtKeyEvent(
            key: VtKey.y,
            modifiers: KeyModifiers.ctrl,
            win32: Win32KeyData(virtualKey: 0x5A),
          ),
        ),
        'ESC[90;21;26;1;8;1_',
      );
      expect(
        encode(_a.copyWith(win32: const Win32KeyData(scanCode: 0x10))),
        'ESC[65;16;97;1;0;1_',
      );
      expect(
        encode(
          const VtKeyEvent(
            key: VtKey.slash,
            modifiers: KeyModifiers.ctrl,
            unshiftedCodepoint: 0x2D,
            win32: Win32KeyData(unicodeChar: 0x1F),
          ),
        ),
        'ESC[189;53;31;1;8;1_',
      );
    });

    test('a character of 0 means the key typed nothing', () {
      expect(
        encode(_a.copyWith(win32: const Win32KeyData(unicodeChar: 0))),
        'ESC[65;30;0;1;0;1_',
      );
    });

    test('isExtended marks the record and needs a scan code', () {
      const ctrlPause = VtKeyEvent(
        key: VtKey.pause,
        modifiers: KeyModifiers.ctrl,
        win32: Win32KeyData(
          virtualKey: 0x03,
          scanCode: 0x46,
          isExtended: true,
          unicodeChar: 0x03,
        ),
      );
      expect(encode(ctrlPause), 'ESC[3;70;3;1;264;1_');
      expect(
        encode(_a.copyWith(win32: const Win32KeyData(isExtended: true))),
        _aRecord,
      );
    });

    test('a character of two UTF-16 units becomes two records', () {
      const emoji = VtKeyEvent(
        key: VtKey.a,
        text: '😀',
        unshiftedCodepoint: 0x61,
        win32: Win32KeyData(
          virtualKey: 0x41,
          scanCode: 0x1E,
          unicodeChar: 0xD83D,
        ),
      );
      expect(encode(emoji), 'ESC[65;30;55357;1;0;1_ESC[65;30;56832;1;0;1_');
    });

    test('text from an input method (VK_PROCESSKEY) stays text', () {
      final bytes = encoder.encode(
        const VtKeyEvent(
          key: VtKey.a,
          text: 'あ',
          unshiftedCodepoint: 0x61,
          win32: Win32KeyData(virtualKey: 0xE5, scanCode: 0x1E),
        ),
      );
      expect(utf8.decode(bytes), 'あ');
    });

    test('does not leak into the next event', () {
      const other = Win32KeyData(virtualKey: 0x42, scanCode: 0x30);
      expect(encode(_a.copyWith(win32: other)), 'ESC[66;48;97;1;0;1_');
      expect(encode(_a), _aRecord);
      // Nor does an event rejected in between.
      expect(encode(_a.copyWith(win32: other)), 'ESC[66;48;97;1;0;1_');
      expect(
        () => encoder.encode(const VtKeyEvent(key: VtKey.unknown)),
        throwsArgumentError,
      );
      expect(encode(_a), _aRecord);
    });

    test('is ignored by the other encodings', () {
      encoder.configure(win32Input: false);
      const other = Win32KeyData(virtualKey: 0x42, scanCode: 0x30);
      expect(encode(_a.copyWith(win32: other)), 'a');
    });

    test('out-of-range values are a RangeError', () {
      for (final data in const [
        Win32KeyData(virtualKey: 0x100),
        Win32KeyData(virtualKey: -1),
        // MapVirtualKey's 0xE0 prefix is isExtended here.
        Win32KeyData(scanCode: 0xE01D),
        Win32KeyData(scanCode: -1),
        Win32KeyData(unicodeChar: 0x10000),
        Win32KeyData(unicodeChar: -1),
      ]) {
        expect(
          () => encoder.encode(_a.copyWith(win32: data)),
          throwsRangeError,
          reason: '$data',
        );
      }
      expect(encode(_a), _aRecord);
    });

    test('equality, copyWith and toString', () {
      const data = Win32KeyData(virtualKey: 0x41, scanCode: 0x1E);
      expect(data, const Win32KeyData(virtualKey: 0x41, scanCode: 0x1E));
      expect(
        data.hashCode,
        const Win32KeyData(virtualKey: 0x41, scanCode: 0x1E).hashCode,
      );
      for (final other in const [
        Win32KeyData.none,
        Win32KeyData(virtualKey: 0x42, scanCode: 0x1E),
        Win32KeyData(virtualKey: 0x41, scanCode: 0x1F),
        Win32KeyData(virtualKey: 0x41, scanCode: 0x1E, isExtended: true),
        Win32KeyData(virtualKey: 0x41, scanCode: 0x1E, unicodeChar: 0),
      ]) {
        expect(data, isNot(other));
      }
      expect(Win32KeyData.none, const Win32KeyData());

      final event = _a.copyWith(win32: data);
      expect(event, isNot(_a));
      expect(event.copyWith(text: 'b').win32, data);
      expect(event.copyWith(win32: Win32KeyData.none), _a);
      expect('$_a', isNot(contains('win32')));
      expect(
        '$event',
        endsWith('win32: Win32KeyData(virtualKey: 0x41, scanCode: 0x1E))'),
      );
      expect(
        '${const Win32KeyData(scanCode: 0x1D, isExtended: true, unicodeChar: 3)}',
        'Win32KeyData(virtualKey: 0x0, scanCode: 0x1D extended, '
            'unicodeChar: 0x3)',
      );
    });
  });
}
