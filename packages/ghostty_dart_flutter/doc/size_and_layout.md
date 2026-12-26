The view fills the space it is given and makes the terminal as large as fits, in
whole cells. The new size reaches your app through `onResize`, once per change
and after the frame.

## A grid of fixed size

With `autoResize: false` the terminal keeps the size of its controller, and
without limits from its parent the view takes the size of the grid. To show a
recording of 80×24 at any size:

<?code-excerpt "example/lib/guides/size_and_layout.dart (fixed)"?>
```dart
// The grid keeps the size of the controller, 80×24 for example.
FittedBox(child: VtTerminalView(controller: controller, autoResize: false))
```

## The soft keyboard

When the soft keyboard opens, a `Scaffold` makes its body smaller step by step.
Each step resizes the terminal, and many programs draw everything again for each
one. To resize only once, keep the grid as it is while the keyboard moves:

<?code-excerpt "example/lib/guides/size_and_layout.dart (settle)"?>
```dart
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
```

While the keyboard closes, the view is taller than the grid. `fillWithScrollback`
shows the lines above there instead of an empty space, where the resize will
leave them.

A terminal that gets shorter moves its text up. `controller.resizeShift` says by
how many rows, for an app that wants to animate it.

## Something next to the cursor

`cursorRect` is the cell of the cursor inside the view, and `globalCursorRect` the
same on the screen. For a popup with completions:

<?code-excerpt "example/lib/guides/size_and_layout.dart (popup)"?>
```dart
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
```

`cellAt` and `globalCellRect` translate between positions and cells, and
`cellSize` is the size of one, for anything else you want to place over the text.

## Tabs

A view that leaves the tree gives its controller back, so the terminal goes on
without it. To keep the views too, use an `IndexedStack`. Hidden tabs then have
the right size when they come back:

<?code-excerpt "example/lib/guides/size_and_layout.dart (tabs)"?>
```dart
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
```

The `TickerMode` tells a view that it is hidden. It stops blinking the cursor and
after a few seconds frees the memory it keeps to draw faster.
