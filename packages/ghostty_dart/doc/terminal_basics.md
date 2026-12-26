A [`VtTerminal`](https://pub.dev/documentation/ghostty_dart/latest/ghostty_dart/VtTerminal-class.html)
is a complete terminal emulator without a screen or a program: it keeps the
cells, the scrollback, the cursor, the colours and the modes. Your app connects
the two ends.

```text
program ── output ──▶ terminal.write ──▶ screen, scrollback, modes
   ▲                       │
   └────── onWritePty ◀────┘   answers to the program's questions
```

In a Flutter app, the
[`ghostty_dart_flutter`](https://pub.dev/packages/ghostty_dart_flutter) widget
does all of this. Use this package directly for a server, a test, a command
line tool or a renderer of your own.

## Create a terminal and write to it

Write the bytes exactly as they arrive. A character or an escape sequence that
is cut between two writes is put together again, so there is no need to decode
the text first.

<?code-excerpt "example/guides/terminal_basics.dart (create)"?>
```dart
final terminal = VtTerminal(cols: 80, rows: 24);
terminal.write(utf8.encode('\x1b]0;build\x07Hello, \x1b[1mworld\x1b[0m!'));

print(terminal.title); // build
print(terminal.cursorX); // 13
print(TerminalFormatter(terminal).formatText()); // Hello, world!

terminal.dispose();
```

## Answer the program

Programs ask the terminal questions, such as where the cursor is or which
features it has, and wait for the answer. Set `onWritePty` as soon as a real
program runs, and send it what you get.

<?code-excerpt "example/guides/terminal_basics.dart (answer)"?>
```dart
final toProgram = BytesBuilder();
final terminal = VtTerminal(cols: 80, rows: 24);
terminal.onWritePty = toProgram.add;
terminal.onTitleChanged = (title) => print('title: $title');
terminal.onBell = () => print('bell');

// A title, a bell, and a query for the cursor position.
terminal.write(utf8.encode('\x1b]2;vim\x07\x07\x1b[6n'));

final reply = toProgram.takeBytes(); // ESC [ 1 ; 1 R: send it to the program
```

Callbacks run inside `write`, before it returns. Reading the terminal there is
fine; writing to it throws a `StateError`, so queue what you want to write and
do it afterwards.

These are the callbacks most apps want. Without one, the terminal ignores that
request.

| Callback | When it runs |
|---|---|
| `onWritePty` | The terminal has bytes for the program |
| `onTitleChanged`, `onPwdChanged` | The program changed the window title or the working directory |
| `onBell` | The program rang the bell |
| `onClipboardWrite`, `onClipboardRead` | The program wants to set or read the clipboard |
| `onDesktopNotification`, `onProgressReport` | The program shows a notification or its progress |
| `onRenderHold` | The program asks to pause drawing until its frame is complete |

Think before you answer `onClipboardRead`: any program, also one on a remote
machine, could then read what the user copied.

## Change the size

Call `resize` when the window changes, and tell the program's pty too, or its
lines will wrap at the wrong column. Lines that the terminal wrapped flow again
at the new width. Pass `cellWidthPx` and `cellHeightPx` if your app draws
images or programs ask for the size in pixels.

## Scrollback

The viewport is the part of the history that is on screen. It follows the
output until you scroll it.

<?code-excerpt "example/guides/terminal_basics.dart (scrollback)"?>
```dart
final terminal = VtTerminal(cols: 80, rows: 24)
  ..scrollbackMaxBytes = 10 * 1024 * 1024
  ..scrollbackMaxLines = 5000; // the first limit reached applies
for (var i = 1; i <= 100; i++) {
  terminal.write(utf8.encode('line $i\r\n'));
}

terminal.scrollViewport(const ViewportScroll.delta(-10)); // 10 rows up
final bar = terminal.scrollbar;
print('${bar.offset} of ${bar.total}, ${bar.length} visible');

terminal.scrollViewport(const ViewportScroll.bottom());
```

The limit a new terminal starts with is low, about a thousand lines of 80
columns, so set your own. The alternate screen, which full-screen programs use,
has no scrollback.

## Read cells

`gridRef` gives any cell, its text, its style and its link. A `GridPoint` says
where to count from: `active` is the area the program writes to, `viewport` what
is on screen, `history` the scrollback, and `screen` everything.

<?code-excerpt "example/guides/terminal_basics.dart (cells)"?>
```dart
final cell = terminal.gridRef(const GridPoint.active(0, 0));
if (cell != null) {
  print(cell.text); // D
  print(cell.style.bold); // true
  print(cell.hyperlinkUri); // https://dart.dev
}
```

This is for looking up a few cells. To draw the screen, use a `RenderState`,
which is much faster: see
[Draw the screen](https://pub.dev/documentation/ghostty_dart/latest/topics/drawing-the-screen-topic.html).

## Dispose what you create

Terminals, encoders, formatters and the other native objects live outside
Dart's memory. Call `dispose()` when you are done; a finalizer frees what you
forget, but later. Disposing a terminal also disposes what was made from it,
such as its formatters and searches.

Using an object after `dispose()` throws a `StateError`. Errors of the library
itself are a `GhosttyException`.

## Check the library

The package works with libghostty-vt 1.x. Some builds leave features out, the
web one for example has no Kitty graphics, and using a missing one throws an
`UnsupportedError`. Ask first if you depend on one:

<?code-excerpt "example/guides/terminal_basics.dart (features)"?>
```dart
print(libghosttyVtVersion); // for example 1.1.0
if (libghosttyVtBuildInfo.supports(VtFeature.kittyGraphics)) {
  // The loaded library can show images.
}
```
