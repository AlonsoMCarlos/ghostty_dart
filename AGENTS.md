# AGENTS.md

Guide for AI coding agents and human contributors working in this repository. `CLAUDE.md` imports this file.

## What this project is

Dart and Flutter bindings for **[libghostty-vt](https://lib.ghostty.org/vt/)** 1.x, the terminal emulation engine of Ghostty (stable C ABI since 1.0.0, 2026-11-06), on every platform we can support. On top of them, an API-compatible replacement for [`package:xterm`](https://pub.dev/packages/xterm) 4.0.0 that is much faster.

**Goal: publish on pub.dev and become the terminal package the Flutter community reaches for.** Every change is judged by whether it moves a published, high-quality, trustworthy package closer.

## Packages (pub workspace)

```
packages/
  ghostty_dart/           Pure Dart. ffigen bindings + idiomatic API, over dart:ffi (native) or its web stand-in
                        (ADR 0015). hook/build.dart ships the library; lib/assets/ holds the web module.
  ghostty_dart_flutter/   Flutter widget: renderer, keyboard/mouse/IME input, selection, scrolling.
  ghostty_dart_xterm/     API-compatible adapter for package:xterm 4.0.0 on top of the two above.
                        It also has members of xterm2 5.6.0 (ADR 0016). COMPATIBILITY.md and
                        COMPATIBILITY_XTERM2.md are generated; MIGRATING_FROM_XTERM is the guide.
apps/demo/              Flutter app: flutter_pty2 on desktop, a fake shell on the web. The live web demo is
                        https://alonsomcarlos.github.io/ghostty_dart/ (demo-pages.yml, on every push to main that changes it).
benchmarks/             Reproducible benchmarks vs xterm 4.0.0, xterm2, flterm. benchmarks/widget/ is the
                        Flutter frame-time benchmark (integration_test + flutter drive --profile).
native/                 upstream.json (pinned libghostty-vt version + hashes), CI build scripts.
tool/                   Repo scripts: lib.sh (shared bash helpers), check_cooldown, check_translations, check_dco +
                        dco_range, release/ (publish helpers),
                        native/ (binary pipeline), pana/ (pinned pana + dartdoc), test/ (tests of the scripts),
                        xterm_compat/ (generator of both COMPATIBILITY files: xterm 4.0.0 and xterm2 5.6.0 API
                        snapshots, status.json, status-xterm2.json).
docs/                   docs/internal/ = ADRs and research (English only). The user guides are in each package's doc/.
```

Dependency direction is one-way: `ghostty_dart_xterm → ghostty_dart_flutter → ghostty_dart → libghostty-vt`. `ghostty_dart` never imports Flutter.

## Decisions already made (read before proposing alternatives)

ADRs in `docs/internal/adr/`. Research with sources in `docs/internal/research/`.

- **0001** Target libghostty-vt **1.x only**, pinned in `native/upstream.json`. Check `ghostty_version()` at load.
- **0002** Own bindings; three packages as above. Existing bindings (`libghostty`/`flterm`, `ghostty_vte`) are references, not dependencies.
- **0003** Prebuilt binaries from our CI, verified by sha256 pinned in source. Opt-in `user_defines`: `source: prebuilt | system | zig`, `url_pattern`, `path`.
- **0004** `ghostty_dart_xterm` is a thin adapter. We never claim "drop-in" without the compatibility suite proving it.
- **0005** English code and docs; user-facing docs are bilingual en/es.
- **0006** Native lifetime and public API conventions. Details are in `docs/internal/architecture/ghostty_dart-conventions.md`, which **every change to `ghostty_dart` must follow**. It covers the handle base, the finalizer rules, callables, borrowed views and epochs, tolerant enums, the naming rules (§11), and the analyzer audit that keeps `dart:ffi` out of the public API.
- **0007** Package names are `ghostty_dart*`. Every README carries the "unofficial, not affiliated" notice and does not use the Ghostty logo.
- **0008** Prebuilt release pipeline: 12 assets named in `native/prebuilt_assets.json`, stripped and bit-reproducible (non-Apple built twice and compared), SLSA L3 attestations from `native-build.yml`, immutable releases tagged `native-v<version>-r<n>`, hashes pinned into `prebuilt.dart` through a reviewed PR (`native:pin`).
- **0009** The package names are kept without asking the Ghostty maintainers first (supersedes that line of 0007).
- **0010** First release and publishing: 0.1.0 uploaded manually first, own `publish.yml`, release-please with `GITHUB_TOKEN` + dispatch, pana and dartdoc pinned. Amended 2026-11-12: several packages (allow-list `ghostty_dart`, `ghostty_dart_flutter`, `ghostty_dart_xterm` in `tool/release/lib.sh`), the tag `<package>-v<X.Y.Z>` selects the package, release-please waits until every configured package has its first, manual tag.
- **0011** `ghostty_dart_flutter` architecture: pty-agnostic `VtTerminalController` + `VtTerminalView` (`Vt` prefix); one repaint-isolated render box with a cached picture per row (content-keyed, so scrolling reuses pictures), run paragraphs at `col * cellWidth`, cursor overlay; keys through libghostty's encoder, IME through a delta text input client, shortcuts that never take Ctrl+V/Ctrl+A; mouse via `MouseEncoder`/`SelectionGesture`; scrolling owned by libghostty; semantics only while accessibility is on. Goldens Linux only (`golden` tag). Since the 2026-11-12 amendments the view's seams coalesce the view's listeners while output floods it (every visible row new in two frames in a row) and deliver them at the start of a frame a whole number of vsyncs after the last paint (`VtTerminalView.floodPacing`: `smooth` ~60 fps by default, `balanced` ~30 fps; vsyncs from `display.refreshRate`; `efficient` ~20 fps was removed because its gaps were irregular on a real GPU), never with a wall-clock interval; the controller still notifies synchronously. Since the 2026-12-24 amendment keys go as Windows key records while the terminal is in DEC mode 9001 (ConPTY), unless the program uses the Kitty protocol or modifyOtherKeys (`VtTerminalController.win32InputEnabled`, on by default), and Shift no longer bypasses mouse tracking for a program that asked for it (XTSHIFTESCAPE). Since the 2026-12-25 amendments a drag goes on with the ambient `ScrollPhysics` (one screen of rows per fling at most to a program), `onTerminalScroll` sees rows before the scroll router, `onReply` separates the terminal's replies from user input, and a long press shows selection handles inside the view (no `Overlay`). On Android the default field is a visible password (every letter at once), and an email address with Chinese, Japanese or Korean among the device's languages, because keyboards do not compose in the first.
- **0012** Glyph atlas for grid text: `VtTextRendering.atlas` (default) draws grid-safe narrow glyphs from a `drawRawAtlas` atlas (key: code unit, faces, one of 16 luminance buckets; 22 bits, web-safe), one call per row and page, in fixed-size pages flushed once per frame; atlas images count in the view's cache budget (`AtlasLedger`, superseded pages pinned by cached pictures included; page images grow by slot rows) and are released with the other caches. Since the 2026-11-11 amendment pictures, atlas images and paragraphs share one pool (`VtTerminalView.cacheBudget`, 16 MiB by default; paragraphs ≤ ¼), and atlas-row pictures are counted by their display list. Wide characters, clusters, emoji and glyphs whose advance is not one cell stay paragraphs; since the 2026-11-12 amendment narrow box drawing and block elements (U+2500–259F) are atlas sprites, rasterised stretched and clipped to the cell. `VtTextRendering.paragraphs` is the opt-out and the differential reference. Since the 2026-12-25 amendment `VtTerminalView.zoom` rasterises the atlas for the scale an ancestor shows the view at (set by the app when the gesture ends).
- **0013** `ghostty_dart_xterm` design: `Terminal` owns a `VtTerminalController` and `TerminalView` builds a `VtTerminalView` (composition, internal seam); xterm's pure Dart parts (value types, `TerminalKey`, keytab, handlers, themes) are ported with `LICENSE.xterm`; the view encodes keys natively unless a custom `inputHandler` is set; xterm's shortcuts (Ctrl+V/Ctrl+A) are the adapter's default; `EscapeHandler` methods are emulated with sequences at ground state; `Buffer` views are lazy, with `clear`/`setCursor` via sequences; additive `dispose()`, `writeBytes`, `onOutputBytes`; `zmodem.dart` planned, debugger 🚫.
- **0014** Kitty graphics images in `ghostty_dart_flutter`: the render box draws `RenderState.imagePlacements()` (re-read when `imagePlacementsGeneration` changes) by layer then z, `belowBackground`/`belowText` under the row pictures and `aboveText` over them, before the cursor; one `ui.Image` per image generation, outside `cacheBudget`, bounded by `VtTerminalController(imageStorageLimit:)` (library default 10 MB per screen, 0 disables); the controller ticks animations with one timer; `decodeVtPng` is a fail-closed pure Dart PNG decoder that apps install explicitly with `setVtPngDecoder(decodeVtPng)` (process-wide hook).

- **0015** Web backend: the idiomatic layer is written once against `lib/src/ffi/{ffi,bindings}.dart`, which conditional exports resolve to `dart:ffi` + ffigen or to `lib/src/ffi/web/` (a small `dart:ffi` over the module's linear memory, bindings generated by `tool/web_bindings.dart` from ffigen's, upstream's wasm32 ABI JSON and the module). Upstream's signed SIMD module ships in `packages/ghostty_dart/lib/assets/ghostty-vt.wasm`; `ghostty_dart_flutter` declares it as a web-only asset. Loading is explicit (`loadVtLibrary`, `ensureVtInitialized`). dart2js and dart2wasm both. No Kitty graphics on the web (upstream).
- **0016** `ghostty_dart_xterm` also offers xterm2 5.6.0's API, as additions with that package's names: where the two differ, xterm 4.0.0 wins (⚠️ row), abstract members are never added to types apps implement (`TerminalState`), and xterm2's emulator internals stay 🚫. Evidence in the generated `COMPATIBILITY_XTERM2.md`. An asynchronous `onClipboardQuery` drops the engine's empty OSC 52 answer and sends its own; `isPasteSafe` is xterm2's stricter rule; `onCopy`/`onPaste` override the widget's actions (an ancestor `Actions` wins); `scrollController` drives a `ScrollPosition` of our own `ScrollContext`, not a `Scrollable`.

If a change contradicts an ADR, write a new ADR that supersedes it. Do not silently diverge.

## Toolchain: mise is the standard

- **[mise](https://mise.jdx.dev) manages every tool.** `mise install` at the repo root installs the exact versions in `mise.toml`: Flutter 3.50.4 (which bundles Dart 3.14.4; an SDK hotfix the maintainer had adopted on 2026-12-23, before its 3-day cooldown; that exception covers the Flutter SDK only, never pub packages), Zig 0.17.1, minisign, jq, plus arbitre and shellcheck (`lint:ci`).
  - Checksums are recorded in `mise.lock`. Commit both files.
  - `minimum_release_age = "3d"` enforces the cooldown for tools.
  - Never install project tools globally or via ad-hoc downloads. Add them to `mise.toml`.
  - System packages mise cannot provide: `libclang-dev` (ffigen only, from the distro), a C compiler for the demo's pty package (`flutter_pty2` compiles its C in a build hook, already during `demo:test`: `clang` on PATH on Linux, as native_toolchain_c has no gcc fallback; Xcode on macOS; MSVC on Windows), `webp` (pana's screenshot check), the Linux desktop toolchain (`clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev`, for the demo and the widget benchmark; on Debian 13 the default `g++` 14 already brings `libstdc++-14-dev`, which is enough there, see CI below), plus the Android SDK and Xcode for mobile app builds. Release builds pin the NDK sysroot (`tool/native/fetch_ndk.sh`) and the Xcode version (`native/toolchain.json`).
- Dart SDK constraint `^3.11.0`. `package:test` and workspace globs need 3.11.
- CI runs on the minimum and on the mise-pinned stable.
- Pub workspaces: the root `pubspec.yaml` has `publish_to: none` and `workspace:`; members have `resolution: workspace`. No melos unless a real need appears.
- Native: libghostty-vt 1.1.0, pinned in `native/upstream.json`, with Zig 0.17.x. The prebuilt binaries the build hook downloads (`prebuilt.dart`) are release `native-v1.1.0-r1` (ADR 0008).
  - `tool/native/build.sh` builds offline, using upstream's deps tarball via `--system`, a fresh Zig cache, and `unshare -rn` where available.
  - `tool/native/fetch_upstream.sh` verifies the minisign signature *and* the pinned sha256.
  - `tool/native/build_host.sh` builds for the host (`x86_64-linux-gnu`, `aarch64-macos`, `x86_64-windows-gnu`: upstream's tier-1 Windows ABI) and stages the library under its bundled name, plus the headers, in `.native-cache/host/`.
  - `tool/native/release_asset.sh <asset>` builds one prebuilt release asset from `native/prebuilt_assets.json` (ADR 0008: `-Dstrip=true`, fresh caches, sources re-verified and extracted fresh every time) into `.native-cache/release/`.
  - `tool/native/check_binary.dart` checks each asset's format, architecture, exports (against the headers), dependencies and platform floors with its own bounded ELF/PE/Mach-O reader. `tool/native/pin_prebuilt.dart` pins a release into `prebuilt.dart` after verifying its attestations. Both are tested by `test:tool`.
  - The scripts are bash and run on Linux, macOS (bash 3.2, `shasum`) and Windows (Git Bash). Shared helpers live in `tool/native/lib.sh`. Do not use GNU-only tools (`sha256sum`, `find -printf`, `mapfile`) outside Linux-only paths.
- Bindings: ffigen 23 (Dart API config in `packages/ghostty_dart/tool/ffigen.dart`, `@Native`).
  - The generated `lib/src/ffi/bindings.g.dart` and `lib/src/ffi/web/bindings.g.dart` are committed and never edited by hand. A new pinned libghostty-vt needs both `ffigen` and `ffigen:web`.
- Local development: the root `pubspec.yaml` sets `hooks: user_defines: ghostty_dart: source: path` with `path: .native-cache/host/`. A directory `path` makes the hook pick the target OS's bundled library name inside it, so the same pubspec works on every host.
- CI: `.github/workflows/ci.yml` runs `deps`, `native:host`, `native:check --host` and `check` on ubuntu-latest, macos-latest (arm64) and windows-latest. On ubuntu the `check` job also installs the GTK desktop toolchain with apt (from the runner image's Ubuntu archive) and runs `demo:build-linux`. It installs `libstdc++-12-dev` because Flutter's Linux setup page lists exactly that package (checked 2026-11-10); clang uses the C++ headers of the newest GCC installation it finds, so on Debian 13 (GCC 14 default) `libstdc++-14-dev` is the one that matters and is already installed with `g++`. The two `apt-get` steps (this one and `webp` in the `pana` job) and the step that opens `/dev/kvm` in the `android` job are the one exception to "every workflow step has a mise task": they change the system with `sudo`, which mise does not manage and which must not run unattended on a developer machine (sudo asks for a password on purpose). A Linux `web` job runs `test:web` in the runner image's Chrome and `demo:build-web`. A Linux `android` job runs `test:android` on the runner image's Android SDK, and an `ios` job runs `test:ios` on macos-latest; both keep their logs and a screenshot after each test when one fails. A Linux `pana` job runs `deps`, `pana` and `publish:dry-run` for the three published packages (`ghostty_dart`, `ghostty_dart_flutter`, `ghostty_dart_xterm`). The frame benchmark (`bench:widget`, and `bench:phone` on a real phone), the firehose and attribution benchmarks (`bench:firehose`, `bench:attribution`) and the device pixel check (`test:grid-pixels`) are **not** in CI: shared runners have no GPU, so their numbers would be noise; run them on a real machine and record the environment. `bench-widget.yml` runs both once on a GitHub macOS runner (manual dispatch, or a PR that changes that file); its virtualised GPU makes the numbers indicative only. `dco.yml` checks every PR commit's `Signed-off-by` (`tool/check_dco.sh`).
- Package releases (ADR 0010): the released packages are the allow-list in `tool/release/lib.sh` (`ghostty_dart`, `ghostty_dart_flutter`, `ghostty_dart_xterm`), which `test:release` keeps equal to the components of `release-please-config.json`, its manifest and `publish.yml`'s tag triggers. `release-please.yml` (manifest mode, `GITHUB_TOKEN`, one release PR per package) runs only once every listed package has a `<package>-v<X.Y.Z>` tag (`release:ready`), and, because its tags do not trigger workflows, dispatches `ci.yml` and `dco.yml` on each release PR and `publish.yml` on each new tag. `publish.yml` takes the package from the tag, validates the tag against that package's pubspec and CHANGELOG, builds `<package>-<version>.tar.gz` offline (`--to-archive`, with the pinned plain Dart SDK even for the Flutter package), and uploads exactly that archive via OIDC from the protected `pub.dev` environment. Steps of `release-please.yml` and `dco.yml` that install no tools call their scripts directly; each script still has a mirror mise task for local use.
- Native releases: `.github/workflows/native-release.yml` (tag `native-v<version>-r<n>`, manual dry run, or any PR touching the native pipeline) calls the reusable `native-build.yml` (read-only build jobs, no caches, a/b reproducibility check, format checks, attestation job), smoke-tests on six real runners, and publishes only after approval in the `native-release` environment. PRs never attest or publish. A `secrets` job runs gitleaks (pinned release binary, sha256 verified) over the full history and the working tree.

## Commands

**`mise run <task>` is the interface.** CI and humans run the same tasks. `mise tasks` lists them.

```sh
mise install            # tools
mise run deps           # flutter pub get --enforce-lockfile
mise run native:host    # libghostty-vt for this machine -> .native-cache/host/ (needed by test)
mise run native:require-host  # fails fast with that fix when .native-cache/host/ is empty; every task that runs the build hook depends on it
mise run native:build   # libghostty-vt for any zig target (default x86_64-linux-gnu)
mise run ffigen         # regenerate bindings
mise run ffigen:web     # update the web module in ghostty_dart and regenerate its bindings (after ffigen)
mise run format
mise run analyze        # format check + dart analyze --fatal-infos
mise run test           # runs inside packages/ghostty_dart, so the build hook runs
mise run test:flutter   # flutter test in packages/ghostty_dart_flutter (spike tag excluded)
mise run test:xterm     # flutter test in packages/ghostty_dart_xterm (own tests, ported xterm tests, migration examples)
mise run test:web       # the three packages' suites in headless Chrome (CHROME_EXECUTABLE), ghostty_dart's with dart2js and dart2wasm
mise run compat         # regenerate packages/ghostty_dart_xterm/COMPATIBILITY.md and COMPATIBILITY_XTERM2.md (snapshots + adapter API + tool/xterm_compat/status*.json)
mise run compat:check   # fail if either is stale or a status file names nothing / is stale (part of check)
mise run compat:snapshot  # re-take the API of xterm 4.0.0 and xterm2 5.6.0 from the locked copies (fail-closed: lock sha256 + lib/ tree hash); review the JSON diff
mise run test:spike     # letterSpacing/metrics spikes on host fonts (manual, not in CI)
mise run test:goldens:update  # regenerate the widget goldens + both doc/screenshot.png (widget, adapter; Linux; review the diff)
mise run deps:no-flutter  # resolve without the Flutter members, exactly as locked (arm64 smoke runners)
mise run cooldown       # no locked dependency younger than 3 days
mise run check          # everything CI runs (analyze, test, test:flutter, test:xterm, demo:test, bench:widget:test, test:tool, test:release, compat:check, cooldown, docs:excerpts, docs:translations, lint:ci)
mise run pana [pkg...]  # pub.dev score of each publish archive (default: ghostty_dart, ghostty_dart_flutter, ghostty_dart_xterm), pinned pana + dartdoc; must be 160/160 (network)
mise run publish:dry-run  # validate the three publish archives (run on committed changes)
mise run docs:excerpts [--fix]  # the code of the guides equals the examples it comes from (part of check); --fix rewrites it
mise run docs:translations  # Spanish translations in sync with their English source
mise run lint:ci        # arbitre + shellcheck
mise run test:tool      # tests of the release tools, repo hygiene (nothing ignored, secret or >1 MiB is tracked) and licence notices
mise run native:release-asset <asset>  # one ADR 0008 asset -> .native-cache/release/
mise run native:check <asset> [file]   # verify a release asset
mise run native:ndk     # pinned Android NDK sysroot (Linux only)
mise run native:pin <tag>              # pin a published release into prebuilt.dart (verifies attestations)
mise run bench:parser   # parser throughput vs xterm 4.0.0 / xterm2_core (benchmarks/README.md)
mise run bench:web [--browser=chrome|firefox|safari] [--browser-path=p] [--tasks=list] [--workloads=list] [--compilers=js,wasm] [--runs=n] [--out=f.json]  # the wasm module in a real browser vs xterm/xterm2_core and native FFI
mise run bench:widget [device] [--frames=n] [--passes=n] [--font-size=px] [--renderer=impeller|skia] [--max-foreign-cpu=cores]  # frame times vs xterm/xterm2; needs a display; --max-foreign-cpu (Linux) repeats the runs that other processes disturb
mise run bench:widget:test  # the frame benchmark harness, headless
mise run bench:phone [--passes=n] [--updates=n]  # the same streams on an arm64 Android phone over adb (ANDROID_HOME, a JDK), against xterm/xterm2: 50x40, and 200x60 zoomed to fit; ANDROID_SERIAL picks the phone
mise run bench:firehose [--mb=n] [--rate=kBps] [--runs=n] [--configs=list] [--pacing=list]  # CPU per MB and frame cadence of tree-like output fed like a pty: no view, blank frames, the view, per VtFloodPacing (profile build, Linux, needs a display)
mise run bench:attribution [--mb=n] [--rate=kBps] [--runs=n] [--layers=list] [--pacing=list] [--variants=list] [--pty=upstream|fork|both] [--fork-ref=<40-hex sha>]  # CPU per MB of a tree-like flood through a real pty child, layer by layer (pty, parser, blank frame, view) and per thread, per renderer/scale/window variant; `fork` measures the maintainer's flutter_pty2 fork at `--fork-ref` (a full commit sha) through a temporary, never committed pubspec_overrides.yaml (profile build, Linux, needs a display)
mise run bench:attribution:profile [--layer=l] [--pacing=p] [--variant=spec] [--perf]  # Dart CPU profile of one layer mid-flood (VM service), optionally perf of the main thread
mise run test:android [36|24]...  # touch, soft keyboard and rotation on Google's emulator, pinned by hash (API 36 with 16 KB pages, API 24), in an app with the published library; Linux with /dev/kvm, ANDROID_HOME, a JDK
mise run test:ios      # the same on the iOS simulator, through XCUITest, on a simulator it creates and deletes; macOS with Xcode
mise run test:grid-pixels [device] [--renderer=impeller|skia]  # glyphs on the device-pixel grid on the real renderer; needs a display (xvfb-run on headless Linux)
mise run demo:test      # demo app tests (fake shell, wiring; fakes instead of a pty, except conpty_test.dart: real key events through ConPTY, on Windows only)
mise run demo:integration [device]  # real shell in a real pty (flutter_pty2), needs a display (xvfb-run on headless Linux)
mise run demo:run [device] [--fake]  # run the demo (default linux; --fake: the web's fake shell)
mise run demo:build-linux   # needs clang, cmake, ninja-build, pkg-config, libgtk-3-dev, libstdc++-12-dev (or 14 on Debian 13)
mise run demo:build-web [--base-href=/path/]  # the web demo, JavaScript and WebAssembly, in apps/demo/build/web
```

When you add a workflow step, add a mise task for it (exception: the steps that change the system with `sudo`, see CI above). A task listed here must work.

Five members need the Flutter SDK: `packages/ghostty_dart_flutter`, `packages/ghostty_dart_xterm`, `apps/demo`, `benchmarks/widget`, and `benchmarks/` (it depends on `xterm` 4.0.0, whose pubspec requires Flutter). Resolving the workspace therefore needs Flutter's Dart (the one mise installs); `mise run deps:no-flutter` drops those five members where only plain Dart exists. Use `mise run deps` (`flutter pub get`): plain `dart pub get` only finds the Flutter SDK when `FLUTTER_ROOT` is set, which is not guaranteed (it fails on the Linux CI runner).

## Code rules

### General
- Everything in English: identifiers, comments, dartdoc, commit messages.
- Lints: `package:lints/recommended.yaml`, plus `strict-casts`, `strict-inference` and `strict-raw-types`. `public_member_api_docs` is on in every published package. A published package carries a self-contained `analysis_options.yaml` (it ships in the archive) that mirrors the root rules; `tool/test/analysis_options_test.dart` keeps them in sync.
- Formatting: `dart format` with the default tall style. Zero analyzer infos.
- Document every public member. Target ≥80% dartdoc coverage (pana requires 20%). Each doc says *what* and *why*, gives one example for main entry points, and documents ownership and lifetime for handles.
- Comments explain non-obvious *why*. No commented-out code and no TODOs without an issue link.

### `ghostty_dart` (bindings)
- **Target:** native platforms and the web, from one idiomatic layer (ADR 0015). Outside `lib/src/ffi/`, import `../ffi/ffi.dart` and `../ffi/bindings.dart`, never `dart:ffi`, `package:ffi` or `bindings.g.dart`. Integers above 2^53 and bitwise operators above 32 bits are wrong in JavaScript.
- Never use `dart:html`. Claiming web without being Wasm-ready costs pana platform points (see sqlite3 at 150/160).
- The same test suite passes on the VM and in Chrome (`test:web`). Every test file awaits `loadForTest()` first.
- Ownership mirrors the C API:
  - Every `_new` has a matching `_free`. Wrappers implement `Finalizable`, attach a `NativeFinalizer`, and have an idempotent `dispose()` that detaches it.
  - On web, use `Finalizer` plus `dispose()`.
- Borrowed handles (render-state rows and cells, grid refs) are valid only until the next mutating call. Never let them escape an iteration scope.
- Callbacks use `NativeCallable.isolateLocal`. They fire synchronously inside `vt_write`. Close them in `dispose()`.
- `isLeaf: true` only for calls that can never call back into Dart.
- Hot paths:
  - Bulk byte input via `Uint8List`, with no `String` round-trip.
  - Read cells in batches; never make one FFI call per cell per frame from Dart if a batched read exists.
  - Use zero-copy views (`asTypedList`, `.address`). On wasm, rebuild the `memory.buffer` view whenever memory grows.
- Map C results to Dart exceptions in one place. `GHOSTTY_UNSUPPORTED` becomes `UnsupportedError`.

### `ghostty_dart_flutter` (widget)
- Repaint only dirty rows, using the render state's `next_dirty`.
- Draw grid text from the glyph atlas (ADR 0012): one `drawRawAtlas` per row and atlas page, inside the row's cached picture; never one call per frame or per cell. The paragraph path (one paragraph per row of style runs; per run, then per cell, when it does not measure the grid) stays as `VtTextRendering.paragraphs`, as the fallback for glyphs the atlas cannot hold, and as the reference in tests. Cache row pictures by content, within a byte budget that also counts atlas images.
- Must work on Skia and Impeller, and on the web renderers (CanvasKit, skwasm).
- Input:
  - Keys are encoded by libghostty's key encoder, including the Kitty protocol.
  - The widget must not steal shell shortcuts by default. Ctrl+V and Ctrl+A go to the shell.
  - IME and mobile soft keyboards are first-class, with tests.

### `ghostty_dart_xterm` (compat adapter)
- Mirror the public API of `xterm` 4.0.0 exactly: names, parameters, defaults and callback signatures. When in doubt, read xterm.dart's source (MIT) and match it.
- `COMPATIBILITY.md` is generated by `tool/xterm_compat` (`mise run compat`) from a committed analyzer snapshot of xterm 4.0.0 (`tool/xterm_compat/xterm-4.0.0.api.json`) and the hand-kept `tool/xterm_compat/status.json` (`differs|missing|wont` + reason). Every member is ✅ same, ⚠️ differs, ❌ missing (planned) or 🚫 won't support (with the reason). Signature differences show as ⚠️ automatically, a member with no entry is ❌ planned, and overrides of Flutter/SDK members are never "additions". Any change to the adapter's public API needs `mise run compat`; `compat:check` (in `check`) fails on a stale file. The snapshot is taken only from the locked xterm 4.0.0 (lock sha256 and a hash of its `lib/` tree, fail-closed). `COMPATIBILITY_XTERM2.md` is the same for xterm2 5.6.0 (with xterm2_core 1.1.0, whose API it re-exports) and `status-xterm2.json`, which inherits `status.json` and holds only what differs from it; its `groups` give one entry to many keys.
- Port xterm.dart's tests into `packages/ghostty_dart_xterm/test/compat/`. A failing compat test is a bug, not a flaky test. A documented divergence is skipped with `skip: "differs from xterm: <reason>, see COMPATIBILITY.md"`, never by weakening an assertion.
- `test/migration/` keeps xterm 4.0.0's own examples (flutter_pty, dartssh2) compiling and running with only the import changed, against fakes with the same API. The package `example/` is xterm's mock example, ported.
- `MIGRATING_FROM_XTERM.md` (en + es) explains the differences for humans; keep it in step with `status.json`.
- Additions beyond xterm are additive only (e.g. `writeBytes`). They must never change the behaviour of an existing xterm member.

## Testing

- Every behaviour change ships with tests, on both backends where they apply.
- Golden tests run on Linux CI only, with a bundled monospace font. In `ghostty_dart_flutter` and `ghostty_dart_xterm` (its pub.dev screenshot) they carry the `golden` tag, which `dart_test.yaml` skips off Linux; regenerate them with `mise run test:goldens:update`.
- Use VT conformance fixtures (vttest-style byte streams) for the adapter.
- Use property tests with random byte streams. Fuzzing belongs upstream in C.
- Benchmarks use `benchmark_harness`, with `--flavor aot` and `wasm`. A PR claiming a perf win includes before/after numbers.

## Supply chain: non-negotiable

This machine had a real compromise via build-time code (2026-08-20). Our build hook runs on users' machines, so it is held to the same standard.

- The hook only downloads the pinned artefact for the target, verifies its sha256 against the value in source, and **fails closed**. It never runs downloaded code at build time and never resolves anything unpinned.
- Licence notices travel with the code. `packages/ghostty_dart/NOTICES` holds the licence of every project compiled into the prebuilt libghostty-vt binaries (upstream's `deps/libghostty-vt-third-party.json`, `"use": "linked"`, plus the Zig runtime and the mingw-w64 / bionic start-up code of the Windows and Android binaries); `packages/ghostty_dart_xterm/NOTICES` holds xterm.dart's. Flutter reads a package's `NOTICES` instead of its `LICENSE` (flutter_tools `LicenseCollector`), so each `NOTICES` repeats the package's own `LICENSE`, which stays plain MIT for pana. `tool/test/notices_test.dart` (`test:tool`) fails if a notice goes missing. Update `NOTICES` whenever the pinned libghostty-vt, Zig or NDK changes.
- Never commit `pubspec_overrides.yaml`, secrets, signing material or build output. `.gitignore` blocks them and `tool/test/repo_hygiene_test.dart` (`test:tool`) fails if one is tracked anyway. Published packages carry a `.pubignore` that keeps test-only assets out of the archive.
- Every `pubspec.lock` is committed: the workspace's and `tool/pana/`'s.
- Never run `dart pub upgrade` blindly. Review every lockfile diff.
- Do not adopt any dependency version published less than 3 days ago (cooldown).
  - `mise run cooldown` checks every committed lockfile, and fails closed if it parses no or too few entries.
  - Hold back a too-new transitive version with a root `dependency_overrides` entry, with a dated comment. Remove it once the version has aged.
  - Prefer fixing an SDK pin conflict without an override. Flutter's `flutter_test` pins exact versions (Flutter 3.50.4: `test_api 0.7.14`), and every workspace member resolves together, so `ghostty_dart`'s dev dependencies stay on `test ^1.32.0` and `analyzer ^14.7.0` (`test` 1.33 and later need a newer `test_api`). Raise them together with the pinned Flutter.
- Flutter 3.50 deprecates `package:flutter/material.dart` and `cupertino.dart`: apps, benchmarks, examples and tests import `package:material_ui` / `package:cupertino_ui` (flutter.dev) instead, as dependencies of the apps and dev dependencies of the published packages. The published packages' `lib/` imports neither.
- Prefer zero dependencies in `ghostty_dart`. Every new dependency needs a justification in the PR.
- The root pubspec declares `analyzer` and `crypto` as dev dependencies for `tool/xterm_compat` (both already locked through `ghostty_dart`). The xterm snapshot is pinned to the locked xterm 4.0.0 archive sha256 and its `lib/` tree hash (`tool/xterm_compat/src/pin.dart`); `compat:snapshot` refuses anything else.
- Before using a library's API, read its source in `~/.pub-cache`. Do not create throwaway projects that compile unpinned code.
- Pin GitHub Actions by commit SHA.
- Native binaries are built only in CI, with provenance attestations (ADR 0008, `native-release.yml`). Non-Apple assets are built twice and must be bit-identical.

## Docs and language

- User-facing docs are bilingual. `X.md` is in English and is the source of truth; `X.es.md` sits next to it.
- The English file carries `**English** | [Español](X.es.md)` near the top (after the title and badges; within its first 20 lines). The Spanish file starts with `<!-- source: X.md@<blob sha> -->` on line 1 and the reverse switcher on line 2. Use absolute GitHub URLs in files rendered on pub.dev.
- The sha is the **blob** sha of the English text the translation matches (`git hash-object X.md`), which survives squash and rebase merges. `mise run docs:translations` (part of `check`) warns when a translation is stale and fails when a header is missing or malformed. Update both files in the same PR.
- Bilingual files:
  - every package `README`;
  - `CONTRIBUTING`;
  - `CODE_OF_CONDUCT` (official Contributor Covenant 3.0 translation);
  - `SECURITY`;
  - `MIGRATING_FROM_XTERM`.
- English only: CHANGELOG, ADRs, `docs/internal/`, dartdoc and the guides in `doc/`, which are part of it.
- Guides follow what the Flutter team does in go_router: one Markdown file per topic in the package's `doc/`, listed in `dartdoc_options.yaml` and shown by dartdoc because the classes it is about carry `{@category <id>}`. A new option or behaviour of the public API goes into its guide in the same PR.
  - Every Dart block of a guide is an excerpt of a real file (`<?code-excerpt "path (region)"?>`, the syntax of flutter/packages), so it is analysed. The files are in `example/guides/` (`example/lib/guides/` in Flutter packages), and `test/example/guides_test.dart` runs them. `docs:excerpts` fails on a block that is not an excerpt or is out of date.
  - The guides explain tasks; the API reference explains members. Do not repeat one in the other.
- Doc comments follow Effective Dart: a summary of one sentence in its own paragraph, booleans start with "Whether".
- Spanish must be correct: full accents and punctuation (¿ ¡), neutral and technical. Keep code identifiers in English.
- README order (banner, demo and "migrating from xterm" apply to the widget and adapter packages only):
  1. banner;
  2. badges;
  3. language switcher;
  4. demo GIF and live-demo link;
  5. three value bullets;
  6. platform table;
  7. minimal quick start (install + one short example);
  8. migrating from xterm;
  9. benchmarks;
  10. honest comparison;
  11. supply chain;
  12. docs link.
- Images use absolute URLs so they render on pub.dev.
- Tone: factual and respectful toward xterm.dart, flterm and other projects. No unverified performance claims; every number links to a reproducible benchmark.

## Publishing and releases

- pana target: **160/160 for every package**. `mise run pana` scores each package's extracted publish archive with pana and dartdoc pinned in `tool/pana/` (`--dartdoc-command`, never an unpinned global dartdoc), with `--exit-code-threshold 0`. A package with pubspec `screenshots` also needs libwebp's tools (`webp` from the distro or Homebrew; pana converts the images with them), which the CI pana job installs with apt.
- pubspec:
  - `description` of 60–180 ASCII characters;
  - `repository` pointing at the package subdirectory;
  - `issue_tracker`;
  - up to 5 `topics`;
  - `screenshots` for the widget packages;
  - `funding`, once the project has a funding URL (none yet).
- Conventional Commits with DCO sign-off (`git commit -s`), checked on every PR by `tool/check_dco.sh`. release-please in manifest mode cuts the releases. `docs:` and `chore:` commits open no release PR: to release a package for its docs alone (a corrected README on pub.dev), add the footer `Release-As: <X.Y.Z>` to a commit that touches only that package. A README does not name its own package's version, which would be stale in the next release.
- Tags are `<package>-v<version>`. Publishing uses our own `.github/workflows/publish.yml` (validate, offline `--to-archive`, OIDC upload with the pinned, sha256-verified Dart; no setup-dart) behind the protected `pub.dev` environment. The first version of each package is uploaded manually (`dart pub publish`, or `flutter pub publish` for a Flutter package; `docs/internal/release-checklist.md`). A package joins the release allow-list (config, manifest, tag triggers) in the PR that prepares that first publish; the `pub.dev` environment's tag policy, the tag ruleset and pub.dev's automated publishing are extended by hand around it.
- release-please uses `GITHUB_TOKEN` and dispatches CI and `publish.yml` explicitly. No GitHub App, no secrets (ADR 0010).
- Semver: start at `0.1.0`; while in `0.x`, a minor bump means breaking. Check breaking changes with `dart_apitool diff`.
- The CHANGELOG entry must match the pubspec version.
- Package skills: each published package ships `skills/<pkg>-<topic>/SKILL.md`. For example, `ghostty_dart_xterm-migrate-from-xterm` and `ghostty_dart-usage`.

## Working style for agents

- Verify against real documentation or source (with date) before deciding. Do not rely on memory for API details of Dart, Flutter or libghostty-vt.
- The C headers at the pinned tag are the source of truth for the native API.
- Make technical decisions yourself, record the reason (ADR, or a PR description for small ones) and report briefly. Ask the maintainer only about product direction.
- Do not commit or push unless asked. Never publish to pub.dev without explicit approval: a published version is permanent.
- Keep this file current. When a decision, command or layout changes, update `AGENTS.md` in the same change.
