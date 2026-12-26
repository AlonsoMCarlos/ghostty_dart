// The code of doc/keyboard_and_text_input.md.
import 'package:flutter/services.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

Widget appShortcut(VtTerminalController controller, VoidCallback openSearch) =>
    // #region app-shortcut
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
// #endregion app-shortcut
;

Widget copyWithCtrlC(VtTerminalController controller) =>
    // #region shortcuts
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
// #endregion shortcuts
;

Widget macros(VtTerminalController controller) =>
    // #region key-hook
    VtTerminalView(
      controller: controller,
      onTerminalKey: (event, modifiers) => switch (event.logicalKey) {
        LogicalKeyboardKey.f1 => 'help\r', // sent instead of the key
        LogicalKeyboardKey.f2 => '', // not sent: left to the rest of the app
        _ => null, // as usual
      },
    )
// #endregion key-hook
;

// #region mobile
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
// #endregion mobile

// #region show-keyboard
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
// #endregion show-keyboard

void sendKeys(VtTerminalController controller) {
  // #region send
  controller.sendText('git status');
  controller.sendKey(const VtKeyEvent(key: VtKey.enter));
  // #endregion send
}
