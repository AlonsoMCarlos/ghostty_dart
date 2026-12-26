# ghostty_dart_flutter

[![pub package](https://img.shields.io/pub/v/ghostty_dart_flutter.svg)](https://pub.dev/packages/ghostty_dart_flutter)
[![pub points](https://img.shields.io/pub/points/ghostty_dart_flutter)](https://pub.dev/packages/ghostty_dart_flutter/score)
[![CI](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/LICENSE)

**English** | [Español](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/README.es.md)

A Flutter terminal widget on top of
[`ghostty_dart`](https://pub.dev/packages/ghostty_dart), the Dart bindings
for [libghostty-vt](https://lib.ghostty.org/vt/) 1.x, the terminal
emulation engine of [Ghostty](https://ghostty.org). Connect it to a pty, a
socket or an SSH channel and it draws the screen and sends the user's
keys, text, mouse and touch input back.

> [!NOTE]
> **Unofficial.** This is an independent project. It is not affiliated
> with, endorsed by or sponsored by the Ghostty project or Hack Club.
> "Ghostty" is a trademark of its respective owners and is used here only
> to describe what this package builds on.

![VtTerminalView showing ANSI and truecolor output, text styles, curly underlines and box drawing](https://raw.githubusercontent.com/AlonsoMCarlos/ghostty_dart/main/packages/ghostty_dart_flutter/doc/screenshot.png)

The [demo app](https://github.com/AlonsoMCarlos/ghostty_dart/tree/main/apps/demo)
runs your shell on Linux, macOS and Windows.
**[Try it in the browser](https://alonsomcarlos.github.io/ghostty_dart/)**, with a small fake shell.

- **Ghostty's terminal engine.** Parsing, the screen, scrollback, key
  encoding (legacy, the Kitty keyboard protocol and Windows key records),
  mouse reports, selection and paste protection all come from libghostty-vt
  1.x, the same code the Ghostty app runs.
- **Draws only what changed, without laying out text.** The view
  re-records only the rows the terminal marks dirty, drawing their glyphs
  from a glyph atlas with one `drawRawAtlas` call per row, and keeps every
  other row (and recently shown row content) as a cached picture. An idle
  terminal re-records nothing.
- **Does not steal the shell's keys.** Ctrl+V and Ctrl+A reach the program;
  copy and paste use your platform's terminal convention. IME composition,
  soft keyboards (with a key toolbar for Esc, Ctrl, Alt, Tab and arrows),
  mouse tracking with a Shift bypass, and screen-reader text are built in.

## Platforms

| Platform | Status | Tested |
|---|---|---|
| Linux | ✅ | Widget tests and goldens in CI; demo build in CI |
| macOS | ✅ | Widget tests in CI (goldens are Linux only) |
| Windows | ✅ | Widget tests, and keys through a real console (ConPTY), in CI (goldens are Linux only) |
| Android | ✅ | CI: the emulator with Android 7.0 and 16 (touch scrolling and selection, the soft keyboard, rotation). By hand on an arm64 phone with Android 16: the same, and zoom |
| iOS | ⚠️ | In CI on the simulator with iOS 26: touch, soft keyboard and rotation; not yet tried on a device |
| Web (JavaScript and WebAssembly builds) | ✅ | Widget tests in Chrome in CI (goldens are Linux only); not yet tried on a phone's browser |

The native library comes from `ghostty_dart`'s build hook (a prebuilt,
sha256-pinned binary by default); see its
[platform table](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/README.md#platforms).

## Quick start

```sh
flutter pub add ghostty_dart_flutter
```

The controller is pty-agnostic: write the program's output into it, and
send what it emits (`onOutput`) to the program's input.

```dart
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

final controller = VtTerminalController(
  onOutput: (bytes) => connection.add(bytes), // keys, pastes, replies
  onResize: (cols, rows, pixelWidth, pixelHeight) =>
      connection.resize(rows: rows, cols: cols), // tell the pty the new size
);
connection.listen(controller.writeBytes); // the program's output (Uint8List)

Widget build(BuildContext context) => VtTerminalView(
  controller: controller,
  autofocus: true,
  textStyle: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14),
);
// When done: controller.dispose(). The view never disposes it.
```

- [`example/lib/main.dart`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/example/lib/main.dart)
  is a complete app with a local echo instead of a shell, so it runs
  without a pty.
- [`apps/demo`](https://github.com/AlonsoMCarlos/ghostty_dart/tree/main/apps/demo)
  connects your real shell through
  [`flutter_pty2`](https://pub.dev/packages/flutter_pty2) (bytes in and
  out, non-blocking writes, a real `close()`), with resize, title and
  restart on exit. `ghostty_dart_flutter` does not depend on any pty
  package. flutter_pty2 is young (four major versions in 2026, few users)
  and compiles its own C code on your machine through a build hook, so it
  needs clang (Linux), Xcode (macOS) or Visual Studio (Windows); pin it and
  review it as you would any native dependency. The demo's README lists
  what we checked and what is left.

Bundle a monospace font with your app: Flutter has no portable monospace
family, and the cells are measured from the font you pass. On the web it is
a must, as Flutter cannot use the fonts installed on the machine there.

**On the web**, load libghostty-vt before you create a controller. The module
travels with your web build as an asset, so there is nothing to serve or
configure, and on native platforms the call only checks the library:

```dart
Future<void> main() async {
  await ensureVtInitialized();
  runApp(const MyApp());
}
```

**On touch screens** a drag scrolls with the platform's inertia, and a long
press selects a word, with handles to adjust the selection
(`selectionControls:` takes your app's own). Inside an `InteractiveViewer`,
pass its scale as `zoom:` when a pinch ends and the text stays sharp.
`onTerminalScroll:` lets the app take a scroll over, for example to page
through a remote history.

On native platforms, images sent with the [Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/)
(`kitten icat`, `timg`, file manager previews) are drawn in the grid,
animations included. Most tools send PNG, which libghostty-vt decodes
through a process-wide hook; install the bundled decoder once at start-up:

```dart
import 'package:ghostty_dart/ghostty_dart.dart' show setVtPngDecoder;

void main() {
  setVtPngDecoder(decodeVtPng); // pure Dart, fail-closed on malformed input
  runApp(const MyApp());
}
```

Pass the window size in pixels to your pty's resize (`pixelWidth`,
`pixelHeight` in `onResize`): image tools read it to size their output.
Images take up to 10 MB per screen by default;
`VtTerminalController(imageStorageLimit: 0)` turns them off.

## Migrating from xterm

[`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) mirrors the public API
of [`xterm`](https://pub.dev/packages/xterm) 4.0.0 on top of this widget, so
most apps move by changing the import; its
[`COMPATIBILITY.md`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_xterm/COMPATIBILITY.md) lists every member that differs and its
[migration guide](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_xterm/MIGRATING_FROM_XTERM.md) explains each difference. To use
this widget directly instead, the shapes are close:

| `xterm` 4.0.0 | `ghostty_dart_flutter` |
|---|---|
| `Terminal` + `TerminalView(terminal)` | `VtTerminalController` + `VtTerminalView(controller: ...)` |
| `terminal.write(String)` | `controller.write(String)` or `controller.writeBytes(Uint8List)` |
| `terminal.onOutput` (`String`) | `onOutput` (`Uint8List`, already UTF-8) |
| `terminal.onResize(w, h, pw, ph)` | `onResize(cols, rows, pixelWidth, pixelHeight)` |
| `TerminalView(theme: ...)` | `controller.theme = VtTerminalTheme(...)` |

Behaviour that differs on purpose:

- **Ctrl+V and Ctrl+A go to the shell.** xterm 4.0.0 binds them to paste
  and select all. Here copy is Ctrl+Shift+C or Ctrl+Insert, paste is
  Ctrl+Shift+V or Shift+Insert, and Cmd+C and Cmd+V on Apple platforms, as
  in most desktop terminals. Pass `shortcuts:` to change them.
- **Unsafe pastes are held back.** Text with a newline, pasted into a
  program without bracketed paste, is pasted only if `onUnsafePaste`
  returns `true`.
- **Scrollback is limited in bytes** (10 MiB by default), not lines;
  `scrollbackMaxLines` is available too.

## Benchmarks

Frame times against `xterm` 4.0.0 and `xterm2` 5.6.0, with the same byte
streams on a 200 × 60 grid, measured on 2026-12-24 on one cloud VM (AMD
Ryzen 5 3600, 6 vCPUs, **no GPU**: Xvfb with Mesa's software rasteriser),
Flutter 3.50.4, Impeller (OpenGL ES), device pixel ratio 2, profile mode,
3 passes of 300 frames. Average UI time (build, layout and paint) per
frame, plus the write before it, in ms. "paragraphs" is this view with
`textRendering: VtTextRendering.paragraphs`:

| Scenario | ghostty_dart_flutter | (paragraphs) | xterm 4.0.0 | xterm2 5.6.0 |
|---|---:|---:|---:|---:|
| idle (forced frame, nothing changed) | 0.15 | 0.16 | 0.17 | 0.16 |
| 3 rows rewritten with new text per frame | **0.97** | 2.78 | 25.92 | 31.02 |
| scrolling output (`cat`, 6 lines per frame) | **1.29** | 1.95 | 7.12 | 7.70 |
| full screen of new text per frame | **6.48** | 38.02 | 28.82 | 32.13 |
| htop-like: 20 % of cells, every row, change per frame | **6.46** | 41.66 | 27.48 | 32.25 |
| full screen, 8 screens repeated (cache replay) | 2.95 | **2.88** | 29.86 | 34.27 |

- **Faster than both in every scenario that changes the screen:** about 27×
  less UI time than `xterm` 4.0.0 when a few rows change (a shell, typing
  in an editor), 5.5× on scrolling output, 4.4× on a full screen of new
  text, 4.3× on an htop-like screen, and 10× when a program switches
  between screens it drew before. Only changed rows are recorded, their
  glyphs come from an atlas instead of a text layout, and rows are cached
  by content.
- **Memory is bounded per view:** cached row pictures, atlas images and
  laid-out text share `cacheBudget` (16 MiB by default; released when the
  view is hidden, detached or under memory pressure). That holds the
  replay's eight heavily coloured 200 × 60 screens with room to spare.
- **Raster time is higher than with paragraphs** on this software
  rasteriser: about 188–197 ms per frame with the atlas, 156–166 ms with
  paragraphs, 194–218 ms for the xterm widgets (while scrolling: 152, 145
  and 140–146 ms). It is software rendering of a 3600 × 2200 px window,
  where each glyph is a textured quad. On a GPU the ratio reverses: on a
  GitHub-hosted macOS runner (Apple M1, virtual; Impeller on Metal; DPR 1,
  7 px font, so indicative only) a fresh full screen rasterised in 1.5 ms
  with the atlas, 5.0 ms with paragraphs and 21–24 ms for the xterm
  widgets. If raster time matters on your device, measure both paths.
- **On a phone** (Snapdragon 7 Gen 3, Android 16, 60 updates a second), a
  200 × 60 session zoomed to fit takes 12.6 ms of UI time per full screen
  of new text, against 49.3 for `xterm` 4.0.0 and 57.0 for `xterm2` 5.6.0,
  which show 13 updates a second where this view shows 53. On a 50 × 40
  grid all three keep up, with 8.3, 9.7 and 11.0 ms.

The full table (p90, p99, worst, raster, write), the methodology and the
command are in
[`benchmarks/README.md`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/benchmarks/README.md#frame-time-benchmark-widgets).

## How it compares

Facts as of 2026-12-24. Each project made a different trade-off, and
`xterm` in particular is the mature, widely used choice today.

| Package | Engine | Web | Repaint strategy | `xterm` 4.0.0 API |
|---|---|---|---|---|
| `ghostty_dart_flutter` | libghostty-vt 1.1.0 (stable C ABI), FFI and wasm | Yes | Dirty rows only, `drawRawAtlas` glyph atlas (row paragraphs as an option), row pictures cached by content | Through [`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) |
| [`xterm`](https://pub.dev/packages/xterm) 4.0.0 | Pure Dart | Yes | Whole screen on every change, paragraph per cell | It is the API |
| [`xterm2`](https://pub.dev/packages/xterm2) 5.6.0 | Pure Dart (`xterm2_core`) | Yes | Paints per cell | Same API (a fork) |
| [`flterm`](https://pub.dev/packages/flterm) 0.0.6 (+ [`libghostty`](https://pub.dev/packages/libghostty) 0.0.13) | A pre-1.0 libghostty-vt commit, FFI and wasm | Yes | `drawRawAtlas` glyph atlas | No |

What `ghostty_dart_flutter` does **not** do yet: it draws no images on the
web, it has been tested on iOS only in the simulator, and its own API is
not xterm's (the `ghostty_dart_xterm` adapter covers that). If you need
any of those today, the packages above already offer them. `flterm`
is not in our frame benchmark because it builds on a different
libghostty-vt.

## Supply chain

- **One dependency besides Flutter:** `ghostty_dart`, from the same
  repository. Its build hook downloads a prebuilt libghostty-vt for your
  target, checks it against a sha256 pinned in its source, fails the build
  on a mismatch, and never runs downloaded code. The binaries are built in
  this repository's CI from the signed upstream source, with provenance
  attestations; all but the Apple ones are bit-reproducible.
- **No build-time code of its own.** This package has no build hook and no
  native code.
- The repository commits its lockfiles, pins its GitHub Actions by commit,
  and does not adopt any dependency version younger than 3 days. Details
  are in the
  [security policy](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.md).

## Documentation

- Guides:
  - [Getting started](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/getting-started-topic.html): install, fonts, a first terminal
  - [Connecting a program](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/connecting-a-program-topic.html): a shell, SSH or anything else
  - [Appearance](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/appearance-topic.html): fonts, colours, the cursor, zoom and accessibility
  - [Keyboard and text input](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/keyboard-and-text-input-topic.html): shortcuts, soft keyboards, input methods
  - [Touch, mouse and scrolling](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/touch-mouse-and-scrolling-topic.html): links, menus, inertia
  - [Selection and clipboard](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/selection-and-clipboard-topic.html): copy, safe pastes, search
  - [Size and layout](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/size-and-layout-topic.html): fixed grids, the soft keyboard, tabs, popups
  - [Images](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/images-topic.html): the Kitty graphics protocol
  - [Performance](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/performance-topic.html): fast output and memory
- [API reference](https://pub.dev/documentation/ghostty_dart_flutter/latest/)
- [`ghostty_dart`](https://pub.dev/packages/ghostty_dart), for the
  terminal API behind `controller.terminal` and the build hook options
- [Changelog](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/CHANGELOG.md)
- [Contributing](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/CONTRIBUTING.md)
  and [security policy](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.md)
- [Issues](https://github.com/AlonsoMCarlos/ghostty_dart/issues)

## License

This package is MIT licensed (see
[LICENSE](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/LICENSE)).
The libghostty-vt library that `ghostty_dart` provides contains code under
other licences too (libghostty-vt itself is MIT, Copyright (c) 2024 Mitchell
Hashimoto, Ghostty contributors). `ghostty_dart` ships every notice in its
[NOTICES](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/NOTICES)
file, and Flutter adds them to your app's licence page
(`LicenseRegistry`, `showLicensePage`) without any extra step.
