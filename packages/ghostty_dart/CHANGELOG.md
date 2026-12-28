# Changelog

## [0.1.8](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.7...ghostty_dart-v0.1.8) (2026-12-28)


### Bug Fixes

* **ghostty_dart:** retry the library download once after a TLS error ([830d2b9](https://github.com/AlonsoMCarlos/ghostty_dart/commit/830d2b9708a36d36b55f601261e3de09448595ca))

## [0.1.7](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.6...ghostty_dart-v0.1.7) (2026-12-26)


### Documentation

* **ghostty_dart:** add guides for every part of the library ([2a64ec8](https://github.com/AlonsoMCarlos/ghostty_dart/commit/2a64ec866f59b1105828423ac0439d7c1bf3bd23))

## [0.1.6](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.5...ghostty_dart-v0.1.6) (2026-12-24)


### Features

* **ghostty_dart:** support the web with libghostty-vt's wasm module ([c7e14f4](https://github.com/AlonsoMCarlos/ghostty_dart/commit/c7e14f4837ba0d1d7492735eb80542eb60cea01a))

## [0.1.5](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.4...ghostty_dart-v0.1.5) (2026-12-24)


### Documentation

* **ghostty_dart:** correct the README and refresh its benchmarks ([5a294f1](https://github.com/AlonsoMCarlos/ghostty_dart/commit/5a294f122e7d3088ae1d5acb2ff88ce29cbcff05))

## [0.1.4](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.3...ghostty_dart-v0.1.4) (2026-12-24)


### Features

* **ghostty_dart:** win32-input-mode keys and the new 1.1.0 terminal state ([1a15506](https://github.com/AlonsoMCarlos/ghostty_dart/commit/1a155068dd32eee203250f4e1a81fc7cfcd1af44))

## [0.1.3](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.2...ghostty_dart-v0.1.3) (2026-12-23)


### Bug Fixes

* **ghostty_dart:** download libghostty-vt 1.1.0 prebuilt binaries ([7fa19e3](https://github.com/AlonsoMCarlos/ghostty_dart/commit/7fa19e36fdf5ac32698c38a797fca47ae7b4954c))

## [0.1.2](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.1...ghostty_dart-v0.1.2) (2026-12-10)


### Bug Fixes

* **ghostty_dart:** download libghostty-vt 1.0.2 prebuilt binaries ([#41](https://github.com/AlonsoMCarlos/ghostty_dart/issues/41)) ([9950b41](https://github.com/AlonsoMCarlos/ghostty_dart/commit/9950b417ce39061858d80e941d3e130eadcbd218))

## [0.1.1](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart-v0.1.0...ghostty_dart-v0.1.1) (2026-11-12)


### Features

* **flutter:** scaffold ghostty_dart_flutter with frozen contracts ([510b7f7](https://github.com/AlonsoMCarlos/ghostty_dart/commit/510b7f7a0bc16315a664e1d252e12df723eca411))


### Bug Fixes

* **ghostty_dart:** say how to fix a missing source: path library ([8047076](https://github.com/AlonsoMCarlos/ghostty_dart/commit/80470767d454efd830ee7844f1913a25739e941b))
* **ghostty_dart:** ship the licences of the code in libghostty-vt in NOTICES ([ab559f8](https://github.com/AlonsoMCarlos/ghostty_dart/commit/ab559f84db35d6693fbb3b3942ee5690f849f39f))

## 0.1.0

- Initial release: idiomatic Dart bindings for the libghostty-vt 1.0.0 C
  API, on Linux, macOS, Windows, Android and iOS (native only).
  - `VtTerminal`: write, resize, reset, state and options, modes, colours,
    scrollback and viewport, memory and compression, stoppable writes and
    continuation, paste.
  - Effects: every terminal callback (`onWritePty`, `onBell`,
    `onTitleChanged`, clipboard, notifications, progress, shell
    integration, device/size/colour-scheme queries, unknown sequences).
  - `RenderState`: batched, allocation-light iteration of dirty rows,
    cells, styles, colours, cursor and image placements.
  - Input: `KeyEncoder` (legacy and Kitty keyboard protocol),
    `MouseEncoder`, focus, paste, size, mode and colour-scheme reports.
  - Text: `TerminalFormatter` (plain, VT, HTML), `VtSelection` and
    `SelectionGesture`, `TerminalSearch`.
  - Grid references, tracked references, snapshots, Kitty graphics,
    OSC/SGR parsers, colour utilities, Unicode width, logging and other
    process-wide settings.
- Forward compatible: enum values added by later 1.x releases decode as
  `unknown`; `GHOSTTY_UNSUPPORTED` is an `UnsupportedError`.
- Ownership: every native object has an idempotent `dispose()` and a
  finalizer; use after dispose throws `StateError`.
- Build hook with three sources, chosen with `hooks: user_defines`:
  - `prebuilt` (default): downloads the binary for the target from release
    `native-v1.0.0-r1` (12 targets: Linux, Windows, macOS, Android, iOS
    device and simulator), verified against a sha256 pinned in the package;
    fails closed on mismatch. Downloads have connect, idle and per-attempt
    timeouts, a 64 MiB size cap, https-only redirects and one retry on
    transient errors, and their error messages point at `url_pattern`,
    `path` and `system`. `url_pattern` (with `$TAG`, `$VERSION` and
    `$FILENAME`) selects an https mirror; the hash is still checked. The
    source refuses Android below API 24, iOS below 14 and macOS below 13.
  - `path`: a local library file, or a directory holding it.
  - `system`: an installed libghostty-vt 1.x.
- Known limitations: Android and iOS binaries are format-checked but not
  yet run on devices or emulators; no web backend yet.
