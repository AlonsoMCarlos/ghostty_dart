// The code of doc/encoding_input.md.
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';

void encodeKeys(VtTerminal terminal, void Function(Uint8List) send) {
  // #region keys
  final keys = KeyEncoder();

  keys.setFromTerminal(terminal); // the modes the program has set
  send(keys.encode(const VtKeyEvent(key: VtKey.arrowUp))); // ESC [ A
  send(
    keys.encode(
      const VtKeyEvent(key: VtKey.c, modifiers: KeyModifiers.ctrl, text: 'c'),
    ),
  ); // 0x03

  keys.dispose();
  // #endregion keys
}

void encodeMouse(VtTerminal terminal, void Function(Uint8List) send) {
  // #region mouse
  final mouse = MouseEncoder()
    ..configure(
      size: const MouseEncoderSize(
        screenWidth: 800,
        screenHeight: 480,
        cellWidth: 10,
        cellHeight: 20,
      ),
    )
    ..setFromTerminal(terminal);

  final report = mouse.encode(
    const VtMouseEvent(
      action: MouseAction.press,
      button: MouseButton.left,
      x: 15, // pixels from the top left corner
      y: 25,
    ),
  );
  if (report.isNotEmpty) send(report); // empty: the program ignores the mouse

  mouse.dispose();
  // #endregion mouse
}

void paste(VtTerminal terminal, bool Function(String) userAccepts) {
  // #region paste
  void paste(String text) {
    final result = terminal.pasteText(text); // leaves through onWritePty
    if (result == PasteResult.rejected && userAccepts(text)) {
      terminal.pasteText(text, allowUnsafe: true);
    }
  }
  // #endregion paste

  paste('ls\n');
}

void reportFocus(VtTerminal terminal, void Function(Uint8List) send) {
  // #region focus
  if (terminal.isModeEnabled(TerminalMode.focusEvent)) {
    send(encodeFocusEvent(VtFocusEvent.gained));
  }
  // #endregion focus
}
