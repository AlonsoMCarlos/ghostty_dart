The view takes the keyboard when it has the focus and sends the program what it
expects for each key. That includes the
[Kitty keyboard protocol](https://sw.kovidgoyal.net/kitty/keyboard-protocol/) for
the programs that use it, and Windows key records in a Windows console.

## The default shortcuts

A shell needs almost every key, so the view keeps only these:

| | Copy | Paste |
|---|---|---|
| macOS, iOS | Cmd+C | Cmd+V |
| The rest | Ctrl+Shift+C, Ctrl+Insert | Ctrl+Shift+V, Shift+Insert |

Ctrl+C, Ctrl+V and Ctrl+A go to the program. To change them, pass your own map.
It replaces the default one, so include everything you want to keep:

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (shortcuts)"?>
```dart
VtTerminalView(
  controller: controller,
  shortcuts: const {
    SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true):
        CopySelectionTextIntent.copy,
    SingleActivator(LogicalKeyboardKey.keyV, control: true):
        PasteTextIntent(SelectionChangedCause.keyboard),
    SingleActivator(LogicalKeyboardKey.keyA, control: true, shift: true):
        SelectAllTextIntent(SelectionChangedCause.keyboard),
  },
)
```

## Shortcuts of your app

`onKeyEvent` sees every key before the terminal does:

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (app-shortcut)"?>
```dart
VtTerminalView(
  controller: controller,
  onKeyEvent: (node, event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyF &&
        keyboard.isControlPressed &&
        keyboard.isShiftPressed) {
      openSearch();
      return KeyEventResult.handled; // the program does not get it
    }
    return KeyEventResult.ignored;
  },
)
```

## Change what a key sends

`onTerminalKey` runs for the keys that are about to go to the program. Return the
text to send instead, an empty string to send nothing, or `null` to leave it as
it is:

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (key-hook)"?>
```dart
VtTerminalView(
  controller: controller,
  onTerminalKey: (event, modifiers) => switch (event.logicalKey) {
    LogicalKeyboardKey.f1 => 'help\r', // sent instead of the key
    LogicalKeyboardKey.f2 => '', // not sent: left to the rest of the app
    _ => null, // as usual
  },
)
```

`onTerminalText` is the same for text that does not come from a key: a word from
an input method or from the soft keyboard.

## Type from code

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (send)"?>
```dart
controller.sendText('git status');
controller.sendKey(const VtKeyEvent(key: VtKey.enter));
```

## Phones and tablets

A tap on the view opens the soft keyboard, unless it clears a selection. Those
keyboards have no Esc, Ctrl, Alt, Tab or arrows, so add a `VtTerminalKeyToolbar`.
Ctrl and Alt stay down until the next key.

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (mobile)"?>
```dart
class MobileTerminal extends StatelessWidget {
  const MobileTerminal({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Expanded(child: VtTerminalView(controller: controller)),
          VtTerminalKeyToolbar(controller: controller),
        ],
      ),
    ),
  );
}
```

To open the keyboard from somewhere else, reach the state of the view with a
`GlobalKey`. `closeKeyboard` hides it again:

<?code-excerpt "example/lib/guides/keyboard_and_text_input.dart (show-keyboard)"?>
```dart
class TerminalWithKeyboardButton extends StatefulWidget {
  const TerminalWithKeyboardButton({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  State<TerminalWithKeyboardButton> createState() =>
      _TerminalWithKeyboardButtonState();
}

class _TerminalWithKeyboardButtonState
    extends State<TerminalWithKeyboardButton> {
  final _view = GlobalKey<VtTerminalViewState>();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: VtTerminalView(key: _view, controller: widget.controller),
    floatingActionButton: FloatingActionButton(
      onPressed: () => _view.currentState?.requestKeyboard(),
      child: const Icon(Icons.keyboard),
    ),
  );
}
```

On Android the view asks for a keyboard without suggestions, so that each letter
arrives as it is typed. Chinese, Japanese and Korean keyboards need another type,
which the view chooses when one of those languages is set up on the device. Set
`keyboardType` to decide yourself.

On iOS the keyboard is dark, like most terminals; `keyboardAppearance` changes it.
Many Android keyboards send no key for Backspace. The view notices it anyway,
unless you set `deleteDetection` to `false`.

## Input methods

Text that is being composed is shown at the cursor and goes to the program when
it is confirmed. There is nothing to set up.

## Turn input off

- `readOnly: true` sends nothing to the program. Scrolling, selecting and copying
  still work.
- `hardwareKeyboardOnly: true` never opens a soft keyboard, for an app with a
  keyboard of its own. Send its keys as in "Type from code".

## Focus

`autofocus` takes the focus when the view appears. To move it yourself, pass a
`focusNode`, and dispose it as you would with a text field.

## Options of the controller

| Option | Default | What it does |
|---|---|---|
| `scrollToBottomOnInput` | `true` | Typing goes back to the end of the output |
| `macosOptionAsAlt` | `none` | Option works as Alt on macOS, instead of typing symbols |
| `win32InputEnabled` | `true` | Sends key records to a Windows console that asks for them. Turn it off for a program that then loses keys such as Shift+Enter |
