# 0012. Glyph atlas for grid text (`drawRawAtlas`)

**Status:** Accepted (2026-11-10), amended 2026-11-11 (cache budget and atlas memory, see the amendment at the end). Proposed the same day after a spike; production design and measurements of wave B below. Plan run: `.claude/plan-runs/20261110-glyph-atlas/` (research `investigacion/A-research.md`, spike `resultados/A.md`, production `resultados/B.md`). Amends ADR 0011 "Rendering (v1)" and its 2026-11-10 "render performance" amendment. **Superseded in part by [ADR 0015](0015-web-backend.md) (2026-12-24): the package also runs on the web.**

## Context
- After ADR 0011's render-performance amendment the widget won idle, scroll, 3 dirty rows and cache replay against xterm 4.0.0, but lost whenever rows held *new* text: a full 200 × 60 screen of new styled text cost 32.30 ms write + UI (xterm 4.0.0: 21.58) and the htop-like screen 33.32 (19.63) on the benchmark VM (DPR 2, Impeller on llvmpipe, `benchmarks/README.md`). 3 dirty rows cost 2.49 ms against the 1 ms target.
- Probes of the fresh frame: ~28 ms of the ~31 ms spent in `RenderTerminal._pullFrame` was recording rows, almost all of it `ui.Paragraph` build + layout (one paragraph per row, ~0.45 ms per 200-column row). The paragraph API cannot get cheaper per row, and caching rows does not help content that is new.
- xterm 4.0.0 avoids layout by caching one paragraph per (character, colours, flags) and calling `drawParagraph` per cell. A glyph atlas does the same with less per-cell work: one `drawRawAtlas` per row with one transform, source rect and colour per glyph, no layout.
- `Canvas.drawRawAtlas` exists on every renderer we target (Impeller, Skia, CanvasKit, skwasm; sources in the research note). No open issue blocks our use (sprites on whole device pixels, no colour filter, at most one row of sprites per call).
- Text rasterisers adjust glyph coverage to the text colour's luminance: Impeller on Linux and Windows raises coverage to `1 + 1.2·luma` in its glyph shader (`impeller/entity/contents/text_contents.cc`, `shaders/glyph_atlas.frag`), Skia does the same with its mask gamma. A white glyph tinted afterwards therefore draws dark and coloured text heavier than a paragraph would (spike: mean |Δ| 7.1 per differing channel on Impeller).

## Decision

