# Changelog

## [0.1.7](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.6...ghostty_dart_xterm-v0.1.7) (2026-12-26)


### Documentation

* **ghostty_dart_xterm:** publish the migration guides as topics ([5a8354c](https://github.com/AlonsoMCarlos/ghostty_dart/commit/5a8354c71150f280b06c67faeae76828b1b2af2f))

## [0.1.6](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.5...ghostty_dart_xterm-v0.1.6) (2026-12-25)


### Bug Fixes

* **ghostty_dart_xterm:** show scrollback in a box taller than the grid ([aea2038](https://github.com/AlonsoMCarlos/ghostty_dart/commit/aea2038ec77517f30c5953d489949b1072390fbe))

## [0.1.5](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.4...ghostty_dart_xterm-v0.1.5) (2026-12-25)


### Bug Fixes

* **flutter:** accept ohos in the default shortcut switch ([#36](https://github.com/AlonsoMCarlos/ghostty_dart/issues/36)) ([6c4a659](https://github.com/AlonsoMCarlos/ghostty_dart/commit/6c4a659b3c6901e21f749184caff5d8a9a869190))

## [0.1.4](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.3...ghostty_dart_xterm-v0.1.4) (2026-12-25)


### Features

* **ghostty_dart_xterm:** search, and what xterm2 reads from a cell ([9c3f952](https://github.com/AlonsoMCarlos/ghostty_dart/commit/9c3f9528ef4e062df5d8832b68298707417d6f0b))
* **ghostty_dart_xterm:** the members of xterm2 that apps use around the view ([7e9b36a](https://github.com/AlonsoMCarlos/ghostty_dart/commit/7e9b36ad9344173609ea092fe17cabca0d9179e9)), refs [#66](https://github.com/AlonsoMCarlos/ghostty_dart/issues/66)
* **ghostty_dart_xterm:** xterm2's search highlights, underlines, links and pointer options ([b38bd9f](https://github.com/AlonsoMCarlos/ghostty_dart/commit/b38bd9fe8fec2a9305f78968e4bc6d443b8e31d9))
* **ghostty_dart_xterm:** xterm2's terminal callbacks and state ([b8e4c8d](https://github.com/AlonsoMCarlos/ghostty_dart/commit/b8e4c8def9a1dce10a62097fb60bffbc7d01c901)), refs [#66](https://github.com/AlonsoMCarlos/ghostty_dart/issues/66)


### Bug Fixes

* **ghostty_dart_xterm:** an anchor at the end of a row follows its row ([c3cdbcf](https://github.com/AlonsoMCarlos/ghostty_dart/commit/c3cdbcf1b33a9ba22e2149903ca3d13dcbf3fb39))
* **ghostty_dart_xterm:** callbacks keep the program's order and survive one that throws ([f02f2ea](https://github.com/AlonsoMCarlos/ghostty_dart/commit/f02f2ea4ca3fbb2744b4395899c846c257e515e3))
* **ghostty_dart_xterm:** highlights go with their text, and the view outlives its terminal ([9a0da3f](https://github.com/AlonsoMCarlos/ghostty_dart/commit/9a0da3f59572474d3401960a94c9e55aa9e7de9a))
* **ghostty_dart_xterm:** require ghostty_dart_flutter 0.1.9 ([6e574da](https://github.com/AlonsoMCarlos/ghostty_dart/commit/6e574da00e826bbf00cf990ba368c47d1947cac1))
* **ghostty_dart_xterm:** search across a wide character that did not fit ([6bbea40](https://github.com/AlonsoMCarlos/ghostty_dart/commit/6bbea408d30834119568f804fbf5988b0fc43b8d))

## [0.1.3](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.2...ghostty_dart_xterm-v0.1.3) (2026-12-25)


### Features

* **ghostty_dart_xterm:** run on the web ([01fcc18](https://github.com/AlonsoMCarlos/ghostty_dart/commit/01fcc186223e78adf66cf0d73bd79a185b0903b8))

## [0.1.2](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.1...ghostty_dart_xterm-v0.1.2) (2026-12-24)


### Bug Fixes

* **ghostty_dart_xterm:** require the packages built on libghostty-vt 1.1.0 ([9686172](https://github.com/AlonsoMCarlos/ghostty_dart/commit/96861723a004730a1a42989d7a9d7c6f08cedc61))

## [0.1.1](https://github.com/AlonsoMCarlos/ghostty_dart/compare/ghostty_dart_xterm-v0.1.0...ghostty_dart_xterm-v0.1.1) (2026-11-12)


### Bug Fixes

* **ghostty_dart_xterm:** ship xterm.dart's licence notice in NOTICES ([9fe8cf9](https://github.com/AlonsoMCarlos/ghostty_dart/commit/9fe8cf9dab247e0c6529d5647929825077dfee9f))

## 0.1.0

- Initial release.
- The public API of `package:xterm` 4.0.0 on libghostty-vt: the
  `xterm.dart`, `core.dart`, `ui.dart`, `suggestion.dart` and `utils.dart`
  libraries with xterm's names, parameters and defaults.
  - `Terminal` owns a `VtTerminalController`; output is parsed by
    libghostty-vt. xterm's `EscapeHandler` methods on `Terminal` write the
    equivalent sequence. `Buffer`, `BufferLine` and `CellAnchor` read the
    engine's active screen.
  - `TerminalView` draws through `ghostty_dart_flutter`'s `VtTerminalView`;
    `TerminalController` (selection, highlights, pointer inputs), themes,
    `TerminalStyle` and `defaultTerminalShortcuts`.
  - xterm's keytab, key and mouse handlers (`TerminalKey`,
    `defaultInputHandler`, `defaultMouseHandler`), value types and
    `SuggestionPortal`, ported from xterm 4.0.0 (MIT, `LICENSE.xterm`).
  - Additions beyond xterm: `Terminal.dispose`, `Terminal.writeBytes` and
    `Terminal.onOutputBytes`.
- Differs from xterm 4.0.0 where libghostty-vt does (keys typed into the
  view, mouse rows, the inactive screen, `maxLines`, anchors, OSC
  callbacks): every member's status is in `COMPATIBILITY.md`, generated
  from both APIs, and the practical differences are in
  `MIGRATING_FROM_XTERM.md`. Not provided: `zmodem.dart` (planned), the
  debugger and `EscapeParser`.
- xterm's own tests are ported under `test/compat/`, and its `flutter_pty`
  and `dartssh2` examples compile and run with only the import changed
  (`test/migration/`). `example/` is xterm's mock-shell example.
