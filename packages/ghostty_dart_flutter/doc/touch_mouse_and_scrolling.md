The same view serves a mouse, a trackpad and a finger. Programs that use the
mouse, such as vim or htop, get its events; in the others it selects and scrolls.

| | The program does not use the mouse | It does |
|---|---|---|
| Click or tap | Takes the focus, calls `onTapUp` | Goes to the program |
| Drag with a mouse | Selects | Goes to the program; with Shift it selects |
| Double click, triple click | Selects a word, a line | Goes to the program |
| Wheel, or a finger | Scrolls | Goes to the program as wheel steps |
| Long press | Selects a word, with handles | The same |

A full-screen program that does not use the mouse, such as `less`, gets arrow
keys when you scroll.

## Open links

Programs can attach a link to their text. Read it from the cell that was tapped,
and check it before you open it: it comes from the program.

<?code-excerpt "example/lib/guides/touch_mouse_and_scrolling.dart (links)"?>
```dart
VtTerminalView(
  controller: controller,
  onTapUp: (details, cell) {
    final link = controller.terminal.gridRef(cell)?.hyperlinkUri;
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri != null && uri.isScheme('https')) openLink(uri);
  },
)
```

## Context menu

<?code-excerpt "example/lib/guides/touch_mouse_and_scrolling.dart (menu)"?>
```dart
VtTerminalView(
  controller: controller,
  onSecondaryTapDown: (details, cell) => showMenu<void>(
    context: context,
    position: RelativeRect.fromSize(
      details.globalPosition & Size.zero,
      MediaQuery.sizeOf(context),
    ),
    items: [
      PopupMenuItem(
        onTap: controller.selectAll,
        child: const Text('Select all'),
      ),
      PopupMenuItem(
        onTap: controller.clearSelection,
        child: const Text('Clear selection'),
      ),
    ],
  ),
)
```

`onSecondaryTapUp` is the release of the button. On a touch screen use
`onLongPressStart`. It takes the place of the long press
that selects a word.

## Decide what the program gets

`mouseReportFilter` keeps events from the program; they then act as if it did not
use the mouse. `onTerminalMouse` goes further and changes the bytes that are
sent.

<?code-excerpt "example/lib/guides/touch_mouse_and_scrolling.dart (mouse-filter)"?>
```dart
VtTerminalView(
  controller: controller,
  // The program gets the wheel, but clicks and drags always select.
  mouseReportFilter: (event) => switch (event.button) {
    MouseButton.four || MouseButton.five => true,
    _ => false,
  },
)
```

The pointer over the text is an I-beam, or the one the program asks for. Set
`mouseCursor` to use another instead of the I-beam.

## Scroll

A drag goes on after the finger lifts, as elsewhere on the platform. Change that
with `scrollPhysics`. While a program is the one that scrolls, the inertia sends
it one screen at most; `maxProgramInertiaRows` sets another limit.

`onTerminalScroll` lets your app do the scrolling, for example through a history
that is on a server:

<?code-excerpt "example/lib/guides/touch_mouse_and_scrolling.dart (scroll-hook)"?>
```dart
VtTerminalView(
  controller: controller,
  onTerminalScroll: (event) {
    if (event.kind != PointerDeviceKind.touch) return false; // as usual
    scrollHistory(event.rows); // negative towards older output
    return true; // the terminal does not scroll
  },
)
```

An app that needs time to decide can keep the rows and give them back later with
`VtTerminalViewState.scrollRows`.

## Show the position

The controller notifies its listeners when the terminal scrolls. `scrollbar`
says how many rows there are, which one is the first on screen and how many fit:

<?code-excerpt "example/lib/guides/touch_mouse_and_scrolling.dart (scrollbar)"?>
```dart
class ScrollPosition extends StatelessWidget {
  const ScrollPosition({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final bar = controller.scrollbar;
      final below = bar.total - bar.length - bar.offset;
      if (below <= 0) return const SizedBox.shrink();
      return TextButton(
        onPressed: () =>
            controller.scrollViewport(const ViewportScroll.bottom()),
        child: Text('$below lines below'),
      );
    },
  );
}
```
