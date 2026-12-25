# Web backend: facts and measurements (2026-12-24)

Input for ADR 0015. Upstream: libghostty-vt 1.1.0. Toolchain: Flutter 3.50.4, Dart 3.14.4.

## The module
- Upstream signs and publishes `ghostty-vt-1.1.0.wasm` (SIMD) and `ghostty-vt-1.1.0-small.wasm` with the other release files (`SHA256SUMS`, minisign). Both are pinned in `native/upstream.json`.

| | Size | gzip | brotli |
|---|---|---|---|
| `ghostty-vt.wasm` | 1,275,254 | 382,751 | 288,652 |
| `ghostty-vt-small.wasm` | 875,305 | 311,983 | 245,081 |

- No imports. 216 exported functions: the 211 our bindings use, plus five `ghostty_wasm_*` allocation helpers.
- Only `ghostty_cell_get(_multi)`, `ghostty_row_get(_multi)` and `ghostty_kitty_graphics_animation_tick` take a 64-bit integer. Every callback takes 32-bit integers only.
- A struct returned by value becomes an extra first out pointer, and a struct passed by value becomes a pointer.
- `src/terminal/c/abi/wasm32-freestanding.json` in the source tarball describes the layout of all 69 structs and unions.
- `ghostty_build_info`: everything is compiled in except SIMD's native libraries, tmux and Kitty graphics. `src/terminal/build_options.zig` (`kittyGraphics`) turns the last one off on every `freestanding` target, because it needs timestamps.
- It has no random source; the embedder sets `GHOSTTY_SYS_OPT_RANDOM_SECURE`.

## The platform
- [Flutter's WebAssembly page](https://docs.flutter.dev/platform-integration/web/wasm) (updated 2026-12-22): `--wasm` is opt-in and always builds a JavaScript fallback. Chrome and Edge 137+ run the WebAssembly build. Safari 26.2+ and Firefox 147+ run it only with `wasmAllowList`; flutter/flutter #197741 (merged 2026-12-04, not in stable) makes it their default.
- [Per-platform assets](https://docs.flutter.dev/ui/assets/assets-and-images) (`platforms: [web]`) exist since Flutter 3.41.0. A package may declare an asset that lives in another package's `lib/` (`flutter_tools`, `asset.dart`, `_resolvePackageAsset`; checked with a real build).
- Data assets from build hooks are on the master channel only (`flutter_tools`, `features.dart`, `dartDataAssets`).
- Flutter's web engine ignores `TextInput.setCaretRect`; the browser places the IME's candidates at the caret of the hidden field, whose position comes from `setEditableSizeAndTransform` (`text_editing.dart`, `EditableTextGeometry`).
- `ffigen_js` 0.1.3 supports Emscripten modules only and has an unverified uploader. dart2wasm's `wasm:import` pragma is internal to the SDK.
- JavaScript's bitwise operators keep 32 bits. `LogicalKeyboardKey.keyId & planeMask` is therefore always 0 there: before this was fixed, pressing Alt alone sent `ESC Ą` to the program. The browser run of the test suite found it.

## Measurements
`mise run bench:web`, 4 MiB per load, median of the runs. GitHub-hosted runners ([run 51661582965](https://github.com/AlonsoMCarlos/ghostty_dart/actions/runs/51661582965)): Linux for Chrome and Firefox, macOS for Safari. Compare the columns of one browser, not two browsers: the machines differ.

**Parser throughput, MB/s, 64 KiB chunks, compiled with dart2js** (dart2wasm is within noise for libghostty-vt):

| Load | Chrome 159: native | wasm | xterm | Firefox 162: native | wasm | xterm | Safari 27.2: native | wasm | xterm |
|---|---|---|---|---|---|---|---|---|---|
| ascii | 291 | 245 | 10 | 364 | 253 | 11 | 677 | 334 | 17 |
| sgr | 110 | 117 | 18 | 146 | 98 | 16 | 104 | 128 | 25 |
| unicode | 134 | 137 | 22 | 205 | 96 | 19 | 214 | 162 | 21 |
| tui | 197 | 148 | 15 | 249 | 100 | 13 | 223 | 183 | 18 |
| wrapped | 452 | 502 | 18 | 681 | 649 | 15 | 815 | 685 | 19 |

"native" is `ghostty_dart` through FFI on the same machine; "xterm" is `xterm` 4.0.0 in the same browser.

**One full-screen frame without painting** (write, update the render state, read the 200×50 cells), µs:

| | Chrome | Firefox | Safari |
|---|---|---|---|
| libghostty-vt, dart2js | 194 | 267 | 181 |
| `xterm`, dart2js | 960 | 951 | 503 |
| libghostty-vt, dart2wasm, reading through a view | 229 | 1,289 | 1,264 |
| libghostty-vt, dart2wasm, copying each row first | 240 | 507 | 526 |

dart2wasm on Firefox and Safari pays for every access to the module's memory, so the web's `CellList` copies whole rows. It is still the slowest part there; Flutter runs JavaScript on both browsers by default today.

**Start-up:** compiling takes 15–195 ms, instantiating up to 6 ms, the first terminal up to 5 ms. A callback into Dart costs 0.6–3.5 µs. Memory: 576 KiB empty, 1,472 KiB with one terminal.

**Same screen as native.** Every line that both platforms still hold is equal. The number of old scrollback lines kept can differ (Linux: 153 more in `unicode`; macOS: from 112 fewer to 165 more), because the byte limit drops whole pages, whose capacity depends on the platform.
