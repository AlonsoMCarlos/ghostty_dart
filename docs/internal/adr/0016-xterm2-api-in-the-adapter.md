# 0016. The adapter also offers xterm2's API, as additions

**Status:** Accepted (2026-12-25). Amends ADR 0004 ("the public API of `xterm` 4.0.0 (not forks)") and ADR 0013. Issue [#66](https://github.com/AlonsoMCarlos/ghostty_dart/issues/66), part B.

## Context
- [`xterm2`](https://pub.dev/packages/xterm2) is the maintained fork of `xterm` 4.0.0. Its API is xterm's plus many members, and apps that left xterm use them.
- Compared by the analyzer (xterm2 5.6.0 with xterm2_core 1.1.0, 2026-12-25): xterm2 has 1773 symbols and members, xterm 4.0.0 has 1127. Before this ADR the adapter lacked 48 symbols and 336 members of the symbols it has, and 37 signatures differed. Most of the gap is emulator internals: methods its Dart parser calls, buffer mutators, key encoders.
- Where both packages have a member, some defaults and behaviours differ (`TerminalController.pointerInputs`, `Terminal.paste`).

## Decision
**One package, additive members.** `ghostty_dart_xterm` gains xterm2's members with xterm2's names and types. A separate package would hold the same `Terminal` under another name. Nothing of xterm 4.0.0 changes: where the two differ, 4.0.0 wins, and the difference is a ⚠️ row. An abstract member is never added to a type that apps implement (`TerminalState`), because it would break them.

**Evidence.** `tool/xterm_compat` takes a second reference: a pinned snapshot of xterm2, its own status file (`status-xterm2.json`, which inherits `status.json`) and a generated `COMPATIBILITY_XTERM2.md`, all checked by `compat:check`. It is a file of its own because a reader migrates from one of the two.

**Scope.** The app-facing API, member by member. What is left (❌ in the table) is `zmodem.dart`, a separate decision (ADR 0013). Emulator internals stay 🚫, as in ADR 0004.

**Clipboard.** `onClipboardStore` and `onClipboardQuery` sit on libghostty-vt's clipboard effects. The engine wants a read answered before its callback returns, while xterm2's query may return a `Future`. The engine answers each OSC 52 read with exactly one chunk, in order, so for a `Future` the adapter drops the engine's empty answer and sends its own when the text comes. It takes that answer in the engine's own write callback: the controller queues output until the write is over, and in the queue nothing tells which reply answers which read. Kitty's OSC 5522 has no late answer: a `Future` refuses it. Without a callback nothing is read or written, and a read is never remembered as granted. xterm2's view installs a callback that writes to the system clipboard while it is focused; ours does not, because output must not change an app's clipboard unless the app asked for it, and xterm 4.0.0 never did.

**`isPasteSafe` is xterm2's rule, not libghostty-vt's.** The engine's check only looks for line terminators and the end marker of a bracketed paste, so it accepts other control characters, such as Ctrl+C (checked with 1.1.0). An app that relied on xterm2's answer must not get a weaker one.

**Copy and paste.** `onCopy` and `onPaste` replace the view's actions. For that, `VtTerminalView`'s copy and paste actions become overridable by an ancestor `Actions`, as `EditableText`'s are.

**Geometry.** `renderTerminal` returns `TerminalViewGeometry`, a small class with the members of xterm2's `RenderTerminal` that relate cells and positions. The render object itself stays private.

**`scrollController`.** libghostty-vt owns the scrollback, so the controller gets a `ScrollPosition` whose extent is the scrollback and whose value follows the viewport; moving it scrolls the terminal to the nearest row. It has its own `ScrollContext` instead of a `Scrollable` around the view, whose gestures would compete with the view's. A user's scroll is reported as a jump. This exists only while the app passes a controller.

**Search.** `Terminal.search` reads every row's text in one call and looks at cells only in the lines that match, so 20,000 lines take under 0.1 s (by cells, 0.7 s; both in a debug build). The adapter joins wrapped rows itself, by the lower row's mark: the engine's `unwrap` goes by the upper row's, and the two disagree after an erase.

**Search highlights change the colour of the text**, which an overlay cannot do. The widget gained that (ADR 0011, amendment of 2026-12-25) instead of the adapter painting anything.

**The mouse.** `shiftOverridesMouseReporting`, `dragOverridesMouseReporting` and `onHyperlinkTap` decide in the view's report filter who gets a press. A drag can only be told from a click when the button goes up, so with `dragOverridesMouseReporting` the press is kept back and a click is reported whole, press and release, at its end. The address of a link comes from the program: the view opens nothing by itself.

**No paint extension.** xterm2's `paintExtension` calls the app for every cell of every frame. This renderer is fast because it does not visit the cells of a row that did not change. An app paints over the view with `renderTerminal`.

**`buffer.lines.evictedCount` is not offered.** Apps use it to keep a reader's place while old lines go. The engine does that itself, an anchor (`buffer.createAnchor`) follows its cell, and the engine does not say how many lines it dropped.

## Consequences
- Apps on xterm2 can move too, but with more edits than from xterm: `COMPATIBILITY_XTERM2.md` says which.
- The adapter's public API is larger, and a new xterm2 release means a new snapshot and a review of what changed.
- An adapter release with `onCopy` and `onPaste` needs the `ghostty_dart_flutter` release that has the overridable actions; with an older one they would do nothing. Search highlights, underlines, `cursorBlink` and `onLongPressStart` do not compile without it. Its dependency constraint must say so.