**Public option.** `VtTerminalView.textRendering` takes `VtTextRendering.atlas` (default) or `VtTextRendering.paragraphs` (ADR 0011's row paragraphs). The paragraph path stays: as the opt-out (exact paragraph shaping, contextual forms, exact per-colour coverage, views shown under a scale transform, debugging), as the fallback for glyphs the atlas does not hold, and as the reference of the differential tests. Changing the option drops the caches like a font change.

**What goes in the atlas.** Every cell of a style run that `RowRecorder` already treats as grid-safe (narrow, single BMP code unit, `isGridSafe`, not a space), in all four faces (regular, bold, italic, bold italic). The rest keeps the paragraph path unchanged: wide characters, grapheme clusters, emoji and other non-grid-safe text (`_opCluster`), box drawing (stretched clusters), the block cursor's glyph, and any grid-safe code unit whose single-glyph advance is not one cell within half a device pixel (a glyph from a fallback font), drawn by `_drawCluster` after the row's atlas calls.

**Key.** `(code unit, faces, luminance bucket)` packed as `bucket << 18 | faces << 16 | unit`: at most 22 bits, so it is exact on the VM, on wasm and on dart2js (whose integers are doubles and whose bitwise operators work on 32 bits). Printable ASCII has a flat `Int32List` lookup (16 buckets × 4 faces × 128); everything else a map. The engine-style cache of `RowRecorder` keys by `color * 8 + faces` (arithmetic, 35 bits) for the same reason.

**Colour: luminance buckets only.** A glyph is rasterised in a grey whose luminance is the cell colour's (Rec. 709 luma, quantised to 16 levels) and drawn with `BlendMode.dstIn` and the cell colour in `colors`, so only its alpha is used. A cell colour that is exactly its bucket's grey (the default theme's foreground `#cccccc`, white, black) needs no tint: those sprites go into a second `drawRawAtlas` call of the row without `colors`, which Impeller draws with its plain texture pipeline instead of the per-sprite blend (17 % less raster time on the benchmark, see Evidence). Each bucket gets the rasteriser's own coverage for that luminance; the key space is at most 16 × glyphs × 4 faces whatever colours a program uses, and the theme's palette does not enter the key (a theme or palette change keeps the atlas). The theme's default foreground (`#cccccc` → bucket 12, grey 204) is reproduced exactly. The spike's other modes are **dropped**: white glyphs tinted with `modulate` (visibly heavier dark and coloured text) and colour-keyed glyphs (rasterised in the exact cell colour, xterm's key space). Colour-keyed matched paragraphs to ±1 and avoided the per-sprite blend on the raster thread, but its key space grows with every truecolor value (`lolcat` fills any budget) and needs the full ARGB in the key; no renderer was found where luminance is not the only colour input of glyph coverage, so it is not kept even as an option.

**Geometry.** Slots are whole device pixels: one cell plus a margin of half a cell left and right, 3/10 of a cell above and 1/8 below. Measured with the pinned JetBrains Mono over every grid-safe glyph in all four faces (DPR 1–3, 12–20 px): ink leaves the cell by up to ~0.3 cell width on either side (Greek tonos `Ύ`, italic `Ĵ`), up to 0.25 cell height above (`Ǻ`; the spike's quarter-cell top margin was borderline at 12 px, DPR 1) and never below. `glyph_atlas_test.dart` asserts that no glyph touches its slot's border, so a font change that clips is caught. A glyph is rasterised from a one-character paragraph in the grid style (same letter spacing, ligatures and `calt` off) at the same sub-pixel offset inside its slot that it has inside its cell, under `scale(devicePixelRatio)`, and drawn back with `RSTransform(scos: 1/dpr, tx: col·width − margin)` and nearest sampling: one texel per device pixel. Bilinear sampling (`FilterQuality.low`) gives the same pixels at 1:1 and blurs instead of aliasing under a scale transform, but cost ~4 % more raster time; paragraphs are re-rasterised at the final scale anyway, so a view shown scaled is the case for the paragraph path, not for a softer atlas.

**Pages and flushes.** Slots live in fixed-size pages (amended 2026-11-11: a page image is only as tall as its slot rows in use): at most 1024 × 512 device pixels and at most ⅛ of the view's cache budget (2 MiB by default), at least one slot. `slotOf` gives a new glyph the next free slot and queues it; `flush` rasterises every queued glyph at once with `Picture.toImageSync`, one new image per page that got glyphs (the page's previous image copied in first). A full page never changes again. The renderer:
- prefills printable ASCII (U+0021–007E) in the regular face and the default foreground's bucket into page 0 when a frame first needs it (once per bucket), and flushes;
- records the frame's changed rows; a row that needs a glyph that is only queued is not kept (`RowRecorder.missedGlyphs`);
- flushes once, after all rows, and records only the missed rows again.
So a page gets at most one new image per frame (the spike made one per row with misses, each a copy of the whole atlas), and at steady state there is no extra cost. The alternative, reserving each row's glyphs in a pre-pass before recording, would cost a second lookup per glyph on every frame; re-recording a missed row costs only on frames with new glyphs.

**Calls.** One `drawRawAtlas` per row, page used and tint (tinted / untinted), inside the row's cached picture, after the row's backgrounds and before clusters and decorations (ADR 0011's stacking). No `cullRect`: passing the sprites' bounds changed nothing measurable. Never one call per frame: row pictures stay content-keyed and cacheable, and skwasm's per-call sprite limit (#185995) stays irrelevant.

**Memory.** A recorded picture holds its own reference to the page image it draws, so a replaced page image stays alive while cached pictures use it. `AtlasImage` does the accounting: every cached row picture retains the page images it draws and releases them when it is disposed; a replaced image is retired and freed with its last user. `AtlasLedger` sums the bytes (4 per pixel) of every image not freed yet, live or pinned, across atlas generations of a view.
- **Budget.** `cacheBudget` (16 MiB by default) is now pictures + atlas images ≤ ¾ and paragraphs ≤ ¼ (superseded 2026-11-11: one pool, see the amendment). Eviction disposes the least recently used pictures not shown in the current frame until pictures plus the ledger fit; each eviction releases the images it pinned, so the ledger shrinks as it goes.
- **Atlas cap.** When the atlas's live pages exceed ½ of the budget and twice what they held after the generation's first frame, the next paint drops the atlas and every picture and records the screen into a new atlas. The "twice the first frame" floor keeps a screen that alone needs more than the cap from rebuilding every frame.
- **Release.** The atlas belongs to the `RowRecorder`, so everything that already drops the recorder drops it: font, size, DPR, text scaler and metrics changes, a `textRendering` change, system font changes, detach, 5 s hidden, dispose. On memory pressure the renderer keeps the visible rows as before, and drops the atlas with every picture (recording the screen again on the next frame) only if the atlas has a page that no visible row draws.

**Web.** Same path on CanvasKit and skwasm once `ghostty_dart` has its wasm backend; the key is already web-safe. Until then the package stays native-only.

## Consequences
- A screen of new text no longer lays out paragraphs. On the benchmark VM (numbers below) write + UI drops from ~33–35 ms to ~6.2–6.5 ms for a fresh full screen and the htop-like screen, about 3.3× faster than xterm 4.0.0, and 3 dirty rows from 2.5 ms to 0.92 ms (xterm 4.0.0: 19.3).
- **Raster thread on a software rasteriser: slower.** On Mesa llvmpipe the atlas costs ~1.2–1.3× the paragraph path's raster time (122–127 ms against 98–104; xterm 4.0.0: 155–160, see Evidence). It is per-sprite work, not fill (sprites shrunk to the bare cell did not change it), and it does not change with a `cullRect` or the paint's anti-aliasing; drawing exact-grey sprites untinted and nearest sampling are kept because they cut it (see Evidence). **Open question:** whether a real GPU shows the same ratio. Impeller draws the atlas with its Porter-Duff blend pipeline (`AtlasContents`), one textured quad per glyph; on a GPU that is normally cheap, but it is unmeasured. The paragraph path is one opt-out away if it matters on some device. Measure `mise run bench:widget` on a machine with a GPU before claiming anything about raster time.
- Text is drawn glyph by glyph without shaping context. Fonts whose default shaping changes a glyph by context even with `liga`/`calt` off draw the isolated form instead (seen on Impeller: JetBrains Mono's grave accent after a letter, 3 cells of a 1,920-cell screen). Ligature-free grid text is what a terminal wants; this is accepted and documented on `VtTextRendering`.
- Coverage is the platform rasteriser's for the nearest of 16 luminance levels, not the exact colour: on flutter_tester (Skia) 0.4–0.7 % of the pixels of a mixed screen differ from paragraphs by more than premultiplied rounding (±1), by at most 12 of 255 (asserted in `test/render/glyph_atlas_test.dart`); the default foreground is exact.
- A view shown under a scale transform resamples its atlas glyphs (nearest); paragraphs would be re-rasterised. Goldens captured at 1× of a DPR-2 scene show it (deltas up to 174 on glyph edges). Documented on `VtTextRendering.paragraphs`.
- **Cache replay is slower than with paragraphs on the benchmark's synthetic streams** (resolved by the amendment of 2026-11-11: 3.14 ms, paragraphs 3.16). Their random 16/256/truecolor words in four faces use ~13 luminance buckets, 1,222 slots, 4 pages (7.8 MiB at DPR 2), which leaves the 480-row replay cycle (8 screens × 60 rows) less than the ¾ share it needs, so part of it is recorded again each frame (still about 3.5× faster than xterm 4.0.0, see Evidence). Atlas-row pictures are estimated by what their display list stores (`RowContent.estimatedAtlasBytes`, ~64 bytes per glyph instead of the paragraph path's 96), so the budget is not overcharged; the budget stays 16 MiB (it is not a `VtTerminalView` parameter yet; exposing it is a follow-up), and an app that replays many heavily styled screens can use paragraphs. A shell session uses one or two pages.
- More GPU memory per view (a few MiB of atlas pages, counted in the budget) and a second text path to keep correct; the differential tests (atlas against paragraphs, warm caches against a cold renderer on both paths) and goldens of both paths guard it.

## Evidence
All on the benchmark VM (AMD Ryzen 5 3600, 6 vCPUs, no GPU; Xvfb 3840 × 2400, Mesa llvmpipe; Flutter 3.47.9, Impeller OpenGL ES; DPR 2; 200 × 60 cells, JetBrains Mono 12 px; profile mode).

**Full benchmark** (`GDK_SCALE=2 xvfb-run -a -s '-screen 0 3840x2400x24' mise run bench:widget`, final code, 2026-11-10, 3 passes × 300 frames, 900/900 frames in every run; table in `benchmarks/README.md`). Write + UI average / raster average, ms:

| Scenario | atlas (default) | paragraphs | xterm 4.0.0 | xterm2 5.4.0 |
|---|---|---|---|---|
| idle | 0.14 / 122.2 | 0.15 / 103.4 | 0.16 / 155.2 | 0.15 / 137.7 |
| 3 dirty rows | 0.92 / 126.1 | 2.49 / 97.7 | 19.31 / 157.0 | 24.83 / 146.5 |
| full screen, fresh | 6.52 / 125.4 | 32.70 / 98.3 | 21.84 / 159.9 | 26.88 / 148.0 |
| scroll (cat) | 1.23 / 106.2 | 1.90 / 103.3 | 6.02 / 77.5 | 6.91 / 82.4 |
| htop-like (20 % of cells) | 6.19 / 126.8 | 35.43 / 98.1 | 20.51 / 158.3 | 24.61 / 148.0 |
| full screen, warm (cache replay) | 5.94 / 127.0 | 3.27 / 99.6 | 20.85 / 157.7 | 25.54 / 146.4 |

An earlier full run the same day (before the asymmetric margins and the atlas picture estimate) gave the same picture: atlas fresh 5.50, htop 5.40, 3 rows 0.88, replay 5.62 (paragraphs 2.81), raster 107–129 ms.

**Raster mitigations** (temporary probe on the same streams, `FrameTiming`, 150 frames after 32 warm-up, same run, ms of raster time; UI unchanged within noise):
- probe 1 (one pass): bilinear sampling with `cullRect` 158.3 / 159.2 / 151.9 / 151.3 (fresh / htop / idle / 3 rows); without `cullRect` 159.0 / 158.4 / 151.4 / 150.2 (no effect: dropped); `isAntiAlias = false` 160.1 / 158.9 / 150.9 / 150.4 (no effect); nearest sampling 153.9 / 151.5 / 146.8 / 145.1 (−4 %: kept); paragraphs 95.7 / 108.6 / 102.7 / 102.6.
- probe 2 (two passes for fresh and htop): atlas 159.5 and 152.6 / 159.6 and 161.1; exact-grey sprites untinted 132.3 and 132.1 / 132.8 and 134.2 (−17 %: kept); untinted + nearest 126.9 and 125.8 / 126.4 and 126.1; idle 151.7 → 130.2 → 125.0; paragraphs 94.1–98.5.
- The spike's margin experiment (sprites shrunk to the cell: unchanged) still says per-sprite, not per-pixel, cost.

**Pixels.** `test:grid-pixels` on Impeller (`xvfb-run -a mise run test:grid-pixels`): 24 of 24 cases (4 DPRs × 3 sizes × both paths) 0 px off the grid, 0 px drift at column 199. flutter_tester (Skia), 40 × 8 mixed screens with truecolor, 8 screens: pixels differing from paragraphs by more than 1: 0.73 % (DPR 1), 0.58 % (1.5), 0.44 % (2), max |Δ| 12. Goldens: the paragraph golden of the 200 × 60 screen is identical to the old one; the atlas goldens at 1:1 differ by rounding (mixed screen 3.7 % of pixels, max 18, mean 1.1; screenshot 0.9 %, max 19); goldens captured at 1× from a DPR-2 scene differ on glyph edges by up to 174 (nearest resampling), invisible at a glance.

**Atlas size.** Bench streams at DPR 2: 1,222 slots, 4 pages of 396 slots (1.99 MiB each), steady from the setup screen on; the replay cycle then keeps ~310 of 480 row pictures.

**Spike numbers** (wave A, `resultados/A.md`): fresh 32.5 → 5.2 ms, htop 34.2 → 4.7, 3 rows 2.5 → 0.80 write + UI; recording a fresh frame 27.6 → 1.7 ms (`_pullFrame` probes).

## Amendment 2026-11-11: cache budget, atlas memory and the write p99

Plan run: `.claude/plan-runs/20261110-glyph-atlas/resultados/C.md`. Measured on the benchmark VM above.

**Cache replay: cause.** A temporary probe (flutter_tester, the benchmark's streams and setup: 200 × 60, DPR 2, JetBrains Mono 12 px, 32 warm-up + 64 measured frames, renderer debug counters plus `Picture.approximateBytesUsed`) showed that the replay regression was total, not partial: with the atlas the 8-screen cycle got **0 picture hits per frame, 60 recordings and 60 evictions per frame**, with 310 pictures cached (paragraphs: 60 hits, 0 recordings, 493 pictures). Least-recently-used eviction of a cycle longer than the cache always evicts the row needed next. Three accounting choices made the cycle not fit:
- the atlas held 8.16 MB in four full 2 MiB page images, although the fourth page held 34 of its 396 slots;
- atlas-row pictures were estimated at 14.3 KB (`RowContent.estimatedAtlasBytes`, 64 bytes per glyph plus 256 per call) while their display lists hold 8.5 KB, and 6,000 cached rows measured 8.8–9.3 KiB of RSS per row (paragraph rows: 25.5 KB estimated; their memory sits in the paragraphs, not the display list);
- pictures and atlas shared a fixed ¾ of the budget (12 MiB) while the ¼ reserved for paragraphs stayed empty on the atlas path (row paragraphs are not cached; only clusters are).

**Decision.**
- **Page images grow by slot rows.** A page image is as tall as its slot rows in use (`GlyphAtlas.imageHeight`), so the last, partly filled page costs what it holds. Free: a page is re-rasterised into a new image whenever it gets glyphs anyway. Bench streams: 8.16 → 6.31 MB.
- **Atlas-row pictures are counted by their display list:** `Picture.approximateBytesUsed` plus `RowContent.atlasOverheadBytes` (1 KiB for the content, 96 bytes per cluster character drawn as a paragraph). 9.3 KiB per bench row, within the measured RSS. The paragraph path keeps its RSS-calibrated estimate.
- **One pool.** Pictures + atlas images + paragraphs ≤ `cacheBudget`, paragraphs alone ≤ ¼ (their cache trims itself). The total bound per view is unchanged (16 MiB by default, plus the pictures shown in the current frame and the atlas images they draw); the share the atlas path left idle is now usable by pictures.
- **`VtTerminalView.cacheBudget`** (additive, default `VtTerminalView.defaultCacheBudget` = 16 MiB), for apps that replay more screens or run many small views. The default had to be fixed too, and is.
- After the fix the same probe gives 60 hits and 0 recordings per frame for the replay on both paths (atlas: 541 pictures, 5.2 MB of pictures + 6.5 MB of atlas images including superseded ones), and `glyph_atlas_test.dart` replays a bench-like 8-screen cycle (it records all 480 rows per cycle with the previous accounting).

**Rejected.**
- *Fewer luminance buckets.* Fewer slots, but the default foreground `#cccccc` is exact (and drawn untinted, −17 % raster) only because 204 = 12 × 17 is one of the 16 levels; 8 levels lose it, and 6 or 11 levels coarsen every other colour's coverage. Not needed once the accounting was right.
- *A separate atlas allowance on top of the budget.* It would raise the per-view bound; the single pool fixes the case inside the same 16 MiB.
- *Another eviction policy.* A scan-resistant policy only helps a cycle that does not fit; LRU stays (it is right for scrolling back and forth). A cycle larger than the budget still gets no hits: raise `cacheBudget`.

**Write p99 on fresh screens: cause, no code change.** The write (`controller.writeBytes`, outside the frame) had p99 4.4 ms with the atlas against 0.5 ms with paragraphs, but the paragraph path's cache replay had 3.6 ms too. A temporary probe in the benchmark harness (a `Timeline` span around each write plus the thread's `/proc/thread-self/schedstat` run-queue delay; one pass, fresh and replay, both paths) showed:
- no GC event on the UI thread inside any write (scavenges and old-generation work happen inside frames or in `NotifyIdle`); the slow writes take the same CPU as the others;
- the slow writes are **run-queue waits**: 8.8 ms wall with 8.4 ms waiting for a CPU, 8.4/8.0, 5.4/5.1, 4.4/4.0;
- with the atlas the write starts ~98 ms into the raster thread's 125 ms frame (median), inside `FlutterCompositorPresentLayers`, where Mesa's llvmpipe rasterises with one thread per CPU; with paragraphs it starts 0.2 ms into it (encoding, one thread). A short UI frame shifts the bench loop's phase against the software rasteriser; the paragraph path's replay (short UI frames too) lands in the same phase and spikes the same way;
- with llvmpipe limited to 3 threads (`LP_NUM_THREADS=3`, same probe) the atlas write p99 is 0.62 ms and the paragraph path's 0.70.
So the write itself did not get slower: on a VM whose software rasteriser saturates every CPU, the write gets pre-empted. Nothing in the widget allocates or runs during the write, so there is nothing to fix there; reusing typed buffers would not change it. The benchmark keeps measuring wall time (that is what an app sees), and its README explains the spikes.

**Full benchmark after the amendment** (`GDK_SCALE=2 xvfb-run -a -s '-screen 0 3840x2400x24' mise run bench:widget`, 2026-11-11, 3 passes × 300 frames, all frames recorded, 74 tests passed). Before = the same command on the unfixed code the same morning. Write + UI average ms (write p99), atlas path:

| Scenario | before | after | paragraphs (after) | xterm 4.0.0 (after) |
|---|---|---|---|---|
| idle | 0.13 | 0.14 | 0.14 | 0.15 |
| 3 dirty rows | 0.80 (0.11) | 0.88 (0.11) | 2.48 | 19.94 |
| full screen, fresh | 5.97 (4.38) | 6.39 (3.54) | 33.13 (0.49) | 22.52 |
| scroll (cat) | 1.14 (0.10) | 1.24 (1.48) | 1.84 (3.52) | 6.42 |
| htop-like | 5.59 (2.55) | 6.15 (1.17) | 35.13 | 21.15 |
| cache replay | 5.97 (4.35) | **3.14** (4.36) | 3.16 (2.59) | 21.84 |

Raster averages unchanged (atlas 122–126 ms, paragraphs 98–102). The other scenarios move within the run-to-run spread of this VM (the fresh screen measured 5.50–6.52 across the runs of 2026-11-10 and 2026-11-11). `test:grid-pixels`: 24 of 24 cases 0 px.

**Memory bound.** Per view: row pictures + atlas images (live and superseded ones still drawn) + cached paragraphs ≤ `cacheBudget` (16 MiB by default), paragraphs alone ≤ ¼ of it, plus whatever the current frame shows (its pictures and the atlas images they draw are never evicted). The atlas is rebuilt from the screen once its live pages pass ½ of the budget (and twice its first frame). Not counted: the engine's own caches (Impeller's glyph atlas for paragraphs, GPU copies of images where the platform keeps them).

## Amendment 2026-11-11: raster time on a GPU (indicative)

The open question under Consequences is answered for one GPU. `bench-widget.yml` ran `bench:widget` (3 passes × 300 frames) and `test:grid-pixels` on a GitHub-hosted `macos-latest` runner: Apple M1 (virtual), macOS 26.7.2, Impeller on Metal, DPR 1.0, a 1024 × 642 window, so JetBrains Mono at **7 px** (`--font-size=7`; still 200 × 60 cells, so the per-cell work is the same; the pixel counts are not, so do not compare these milliseconds with the VM's). The GPU is virtualised and shared, so the numbers are indicative. Run 42996476721, commit 38f1ac0.

Raster average, ms (atlas / paragraphs / xterm 4.0.0 / xterm2 5.4.0):

| Scenario | atlas | paragraphs | xterm 4.0.0 | xterm2 5.4.0 |
|---|---:|---:|---:|---:|
| idle | 1.94 | 5.93 | 25.04 | 19.49 |
| 3 dirty rows | 1.98 | 4.23 | 29.48 | 22.20 |
| full screen, fresh | 1.89 | 5.55 | 26.45 | 23.82 |
| scroll (cat) | 0.91 | 1.45 | 7.03 | 6.84 |
| htop-like | 1.79 | 5.83 | 24.26 | 22.74 |
| cache replay | 1.72 | 4.20 | 26.79 | 22.12 |

On this GPU the atlas path rasterises **2–3× faster than paragraphs** and 10–14× faster than the xterm widgets, the opposite of the software rasteriser's ratio. The software-raster cost above is a property of llvmpipe, not of the atlas. Write + UI averages there (atlas / paragraphs / xterm 4.0.0): fresh 5.16 / 32.54 / 21.98, htop-like 4.67 / 34.66 / 17.93, 3 dirty rows 1.05 / 2.77 / 21.64, scroll 1.67 / 2.29 / 4.06, replay 2.98 / 2.81 / 21.29. Write p99 for a fresh screen: 1.16 ms atlas, 0.88 paragraphs. `test:grid-pixels` on Metal: 24 of 24 cases at 0 px, both text paths. A run on a dedicated GPU (desktop or phone) is still welcome.

## Amendment 2026-11-12: box drawing in the atlas

**Context.** A program that floods the terminal with `tree -C` output (the maintainer's report: 570,000 files, vtterm at ~190 % CPU where Kitty uses ~66 %) draws mostly box-drawing indentation (`│   ├── `). Box drawing was a cluster (`_opCluster`) drawn as its own paragraph per cell, stretched to the cell and clipped to it (`save`, `clipRect`, `translate`, `scale`, `drawParagraph`, `restore`), so a tree row cost a clipped text draw per box character. The firehose benchmark (`mise run bench:firehose`, 40 MB at 7 MB/s, 200 × 60, Xvfb + llvmpipe, Ryzen 5 3600) measured 3.0 ms of build per frame and 9.8 ms of raster-thread CPU per frame for the tree stream, against 1.4 ms and 4.4 ms for the same stream drawn with ASCII indentation (`--dart-define=FIREHOSE_ASCII=true`).

**Decision.** Narrow box-drawing and block-element characters (U+2500–259F, `GlyphAtlas.stretches`) get atlas slots like grid-safe glyphs. Their glyph is laid out without the grid letter spacing (the `unspaced` face bit, as the paragraph path does) and rasterised into the slot stretched horizontally to the cell and clipped to it, so the slot margins stay empty and the sprite needs no clip when drawn. The row content is unchanged (box drawing is still an `_opCluster`, so content keys, the paragraph path and the cursor's glyph are untouched); with an atlas, `RowRecorder` draws those clusters as sprites in the row's `drawRawAtlas` and skips their paragraphs. A box glyph with no advance falls back to the paragraph path. The key space grows by at most 160 code units × 4 faces × 16 buckets.

**Result** (same benchmark): build 3.0 → 1.8 ms per frame, raster-thread CPU 9.8 → 4.3 ms per frame (the ASCII stream's cost). `test:flutter` passes; the goldens changed by at most 1 level per channel except one `─` in `wide_and_emoji.png`, whose antialiased edge moved by half a pixel (8 pixels, 72 levels); the seam and row-join pixel tests (`grid_pixel_test.dart`) pass unchanged. Wide box characters (an East Asian ambiguous width set to wide) stay paragraphs.

## Amendment (2026-12-25, `VtTerminalView.zoom`)

**Context.** Under a scale transform the atlas glyphs were resampled with nearest (Consequences, above), so a pinch zoom in an `InteractiveViewer`, normal on a phone, showed jagged text (issue #66). `paragraphs` is sharp but lays out every new row.

**Decision.**

1. **The app says the scale**: `VtTerminalView.zoom` (1 by default). The view cannot see it change: it is repaint-isolated, so an ancestor's transform moves its layer without painting it, and polling the transform every frame would cost every app for the few that zoom. The app sets it when the gesture ends.
2. The atlas rasterises at device pixel ratio × zoom. The grid, the metrics and every rectangle stay as they are. With `zoom` other than 1 the sprites are sampled with `FilterQuality.low`, because cells no longer start on whole pixels; at 1 nothing changes.
3. When printable ASCII alone would take the atlas's half of the cache budget (a cell of about 60 × 125 pixels with the default budget), the view uses paragraphs until the zoom goes down: few cells are on screen then, and the engine draws them sharp.

**Evidence** (flutter_tester, JetBrains Mono 13 px, mean difference per channel with paragraphs shown at the same scale, 0–255):

| Device pixel ratio, scale | atlas before | atlas with `zoom` |
|---|---:|---:|
| 2, 2 | 5.17 | 0.00 |
| 2, 2.5 | 4.18 | 0.35 |
| 2, 1.73 | 4.84 | 1.45 |
| 1, 1.73 | 7.50 | 2.90 |
| 2, 0.6 | 4.81 | 1.66 |

At fractional scales box drawing shows faint seams between cells, as the paragraph path does. On the phone of ADR 0011's evidence, flings at 1.7× with `zoom` cost the same as at 1× (raster p50 2.9 ms both, p90 3.9 and 3.6).
