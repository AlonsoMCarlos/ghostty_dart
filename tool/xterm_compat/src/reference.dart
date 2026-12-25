// The packages whose API the adapter mirrors, and where the evidence of each
// is kept.

import 'pin.dart';

/// A package the adapter mirrors.
final class Reference {
  const Reference(
    this.pins, {
    required this.snapshotPath,
    required this.reportPath,
    required this.statusPaths,
    required this.guide,
    required this.intro,
    this.adrs = const {},
  });

  /// The package, then those whose API it re-exports.
  final List<PackagePin> pins;

  /// The committed API, relative to the repository root.
  final String snapshotPath;

  /// The generated report.
  final String reportPath;

  /// The hand-kept statuses. The last file is this reference's own; what the
  /// files before it say about a member that this reference has too holds
  /// unless its own file says otherwise.
  final List<String> statusPaths;

  /// The migration guide, a file next to the report.
  final String guide;

  /// The report's first sentence: what the adapter offers of it.
  final String intro;

  /// The ADRs the notes cite besides 0013: number -> file name.
  final Map<String, String> adrs;

  /// Links to [adrs] for the report, each after a comma.
  String adrLinks(String repoUrl) => [
    for (final MapEntry(key: number, value: file) in adrs.entries)
      ', [ADR $number]($repoUrl/docs/internal/adr/$file)',
  ].join();

  String get package => pins.first.name;

  /// How the report calls it, for example `xterm 4.0.0`.
  String get title => '$package ${pins.first.version}';
}

const _tool = 'tool/xterm_compat';
const _adapter = 'packages/ghostty_dart_xterm';

/// The package the adapter mirrors (ADR 0004).
const xterm = Reference(
  [xtermPin],
  snapshotPath: '$_tool/xterm-4.0.0.api.json',
  reportPath: '$_adapter/COMPATIBILITY.md',
  statusPaths: ['$_tool/status.json'],
  guide: 'MIGRATING_FROM_XTERM.md',
  intro:
      '`ghostty_dart_xterm` offers the public API of '
      '[`xterm`](https://pub.dev/packages/xterm) 4.0.0 on top of '
      'libghostty-vt, so that most apps move by changing their import.',
);

/// Its maintained fork, whose additions the adapter offers too (ADR 0016).
const xterm2 = Reference(
  [xterm2Pin, xterm2CorePin],
  snapshotPath: '$_tool/xterm2-5.6.0.api.json',
  reportPath: '$_adapter/COMPATIBILITY_XTERM2.md',
  statusPaths: ['$_tool/status.json', '$_tool/status-xterm2.json'],
  guide: 'MIGRATING_FROM_XTERM.md',
  intro:
      '[`xterm2`](https://pub.dev/packages/xterm2) is a maintained fork of '
      'xterm 4.0.0 with a larger API. `ghostty_dart_xterm` keeps the names, '
      'defaults and behaviour of xterm 4.0.0, and adds members of xterm2 '
      'on top of libghostty-vt.',
  adrs: {'0016': '0016-xterm2-api-in-the-adapter.md'},
);

const references = [xterm, xterm2];
