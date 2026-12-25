# Architecture Decision Records

ADRs are immutable once accepted. To change a decision, write a new ADR that supersedes the old one and update the status line of the old one.

Format: `NNNN-short-title.md` with sections **Status**, **Context**, **Decision**, **Consequences**.

| # | Title | Status |
|---|---|---|
| [0001](0001-target-libghostty-vt-1-0.md) | Target libghostty-vt 1.0 stable ABI | Accepted |
| [0002](0002-own-bindings-and-package-layout.md) | Own bindings and three-package layout | Accepted |
| [0003](0003-native-distribution-and-supply-chain.md) | Native library distribution and supply chain | Accepted |
| [0004](0004-xterm-compatibility-as-adapter.md) | xterm compatibility as a thin adapter | Accepted |
| [0005](0005-language-policy.md) | Language policy: English code, bilingual docs | Accepted |
| [0006](0006-native-lifetime-and-api-conventions.md) | Native lifetime and public API conventions | Accepted |
| [0007](0007-package-names-and-trademark.md) | Package names and the Ghostty trademark | Accepted |
| [0008](0008-prebuilt-release-pipeline.md) | Prebuilt binary release pipeline | Accepted |
| [0009](0009-keep-package-names-without-consultation.md) | Keep the package names without asking the Ghostty maintainers first | Accepted |
| [0010](0010-first-release-and-publishing.md) | First release and the publishing pipeline | Accepted |
| [0011](0011-flutter-widget-architecture.md) | `ghostty_dart_flutter` widget architecture | Accepted |
| [0012](0012-glyph-atlas.md) | Glyph atlas for grid text | Accepted |
| [0013](0013-xterm-adapter-design.md) | `ghostty_dart_xterm` adapter design | Accepted |
| [0014](0014-kitty-graphics-in-the-widget.md) | Kitty graphics images in `ghostty_dart_flutter` | Accepted |
| [0015](0015-web-backend.md) | Web backend: one idiomatic layer over a small `dart:ffi` for the web | Accepted |
| [0016](0016-xterm2-api-in-the-adapter.md) | The adapter also offers xterm2's API, as additions | Accepted |
