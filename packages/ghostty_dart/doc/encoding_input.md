A program does not receive keys or clicks but bytes, and which bytes depends on
the modes it has set. The encoders know them all. Each one copies the modes of
the terminal and turns an event into what to send to the program.

## Keys

<?code-excerpt "example/guides/encoding_input.dart (keys)"?>
```dart
final keys = KeyEncoder();

keys.setFromTerminal(terminal); // the modes the program has set
send(keys.encode(const VtKeyEvent(key: VtKey.arrowUp))); // ESC [ A
send(
  keys.encode(
    const VtKeyEvent(key: VtKey.c, modifiers: KeyModifiers.ctrl, text: 'c'),
  ),
); // 0x03

keys.dispose();
```

Call `setFromTerminal` before each key, or at least after each write: an editor
switches modes when it starts and when it exits. Arrow up, for example, is
`ESC [ A` in a shell and `ESC O A` in many full-screen programs.

An event has the physical `key` and the `text` it types. Give both when you
have them; for text without a key, such as that of an input method, use
`VtKey.unidentified`.

The encoder supports the
[Kitty keyboard protocol](https://sw.kovidgoyal.net/kitty/keyboard-protocol/),
which some programs turn on to tell apart keys like Tab and Ctrl+I. With it,
releases and repeats are reported as well: pass them with the `action` of the
event, and send nothing when the result is empty.

## Mouse

Give the encoder the size of the screen and of a cell, both in pixels, and the
position of the pointer.

<?code-excerpt "example/guides/encoding_input.dart (mouse)"?>
```dart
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
```

`VtTerminal.isMouseTracking` says whether the program wants the mouse. Most
terminals select text with it when the program does not, or while Shift is held.

## Paste

Use `pasteText` instead of writing the text to the program. It wraps the text
the way the program asked for, and it stops a paste that could run commands by
itself: text with a newline, in a program that did not ask to be told about
pastes.

<?code-excerpt "example/guides/encoding_input.dart (paste)"?>
```dart
void paste(String text) {
  final result = terminal.pasteText(text); // leaves through onWritePty
  if (result == PasteResult.rejected && userAccepts(text)) {
    terminal.pasteText(text, allowUnsafe: true);
  }
}
```

## Focus

Some programs want to know when the window gains or loses the focus. They turn on
a mode for it:

<?code-excerpt "example/guides/encoding_input.dart (focus)"?>
```dart
if (terminal.isModeEnabled(TerminalMode.focusEvent)) {
  send(encodeFocusEvent(VtFocusEvent.gained));
}
```
