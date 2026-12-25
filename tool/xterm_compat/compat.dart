// Generates packages/ghostty_dart_xterm/COMPATIBILITY.md and
// COMPATIBILITY_XTERM2.md (ADR 0013, "Evidence", and ADR 0016): the public
// API of xterm 4.0.0 and of xterm2 5.6.0 against the adapter's.
//
//   dart tool/xterm_compat/compat.dart snapshot   # mise run compat:snapshot
//   dart tool/xterm_compat/compat.dart write      # mise run compat
//   dart tool/xterm_compat/compat.dart check      # mise run compat:check
//
// `snapshot` reads both packages from the workspace's locked copies, after the
// fail-closed pins of src/pin.dart, and writes the *.api.json files (commit
// them after review, like `native:pin`). `write` and `check` never read those
// packages: they read the snapshots, the adapter's sources (analyzer, no
// compilation) and the status files, and need no network. `check` fails if a
// report is not what `write` would produce, or if a status file is
// inconsistent.
// Run `mise run deps` first: the analyzer resolves through the workspace's
// .dart_tool/package_config.json.
// Tests: tool/test/xterm_compat_test.dart (`mise run test:tool`).

import 'dart:convert';
import 'dart:io';

import 'src/compare.dart';
import 'src/extract.dart';
import 'src/model.dart';
import 'src/pin.dart';
import 'src/reference.dart';
import 'src/report.dart';

Future<void> main(List<String> args) async {
  final root = Platform.script
      .resolve('../..')
      .toFilePath()
      .replaceFirst(RegExp(r'[/\\]$'), '');
  final command = args.length == 1 ? args.single : '';
  try {
    switch (command) {
      case 'snapshot':
        for (final reference in references) {
          await _snapshot(root, reference);
        }
      case 'write':
        for (final (reference, report) in await buildReports(root)) {
          File('$root/${reference.reportPath}').writeAsStringSync(report);
          stdout.writeln('compat: wrote ${reference.reportPath}');
        }
      case 'check':
        for (final (reference, report) in await buildReports(root)) {
          final path = reference.reportPath;
          if (isCurrent(File('$root/$path'), report)) {
            stdout.writeln('compat: $path is up to date');
          } else {
            stderr.writeln(
              'compat: $path is stale; run `mise run compat` and commit the '
              'result',
            );
            exitCode = 1;
          }
        }
      default:
        stderr.writeln('usage: compat.dart snapshot|write|check');
        exitCode = 64;
    }
  } on PinError catch (e) {
    stderr.writeln('compat: pin check failed: $e');
    exitCode = 1;
  } on StatusError catch (e) {
    stderr.writeln('compat: a status file is inconsistent:');
    for (final p in e.problems) {
      stderr.writeln('  $p');
    }
    exitCode = 1;
  } on ExtractError catch (e) {
    stderr.writeln('compat: $e');
    exitCode = 1;
  } on FormatException catch (e) {
    stderr.writeln('compat: $e');
    exitCode = 1;
  }
}

Map<String, String> _uris(String package) => {
  for (final lib in libraryOrder) lib: 'package:$package/$lib',
};

Future<void> _snapshot(String root, Reference reference) async {
  for (final pin in reference.pins) {
    verifyPackage(root, pin);
  }
  final model = await extractApi(
    analysisRoot: '$root/tool/xterm_compat',
    libraries: _uris(reference.package),
    ownUriPrefixes: [for (final pin in reference.pins) 'package:${pin.name}/'],
    requireAll: true,
  );
  // The sources must not have changed while the analyzer read them.
  for (final pin in reference.pins) {
    verifyPackage(root, pin);
  }
  final text = encodeSnapshot(model, reference);
  if (text.contains('InvalidType')) {
    throw ExtractError(
      'the snapshot has unresolved types (InvalidType); is the workspace '
      'resolved (`mise run deps`)?',
    );
  }
  File('$root/${reference.snapshotPath}').writeAsStringSync(text);
  stdout.writeln(
    'compat: wrote ${reference.snapshotPath} (${model.symbols.length} '
    'symbols, ${model.size - model.symbols.length} members)',
  );
}

Map<String, Object?> _pinsJson(Reference reference) => {
  for (final pin in reference.pins) pin.name: pin.toJson(),
};

/// The snapshot file: the pins it was taken under, then the API.
String encodeSnapshot(ApiModel model, Reference reference) =>
    '${const JsonEncoder.withIndent('  ').convert({'pins': _pinsJson(reference), 'symbols': model.toJson()})}\n';

/// Reads a snapshot written by [encodeSnapshot]. Throws [PinError] when it
/// was taken under other pins than the ones in source.
ApiModel decodeSnapshot(String text, Reference reference) {
  final json = jsonDecode(text) as Map<String, Object?>;
  if (jsonEncode(json['pins']) != jsonEncode(_pinsJson(reference))) {
    throw PinError(
      '${reference.snapshotPath} was not taken from the pinned '
      '${reference.title}; run `mise run compat:snapshot`',
    );
  }
  return ApiModel.fromJson(json['symbols']! as Map<String, Object?>);
}

/// Every report as `write` produces it, for the workspace at [root].
Future<List<(Reference, String)>> buildReports(String root) async {
  final ours = await _extractOurs(
    analysisRoot: '$root/tool/xterm_compat',
    libraries: _uris('ghostty_dart_xterm'),
    uriPrefix: 'package:ghostty_dart_xterm/',
  );
  String read(String path) => File('$root/$path').readAsStringSync();
  return [
    for (final reference in references)
      (
        reference,
        _render(
          reference,
          theirs: decodeSnapshot(read(reference.snapshotPath), reference),
          ours: ours,
          statusTexts: [for (final path in reference.statusPaths) read(path)],
        ),
      ),
  ];
}

/// Reads our API from [ourLibraries], merges [statusTexts] and renders the
/// report. Throws [StatusError] when the last status file is inconsistent.
Future<String> renderFor(
  Reference reference, {
  required ApiModel theirs,
  required String analysisRoot,
  required Map<String, String> ourLibraries,
  required String ourUriPrefix,
  required List<String> statusTexts,
}) async => _render(
  reference,
  theirs: theirs,
  ours: await _extractOurs(
    analysisRoot: analysisRoot,
    libraries: ourLibraries,
    uriPrefix: ourUriPrefix,
  ),
  statusTexts: statusTexts,
);

Future<ApiModel> _extractOurs({
  required String analysisRoot,
  required Map<String, String> libraries,
  required String uriPrefix,
}) => extractApi(
  analysisRoot: analysisRoot,
  libraries: libraries,
  ownUriPrefixes: [uriPrefix],
  keepForeign: true,
);

String _render(
  Reference reference, {
  required ApiModel theirs,
  required ApiModel ours,
  required List<String> statusTexts,
}) {
  final statuses = [for (final text in statusTexts) parseStatus(text)];
  return renderReport(
    reference,
    compare(
      theirs,
      ours,
      statuses.last,
      inherited: {
        for (final status in statuses.take(statuses.length - 1)) ...status,
      },
      them: reference.package,
    ),
  );
}

/// Whether [file] holds exactly [report].
bool isCurrent(File file, String report) =>
    file.existsSync() && file.readAsStringSync() == report;
