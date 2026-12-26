The font and the cursor are options of the view. The colours belong to the
controller, because programs can ask for them and change them.

## Font

<?code-excerpt "example/lib/guides/appearance.dart (font)"?>
```dart
VtTerminalView(
  controller: controller,
  textStyle: const TextStyle(
    fontFamily: 'JetBrains Mono',
    fontSize: 14,
    height: 1.2, // the line height
  ),
  padding: const EdgeInsets.all(8),
)
```

The size of a cell comes from this font, so it has to be monospaced. The view
ignores the colour, the letter spacing and the decorations of the style: those
come from the program.

`padding` is filled with the background of the terminal. For the notch of a
phone, wrap the view in a `SafeArea`.

## Colours

A `VtTerminalTheme` has the 16 ANSI colours, the default text and background,
the cursor, the selection and the search matches.

<?code-excerpt "example/lib/guides/appearance.dart (theme)"?>
```dart
const nord = VtTerminalTheme(
  cursor: Color(0xFFD8DEE9),
  selection: Color(0xFF434C5E),
  foreground: Color(0xFFD8DEE9),
  background: Color(0xFF2E3440),
  black: Color(0xFF3B4252),
  red: Color(0xFFBF616A),
  green: Color(0xFFA3BE8C),
  yellow: Color(0xFFEBCB8B),
  blue: Color(0xFF81A1C1),
  magenta: Color(0xFFB48EAD),
  cyan: Color(0xFF88C0D0),
  white: Color(0xFFE5E9F0),
  brightBlack: Color(0xFF4C566A),
  brightRed: Color(0xFFBF616A),
  brightGreen: Color(0xFFA3BE8C),
  brightYellow: Color(0xFFEBCB8B),
  brightBlue: Color(0xFF81A1C1),
  brightMagenta: Color(0xFFB48EAD),
  brightCyan: Color(0xFF8FBCBB),
  brightWhite: Color(0xFFECEFF4),
  searchHitBackground: Color(0xFFEBCB8B),
  searchHitBackgroundCurrent: Color(0xFFD08770),
  searchHitForeground: Color(0xFF2E3440),
);

final controller = VtTerminalController(theme: nord);
```

Assign another one at any time, from an event and not from `build`:

<?code-excerpt "example/lib/guides/appearance.dart (change-theme)"?>
```dart
controller.theme = VtTerminalTheme.defaultTheme;
```

What is already on screen changes too, except the text to which a program gave a
colour from outside those 16.

## Background

With `backgroundOpacity` below 1, what is behind the view shows through. Cells
with a background of their own stay opaque.

<?code-excerpt "example/lib/guides/appearance.dart (translucent)"?>
```dart
DecoratedBox(
  decoration: const BoxDecoration(
    gradient: LinearGradient(
      colors: [Color(0xFF1D3557), Color(0xFF457B9D)],
    ),
  ),
  child: VtTerminalView(controller: controller, backgroundOpacity: 0.8),
)
```

## Cursor

The program chooses the shape of the cursor and whether it blinks. These options
decide for it:

<?code-excerpt "example/lib/guides/appearance.dart (cursor)"?>
```dart
VtTerminalView(
  controller: controller,
  cursorStyle: VtCursorStyle.bar,
  cursorBlink: false,
  cursorGlide: true,
  barCursorThicknessFraction: 1 / 6,
)
```

| Option | Default | What it does |
|---|---|---|
| `cursorStyle` | `null`: the program's | Always this shape |
| `cursorBlink` | `null`: the program's | Always, or never, blinking |
| `alwaysShowCursor` | `false` | Shows it even if the program hides it |
| `cursorGlide` | `false` | It glides to its new cell instead of jumping |
| `cursorGlideDuration` | 160 ms | How long a glide takes |
| `barCursorThicknessFraction` | 1/8 | The width of a bar, as a fraction of a cell |

While the cursor glides, the view paints on every frame. That costs some
battery, which is why it is off by default.

## Zoom

The text follows the text size of the system; set `textScaler` to use another
one. A new size changes how many cells fit, and the program is told.

To magnify the view without changing the grid, put it in an `InteractiveViewer`
and pass the scale as `zoom`, so that the text is drawn sharp at that size. Set
it when the gesture ends: every new value draws all the glyphs again.

<?code-excerpt "example/lib/guides/appearance.dart (zoom)"?>
```dart
class ZoomableTerminal extends StatefulWidget {
  const ZoomableTerminal({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  State<ZoomableTerminal> createState() => _ZoomableTerminalState();
}

class _ZoomableTerminalState extends State<ZoomableTerminal> {
  final _transform = TransformationController();
  var _zoom = 1.0;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _transform,
    onInteractionEnd: (_) =>
        setState(() => _zoom = _transform.value.getMaxScaleOnAxis()),
    child: VtTerminalView(controller: widget.controller, zoom: _zoom),
  );
}
```

## Accessibility

- **Screen readers** get the visible text as one element, named by
  `semanticsLabel`. With `announceOutput: true` new output is read aloud as
  well. It is off by default, as a busy program would never stop talking.
- **Text size** follows the system, as described above.
- **Reduced motion** turns the glide of the cursor off.
