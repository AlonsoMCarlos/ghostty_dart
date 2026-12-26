Users select with the mouse or with a long press, and copy and paste with the
shortcuts of their platform. This guide is for doing the same from your app, and
for deciding what the program may do.

## Copy from code

<?code-excerpt "example/lib/guides/selection_and_clipboard.dart (copy)"?>
```dart
Future<void> copySelection(VtTerminalController controller) async {
  final text = controller.selectedText;
  if (text == null) return;
  controller.clearSelection();
  await Clipboard.setData(ClipboardData(text: text));
}
```

`selectAll` selects everything, scrollback included. For a word, a line or the
output of a command, use the `select…` methods of `controller.terminal` and
assign the result to `controller.selection`.

## Confirm a paste

A pasted line break is an Enter: whatever comes before it runs. Most shells
protect the user from that, and when the program does not, the view refuses text
with several lines unless you allow it. Ask the user:

<?code-excerpt "example/lib/guides/selection_and_clipboard.dart (unsafe-paste)"?>
```dart
VtTerminalView(
  controller: controller,
  onUnsafePaste: (text) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Paste several lines?'),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Paste'),
          ),
        ],
      ),
    );
    return accepted ?? false;
  },
)
```

From code, `controller.paste(text)` follows the same rule and returns
`PasteResult.rejected`.

To paste something else than text, or to copy in another way, put an `Actions`
widget above the view, with your own action for `PasteTextIntent` or
`CopySelectionTextIntent`.

## Let the program copy

Editors such as vim and tmux can set the clipboard, also from another machine. It
is off until you handle it:

<?code-excerpt "example/lib/guides/selection_and_clipboard.dart (program-copy)"?>
```dart
controller.terminal.onClipboardWrite = (request) {
  for (final content in request.contents) {
    if (content.mimeType != 'text/plain') continue;
    unawaited(Clipboard.setData(ClipboardData(text: content.text)));
    return ClipboardWriteReply.success;
  }
  return ClipboardWriteReply.denied;
};
```

`onClipboardRead` is the other direction. With it any program, also a remote one,
can read what the user copied somewhere else, so ask the user first.

## Selection options

| Option | What it does |
|---|---|
| `selectionControls` | The look of the handles, `materialTextSelectionControls` for example |
| `wordBoundaryCodepoints` | The characters that end a word for a double click |
| `rectangleSelection` | A drag selects a block of columns |

Without `rectangleSelection`, a drag selects a block while Option (on Apple
platforms) or Ctrl+Alt is held.

## Search

Search with `TerminalSearch`, of `package:ghostty_dart`, and mark the matches with
`addHighlight`. A highlight follows its text while the output scrolls.

<?code-excerpt "example/lib/guides/selection_and_clipboard.dart (search)"?>
```dart
class TerminalFinder {
  TerminalFinder(this._controller);

  final VtTerminalController _controller;
  final _hits = <VtTerminalHighlight>[];

  /// Highlights [text] wherever it is, shows the newest match and returns how
  /// many there are.
  int find(String text) {
    clear();
    final search = TerminalSearch(_controller.terminal, needle: text)..run();
    // Newest first. Read the places before anything changes the terminal.
    final places = [
      for (final match in search.matches)
        (
          match.start.pointIn(PointSpace.screen)!,
          match.end.pointIn(PointSpace.screen)!,
        ),
    ];
    search.dispose();

    final theme = _controller.theme;
    for (final (start, end) in places) {
      _hits.add(
        _controller.addHighlight(
          start,
          end,
          color: theme.searchHitBackground,
          textColor: theme.searchHitForeground,
        ),
      );
    }
    if (places.isNotEmpty) {
      _controller.scrollViewport(ViewportScroll.row(places.first.$1.y));
    }
    return places.length;
  }

  void clear() {
    for (final hit in _hits) {
      hit.dispose();
    }
    _hits.clear();
  }
}
```

`addUnderline` draws a line instead, for a link under the pointer for example.
