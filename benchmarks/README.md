# Parser throughput benchmark

How fast can each Dart terminal engine consume program output? This benchmark
feeds the same deterministic VT byte streams to three engines and measures
input throughput, memory growth, and whether they end up with the same screen.

| Engine | Package | Input |
|---|---|---|
| `ghostty_dart` | this workspace (`packages/ghostty_dart`), libghostty-vt 1.1.0 via FFI | `Uint8List` (pty bytes) |
| `xterm` | [`xterm`](https://pub.dev/packages/xterm) 4.0.0, `package:xterm/core.dart` | `String` |
| `xterm2_core` | [`xterm2_core`](https://pub.dev/packages/xterm2_core) 1.1.0, the pure-Dart core of [`xterm2`](https://pub.dev/packages/xterm2) 5.6.0 | `String` |

`xterm2` 5.6.0 re-exports its terminal from `xterm2_core` 1.1.0
(`export 'package:xterm2_core/xterm2_core.dart'` in `lib/core.dart`), so
benchmarking `xterm2_core` measures exactly the parser and buffer that `xterm2`
ships, without Flutter. `package:xterm/core.dart` imports only `dart:` libraries,
so all three engines run on the plain Dart VM.

## Run it

From the repository root, after `mise install`, `dart pub get` and
`mise run native:build` (or any build that fills `.native-cache/out`):

```sh
mise run bench:parser                        # JIT + AOT, 16 MiB per workload, ~10 min
mise run bench:parser -- --runtime=aot --size=4 --runs=3   # quicker
```

Options, all `--key=value`:

| Option | Default | Meaning |
|---|---|---|
| `--runtime` | `jit,aot` | `jit` = `dart run`; `aot` = `dart build cli` executable |
| `--size` | `16` | MiB generated per workload |
| `--runs` / `--warmup` | `5` / `1` | measured / discarded runs per cell; the median is reported |
| `--chunks` | `4096,65536` | bytes per `write` call |
| `--workloads` | all | `ascii,sgr,unicode,tui,wrapped` |
| `--engines` | all | `ghostty_dart,xterm,xterm2_core` |
| `--memory` | `true` | also run the RSS measurement |
| `--out` | – | also write the Markdown report to a file |

The report goes to stdout (progress to stderr). The process exits with code 1
if the engines disagree on the screen of a required workload (`ascii`, `sgr`).

## Methodology

- **Same terminal for everyone:** 200 × 50 cells, 10,000 lines of scrollback.
  For `ghostty_dart` that means `scrollbackMaxLines = 10000` and
  `scrollbackMaxBytes = null` (its default is a ~400 KB byte limit, which would
  keep far less history). `xterm`/`xterm2_core` get `maxLines: 10050`, because
  their `maxLines` includes the visible rows. Reflow stays at each engine's
  default.
- **Workloads** (`lib/src/workloads.dart`), generated from `Random(42)` so
  every engine and run sees identical bytes:
  1. `ascii`: plain words in lines shorter than 120 columns, CRLF endings.
  2. `sgr`: `ls --color`-style names, each with an SGR sequence: 16-colour,
     bold directory, 256-colour, truecolor, mixed attributes + backgrounds.
  3. `unicode`: CJK ideographs, Hiragana, emoji, skin-tone modifiers, ZWJ
     sequences, flags, precomposed and combining accents, mixed with ASCII.
  4. `tui`: htop/vim-like full-screen redraws in the alternate screen: CUP,
     coloured meters, a scroll region scrolled with LF and `SD`, EL, ICH/DCH,
     IL/DL, ECH, DECSC/DECRC and a status line.
  5. `wrapped`: `cat` of long lines (500–5,000 columns) that soft-wrap.
- **Chunks:** the stream is cut into fixed 4 KiB and 64 KiB pieces, ignoring
  UTF-8 and escape-sequence boundaries, like real pty reads.
- **Feeds:** `ghostty_dart` takes the bytes directly (`bytes`). The xterm
  engines take decoded text, so they are measured twice:
  - `decode`: a chunked `Utf8Decoder(allowMalformed: true)` runs inside the
    timed loop, which is what an app using `flutter_pty` or `dartssh2` with
    `utf8.decoder` pays end to end;
  - `text`: strings decoded before timing, i.e. the parser alone.
  The "vs fastest other" column compares end-to-end numbers (`bytes` against
  the faster `decode`).
- **Timing:** each run constructs a fresh engine (not timed), feeds the whole
  workload, and stops the clock. One warm-up run, then the median of five.
  MB/s is 10^6 bytes of pty input per second.
- **Isolation:** every engine × workload runs in its own process, for both
  JIT and AOT, so one engine's JIT profile, heap growth or native allocations
  never affect another.
- **Memory:** a separate fresh process per engine × workload records
  `ProcessInfo.currentRss` after generating the input and creating the engine
  type once (so code and the native library are already loaded), feeds the
  workload once in 64 KiB chunks (xterm engines with decoding), and records RSS
  again; the peak is sampled after every chunk. RSS is the fair metric because
  libghostty-vt's memory is native and invisible to Dart heap tools.
- **Correctness:** after the last run of every chunk size and feed, the
  visible screen is extracted with the same normalisation for every engine
  (empty cell = space, wide-character spacer skipped, trailing blanks trimmed,
  plus ` ⟦n⟧` = columns occupied so a different cell layout cannot hide behind
  equal text). Screens are compared across engines, and within an engine
  across chunk sizes and feeds ("chunking").

## Results

Measured on 2026-12-24 with the harness's defaults (16 MiB per workload,
1 warm-up + 5 runs, JIT and AOT). In short: end to end, `ghostty_dart`
consumed pty output **5.2–13.5× faster** than the faster of the two xterm
engines in every workload, and grew RSS by 0.5–18.3 MiB where they grew
by 1.5–91.7 MiB. The xterm engines spend little on UTF-8 decoding
(`decode` vs `text` is within ~20%): their cost is in the parser and buffer.

The run of 2026-11-09 (libghostty-vt 1.0.0, xterm2_core 1.0.0, Dart 3.13.7)
gave 3.3–7.6×. The xterm engines measure about the same now; `ghostty_dart`
gained most in `ascii` and `wrapped` (AOT, 64 KiB: 99.5 → 276.4 and
318.5 → 726.8 MB/s), see "The scrollback setting" under Caveats.

**How this run was kept fair.** The VM is shared, and two full runs were
discarded: other processes used up to three cores during them, and in the
first one every engine had cells up to about 30% slower than on a quiet
machine. So each runtime × workload pair (all three engines) was run on its
own, with `--runtime` and `--workloads`, and kept only if every other process
together used less than 0.3 cores on average while it ran; otherwise it was
repeated. The limit was fixed before measuring and does not look at the
results.

### Machine

| | |
|---|---|
| Date | 2026-12-24 |
| CPU | AMD Ryzen 5 3600 6-Core Processor (6 logical CPUs) |
| Memory | 23.9 GiB |
| OS | linux Linux 6.12.121+deb13-cloud-amd64 #1 SMP PREEMPT_DYNAMIC Debian 6.12.121-1 (2026-12-06) |
| Dart | 3.14.4 (stable) (Tue Dec 15 00:00:34 2026 -0800) on "linux_x64" |
| libghostty-vt | libghostty-vt 1.1.0, optimize=releaseFast, simd=true |

### Settings

- Engines: ghostty_dart (workspace), xterm 4.0.0, xterm2_core 1.1.0
- Terminal: 200x50, 10000 scrollback lines
- Workload size: 16.0 MiB each; chunk sizes: 4 KiB, 64 KiB
- 1 warm-up + 5 measured runs per cell; median shown. MB/s = 10^6 bytes of pty input per second.

### Throughput — JIT

`bytes`: raw pty bytes. `decode`: UTF-8 decoding inside the timed loop (end to end, as apps do). `text`: pre-decoded strings (parser only).

| Workload | Chunk | ghostty_dart (bytes) | xterm (decode) | xterm (text) | xterm2_core (decode) | xterm2_core (text) | ghostty_dart vs fastest other, end to end |
|---|---:|---:|---:|---:|---:|---:|---:|
| ascii | 4 KiB | 273.5 MB/s · 61 ms | 15.7 MB/s · 1068 ms | 15.7 MB/s · 1070 ms | 27.2 MB/s · 617 ms | 28.6 MB/s · 588 ms | 10.1× |
| ascii | 64 KiB | 282.6 MB/s · 59 ms | 12.8 MB/s · 1311 ms | 13.7 MB/s · 1227 ms | 28.1 MB/s · 597 ms | 28.5 MB/s · 589 ms | 10.1× |
| sgr | 4 KiB | 126.9 MB/s · 132 ms | 20.7 MB/s · 809 ms | 21.0 MB/s · 799 ms | 24.5 MB/s · 685 ms | 24.4 MB/s · 687 ms | 5.2× |
| sgr | 64 KiB | 127.8 MB/s · 131 ms | 17.0 MB/s · 991 ms | 17.0 MB/s · 989 ms | 24.2 MB/s · 693 ms | 24.8 MB/s · 678 ms | 5.3× |
| unicode | 4 KiB | 202.2 MB/s · 83 ms | 30.3 MB/s · 553 ms | 35.3 MB/s · 476 ms | 8.9 MB/s · 1882 ms | 9.6 MB/s · 1753 ms | 6.7× |
| unicode | 64 KiB | 204.9 MB/s · 82 ms | 28.7 MB/s · 584 ms | 33.3 MB/s · 504 ms | 9.0 MB/s · 1858 ms | 9.4 MB/s · 1779 ms | 7.1× |
| tui | 4 KiB | 181.2 MB/s · 93 ms | 25.0 MB/s · 672 ms | 25.1 MB/s · 668 ms | 24.7 MB/s · 681 ms | 23.8 MB/s · 705 ms | 7.3× |
| tui | 64 KiB | 183.2 MB/s · 92 ms | 16.6 MB/s · 1010 ms | 16.3 MB/s · 1032 ms | 24.2 MB/s · 694 ms | 24.0 MB/s · 699 ms | 7.6× |
| wrapped | 4 KiB | 692.3 MB/s · 24 ms | 21.3 MB/s · 791 ms | 21.5 MB/s · 783 ms | 59.4 MB/s · 283 ms | 61.2 MB/s · 275 ms | 11.7× |
| wrapped | 64 KiB | 721.2 MB/s · 23 ms | 17.1 MB/s · 982 ms | 17.5 MB/s · 963 ms | 53.4 MB/s · 315 ms | 53.0 MB/s · 318 ms | 13.5× |

### Throughput — AOT

`bytes`: raw pty bytes. `decode`: UTF-8 decoding inside the timed loop (end to end, as apps do). `text`: pre-decoded strings (parser only).

| Workload | Chunk | ghostty_dart (bytes) | xterm (decode) | xterm (text) | xterm2_core (decode) | xterm2_core (text) | ghostty_dart vs fastest other, end to end |
|---|---:|---:|---:|---:|---:|---:|---:|
| ascii | 4 KiB | 269.6 MB/s · 62 ms | 14.5 MB/s · 1156 ms | 14.8 MB/s · 1138 ms | 23.7 MB/s · 709 ms | 23.8 MB/s · 705 ms | 11.4× |
| ascii | 64 KiB | 276.4 MB/s · 61 ms | 12.1 MB/s · 1383 ms | 12.1 MB/s · 1382 ms | 23.6 MB/s · 710 ms | 24.1 MB/s · 698 ms | 11.7× |
| sgr | 4 KiB | 128.7 MB/s · 130 ms | 17.6 MB/s · 953 ms | 17.5 MB/s · 961 ms | 22.1 MB/s · 759 ms | 22.2 MB/s · 757 ms | 5.8× |
| sgr | 64 KiB | 128.2 MB/s · 131 ms | 14.7 MB/s · 1140 ms | 14.9 MB/s · 1127 ms | 22.2 MB/s · 756 ms | 21.9 MB/s · 766 ms | 5.8× |
| unicode | 4 KiB | 201.1 MB/s · 83 ms | 27.5 MB/s · 610 ms | 31.5 MB/s · 533 ms | 8.4 MB/s · 2006 ms | 8.7 MB/s · 1922 ms | 7.3× |
| unicode | 64 KiB | 203.1 MB/s · 83 ms | 25.8 MB/s · 650 ms | 29.6 MB/s · 568 ms | 8.4 MB/s · 2003 ms | 8.7 MB/s · 1922 ms | 7.9× |
| tui | 4 KiB | 182.0 MB/s · 92 ms | 19.9 MB/s · 844 ms | 20.1 MB/s · 835 ms | 22.7 MB/s · 740 ms | 23.0 MB/s · 730 ms | 8.0× |
| tui | 64 KiB | 184.5 MB/s · 91 ms | 15.0 MB/s · 1121 ms | 15.1 MB/s · 1112 ms | 22.4 MB/s · 749 ms | 22.8 MB/s · 735 ms | 8.2× |
| wrapped | 4 KiB | 666.5 MB/s · 25 ms | 17.5 MB/s · 961 ms | 17.6 MB/s · 956 ms | 58.7 MB/s · 287 ms | 61.6 MB/s · 273 ms | 11.4× |
| wrapped | 64 KiB | 726.8 MB/s · 23 ms | 14.7 MB/s · 1145 ms | 14.8 MB/s · 1139 ms | 59.9 MB/s · 281 ms | 61.2 MB/s · 275 ms | 12.1× |

### Memory — AOT, fresh process per cell

Resident set size growth while writing the whole workload once (64 KiB chunks; xterm engines include UTF-8 decoding): `ProcessInfo.currentRss` after − before, and in brackets the peak growth (sampled after every chunk). Includes native memory.

| Workload | ghostty_dart | xterm | xterm2_core |
|---|---:|---:|---:|
| ascii | +17.0 MiB (peak +17.0 MiB) | +91.7 MiB (peak +95.0 MiB) | +35.2 MiB (peak +38.2 MiB) |
| sgr | +18.3 MiB (peak +18.3 MiB) | +62.7 MiB (peak +76.3 MiB) | +31.2 MiB (peak +33.7 MiB) |
| unicode | +18.1 MiB (peak +18.1 MiB) | +70.6 MiB (peak +78.0 MiB) | +50.7 MiB (peak +54.7 MiB) |
| tui | +0.5 MiB (peak +0.5 MiB) | +5.3 MiB (peak +5.3 MiB) | +1.5 MiB (peak +1.6 MiB) |
| wrapped | +17.0 MiB (peak +17.0 MiB) | +63.8 MiB (peak +73.7 MiB) | +68.6 MiB (peak +78.9 MiB) |

### Correctness

Visible screen text after each workload (empty cells as spaces, trailing blanks trimmed). Required to match: ascii, sgr. "chunking" checks that every chunk size and feed left each engine with the same screen.

| Runtime | Workload | ghostty_dart vs xterm | ghostty_dart vs xterm2_core | xterm vs xterm2_core | chunking |
|---|---|---|---|---|---|
| jit | ascii | ✅ identical | ✅ identical | ✅ identical | ✅ |
| jit | sgr | ✅ identical | ✅ identical | ✅ identical | ✅ |
| jit | unicode | ⚠️ 40/50 rows differ | ⚠️ 43/50 rows differ | ⚠️ 43/50 rows differ | ✅ |
| jit | tui | ✅ identical | ✅ identical | ✅ identical | ✅ |
| jit | wrapped | ✅ identical | ✅ identical | ✅ identical | ✅ |
| aot | ascii | ✅ identical | ✅ identical | ✅ identical | ✅ |
| aot | sgr | ✅ identical | ✅ identical | ✅ identical | ✅ |
| aot | unicode | ⚠️ 40/50 rows differ | ⚠️ 43/50 rows differ | ⚠️ 43/50 rows differ | ✅ |
| aot | tui | ✅ identical | ✅ identical | ✅ identical | ✅ |
| aot | wrapped | ✅ identical | ✅ identical | ✅ identical | ✅ |

First differing row per mismatch:

- unicode, ghostty_dart vs xterm, first at row 0:
  - ghostty_dart: `…杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦152⟧`
  - xterm: `…杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦154⟧`
- unicode, ghostty_dart vs xterm2_core, first at row 0:
  - ghostty_dart: `…咶杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦152⟧`
  - xterm2_core: `…咶杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦145⟧`
- unicode, xterm vs xterm2_core, first at row 0:
  - xterm: `…咶杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦154⟧`
  - xterm2_core: `…咶杸 ごりぎぼ 鄣陫雒菫侰 #1k3V 觯鮀之 呦漵朝 ⟦145⟧`


## Caveats

- **Only input processing is measured:** VT parsing, screen and scrollback
  updates. Painting, layout, widgets, the render state/frame snapshot, input
  encoding and selection are not measured, so these numbers do not predict
  frame rates in a Flutter app.
- **The scrollback setting matters for `ghostty_dart`.** Every engine keeps
  10,000 lines here, because that is the fair comparison. libghostty-vt's
  default is a byte limit of about one page of history, which is faster: a
  quick JIT probe on 2026-12-24 (1.1.0, 16 MiB, 64 KiB chunks, median of 7)
  gave 621 MB/s for `ascii` and 155 for `sgr`, against 272 and 128 with
  10,000 lines. No limit at all is the slowest setting (108 and 95).
  With 1.0.0 the line limit was also slow for its own sake: each page
  pruned by line count was decommitted and faulted back in for the next one
  (`docs/internal/research/2026-11-09-upstream-findings.md` §7). Upstream
  fixed that in ghostty-org/ghostty#15173, which ships since 1.0.1, so it is
  part of the difference between the run of 2026-11-09 and this one. In the
  same probe the byte limit that keeps about the same history
  (`scrollbackMaxBytes = 18276352`) was no faster: 265 and 129 MB/s.
- **JIT vs AOT:** Flutter release builds are AOT, so the AOT table is the one
  that predicts shipped apps; JIT (`dart run`, debug builds) is shown because
  it is what developers see. The FFI cost of `ghostty_dart` is the same in both;
  the xterm engines are pure Dart and benefit more from AOT/JIT differences.
- **`ghostty_dart.write` copies** each chunk into native memory before calling
  `ghostty_terminal_vt_write`; that copy is included, as it is in real use.
- **Chunk size matters:** smaller chunks mean more calls (FFI transitions for
  `ghostty_dart`, decoder and `notifyListeners` calls for the xterm engines).
  Real ptys deliver anything from a few bytes to 64 KiB per read.
- **RSS deltas are coarse:** they include garbage the Dart GC has not yet
  returned (decoded strings for the xterm engines) and allocator retention, and
  vary with GC timing. There is no forced GC (that would need `vm_service`).
  Read them as orders of magnitude, not exact retained sizes.
- **Single machine, not isolated:** the numbers above come from a shared
  cloud VM with other work running; expect a few percent of noise. Re-run on
  your hardware before quoting a figure.
- **Narrow text outside ASCII is not measured on its own.** `xterm2_core`
  1.1.0 parses runs of Cyrillic, Greek, accented Latin and box drawing about
  14 times faster than 1.0.0 (its changelog); `unicode` here is mostly wide
  characters and emoji, which that change does not cover.
- **Correctness check is screen text and layout only**, not colours or
  attributes, and only the final screen, not the scrollback.
- **Known, expected disagreements:**
  - `unicode`: the text is identical in all three engines, but the cell layout
    of some graphemes differs (the ` ⟦n⟧` column counts). libghostty-vt
    clusters graphemes (flags, ZWJ sequences, VS16 emoji take one 2-column
    cell), whereas xterm.dart 4.0.0 and xterm2_core give code points their own
    widths, and they also differ from each other. This is a real behavioural
    difference, not a benchmark artefact, so the workload is reported and
    not enforced.
  - `CSI 0 T` (scroll down, parameter 0): xterm2_core scrolls one line, as
    the real xterm does (0 means "default"); libghostty-vt 1.0.0 and xterm.dart
    4.0.0 do nothing. The first version of the `tui` workload emitted it by
    accident and showed 18 differing rows; the workload now always scrolls 1–4
    lines, since real programs do not send a 0 count.

## Dependency audit

Added only to this unpublished member (`publish_to: none`); the published
packages gain no dependency. Checked on 2026-11-09 against pub.dev, with every
package's source read in `~/.pub-cache`:

| Package | Version | Published | Why it is here | `hook/` or build-time code |
|---|---|---|---|---|
| `xterm` | 4.0.0 | 2024-02-27 | engine under test | none |
| `xterm2_core` | 1.1.0 | 2026-11-20 | engine under test | none |
| `equatable` | 2.1.0 | 2026-07-05 | xterm | none |
| `zmodem` | 0.0.6 | 2023-04-27 | xterm | none |
| `characters` | 1.4.1 | 2025-06-25 | xterm2_core, Flutter | none |
| `material_color_utilities` | 0.13.0 | 2025-06-04 | Flutter SDK | none |
| `vector_math` | 2.4.4 | 2026-10-26 | Flutter SDK | none (`build.yaml` only configures its own web tests for build_runner) |
| `flutter`, `sky_engine` | SDK | – | xterm's pubspec requires `flutter: sdk` | none |

Already in the lockfile and also reached through xterm: `convert` 3.1.2,
`meta` 1.19.0, `quiver` 3.2.2 (→ `matcher` 0.12.20 → `async`, `stack_trace`,
`term_glyph`, `test_api`, `boolean_selector`, `source_span`, `string_scanner`,
`stream_channel`, `path`, `collection`), `typed_data` 1.4.0 — none ships a
`hook/` directory. `mise run cooldown` passes (every locked version ≥ 3 days
old) and the lockfile diff adds exactly the nine entries above.

Because xterm 4.0.0 declares `flutter: sdk: flutter`, the workspace now
resolves only with Flutter's Dart (which mise installs); a standalone Dart SDK
fails at `dart pub get`. Nothing from Flutter is imported: both xterm entry
points used here import only `dart:` libraries (plus `characters` for
xterm2_core).

`benchmark_harness` is not used: it reports a mean of a time-boxed loop,
whereas this benchmark needs per-run medians over a fixed amount of input, and
avoiding it keeps the dependency set smaller.

## Web benchmark

`mise run bench:web` runs the parser workloads in a real browser: upstream's
WebAssembly module driven from Dart, against `xterm` 4.0.0 and
`xterm2_core`, all compiled with dart2js and with dart2wasm, and against
`ghostty_dart` through FFI on the same machine. It also measures loading and
reading a frame, and checks that the browser ends with the native library's
screen.

```sh
mise run bench:web --browser=chrome      # or firefox, safari; --browser-path=<binary>
mise run bench:web --tasks=throughput --workloads=tui --compilers=js --out=web.json
```

Results of 2026-12-24 on GitHub-hosted runners
([run 51661582965](https://github.com/AlonsoMCarlos/ghostty_dart/actions/runs/51661582965),
`bench-web.yml`): MB/s, dart2js, 64 KiB chunks. The browsers ran on different
machines, so compare the columns of one browser only.

| Workload | Chrome 159: ghostty | xterm | xterm2_core | Firefox 162: ghostty | xterm | xterm2_core | Safari 27.2: ghostty | xterm | xterm2_core |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `ascii` | 245 | 10 | 9 | 253 | 11 | 19 | 334 | 17 | 16 |
| `sgr` | 117 | 18 | 12 | 98 | 16 | 16 | 128 | 25 | 20 |
| `unicode` | 137 | 22 | 8 | 96 | 19 | 7 | 162 | 21 | 9 |
| `tui` | 148 | 15 | 6 | 100 | 13 | 13 | 183 | 18 | 17 |
| `wrapped` | 502 | 18 | 18 | 649 | 15 | 42 | 685 | 19 | 61 |

Painting is not measured. The dart2wasm figures, the start-up times and the
cost of a frame are in
[the research note](../docs/internal/research/2026-12-24-web-backend.md).

## Frame-time benchmark (widgets)

How long does each Flutter terminal widget take to produce a frame? This
benchmark (`benchmarks/widget/`, a Flutter app and workspace member) drives
the same per-frame byte streams into four widgets and records the frame
timeline with `integration_test`'s `traceTimeline` under `flutter drive
--profile`, summarised with `flutter_driver`'s `TimelineSummary` as the
[Flutter profiling
cookbook](https://docs.flutter.dev/cookbook/testing/integration/profiling)
describes (checked 2026-11-10).

| Widget | Package | Input |
|---|---|---|
| `ghostty_dart_flutter` | this workspace, `VtTerminalView` with its default glyph atlas (ADR 0012) | `Uint8List` via `writeBytes` |
| `ghostty_dart_flutter (paragraphs)` | the same view with `textRendering: VtTextRendering.paragraphs` (row paragraphs, ADR 0011) | `Uint8List` via `writeBytes` |
| `xterm 4.0.0` | [`xterm`](https://pub.dev/packages/xterm) 4.0.0, `TerminalView` | `String` (UTF-8 decoded in the write) |
| `xterm2 5.6.0` | [`xterm2`](https://pub.dev/packages/xterm2) 5.6.0, `TerminalView` | `String` (UTF-8 decoded in the write) |

### Run it

It needs a display and a desktop toolchain (Linux: `clang cmake ninja-build
pkg-config libgtk-3-dev`, from the [Flutter Linux
setup](https://docs.flutter.dev/platform-integration/linux/setup), updated
2026-09-10), plus the JetBrains Mono test fonts in
`packages/ghostty_dart_flutter/test/fonts/`.

```sh
mise run bench:widget                      # Linux desktop: 3 passes x 300 traced frames, Impeller
mise run bench:widget --frames=600 --passes=5
mise run bench:widget --renderer=skia      # --no-enable-impeller
mise run bench:widget macos                # on a Mac
mise run bench:widget --max-foreign-cpu=0.3   # Linux: repeat the runs other processes disturb
# Headless Linux: a virtual display large enough for the window; GDK_SCALE=2
# asks GTK for device pixel ratio 2 (the ADR 0011 targets are at DPR 2).
GDK_SCALE=2 xvfb-run -a -s '-screen 0 3840x2400x24' mise run bench:widget
```

The report goes to stdout and `benchmarks/widget/build/widget_bench.md`;
every run's timeline and `TimelineSummary` are in
`benchmarks/widget/build/<scenario>__<widget>__p<pass>.timeline{,_summary}.json`.
`mise run bench:widget:test` (part of `mise run check`) tests the harness
headlessly: the streams, the report, and that all four widgets end up with
the same screen text for every scenario.

The macOS bench app is not sandboxed, because it reads the test fonts from
the repository.

### Methodology

- **Same grid for everyone:** 200 × 60 cells, JetBrains Mono 12 px, no
  focus (no cursor blink), cursor hidden. `ghostty_dart_flutter` gets a box
  of exactly 200 × 60 device-pixel-aligned cells (`VtCellMetrics.measure`,
  the style's natural line height). The xterm widgets get `autoResize:
  false`, a 200 × 60 terminal, line height 1.0, and a box measured from the
  font plus 2% slack, so every row is inside the viewport and painted. The
  row and column counts are identical (the harness test proves the same
  text), but the painted areas differ slightly. The test fails if the window
  cannot hold the grid (the Linux runner opens 1800 × 1100 logical px).
- **Streams** (`lib/src/frame_streams.dart`, `Random(42)`): printable ASCII
  in words with SGR styling (16, 256 and truecolor foregrounds, bold,
  italic, underline, backgrounds). Rows are exactly 200 columns and
  addressed with CUP, except in the scroll scenario. The setup writes RIS
  and ED, hides the cursor and fills the screen.
- **Scenarios** (ADR 0011 targets for `ghostty_dart_flutter`, UI / raster):
  1. `idle`: no output; a forced frame recomposites the unchanged screen
     (≤ 0.5 / ≤ 1 ms);
  2. `3 dirty rows`: three rows 20 apart are rewritten per frame with new
     text, moving down one row each frame (≤ 1 / ≤ 2 ms);
  3. `full screen, fresh`: all 60 rows are rewritten per frame with new
     text that never repeats, warm-up included (≤ 4 / ≤ 4 ms: the ADR's
     "full screen, warm cache" target, caches warmed by the same kind of
     output);
  4. `scroll (cat)`: `cat` of a plain text file, 6 new lines (0–160
     columns, no escapes) at the bottom per frame, so the screen scrolls
     (no ADR target);
  5. `htop-like (20 % of cells)`: the setup screen stays, and every frame
     writes new 8-digit values into 5 fixed fields of every row (2,400 of
     12,000 cells; every row changes) (no ADR target);
  6. `full screen, warm (cache replay)`: all 60 rows are rewritten per
     frame, cycling through 8 screens. After the warm-up every frame repeats
     one already drawn, so it measures replaying caches, not drawing new
     text; a widget that caches whole rows by content (ours) draws no text
     when its cache holds the cycle. Kept for comparison with the first
     runs; read the fresh scenario for full-screen output.
- **Warm-up:** 32 untraced frames from the *same* stream as the measured
  frames. The measured frames continue that stream: in the cache-replay
  scenario every measured frame has already been drawn once; in the fresh
  scenario none has.
- **Frames:** the binding uses `benchmarkLive`, so frames come from the
  engine's vsync, as in an app. Each step writes its bytes, forces a frame
  and waits for it (`endOfFrame`).
- **Write time:** the write runs before the frame, on the UI thread. It
  includes parsing and anything the widget does synchronously on a write
  (listeners, render-state updates). It is timed per step with a
  `Stopwatch` and reported next to the frame times. The UI target is
  checked against **write + UI frame** time, so work moved out of the frame
  still counts.
- **Passes:** 3 by default. Each pass runs every scenario on every widget,
  rotating the widget order, so no widget always runs first or last.
  Averages are the median of the per-pass averages. p90, p99 (nearest rank)
  and worst pool every pass. A run where the timeline recorded fewer than
  95% of the driven frames is flagged `⚠` and must not be published.
- **Quiet machine** (`--max-foreign-cpu=<cores>`, Linux, off by default):
  every run waits until other processes have used less than the limit for
  10 s, and a run during which they used more on average is thrown away and
  repeated. "Other" is everything the machine did (`/proc/stat`) minus the
  benchmark and its X server. The decision looks only at the load, never at
  the frame times, and the report shows the highest load of a kept run and
  how many runs were repeated.
- **Summaries in the app:** each run's timeline is summarised inside the
  benchmark app right after the run (`TimelineSummary.summarize`), written
  to `build/<key>.timeline{,_summary}.json` (`BENCH_OUT_DIR`), and dropped
  before the next run; only the summaries go to the driver. Until
  2026-11-10 every timeline was sent to the driver at the end and
  summarised there, which held all of them in memory at once in both
  processes: a 5-widget run (90 timelines) was killed for low memory
  while its driver summarised them.
- **Tracing:** only the `Dart`, `Embedder` and `GC` timeline streams, into
  an endless buffer (`--endless-trace-buffer`). The first run on
  2026-11-10 traced `all` streams into the VM's ring buffer: the `API`
  stream (tens of thousands of `Dart_StringToUTF8` events per full-screen
  run) evicted the frame events, the 3-dirty-rows timeline covered only
  the last 1.5 s, and the driver stopped on a run with no frames left.
  Those numbers were discarded.
- **Renderer and DPR:** the task passes `--enable-impeller` (the default)
  or `--no-enable-impeller`, which the desktop device forwards to the
  engine. The report records the renderer the timeline's engine event
  names show (Impeller's OpenGL ES backend: `ReactorGLES::React` and
  `RenderPassGLES::*`; Impeller on any backend: `CreateGlyphAtlas`; Skia:
  `SkCanvas::Flush`, which the engine only traces with `--trace-skia`, so
  a Skia run reads `unknown`) and the actual device pixel ratio. The ADR
  verdict is printed only at DPR 2. Under `xvfb-run` there is no GPU, so
  the raster numbers are software rendering; report them only next to the
  machine and display they come from.

### Results

The run of 2026-12-24 with four widgets: `ghostty_dart_flutter` (the glyph
atlas, its default), the same view with `VtTextRendering.paragraphs` (the
previous renderer, ADR 0011), xterm 4.0.0 and xterm2 5.6.0, on a cloud VM
**without a GPU**. Read the raster columns as software rendering and the UI
columns as one 6-core VM; neither predicts a phone or a desktop with a GPU.
Re-run on your hardware before quoting a number.

```sh
GDK_SCALE=2 xvfb-run -a -s '-screen 0 3840x2400x24' \
  mise run bench:widget --max-foreign-cpu=0.3
```

| | |
|---|---|
| Machine | AMD Ryzen 5 3600 (`lscpu`: 6 vCPUs, 1 thread per core), 23.9 GiB RAM, KVM guest with an emulated VGA (no GPU) |
| OS | Debian 13, Linux 6.12.121 |
| Display | Xvfb 21.1.16, 3840 × 2400 × 24; Mesa 25.0.7 (software rasteriser) |
| Flutter / Dart | 3.50.4 / 3.14.4, `flutter drive --profile` |
| libghostty-vt | 1.1.0 |
| Renderer | Impeller, OpenGL ES backend (requested with `--enable-impeller`; the report read `Impeller (OpenGL ES)` from the timelines) |
| Device pixel ratio | 2.0 (`GDK_SCALE=2`), window 1800 × 1100 logical px |
| Grid, font | 200 × 60 cells, JetBrains Mono 12 px |
| Frames | 300 traced per run (+ 32 warm-up), 3 passes, widget order rotated; every run recorded all its frames |
| Other processes | at most 0.29 cores during a kept run (limit 0.3); 55 disturbed runs repeated |
| Semantics | On for all four widgets: the Linux embedder enabled it (all 72 timelines have `Semantics.*` events). `ghostty_dart_flutter` then also reads its visible text at most every 500 ms. |

Times in ms. UI = frame build time (build, layout, paint on the UI
thread); raster = rasterizer time; write = the synchronous write before
the frame. avg = median of the per-pass averages; p90, p99 and worst pool
all passes. The ADR verdict checks write + UI against the UI target.

| Scenario | Widget | Frames | UI avg | UI p90 | UI p99 | UI worst | Raster avg | Raster p90 | Raster p99 | Raster worst | Write avg | Write p99 | Write + UI avg | ADR target (UI / raster) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| idle | ghostty_dart_flutter | 900/900 | 0.15 | 0.17 | 0.22 | 0.68 | 187.83 | 203.06 | 256.27 | 293.37 | 0.00 | 0.00 | 0.15 | UI met, raster missed (≤ 0.5 / ≤ 1.0) |
| idle | ghostty_dart_flutter (paragraphs) | 901/900 | 0.16 | 0.18 | 0.23 | 1.09 | 158.27 | 169.26 | 203.14 | 245.45 | 0.00 | 0.00 | 0.16 | UI met, raster missed (≤ 0.5 / ≤ 1.0) |
| idle | xterm 4.0.0 | 900/900 | 0.17 | 0.19 | 0.26 | 3.87 | 211.36 | 227.80 | 261.82 | 836.05 | 0.00 | 0.00 | 0.17 | – |
| idle | xterm2 5.6.0 | 900/900 | 0.16 | 0.19 | 0.25 | 0.73 | 193.55 | 205.12 | 292.22 | 440.56 | 0.00 | 0.00 | 0.16 | – |
| 3 dirty rows | ghostty_dart_flutter | 900/900 | 0.88 | 0.94 | 2.96 | 8.35 | 196.92 | 205.59 | 306.17 | 492.35 | 0.09 | 0.88 | 0.97 | UI met, raster missed (≤ 1.0 / ≤ 2.0) |
| 3 dirty rows | ghostty_dart_flutter (paragraphs) | 900/900 | 2.71 | 3.23 | 6.21 | 11.28 | 160.63 | 172.37 | 202.26 | 227.79 | 0.07 | 0.47 | 2.78 | missed (≤ 1.0 / ≤ 2.0) |
| 3 dirty rows | xterm 4.0.0 | 900/900 | 25.81 | 36.76 | 48.96 | 56.52 | 217.81 | 234.00 | 265.56 | 321.39 | 0.11 | 0.17 | 25.92 | – |
| 3 dirty rows | xterm2 5.6.0 | 900/900 | 30.92 | 41.36 | 52.69 | 73.43 | 204.21 | 217.85 | 250.19 | 325.08 | 0.10 | 0.15 | 31.02 | – |
| full screen, fresh | ghostty_dart_flutter | 901/900 | 5.86 | 9.05 | 13.57 | 16.39 | 189.90 | 201.77 | 252.57 | 283.64 | 0.62 | 4.87 | 6.48 | missed (≤ 4.0 / ≤ 4.0) |
| full screen, fresh | ghostty_dart_flutter (paragraphs) | 901/900 | 37.67 | 43.64 | 53.53 | 89.49 | 162.22 | 171.53 | 200.65 | 280.53 | 0.35 | 0.50 | 38.02 | missed (≤ 4.0 / ≤ 4.0) |
| full screen, fresh | xterm 4.0.0 | 900/900 | 27.10 | 36.63 | 49.25 | 68.56 | 216.93 | 233.44 | 259.23 | 382.33 | 1.72 | 5.14 | 28.82 | – |
| full screen, fresh | xterm2 5.6.0 | 900/900 | 30.88 | 40.40 | 52.20 | 64.64 | 201.54 | 215.22 | 261.82 | 400.59 | 1.25 | 2.45 | 32.13 | – |
| scroll (cat) | ghostty_dart_flutter | 901/900 | 1.21 | 1.41 | 2.48 | 6.07 | 152.29 | 161.97 | 174.64 | 217.53 | 0.08 | 0.64 | 1.29 | – |
| scroll (cat) | ghostty_dart_flutter (paragraphs) | 901/900 | 1.87 | 2.16 | 4.54 | 11.92 | 144.91 | 153.56 | 162.72 | 205.74 | 0.08 | 1.28 | 1.95 | – |
| scroll (cat) | xterm 4.0.0 | 900/900 | 7.05 | 8.46 | 14.49 | 16.84 | 139.70 | 148.03 | 162.91 | 204.99 | 0.07 | 0.11 | 7.12 | – |
| scroll (cat) | xterm2 5.6.0 | 901/900 | 7.65 | 9.21 | 14.16 | 21.93 | 145.80 | 155.90 | 220.99 | 307.25 | 0.05 | 0.09 | 7.70 | – |
| htop-like (20 % of cells) | ghostty_dart_flutter | 900/900 | 6.28 | 9.00 | 14.67 | 32.59 | 190.73 | 204.35 | 267.90 | 358.68 | 0.18 | 4.58 | 6.46 | – |
| htop-like (20 % of cells) | ghostty_dart_flutter (paragraphs) | 900/900 | 41.57 | 48.16 | 57.55 | 81.22 | 165.82 | 175.74 | 197.55 | 263.48 | 0.09 | 0.15 | 41.66 | – |
| htop-like (20 % of cells) | xterm 4.0.0 | 900/900 | 27.13 | 37.39 | 47.40 | 58.22 | 214.50 | 233.35 | 263.17 | 300.85 | 0.36 | 0.73 | 27.48 | – |
| htop-like (20 % of cells) | xterm2 5.6.0 | 900/900 | 31.96 | 43.72 | 56.12 | 93.57 | 201.64 | 218.42 | 263.79 | 390.00 | 0.29 | 0.42 | 32.25 | – |
| full screen, warm (cache replay) | ghostty_dart_flutter | 900/900 | 2.54 | 3.75 | 7.12 | 9.14 | 189.42 | 199.04 | 215.57 | 256.96 | 0.41 | 1.81 | 2.95 | UI met, raster missed (≤ 4.0 / ≤ 4.0) |
| full screen, warm (cache replay) | ghostty_dart_flutter (paragraphs) | 900/900 | 2.50 | 3.19 | 6.67 | 13.54 | 155.85 | 164.31 | 180.92 | 257.02 | 0.38 | 1.40 | 2.88 | UI met, raster missed (≤ 4.0 / ≤ 4.0) |
| full screen, warm (cache replay) | xterm 4.0.0 | 900/900 | 28.09 | 39.61 | 54.58 | 93.00 | 215.02 | 235.28 | 276.55 | 528.98 | 1.78 | 6.38 | 29.86 | – |
| full screen, warm (cache replay) | xterm2 5.6.0 | 900/900 | 33.01 | 45.38 | 59.81 | 118.73 | 201.18 | 216.32 | 242.82 | 474.81 | 1.26 | 2.51 | 34.27 | – |

Write + UI average per pass (ms):

| Scenario | Widget | Pass 1 | Pass 2 | Pass 3 |
|---|---|---:|---:|---:|
| idle | ghostty_dart_flutter | 0.15 | 0.16 | 0.15 |
| idle | ghostty_dart_flutter (paragraphs) | 0.16 | 0.16 | 0.15 |
| idle | xterm 4.0.0 | 0.17 | 0.18 | 0.17 |
| idle | xterm2 5.6.0 | 0.16 | 0.16 | 0.16 |
| 3 dirty rows | ghostty_dart_flutter | 0.89 | 0.97 | 0.97 |
| 3 dirty rows | ghostty_dart_flutter (paragraphs) | 2.74 | 2.92 | 2.76 |
| 3 dirty rows | xterm 4.0.0 | 24.58 | 25.92 | 28.84 |
| 3 dirty rows | xterm2 5.6.0 | 30.07 | 31.02 | 32.57 |
| full screen, fresh | ghostty_dart_flutter | 7.08 | 6.44 | 6.38 |
| full screen, fresh | ghostty_dart_flutter (paragraphs) | 38.61 | 38.02 | 37.67 |
| full screen, fresh | xterm 4.0.0 | 28.38 | 28.79 | 29.28 |
| full screen, fresh | xterm2 5.6.0 | 31.40 | 32.13 | 32.11 |
| scroll (cat) | ghostty_dart_flutter | 1.34 | 1.29 | 1.27 |
| scroll (cat) | ghostty_dart_flutter (paragraphs) | 1.95 | 1.99 | 1.96 |
| scroll (cat) | xterm 4.0.0 | 6.74 | 7.11 | 7.25 |
| scroll (cat) | xterm2 5.6.0 | 7.70 | 7.55 | 7.82 |
| htop-like (20 % of cells) | ghostty_dart_flutter | 6.15 | 6.49 | 6.53 |
| htop-like (20 % of cells) | ghostty_dart_flutter (paragraphs) | 41.48 | 42.01 | 41.66 |
| htop-like (20 % of cells) | xterm 4.0.0 | 25.66 | 28.77 | 27.48 |
| htop-like (20 % of cells) | xterm2 5.6.0 | 32.03 | 32.25 | 33.07 |
| full screen, warm (cache replay) | ghostty_dart_flutter | 2.95 | 2.94 | 2.91 |
| full screen, warm (cache replay) | ghostty_dart_flutter (paragraphs) | 2.99 | 2.85 | 2.79 |
| full screen, warm (cache replay) | xterm 4.0.0 | 29.74 | 29.90 | 31.43 |
| full screen, warm (cache replay) | xterm2 5.6.0 | 34.31 | 32.47 | 34.88 |

What this run shows, and what it does not:

- **Few changed rows and scrolling:** 3 dirty rows cost 0.97 ms write + UI
  (paragraphs 2.78; xterm 4.0.0 25.92, about 27×), `cat` 1.29 (paragraphs
  1.95; xterm 7.12, about 5.5×).
- **New text:** a full screen of new text costs 6.48 ms with the atlas
  (paragraphs 38.02; xterm 4.0.0 28.82, about 4.4×) and the htop-like
  screen 6.46 (paragraphs 41.66; xterm 4.0.0 27.48, about 4.3×). Row
  recording does not lay out text: each row is one `drawRawAtlas` call (two
  when it mixes tinted and untinted glyphs) from an atlas of rasterised
  glyphs (ADR 0012).
- **Cache replay:** 2.95 ms with the atlas and 2.88 with paragraphs (xterm
  4.0.0 29.86, about 10×). The whole eight-screen cycle (480 rows) stays in
  the view's 16 MiB cache budget.
- **ADR 0011 targets on this VM:** UI met for idle (0.15 ≤ 0.5), 3 dirty
  rows (0.97 ≤ 1, just) and the cache replay (2.95 ≤ 4); missed for a fresh
  full screen (6.48 > 4). Raster is missed in every scenario (software
  rasteriser).
- **Raster is software here, and the atlas costs more of it:** about
  188–197 ms per frame with the atlas against 156–166 ms with paragraphs
  and 194–218 ms for the xterm widgets (while scrolling: 152, 145 and
  140–146). Mesa's software rasteriser redraws the whole 3600 × 2200 px
  window every frame, and each glyph is a textured quad; tinted quads go
  through Impeller's blend pipeline. Glyphs whose colour is exactly their
  luminance level's grey (the default foreground) are drawn untinted, which
  cut raster time by ~17 % in a same-run probe (2026-11-11). On a GPU the
  ratio reverses: see "Indicative run on a macOS runner (Metal)" below.
- **Write** averages at most 0.62 ms for `ghostty_dart_flutter` (parsing
  included), against up to 1.78 ms for the xterm widgets. Read its **p99**
  on this VM as scheduling, not cost: 4.87 ms for a fresh full screen with
  the atlas against 0.50 with paragraphs, which parse the same bytes. A
  probe (2026-11-11, ADR 0012 amendment) found no GC in any slow write and
  the same CPU time as in fast ones; the slow writes waited 4–8 ms for a CPU
  because the bench loop's write landed in the raster thread's present
  phase, where llvmpipe rasterises on every CPU. A short UI frame puts the
  write there; with `LP_NUM_THREADS=3` the atlas write p99 was 0.62 ms
  (paragraphs 0.70).
- **Against the run of 2026-11-11** (Flutter 3.47.9, libghostty-vt 1.0.0,
  xterm2 5.4.0; in this file's history): `ghostty_dart_flutter` measured
  about the same (3 rows 0.88 → 0.97, `cat` 1.24 → 1.29, fresh 6.39 → 6.48,
  htop 6.15 → 6.46, replay 3.14 → 2.95), and xterm 4.0.0, the same package
  in both runs, 11–37 % slower (3 rows 19.94 → 25.92, fresh 22.52 → 28.82).
  Raster went up by 39–77 % for every widget (125 → 190 ms for a fresh full
  screen with the atlas). Flutter, the kernel and the libraries all changed
  in between and the cause was not investigated; the macOS runner shows no
  such jump. Compare widgets within one run, not runs.
- **Before that** (2026-11-10): the first run measured 63.56 ms UI for the
  cache-replay scenario (then labelled "full screen, warm"); row paragraphs
  and the content-keyed picture cache brought it to 3.05, but a fresh full
  screen still cost 32.30 (xterm 4.0.0: 21.58). The glyph atlas was built
  for that case.
- In the CUP scenarios nothing scrolls. The scroll scenario does scroll,
  into the default scrollback (libghostty-vt's byte limit, xterm's 1,000
  lines).

### Indicative run on a macOS runner (Metal)

`.github/workflows/bench-widget.yml` (manual dispatch) runs the same
benchmark on a GitHub-hosted `macos-latest` runner: Apple M1 (virtual),
macOS 26.7.3, Flutter 3.50.4, Impeller on Metal, DPR 1.0. Its display is
1024 × 768, so the window is 1024 × 642 logical px and the font is 7 px
(`--font-size=7`): still 200 × 60 cells, but fewer pixels than the VM's
DPR 2, 12 px run, so compare widgets within this table, not with the
table above. The GPU is virtualised and shared: indicative numbers.
2026-12-24, run 51512659966, 3 passes × 300 frames, every frame recorded.

| Scenario | Widget | write + UI avg | raster avg |
|---|---|---:|---:|
| full screen, fresh | ghostty_dart_flutter | **3.95** | **1.49** |
| full screen, fresh | ghostty_dart_flutter (paragraphs) | 25.92 | 5.01 |
| full screen, fresh | xterm 4.0.0 | 17.55 | 23.94 |
| full screen, fresh | xterm2 5.6.0 | 23.00 | 20.53 |
| htop-like | ghostty_dart_flutter | **4.30** | **1.69** |
| htop-like | ghostty_dart_flutter (paragraphs) | 28.31 | 4.77 |
| htop-like | xterm 4.0.0 | 17.72 | 26.76 |
| htop-like | xterm2 5.6.0 | 20.43 | 20.01 |
| 3 dirty rows | ghostty_dart_flutter | **0.90** | **1.93** |
| 3 dirty rows | ghostty_dart_flutter (paragraphs) | 2.87 | 4.85 |
| 3 dirty rows | xterm 4.0.0 | 17.30 | 25.70 |
| 3 dirty rows | xterm2 5.6.0 | 21.49 | 20.66 |
| scroll (cat) | ghostty_dart_flutter | **1.68** | **0.87** |
| scroll (cat) | ghostty_dart_flutter (paragraphs) | 2.30 | 1.41 |
| scroll (cat) | xterm 4.0.0 | 4.17 | 7.08 |
| scroll (cat) | xterm2 5.6.0 | 4.07 | 6.19 |
| cache replay | ghostty_dart_flutter | 2.77 | **1.60** |
| cache replay | ghostty_dart_flutter (paragraphs) | **2.26** | 3.53 |
| cache replay | xterm 4.0.0 | 18.43 | 24.76 |
| cache replay | xterm2 5.6.0 | 22.72 | 20.65 |

Idle: 0.16–0.18 ms UI for every widget; raster 1.91 (atlas), 4.28
(paragraphs), 21.81 and 16.98 (xterm, xterm2). On this GPU the atlas
rasterises 1.6–3.4× faster than paragraphs, the opposite of llvmpipe.
`test:grid-pixels` on Metal: 24 of 24 cases at 0 px, both text paths.

### Grid pixel check on the device renderer

`mise run test:grid-pixels` (`integration_test/grid_pixel_test.dart`) is
the device half of the check `ghostty_dart_flutter` runs on
flutter_tester's software raster: three 200-column rows of `|` (regular,
bold, italic) through `VtTerminalView` on both text paths, read back with
`RenderRepaintBoundary.toImage`; the first lit device pixel of each cell
must sit at `col × widthPx + constant` within 1 px, at DPR 1, 1.5, 2 and
3 and font sizes 11, 13 and 15.5. The renderer is read from the traced
on-screen frame.

The pixels come from that **offscreen** `toImage` snapshot, rendered by
the same engine backend but not into the window's surface, so anything
specific to the on-screen surface (its multisampling, the compositor) is
not covered. Only `|` glyphs are drawn: the check catches advance drift
across the row, not per-glyph bearing differences.

It runs every case on both text paths (`VtTextRendering.atlas` and
`.paragraphs`). On 2026-11-10, after the atlas became the default
(`xvfb-run -a mise run test:grid-pixels`): **Impeller (OpenGL ES), 24 of
24 cases (12 per path) with 0 px deviation and 0 px drift at column
199**, again on 2026-11-11 after the cache-budget fix. The earlier run, paragraphs only (`GDK_SCALE=2 xvfb-run -a -s
'-screen 0 3840x2400x24' mise run test:grid-pixels`), gave 12 of 12 at
0 px too. The same run
with `--renderer=skia` (`--no-enable-impeller`) also gave 0 px in all 12
cases, but its timeline had no Impeller events and no Skia ones either
(Skia is only traced with `--trace-skia`), so it does not prove which
renderer drew it. Both are Mesa's software rasteriser; a GPU driver may
round glyph positions differently, so re-run it on real hardware.

### On an Android phone

`mise run bench:phone` measures the same streams on a phone, for a grid that
fits one held upright (50 × 40) and for the 200 × 60 grid zoomed to fit its
width, as an app does that shows a desktop session. It needs an Android SDK
(`ANDROID_HOME`), a JDK, and an arm64 phone that `adb` sees, plugged in, awake
and left alone for about ten minutes; `ANDROID_SERIAL` picks one of several.

```sh
mise run bench:phone                          # 3 passes x 120 updates per run
mise run bench:phone --passes=1 --updates=60  # a quick look
```

What differs from the desktop benchmark:

- **Output arrives 60 times a second** and the times are **per update**, all
  its frames together, not per frame. `ghostty_dart_flutter` paints a flood
  at most 60 times a second, so frames driven at 120 Hz would be half empty
  for it, and its average half of the truth. A widget that cannot keep up
  shows fewer updates per second.
- **`FrameTiming`** instead of a timeline: the app runs alone, because
  `flutter drive` finds it through log lines that some phones drop. UI is
  the write plus build, layout and paint; raster is the raster thread's
  time, not the GPU's.
- **`zoom`:** `ghostty_dart_flutter` is told the scale, as an app would. The
  others have no such setting and draw at full size under the transform.
- **The app** is generated in `benchmarks/widget/build/phone` with the
  workspace's `pubspec.lock`, and carries the published arm64 library.

Run of 2026-12-25: Snapdragon 7 Gen 3 (SM7550), Android 16, 1200 × 2664 px,
device pixel ratio 3.25, an adaptive 60–120 Hz display, Flutter 3.50.4,
Impeller, JetBrains Mono 12 px, profile build, 3 passes of 120 updates (+ 32
warm-up) with the widget order rotated, thermal status 0 before and after.
Times in ms; averages are the median of the passes, p99 pools their frames.

**50 × 40**

| Scenario | Widget | UI per update | Raster per update | UI p99 | Raster p99 | Updates/s | Frames per update |
|---|---|---:|---:|---:|---:|---:|---:|
| idle | ghostty_dart_flutter | 0.52 | 7.28 | 0.94 | 9.77 | 60 | 1.00 |
| idle | xterm 4.0.0 | 0.17 | 13.21 | 0.55 | 18.33 | 60 | 1.00 |
| idle | xterm2 5.6.0 | 0.18 | 12.94 | 0.53 | 17.86 | 60 | 1.00 |
| 3 dirty rows | ghostty_dart_flutter | 2.87 | 8.46 | 4.92 | 10.74 | 60 | 1.00 |
| 3 dirty rows | xterm 4.0.0 | 9.49 | 14.55 | 14.78 | 22.38 | 58 | 1.00 |
| 3 dirty rows | xterm2 5.6.0 | 10.43 | 14.02 | 14.16 | 17.42 | 60 | 1.00 |
| full screen, fresh | ghostty_dart_flutter | 8.26 | 8.07 | 11.00 | 12.22 | 60 | 1.00 |
| full screen, fresh | xterm 4.0.0 | 9.67 | 14.48 | 13.16 | 20.74 | 59 | 1.00 |
| full screen, fresh | xterm2 5.6.0 | 11.04 | 14.04 | 12.75 | 16.89 | 60 | 1.00 |
| scroll (cat) | ghostty_dart_flutter | 2.87 | 3.06 | 5.11 | 4.54 | 60 | 1.00 |
| scroll (cat) | xterm 4.0.0 | 6.39 | 10.53 | 10.45 | 15.62 | 60 | 1.00 |
| scroll (cat) | xterm2 5.6.0 | 6.74 | 10.93 | 10.60 | 15.93 | 60 | 1.00 |
| htop-like (20 % of cells) | ghostty_dart_flutter | 7.88 | 6.71 | 11.47 | 9.74 | 60 | 1.00 |
| htop-like (20 % of cells) | xterm 4.0.0 | 8.69 | 14.53 | 14.79 | 24.54 | 59 | 1.00 |
| htop-like (20 % of cells) | xterm2 5.6.0 | 9.61 | 14.02 | 12.71 | 17.58 | 60 | 1.00 |
| full screen, warm (cache replay) | ghostty_dart_flutter | 8.65 | 8.35 | 11.43 | 12.03 | 60 | 1.00 |
| full screen, warm (cache replay) | xterm 4.0.0 | 9.55 | 14.40 | 11.83 | 17.42 | 60 | 1.00 |
| full screen, warm (cache replay) | xterm2 5.6.0 | 10.94 | 14.09 | 13.93 | 18.67 | 59 | 1.00 |

**200 × 60, zoomed to fit**

| Scenario | Widget | UI per update | Raster per update | UI p99 | Raster p99 | Updates/s | Frames per update |
|---|---|---:|---:|---:|---:|---:|---:|
| idle | ghostty_dart_flutter | 0.54 | 8.87 | 0.99 | 11.28 | 60 | 1.00 |
| idle | xterm 4.0.0 | 0.46 | 57.15 | 0.91 | 60.40 | 17 | 1.00 |
| idle | xterm2 5.6.0 | 0.48 | 50.69 | 0.90 | 54.20 | 20 | 1.00 |
| 3 dirty rows | ghostty_dart_flutter | 3.48 | 8.22 | 5.99 | 10.08 | 60 | 1.00 |
| 3 dirty rows | xterm 4.0.0 | 46.86 | 72.41 | 63.16 | 102.68 | 14 | 1.00 |
| 3 dirty rows | xterm2 5.6.0 | 55.50 | 72.77 | 88.58 | 117.52 | 14 | 1.00 |
| full screen, fresh | ghostty_dart_flutter | 12.62 | 5.80 | 19.15 | 9.91 | 53 | 1.00 |
| full screen, fresh | xterm 4.0.0 | 49.27 | 74.41 | 62.62 | 120.73 | 13 | 1.00 |
| full screen, fresh | xterm2 5.6.0 | 56.99 | 73.64 | 88.96 | 122.25 | 13 | 1.00 |
| scroll (cat) | ghostty_dart_flutter | 5.36 | 3.44 | 6.99 | 4.64 | 60 | 1.00 |
| scroll (cat) | xterm 4.0.0 | 11.23 | 22.16 | 17.06 | 29.96 | 43 | 1.00 |
| scroll (cat) | xterm2 5.6.0 | 11.72 | 22.09 | 19.43 | 32.99 | 42 | 1.00 |
| htop-like (20 % of cells) | ghostty_dart_flutter | 11.94 | 5.97 | 19.26 | 10.15 | 55 | 1.00 |
| htop-like (20 % of cells) | xterm 4.0.0 | 45.64 | 72.31 | 53.80 | 93.91 | 14 | 1.00 |
| htop-like (20 % of cells) | xterm2 5.6.0 | 52.55 | 72.50 | 75.42 | 123.10 | 14 | 1.00 |
| full screen, warm (cache replay) | ghostty_dart_flutter | 9.45 | 7.53 | 12.92 | 10.54 | 60 | 1.00 |
| full screen, warm (cache replay) | xterm 4.0.0 | 50.82 | 75.88 | 74.54 | 126.59 | 13 | 1.00 |
| full screen, warm (cache replay) | xterm2 5.6.0 | 57.66 | 73.47 | 76.28 | 119.86 | 13 | 1.00 |

What this run shows, and what it does not:

- **200 × 60 zoomed to fit is where it matters:** the xterm widgets draw all
  12,000 cells on every change, 46–58 ms of UI and 72–76 ms of raster, so
  they show 13–14 updates a second (42–43 while scrolling), and 17–20 even
  when nothing changes.
  `ghostty_dart_flutter` keeps up with 60 while a few rows change or the
  screen scrolls, and shows 53–55 when every row gets new text.
- **On 50 × 40 every widget keeps up** with 60 updates a second. A full
  screen of new text costs 8.26 ms of UI against 9.67 and 11.04: with 2,000
  cells the difference is small. It is larger for raster (8.07 against 14)
  and when few rows change (2.87 against 9.49 and 10.43).
- **Light work looks heavier than it is.** A phone lowers its clocks when
  there is little to do, so a widget that needs less time also runs slower:
  `ghostty_dart_flutter`'s idle raster was 2.97 ms in a one-pass trial and
  7.28 in this run, with nothing to draw in either. Compare large
  differences, not these.
- One phone, one renderer. No iOS device has been measured.

### Dependency audit (frame benchmark)

Checked on 2026-11-10 against the pub.dev API (versions, dates, and archive
sha256 equal to `pubspec.lock`), with the sources read in `~/.pub-cache`.
The lockfile diff adds exactly these entries, and `mise run cooldown`
passes.

| Package | Version | Published | Why it is here | `hook/` or build-time code |
|---|---|---|---|---|
| `xterm2` | 5.6.0 | 2026-12-04 | widget under test; replaced 5.4.0 on 2026-12-24 | none (no `hook/`, no native code) |
| `flutter_pty2` | 4.0.0 | 2026-12-07 | demo app (`apps/demo`); replaced `flutter_pty` 0.4.2 on 2026-11-10 | a build hook that compiles its own C with `native_toolchain_c`, no downloads (below) |
| `integration_test`, `flutter_driver`, `fuchsia_remote_debug_protocol` | SDK | – | the harness | none |
| `webdriver` | 3.2.0 | 2026-09-09 | flutter_driver | none |
| `sync_http` | 0.3.2 | 2026-12-03 | webdriver | none |

`xterm` 4.0.0 was already locked for the parser benchmark.

**flutter_pty2 3.0.0 native build**, read 2026-11-10 (archive sha256
`9802f793109fe7241cc172780571d501e50db6b247624a6b7c4df889bb9cbfe6`, equal to
the pub.dev API's `archive_sha256` and to `pubspec.lock`):
- `hook/build.dart` (54 lines) only calls `CBuilder.library` of
  `native_toolchain_c` 0.19.5 (already locked) on the package's own C files:
  Dart's `dart_api_dl.c`, `src/common/*.c`, then `src/unix/*.c` or
  `src/windows/*.c` (ConPTY). Every `#include` is a system header or one of
  its own.
- There is no network access, no `Process` and no download in the hook or
  the sources. `src/CMakeLists.txt` only builds the same library for the
  package's own native tests and is not used by the hook.
- It is not a Flutter plugin, so the macOS demo no longer needs CocoaPods.
  Building it needs clang on Linux (native_toolchain_c has no gcc
  fallback), Xcode on macOS and MSVC on Windows.
- At run time it honours `FLUTTER_PTY2_LIBRARY`, which makes it load a
  library from that path instead of the bundled one (the same class of risk
  as `LD_PRELOAD`).
- The full comparison with `flutter_pty`, `pty2` and `portable_pty`:
  `docs/internal/research/2026-11-10-pty-packages.md`.

**flutter_pty2 4.0.0**, diffed against 3.0.0 on 2026-12-23 (archive sha256
`e8a4461144bafa828803e475424ef11be33ebac03362119ee561ec8a77f62983`): the
points above still hold. The hook only adds an early return on iOS. The C
changes batch and coalesce output on Unix (2 ms by default, the work of the
fork that `bench:attribution` measures) and add
`pty_session_has_foreground_process`. Results recorded before that date were
measured with 3.0.0.

Its runtime defects and what the demo does about them are listed under
"Known limitations" in `apps/demo/README.md`.

## Firehose benchmark (CPU per MB under a flood)

What does it cost to show a program that floods the terminal, such as
`tree -C` over a huge directory or `cat` of a large log? The program sets
the pace there, so the figure of merit is not throughput but **process CPU
time per MB of output** (all threads: UI, raster, GPU driver, IO, GC), next
to the frames drawn and memory. `benchmarks/widget/lib/firehose_main.dart`
is a plain profile-mode app (no test binding, which schedules frames of its
own) that feeds a `VtTerminalController` the way a pty does and prints one
`FIREHOSE {json}` line per run.

### Run it

Linux only (it reads `/proc`), on a display:

```sh
mise run bench:firehose                       # 40 MB at 7 MB/s, 3 runs
mise run bench:firehose -- --rate 0 --runs 1  # as fast as it is taken
mise run bench:firehose -- --configs "no view,view" --pacing balanced  # one policy
xvfb-run -a -s "-screen 0 2560x1600x24" mise run bench:firehose   # headless
```

### Methodology

- **Stream** (`lib/src/firehose.dart`): `tree -C`-like lines after the pty's
  `onlcr`: box-drawing indentation, bold blue directories, green
  executables, CRLF; ~45 bytes per line, from `Random(42)`.
  `--dart-define=FIREHOSE_ASCII=true` draws the indentation in ASCII, to
  isolate the cost of box-drawing glyphs.
- **Feed:** a producer isolate posts 4 KiB chunks (a Linux pty read) to the
  UI isolate with a 256 KiB acknowledgement window (flutter_pty2 3.0.0's
  `outputWindowBytes`) at 7 MB/s by default, about what `tree -C` produced
  over 570,000 files on the maintainer's machine (2026-11-12). Each chunk
  is one `writeBytes`.
- **Configurations** (`--configs`, all three by default): `no view` (the
  controller alone, the floor), `blank` (the controller, plus a widget of
  the view's size that only fills a rectangle, repainted at the view's
  flood cadence: what a Flutter frame costs on this machine with no
  terminal in it) and `view` (`VtTerminalView`, 200 × 60, JetBrains Mono
  12 px, atlas path). On Linux the UI isolate runs on the platform thread,
  which also presents every frame through GTK, so `blank` is the per-frame
  floor no terminal widget can go under; `view` minus `blank` is the
  view's own cost. `blank` and `view` run once per `VtFloodPacing` policy
  (`--pacing`, default `smooth,balanced`); `blank` repaints with
  the same vsync pacing as the view's seams.
- **Reported:** wall time, process CPU (`/proc/self/stat`) and CPU per
  thread name (`/proc/self/task/*/stat`), frames and build/raster time per
  frame (`FrameTiming`), frame interval percentiles, RSS at start, peak
  (sampled every 50 ms) and end. RSS includes the harness's copies of the
  stream (three of 40 MB in the first run). `ui thread ms` is the main
  thread's CPU (UI isolate plus GTK), and `ui ms/frame over no view` is
  that minus the same run's `no view`, per frame. The `FIREHOSE_ENV` line
  adds `window px` (what the embedder presents each frame) and `display`
  (`x11` or `wayland`: on X11, Flutter's Linux embedder copies every frame
  through the CPU, `fl_view_renderer.cc` at the pinned engine) and
  `refresh Hz` (`display.refreshRate`; 0 under Xvfb, read as 60). Cadence:
  `frame gap jitter ms` is the standard deviation of the gaps between
  frame starts, `frame gap irregular %` the share of gaps that are not the
  median gap's whole number of vsyncs (the jumps a viewer sees), and
  `present gap ms p10/p50/p90` the gaps between raster finishes.
- **Harness cost:** the producer isolate (a `DartWorker` thread), its
  1 ms pacing timer (the `dart:io EventHandler` thread) and the message
  hop to the UI isolate are the harness's, in every configuration. A Dart
  CPU profile of `no view` (2026-11-12) puts 66 % of the UI isolate's time
  in `ghostty_terminal_vt_write` and the rest in the harness's port and
  stream handling; `VtTerminalController.writeBytes` adds under 0.1 ms
  per MB to the parser.

### Results (2026-11-12)

Ryzen 5 3600 (6 cores), Debian 13, Xvfb with Mesa llvmpipe (no GPU: the
`llvmpipe-#` threads are the software GPU and would not exist, as CPU, on
real hardware), Impeller (OpenGL ES), DPR 1, Flutter 3.47.9 profile build.
40 MB at 7 MB/s, three runs each.

| | before | after |
|---|---:|---:|
| process CPU, ms per MB (view) | 457–473 | 154–217 |
| the same without llvmpipe | ~103 | 32–41 |
| frames in 5.8 s | 177–181 | 56–88 |
| UI thread CPU, s | 1.86–1.88 | 0.76–0.97 |
| raster thread CPU, s | 1.73–1.79 | 0.22–0.34 |
| build per frame, ms | 3.0 | 1.5 |
| no view (floor), ms per MB | 16 | 16 |
| throughput with the view at `--rate 0`, MB/s | 25 | 49 |

"Before" is ghostty_dart_flutter 0.1.0; "after" adds box drawing in the
glyph atlas (ADR 0012, amendment 2026-11-12: raster-thread CPU per frame
9.8 → 4.3 ms, the ASCII stream's cost) and the flood frame rate (ADR 0011,
amendment 2026-11-12: about 30 fps while every row is replaced each frame).
For reference, raw `VtTerminal.write` of the same stream in AOT parses
212 MB/s in 4 KiB chunks, 5 ms of CPU per MB. On this machine the flood
paints every 50–80 ms instead of ~33 ms, because GTK presents each llvmpipe
frame on the UI thread; a run on a real GPU, and at 120/144 Hz, is still to
be recorded.

### Results, second round (2026-11-12)

Same machine and stream, DPR 2 (`GDK_SCALE=2`, window 3600 × 2200 px), Xvfb
(`display: x11`). Llvmpipe limits this machine to 8–20 frames a second
whatever the view does, so the frame-rate change below cannot show here;
what can is the cost per frame and per write:

| | `blank` | `view` |
|---|---:|---:|
| UI thread per frame over `no view`, ms | 15.7–17.1 | 17.0–18.3 |
| Dart (UI isolate) per frame, from a CPU profile, ms | — | 0.7–1.9 |

Nearly all the UI thread's cost per frame is the embedder presenting the
frame, which a blank frame pays too; the view adds 1–2 ms. In the demo app
(real shell, flutter_pty2, focused view, 64 MB at 10.2 MB/s, line by line),
the Dart profile of the UI isolate showed the controller notifying the
view's listeners on every write while a slow frame was pending (126 ms per
64 MB, plus 38 ms reading the grid size on every write); after this round
9–14 ms and 1–2 ms. Of what remains per write, `ghostty_terminal_vt_write` is
~4 ms per MB and flutter_pty2's per-read acknowledgement another ~4 ms per
MB (`pty_session_ack_output` wakes its reactor with a pipe write on every
call). ADR 0011's amendment "frame cost and sustained floods" has the
details.

