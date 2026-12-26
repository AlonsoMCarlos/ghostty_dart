---
name: ghostty_dart_flutter-usage
description: How to embed a terminal in a Flutter app with ghostty_dart_flutter (VtTerminalController + VtTerminalView on libghostty-vt). Use when adding a terminal widget, connecting it to a pty, socket or SSH channel, theming it, handling copy/paste, resize, focus or soft keyboards, or migrating a screen from package:xterm.
---

# Using ghostty_dart_flutter

`ghostty_dart_flutter` is a Flutter terminal widget on top of
`ghostty_dart`, the Dart bindings for libghostty-vt (Ghostty's terminal
emulation engine). It is unofficial and not affiliated with the Ghostty
project. It runs on Linux, macOS, Windows, Android, iOS and the web. An app
that targets the web must `await ensureVtInitialized()` in `main`, before it
creates a controller, and bundle a monospace font.

## The two objects

- `VtTerminalController` owns the terminal (a `VtTerminal` from
  `package:ghostty_dart`). It is pty-agnostic: you write the program's
  output into it and forward its `onOutput` bytes to the program's input.
- `VtTerminalView` draws a controller and takes keyboard, IME, mouse and
  touch input. It never disposes the controller.

```dart
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key, required this.connection});
  final MyConnection connection; // your pty, socket or SSH channel

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  late final VtTerminalController controller = VtTerminalController(
    onOutput: widget.connection.write, // Uint8List: keys, pastes, replies
    onResize: (cols, rows, pixelWidth, pixelHeight) =>
        widget.connection.resize(rows: rows, cols: cols),
    onTitleChanged: (title) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    widget.connection.output.listen(controller.writeBytes); // Uint8List
  }

  @override
  void dispose() {
    controller.dispose(); // the app owns the controller
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VtTerminalView(
    controller: controller,
    autofocus: true,
    textStyle: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14),
  );
}
```

## Rules that matter

- **Feed bytes, not strings**, when you have bytes: `writeBytes(Uint8List)`
  avoids a UTF-8 round trip; `write(String)` is for text you build in Dart.
- **Never call `controller.terminal.write`** or dispose
  `controller.terminal`; go through the controller so the view is notified
  and the output callbacks are delivered.
- **Several terminals on one program** (clients of a shared session): give
  all but one an `onReply` that drops the bytes, so that only one answers
  the program's queries. Without `onReply`, replies go to `onOutput`.
- **Callbacks are never re-entrant.** `onOutput`, `onBell` and
  `onTitleChanged` are delivered after the terminal finishes parsing, so a
  callback may call `write` again (a local echo).
- **Size comes from layout.** The view needs bounded constraints; with
  `autoResize: true` (default) it fits the largest grid of whole cells and
  reports it once per change through `onResize`, after the frame. Forward
  that to the pty (`TIOCSWINSZ`), or programs will wrap at the wrong width.
- **Bundle a monospace font.** Cells are measured from `textStyle`; Flutter
  has no portable monospace family. Without a font the view falls back to
  `VtTerminalView.defaultTextStyle` (platform monospace fonts by name).
- **Colours live on the controller:** `controller.theme = VtTerminalTheme(...)`
  (or `VtTerminalTheme.defaultTheme`, `VtTerminalTheme.whiteOnBlack`). Do not
  set it from `build`.
- **One controller, one view.** Dispose the controller when done; it is safe
  to call twice, and every other member throws `StateError` afterwards.
- **Text is drawn from a glyph atlas by default**
  (`textRendering: VtTextRendering.atlas`): each glyph is rasterised once
  and rows are drawn with `drawRawAtlas`, which makes screens full of new
  text cheap. Pass `textRendering: VtTextRendering.paragraphs` for exact
  paragraph shaping and coverage (fonts that change glyphs by context, a
  view whose scale animates, or to rule the atlas out while
  debugging a rendering difference). Wide characters, emoji and
  grapheme clusters are paragraphs on both paths.
- **Rendering caches are bounded per view** by `cacheBudget` (default
  `VtTerminalView.defaultCacheBudget`, 16 MiB: cached row pictures, atlas
  images and laid-out text together). Raise it only for an app that
  switches between many full screens and wants them all redrawn from the
  cache; lower it for many small views. Caches are released when the view
  is hidden, detached or under memory pressure.

## Input behaviour (differs from package:xterm)

- Ctrl+V and Ctrl+A reach the shell (literal next, start of line).
- Copy: Ctrl+Shift+C or Ctrl+Insert; paste: Ctrl+Shift+V or Shift+Insert.
  On macOS and iOS: Cmd+C and Cmd+V. Override with `shortcuts:`.
- Pasting text with a newline into a program without bracketed paste is
  refused unless `onUnsafePaste` returns `true` (Ghostty's paste
  protection). Show your own confirmation dialog there.
- While the program tracks the mouse, presses, motion and the wheel are
  reported to it; hold Shift to select instead.
- `readOnly: true` sends nothing to the program; selection and scrolling
  still work.
- Touch screens: add `VtTerminalKeyToolbar(controller: ...)` for Esc, Ctrl,
  Alt, Tab and arrows. A long press selects a word and shows handles; pass
  `selectionControls: materialTextSelectionControls` for your app's look.
- A drag goes on with inertia, which sends a program one screen of rows at
  most (`maxProgramInertiaRows`). `onTerminalScroll` sees every scroll by
  rows first: return `true` to consume it, and give rows back later with
  `VtTerminalViewState.scrollRows`.
- Inside an `InteractiveViewer`, set `zoom:` to its scale when the gesture
  ends, not on every update: each value rasterises the glyphs again.
- `VtTerminalViewState` has `cellSize`, `cellAt(globalPosition)` and
  `globalCellRect(cell)` for popups and overlays, and
  `controller.resizeShift` tells how many rows a resize moved the text.
- An app that resizes the terminal only after the keyboard animation passes
  `autoResize: false` with `fillWithScrollback: true`: a view taller than the
  grid then shows the scrollback above it, where the resize will leave it.

## Connecting a real shell

The package has no pty dependency. On desktop, `flutter_pty2` (pin an
exact version; its build hook compiles C, so it needs clang, Xcode or MSVC)
works: `session = await Pty.spawn(PtySpawnOptions(executable: shell,
size: PtySize(columns: cols, rows: rows)))`, `session.output` to
`controller.writeBytes`, `onOutput` to `session.input.tryWrite` (or the
asynchronous `session.input.write` when it reports `backpressured`),
`onResize` to `session.resize(PtySize(columns: cols, rows: rows))`, and
`session.done` for the exit. `close()` sends SIGKILL; to hang up a shell
the way closing a terminal does, send `PosixSignal.hup` to
`PosixSignalTarget.shellProcessGroup` first (Unix only). The repository's
`apps/demo` (`lib/src/shell/pty_shell.dart`) does exactly this, including
restart on exit and the fallback when no pty can be started.

## Native library

`ghostty_dart`'s build hook supplies libghostty-vt: by default it downloads
a prebuilt binary pinned by sha256 and fails closed on mismatch. Offline or
custom builds use `hooks: user_defines: ghostty_dart: source: path|system`
in the app's root `pubspec.yaml` (see the `ghostty_dart` README).

## Guides

One per task, with more examples:
https://pub.dev/documentation/ghostty_dart_flutter/latest/
