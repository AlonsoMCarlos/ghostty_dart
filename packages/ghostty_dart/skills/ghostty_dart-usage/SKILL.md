---
name: ghostty_dart-usage
description: How to run a terminal emulator in pure Dart with ghostty_dart (VtTerminal on libghostty-vt). Use when parsing the output of a program, reading or testing a terminal's screen, answering a program's queries, encoding keys, mouse or pastes, writing a renderer with RenderState, searching or copying scrollback, saving a terminal's state, or measuring the cell width of text. For a Flutter widget use ghostty_dart_flutter instead.
---

# Using ghostty_dart

`ghostty_dart` is the Dart API of libghostty-vt, Ghostty's terminal emulation
engine. It is unofficial and not affiliated with the Ghostty project. It has no
screen, no window and no pty: you give it the output of a program and read the
result. It runs on Linux, macOS, Windows, Android, iOS and the web.

In a Flutter app, use the `ghostty_dart_flutter` widget, which does all of this.

## A terminal

<?code-excerpt "example/guides/terminal_basics.dart (create)"?>
```dart
final terminal = VtTerminal(cols: 80, rows: 24);
terminal.write(utf8.encode('\x1b]0;build\x07Hello, \x1b[1mworld\x1b[0m!'));

print(terminal.title); // build
print(terminal.cursorX); // 13
print(TerminalFormatter(terminal).formatText()); // Hello, world!

terminal.dispose();
```

## Answers to the program

Programs ask the terminal questions and wait. Set `onWritePty` before running a
real one, and send it those bytes.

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

## Rules that matter

- **Write bytes as they arrive.** `write` takes a `Uint8List` and joins sequences
  and characters cut between two writes. Do not decode to a `String` first.
- **Never write from a callback.** Callbacks run inside `write`; reading there is
  fine, writing throws a `StateError`. Queue it and write afterwards.
- **Dispose what you create**: terminals, encoders, formatters, searches, render
  states, gestures and parsers. After `dispose()` they throw a `StateError`.
- **Do not keep borrowed objects.** A `VtSelection`, a `gridRef` or a row of
  `dirtyRows` is valid only until the terminal, or the loop, goes on. To remember
  a place use `trackGridRef`.
- **Set the scrollback** (`scrollbackMaxBytes`, `scrollbackMaxLines`): the default
  is about a thousand lines of 80 columns.
- **Resize both ends**: `terminal.resize(cols, rows)` and the pty.
- **Do not read the screen cell by cell** with `gridRef`. For text use a
  `TerminalFormatter`, and for drawing a `RenderState`.
- **On the web** `await loadVtLibrary(url: …)` first. There are no Kitty images.

## What to use

| To | Use |
|---|---|
| Get text, HTML or escape sequences out | `TerminalFormatter` |
| Look up a cell, its style or its link | `terminal.gridRef(GridPoint…)` |
| Draw the screen | `RenderState`: `update`, `dirtyRows`, `cursor`, `markClean` |
| Send a key or a click | `KeyEncoder`, `MouseEncoder`, with `setFromTerminal` first |
| Paste | `terminal.pasteText`, which rejects unsafe text |
| Select | `selectWord`, `selectLine`, …, or `SelectionGesture` for a pointer |
| Search the scrollback | `TerminalSearch`: `run`, or `step` to not block |
| Save and restore a terminal | `encodeSnapshot`, `SnapshotDecoder` |
| Measure text in cells | `textCellWidth` |

When drawing, the cursor can move without any dirty row, so compare
`RenderState.cursor` on every frame instead of skipping the clean ones.

## Errors

Misuse throws Dart's own errors (`StateError`, `ArgumentError`, `RangeError`). A
failure of the library is a `GhosttyException`. A feature that the loaded library
was built without throws an `UnsupportedError`; ask first with
`libghosttyVtBuildInfo.supports(VtFeature…)`.

## Native library

A build hook downloads the library for the platform and checks it against a hash
in the package; there is nothing to compile. For a mirror, an offline build or a
library of your own, see the build hook options:
https://pub.dev/documentation/ghostty_dart/latest/topics/build-hook-options-topic.html

## Guides

One per task, with more examples: https://pub.dev/documentation/ghostty_dart/latest/
