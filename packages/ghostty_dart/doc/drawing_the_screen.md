A [`RenderState`](https://pub.dev/documentation/ghostty_dart/latest/ghostty_dart/RenderState-class.html)
is what a renderer reads: the rows on screen, their styles, the cursor and the
colours, copied from the terminal in one call. It remembers what changed since
the last frame, so a frame costs as much as the change and not as much as the
screen.

For Flutter there is a finished renderer in
[`ghostty_dart_flutter`](https://pub.dev/packages/ghostty_dart_flutter). This
guide is for writing one for something else.

## The frame

Keep one `RenderState` for each screen you draw. On every frame, update it, draw
the dirty rows and mark it clean.

<?code-excerpt "example/guides/drawing_the_screen.dart (frame)"?>
```dart
class ScreenPainter {
  final RenderState _state = RenderState(); // one per screen, kept
  RenderCursor? _cursor;

  void paint(VtTerminal terminal, Canvas canvas) {
    _state.update(terminal);
    for (final row in _state.dirtyRows) {
      _paintRow(row, canvas);
    }
    if (!identical(_state.cursor, _cursor)) {
      canvas.moveCursor(_cursor = _state.cursor);
    }
    _state.markClean(); // the frame is drawn
  }
```

`dirtyRows` gives every row when all of them changed, after a resize or a colour
change for example, so there is no special case for that.

The cursor is separate. It can move within its row, blink or change shape without
making any row dirty, so compare it as above and draw it on a layer of its own.
`cursor` returns the same object while nothing about it changes.

After `update` the state no longer reads the terminal, which can go on receiving
output while you draw. One frame per vsync is enough, however many writes there
were in between.

## A row

Draw runs of cells with the same style instead of single cells: a line of a log
is then one or two calls.

<?code-excerpt "example/guides/drawing_the_screen.dart (row)"?>
```dart
void _paintRow(RenderRow row, Canvas canvas) {
  final colors = _state.colors;
  canvas.clearRow(row.viewportY);
  for (var x = 0; x < row.length;) {
    final end = row.styleRunEnd(x); // cells x..end-1 share one style
    final text = StringBuffer();
    for (var i = x; i < end; i++) {
      if (row.widthAt(i).isSpacer) continue; // the tail of a wide character
      row.hasTextAt(i) ? row.writeTextTo(i, text) : text.write(' ');
    }

    var foreground = row.foregroundRgbAt(x) ?? colors.foreground;
    var background = row.backgroundRgbAt(x) ?? colors.background;
    if (row.styleAt(x).inverse) {
      (foreground, background) = (background, foreground);
    }
    canvas.drawText(x, row.viewportY, '$text', foreground, background);
    x = end;
  }
}
```

A few details that are easy to miss:

- **Wide characters** take two cells. The second one is a spacer, without text.
- **No colour of its own** is `null`, which means the default in
  `RenderState.colors`. Programs can change those defaults too.
- **Inverse** is not applied for you, nor is bold as bright.
- **The selection** is in `selectionStart` and `selectionEnd` of each row.
- **Rows are borrowed.** `dirtyRows` reuses a single object, valid until the
  next step of the loop. Use `cellsToList` to keep a copy.

## Rows that only moved

When the screen scrolls, most rows are the ones of the previous frame at another
height. `RenderRow.id` stays the same while a row moves, so a renderer that
caches what it drew can use it as the key.

## Images

`imagePlacements()` lists the images of the Kitty graphics protocol, with where
and in which layer they go, and `VtTerminal.kittyImagePixels` gives their pixels.
Read the list again only when `imagePlacementsGeneration` changes.