### Results, vsync-aligned flood pacing (2026-11-12)

Same machine, Xvfb + llvmpipe, DPR 1 (window 1800 × 1100 px), 40 MB at
7 MB/s, three runs per policy. `before` is the wall-clock timer (25 ms, then
60 ms after a second); the policies are ADR 0011's amendment "vsync-aligned
flood pacing". Ranges over runs:

| | frames | gap p50, ms | jitter, ms | irregular % | ms/MB without llvmpipe |
|---|---:|---:|---:|---:|---:|
| view, before | 38–49 | 127–161 | 32–53 | 65–96 | 27–32 |
| view, smooth | 88–154 | 33–53 | 15–35 | 31–74 | 42–60 |
| view, balanced | 86–104 | 56–66 | 10–28 | 29–78 | 41–47 |
| view, efficient (removed) | 62–90 | 66–87 | 13–48 | 19–79 | 34–42 |
| blank, balanced | 92–167 | 33–61 | 4–33 | 1–89 | 34–49 |

Here a view frame does not fit in a 33 ms period (software raster, then
GTK's present on the UI thread), so the policies converge near 15 fps; the
`blank` runs (4 of 6 at ≤ 15 % irregular gaps, p50 33.3 ms) show the
cadence when frames fit. The numbers that decide the default come from a
real GPU (next section).

### Results, flood pacing on a real GPU (2026-11-12)

The maintainer's machine: CachyOS, Wayland, AMD GPU, 60 Hz monitor, window
3600 × 2200 px, the `view` configuration above, 40 MB at 7 MB/s:

| policy | frame rate | frame gaps, ms | irregular gaps | CPU, ms/MB |
|---|---:|---|---:|---:|
| smooth (default) | 60 fps | 16 / 16.8 / 17.2 (p10/p50/p90) | 1–3 % | 118 |
| balanced | 30 fps | 33 | 12–16 % | 74–80 |
| efficient (removed) | 20 fps | 35 / 50 / 67, alternating | 44–50 % | 57–61 |

With a GPU every view frame fits in a vsync, so `smooth` and `balanced`
paint on their vsyncs. `efficient` (every third vsync) missed about every
third due vsync, so its gaps alternated between 50 and 67 ms. It was
removed, and `smooth` became the default (ADR 0011, amendment "real-GPU
pacing"). To reproduce:

```sh
mise run bench:firehose -- --configs "no view,blank,view" --pacing smooth,balanced --runs 3
```

## Attribution benchmark (where the CPU of a flood goes)

The firehose benchmark feeds the controller from an isolate of its own
process. The attribution benchmark runs the stream the way an app such as
vtterm gets it: a **real pty child** writes it through flutter_pty2, and
the same 65 MB go through four cumulative layers, so each layer's cost is
the difference to the one below. `benchmarks/widget/lib/attribution_main.dart`
prints one `ATTRIBUTION {json}` line per run and a markdown table per
variant.

### Run it

Linux only (it reads `/proc`), on a display; about 25 minutes with the
defaults (6 variants and the fork, 3 runs each):

```sh
mise run bench:attribution                                  # everything
mise run bench:attribution -- --pty upstream --variants impeller:2:1800x1100 --runs 1
mise run bench:attribution:profile -- --layer view          # Dart CPU profile mid-flood
mise run bench:attribution:profile -- --layer blank --perf  # plus perf of the main thread
xvfb-run -a -s "-screen 0 3840x2400x24" mise run bench:attribution   # headless
```

### Methodology

- **Child:** `tool/paced_cat.dart` writes the fixture (`tool/attribution_fixture.dart`:
  the firehose stream with LF line ends, the pty's `onlcr` adds the CRs) at
  7 MB/s in 4 KiB writes; `--rate 0` uses plain `cat`. The line discipline
  hands a reader each line as soon as it is written, so a fast reader gets
  one message per few lines (~245 bytes per message with flutter_pty2
  3.0.0, ~500 with the fork), as with the real `tree`, which writes one
  line at a time (stdio is line-buffered on a tty).
- **Layers:** `pty` (flutter_pty2 reads and acknowledges, bytes dropped),
  `parser` (plus `VtTerminalController.writeBytes`, no view), `blank` (plus
  a full-window widget that only fills a rectangle, repainted at the view's
  flood cadence, per `VtFloodPacing`) and `view` (a full-window
  `VtTerminalView`, JetBrains Mono 14 px like vtterm). The grid is the one
  a full-window view gets.
- **Variants** (`--variants renderer:GDK_SCALE:window[:options]`): Impeller
  or Skia (`FLUTTER_ENGINE_SWITCH_1=enable-impeller=false`, read by the
  Linux embedder in profile builds, `fl_engine.cc` and
  `shell/platform/common/engine_switches.cc` at the pinned engine), the
  device pixel ratio, the window size (`BENCH_WINDOW_SIZE`, read by the
  benchmark's runner), `x11`/`wayland` (`GDK_BACKEND`) and `uithread`
  (`BENCH_UI_THREAD=separate`: the UI isolate on its own thread,
  `FL_UI_THREAD_POLICY_RUN_ON_SEPARATE_THREAD`, instead of GTK's).
- **pty package:** `--pty both` (default) also builds against the
  maintainer's flutter_pty2 fork at commit `f2515818` (batched reads,
  SoFluffyOS/flutter_pty2#3) through a temporary root
  `pubspec_overrides.yaml`; the task checks that only flutter_pty2's lock
  entry changes and restores `pubspec.lock` on exit. The fork runs the
  first variant only.
- **Reported:** process CPU per MB and per thread group: `main` (GTK and,
  by default, the UI isolate), `raster`, `gpu driver` (Mesa/llvmpipe
  worker threads), `dart workers`, and `other`, which is mostly
  flutter_pty2's reader thread (it exits with the session, so it is
  counted as the process total minus the live threads). The increment
  table gives each layer's difference per MB and, for the painting layers,
  per frame (comparable across machines that draw different frame rates).
  The layers are not strictly additive: when the UI thread is busy, the
  reader batches more per message and the pty layer gets cheaper.

### Results on the benchmark VM (2026-11-12, Xvfb + llvmpipe)

Ryzen 5 3600 VM (6 vCPUs, Debian 13 cloud kernel), Flutter 3.47.9,
Xvfb (X11) with llvmpipe, so the painting layers are dominated by the
software GPU and are not representative of a desktop; the pty and parser
layers are, except that cross-CPU wake-ups cost more in a VM. 65 MB at
7 MB/s, 3 runs, window 3600 × 2200 px (DPR 2), grid 211 × 59:

| layer, ms/MB | flutter_pty2 3.0.0 | fork `f2515818` |
|---|---:|---:|
| pty (L0) | 190 (main 82, reader 108) | 91 (main 26, reader 65) |
| parser + controller (L1 - L0) | 4.6 | 4.6 |
| Flutter frame (L2 - L1), smooth | 129 (llvmpipe) | 209 (llvmpipe) |
| widget (L3 - L2), smooth | 48 (llvmpipe) | 66 (llvmpipe) |

A flutter_pty2 experiment (not in the fork): sleeping 0.5 ms in the reader
after each read that returned data, so a fast writer fills the line
discipline before the next read (Kitty's `input_delay`, 3 ms by default),
took the fork's pty layer from 88 to 14 ms/MB and the parser layer from 98
to 20 ms/MB (1 ms: 11.5 and 17.4; 2 ms: 7.5 and 14.0; 2 runs each).

Under llvmpipe a blank Flutter frame costs 81–98 ms of CPU at 3600 × 2200 px
and 27 ms at 1800 × 1100 px (DPR 1, or DPR 2 in a quarter window): the
present scales with the window's pixels. The numbers for a real GPU come
from running `mise run bench:attribution` on a desktop.
