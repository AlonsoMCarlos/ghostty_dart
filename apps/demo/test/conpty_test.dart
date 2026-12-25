// Keys through a real Windows console (ConPTY) to a program that reads them
// with the console API, as PowerShell's line editor and cmd do. The other
// tests compare bytes; only this one shows that Windows understands them.
@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter_pty2/flutter_pty2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

/// Prints one line per key event; `state` is `dwControlKeyState` (8 is left
/// Ctrl, 16 is Shift).
const _printKeys = r'''
[Console]::Out.Write("READY`n")
while ($true) {
  $k = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown,IncludeKeyUp')
  $d = if ($k.KeyDown) { 'down' } else { 'up' }
  [Console]::Out.Write(("<{0} vk={1} ch={2} state={3}>`n" -f $d, $k.VirtualKeyCode, [int]$k.Character, [int]$k.ControlKeyState))
}
''';

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _getStdHandle = _kernel32
    .lookupFunction<IntPtr Function(Uint32), int Function(int)>('GetStdHandle');
final _setStdHandle = _kernel32
    .lookupFunction<Int32 Function(Uint32, IntPtr), int Function(int, int)>(
      'SetStdHandle',
    );

/// Spawns with no standard handles, as in an app with a window. `flutter
/// test` has redirected ones, and the child would use those instead of its
/// console.
Future<PtySession> _spawn(PtySpawnOptions options) async {
  const ids = [0xFFFFFFF6, 0xFFFFFFF5, 0xFFFFFFF4]; // input, output, error
  final saved = [for (final id in ids) _getStdHandle(id)];
  for (final id in ids) {
    _setStdHandle(id, 0);
  }
  try {
    return await Pty.spawn(options);
  } finally {
    for (final (i, id) in ids.indexed) {
      _setStdHandle(id, saved[i]);
    }
  }
}

void main() {
  test('key records reach a console program whole', () async {
    final dir = Directory.systemTemp.createTempSync('ghostty_dart_conpty');
    addTearDown(() => dir.deleteSync(recursive: true));
    final script = File('${dir.path}\\keys.ps1')..writeAsStringSync(_printKeys);

    const size = PtySize(columns: 100, rows: 60);
    final controller = VtTerminalController(
      cols: size.columns,
      rows: size.rows,
    );
    addTearDown(controller.dispose);
    final session = await _spawn(
      PtySpawnOptions(
        executable: 'powershell.exe',
        arguments: [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          script.path,
        ],
        size: size,
      ),
    );
    addTearDown(session.close);
    controller.onOutput = (bytes) => session.input.tryWrite(bytes);
    final output = session.output.listen(controller.writeBytes);
    addTearDown(output.cancel);

    String screen() {
      final formatter = TerminalFormatter(controller.terminal);
      try {
        return formatter.formatText();
      } finally {
        formatter.dispose();
      }
    }

    Future<void> waitFor(String text) async {
      for (var i = 0; i < 300; i++) {
        if (screen().contains(text)) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('"$text" never appeared; screen:\n${screen()}');
    }

    await waitFor('READY');
    expect(controller.isModeEnabled(TerminalMode.win32Input), isTrue);

    Future<void> tap(VtKeyEvent key, {required String down, String? up}) async {
      controller
        ..sendKey(key)
        ..sendKey(key.copyWith(action: KeyAction.release));
      await waitFor('<down $down>');
      await waitFor('<up ${up ?? down}>');
    }

    // The first two are lost in the legacy encoding, and Ctrl+Space comes
    // out as Ctrl+Shift+2.
    await tap(
      const VtKeyEvent(key: VtKey.enter, modifiers: KeyModifiers.ctrl),
      down: 'vk=13 ch=10 state=8',
    );
    await tap(
      const VtKeyEvent(key: VtKey.enter, modifiers: KeyModifiers.shift),
      down: 'vk=13 ch=13 state=16',
    );
    await tap(
      const VtKeyEvent(
        key: VtKey.space,
        modifiers: KeyModifiers.ctrl,
        unshiftedCodepoint: 0x20,
      ),
      down: 'vk=32 ch=32 state=8',
    );
    await tap(
      const VtKeyEvent(key: VtKey.arrowUp),
      down: 'vk=38 ch=0 state=256',
    );
    // Text is sent as text; the console makes the key events itself.
    controller.sendText('z');
    await waitFor('<down vk=90 ch=122 state=0>');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
