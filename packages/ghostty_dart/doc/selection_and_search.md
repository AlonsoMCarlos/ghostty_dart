Selections, copies and searches work on the text of the terminal, scrollback
included, and know about wrapped lines and wide characters.

## Select and copy

The `select…` methods find a range: a word, a line, everything, the output of a
command, or from one cell to another. Assign it to `selection` to show it, and
format it to copy it.

<?code-excerpt "example/guides/selection_and_search.dart (select)"?>
```dart
final terminal = VtTerminal(cols: 80, rows: 24)
  ..write(utf8.encode('error: file not found\r\n'));
final formatter = TerminalFormatter(terminal, unwrap: true);

// The word under the cell in column 8 of the first visible row.
terminal.selection = terminal.selectWord(const GridPoint.viewport(8, 0));

print(formatter.formatText(selection: terminal.selection)); // file
terminal.selection = null;
```

With `unwrap: true` a line that the terminal wrapped is copied as one line, as
the program wrote it.

A selection is borrowed: it is valid until the terminal changes. Use it at once
and ask for it again later instead of keeping it.

`SelectionGesture` turns presses and drags into selections as Ghostty does, with
double click for words, triple click for lines and scrolling at the edges.

## Export with colours

A formatter can also write HTML, or escape sequences that draw the same screen
in another terminal (`TextFormat.vt`).

<?code-excerpt "example/guides/selection_and_search.dart (export)"?>
```dart
final html = TerminalFormatter(terminal, format: TextFormat.html);
final page = html.formatText(); // scrollback included, with its colours
html.dispose();
```

## Search

<?code-excerpt "example/guides/selection_and_search.dart (search)"?>
```dart
final search = TerminalSearch(terminal, needle: 'error')..run();
print('${search.totalMatches} matches');

if (search.selectNext()) {
  // The newest match, scrolled into view. Show it as the selection.
  terminal.selection = search.selectedMatch;
}
search.dispose();
```

`run` searches everything at once. In an app with a long scrollback, do it in
steps, and show the matches as they come:

<?code-excerpt "example/guides/selection_and_search.dart (steps)"?>
```dart
// Once per frame or timer tick, so a long scrollback never blocks the app.
if (search.step() != SearchStatus.complete) later();
```

## Follow a cell

A row number changes as output scrolls. To remember a place, such as a bookmark
or the start of a command, track its cell with a `TrackedGridRef`:

<?code-excerpt "example/guides/selection_and_search.dart (tracked)"?>
```dart
final mark = terminal.trackGridRef(const GridPoint.active(0, 0));
terminal.write(utf8.encode('\r\n' * 100)); // the cell moves into history

print(mark?.pointIn(PointSpace.screen)); // where it is now, null if dropped
mark?.dispose();
```

If its line is dropped from the scrollback, the reference has no value and gives
`null`.
