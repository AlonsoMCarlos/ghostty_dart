// The code of doc/size_and_layout.md.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

Widget fixedSize(VtTerminalController controller) =>
    // #region fixed
    // The grid keeps the size of the controller, 80×24 for example.
    FittedBox(child: VtTerminalView(controller: controller, autoResize: false))
// #endregion fixed
;

// #region settle
/// Resizes the terminal once its height has stopped changing.
class SettledTerminal extends StatefulWidget {
  const SettledTerminal({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  State<SettledTerminal> createState() => _SettledTerminalState();
}

class _SettledTerminalState extends State<SettledTerminal> {
  double? _height;
  Timer? _changing;

  @override
  void dispose() {
    _changing?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (_height != null && _height != constraints.maxHeight) {
        _changing?.cancel();
        _changing = Timer(const Duration(milliseconds: 100), () {
          setState(() => _changing = null);
        });
      }
      _height = constraints.maxHeight;

      final changing = _changing != null;
      return ClipRect(
        child: OverflowBox(
          // While the height changes the grid keeps its size, and its last
          // rows, where the cursor usually is, stay in sight.
          alignment: Alignment.bottomLeft,
          maxHeight: changing ? double.infinity : null,
          child: VtTerminalView(
            controller: widget.controller,
            autoResize: !changing,
            fillWithScrollback: true,
          ),
        ),
      );
    },
  );
}
// #endregion settle

// #region popup
class CompletionPopup extends StatelessWidget {
  const CompletionPopup({super.key, required this.view, required this.child});

  final GlobalKey<VtTerminalViewState> view;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Local to the view: put the popup in a Stack above it.
    final cursor = view.currentState?.cursorRect ?? Rect.zero;
    return Positioned(left: cursor.left, top: cursor.bottom, child: child);
  }
}
// #endregion popup

// #region tabs
class TerminalTabs extends StatelessWidget {
  const TerminalTabs({
    super.key,
    required this.controllers,
    required this.current,
  });

  final List<VtTerminalController> controllers;
  final int current;

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: current,
    children: [
      for (final (i, controller) in controllers.indexed)
        TickerMode(
          enabled: i == current,
          child: VtTerminalView(
            key: ObjectKey(controller),
            controller: controller,
          ),
        ),
    ],
  );
}
// #endregion tabs
