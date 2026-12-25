# 0015. Web backend: one idiomatic layer over a small `dart:ffi` for the web

**Status:** Accepted (2026-12-24). Supersedes the "one `VtBackend` interface" rule of AGENTS.md and the native-only scope of ADR 0011 and 0013. Research, measurements and sources: `docs/internal/research/2026-12-24-web-backend.md`.

## Context
- Upstream publishes signed `ghostty-vt.wasm` modules with every libghostty-vt release. They export every function of the C API, import nothing, and end with the same screen as the native library (checked in Chrome, Firefox and Safari).
- `ghostty_dart`'s idiomatic layer is about 60 files written directly against `dart:ffi`, `package:ffi` and the ffigen bindings. None of the three exists on the web.
- A Flutter web build always contains a JavaScript version (dart2js) and, with `--wasm`, a WebAssembly one (dart2wasm). Both must work.
- A browser compiles a module of this size asynchronously only. Our API, like xterm's, is synchronous.

## Decision

**One layer, two sets of primitives.** The idiomatic layer imports `lib/src/ffi/ffi.dart` and `lib/src/ffi/bindings.dart` instead of `dart:ffi`, `package:ffi` and `bindings.g.dart`. Conditional exports give native platforms the real libraries. The web gets `lib/src/ffi/web/`: the part of `dart:ffi` this package uses (pointers, structs, allocators, `NativeCallable`, finalizers), implemented over the module's linear memory and function table. A `VtBackend` interface with two implementations was rejected: it would mean writing the idiomatic layer twice (every struct, callback and lifetime rule), with twice the places for a bug to live in only one of them.

**Generated bindings that three sources must agree on.** `tool/web_bindings.dart` derives `web/bindings.g.dart` from the ffigen bindings (names and types), upstream's `wasm32-freestanding.json` (field offsets and struct sizes on wasm32) and the module itself (the signature of every export). It stops at the first disagreement. `mise run ffigen:web` runs it.

**64-bit integers.** JavaScript numbers hold 53 bits. Cells and rows are 64-bit values, but the library only uses the low 48 bits of a cell, so `CellList` reads them as two 32-bit words on the web. The few functions with 64-bit parameters go through `wide_ints.dart`, which takes the address of the value and reads it as a `BigInt`. Bitwise operators keep 32 bits in JavaScript: code that runs on the web must not use them on anything wider (Flutter's logical key ids are).

**The module ships in `ghostty_dart`**, as `lib/assets/ghostty-vt.wasm`: upstream's own file, whose sha256 `test:tool` compares with `native/upstream.json`. A build hook cannot deliver it (data assets are not in stable Flutter), and downloading it from a CDN at run time would add a third party to every app. We ship the SIMD variant, not `-small`: it is up to 15% faster and costs 44–70 KB more to transfer.

**Loading is explicit.** `loadVtLibrary({Uri? url, Uint8List? bytes})` in `ghostty_dart`, and `ensureVtInitialized()` in `ghostty_dart_flutter` (re-exported by the xterm adapter), which finds the module by itself: `ghostty_dart_flutter` declares it as an asset with `platforms: [web]`, so only web builds carry it. On native platforms both only check the version, so one `main` serves every platform. Using the API before loading throws a `StateError` that says what to await.

**The same tests run on both sides.** `mise run test:web` runs the three packages' suites in Chrome, `ghostty_dart`'s under dart2js and dart2wasm.

## Known limits on the web
- **No Kitty graphics.** Upstream turns them off on `freestanding` targets because they need a clock (`build_options.zig`, `kittyGraphics`). `VtFeature.kittyGraphics` reports it, so the widget already copes; `decodeVtPng` rejects every image there and needs no inflater.
- **`macosOptionAsAlt` has no effect**, as upstream compiles it in on macOS only (`key_encode.zig`).
- **Flutter cannot use the fonts installed on the machine.** An app must bundle a monospace font.
- The hidden text field of Flutter's web engine ignores the caret rectangle, so on the web the widget places the field itself on the cursor. Otherwise an IME shows its candidates far from the text.
- A forgotten terminal is freed when the browser collects garbage, which may be never. Calling `dispose()` matters more than on native platforms.

## Consequences
- `ghostty_dart`'s archive grows by the module (1.3 MB, about 380 KB compressed). Native apps do not carry it.
- A new pinned libghostty-vt version needs `mise run ffigen` and `mise run ffigen:web`.
- New code in `ghostty_dart` must not import `dart:ffi`, `package:ffi` or `bindings.g.dart` outside `lib/src/ffi/`.
- An app that adopts the xterm adapter on the web needs one line more than on native platforms: `await ensureVtInitialized()` in `main`.
