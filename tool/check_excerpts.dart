// Keeps the code blocks of the Markdown docs equal to real code, which the
// analyzer checks and the tests run:
//
//   dart tool/check_excerpts.dart          fail if a block is out of date
//   dart tool/check_excerpts.dart --fix    rewrite the blocks
//
// The syntax is the one of the flutter/packages repository. In the Markdown
// file, a line above the block names a file, relative to the package, and one
// of its regions:
//
//   <?code-excerpt "example/lib/main.dart (create)"?>
//
// In that file the region is between `// #region create` and
// `// #endregion create`. A line with `#hide` is left out, as in dartdoc's
// {@example}.
//
// Every Dart block of a guide (packages/*/doc/*.md) must be an excerpt.
import 'dart:io';

final _pragma = RegExp(r'^<\?code-excerpt "([^" ]+) \(([\w-]+)\)"\?>$');
final _marker = RegExp(r'#(end)?region\b');

/// The lines of [region] in [source], without their shared indentation.
List<String> excerptOf(List<String> source, String region) {
  final start = source.indexWhere(
    (line) => line.trim() == '// #region $region',
  );
  final end = source.indexWhere(
    (line) => line.trim() == '// #endregion $region',
  );
  if (start < 0 || end < start) {
    throw FormatException('no region "$region"');
  }
  final lines = [
    for (final line in source.sublist(start + 1, end))
      if (!line.contains('#hide') && !_marker.hasMatch(line)) line,
  ];
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  final indent = lines
      .where((line) => line.trim().isNotEmpty)
      .map((line) => line.length - line.trimLeft().length)
      .fold(80, (a, b) => a < b ? a : b);
  return [
    for (final line in lines) line.trim().isEmpty ? '' : line.substring(indent),
  ];
}

/// [markdown] with every excerpt replaced by what [read] gives for its file.
///
/// Problems go to [errors]. With [requireExcerpts], so does a Dart block that
/// is not an excerpt.
List<String> updateExcerpts(
  List<String> markdown, {
  required List<String> Function(String path) read,
  required List<String> errors,
  bool requireExcerpts = false,
}) {
  final out = <String>[];
  for (var i = 0; i < markdown.length; i++) {
    final line = markdown[i];
    out.add(line);
    final match = _pragma.firstMatch(line);
    if (match == null) {
      if (line.startsWith('<?code-excerpt')) {
        errors.add('line ${i + 1}: malformed excerpt: $line');
      } else if (requireExcerpts && line == '```dart') {
        errors.add('line ${i + 1}: a Dart block that is not an excerpt');
      }
      continue;
    }
    final close = markdown.indexOf('```', i + 1);
    if (i + 1 >= markdown.length || markdown[i + 1] != '```dart' || close < 0) {
      errors.add('line ${i + 1}: no ```dart block under the excerpt');
      continue;
    }
    try {
      final code = excerptOf(read(match[1]!), match[2]!);
      out.addAll(['```dart', ...code, '```']);
    } on Exception catch (e) {
      errors.add('line ${i + 1}: ${match[1]}: $e');
      out.addAll(markdown.sublist(i + 1, close + 1));
    }
    i = close;
  }
  return out;
}

/// The directory paths in [file] are relative to: the closest package's.
Directory _packageOf(File file) {
  var dir = file.parent;
  while (!File('${dir.path}/pubspec.yaml').existsSync()) {
    dir = dir.parent;
  }
  return dir;
}

void main(List<String> args) {
  final fix = args.contains('--fix');
  final listed = Process.runSync('git', [
    'ls-files',
    '--cached',
    '--others',
    '--exclude-standard',
    '*.md',
  ]);
  final guide = RegExp(r'^packages/[^/]+/doc/[^/]+\.md$');
  var failed = false;
  var excerpts = 0;
  for (final path in (listed.stdout as String).trim().split('\n')) {
    final file = File(path).absolute;
    if (!file.existsSync()) continue;
    final before = file.readAsLinesSync();
    excerpts += before.where(_pragma.hasMatch).length;
    final errors = <String>[];
    final after = updateExcerpts(
      before,
      read: (path) => File('${_packageOf(file).path}/$path').readAsLinesSync(),
      errors: errors,
      requireExcerpts: guide.hasMatch(path),
    );
    if (before.join('\n') != after.join('\n')) {
      if (fix) {
        file.writeAsStringSync('${after.join('\n')}\n');
        stdout.writeln('updated $path');
      } else {
        errors.add('out of date: run `mise run docs:excerpts --fix`');
      }
    }
    for (final error in errors) {
      stderr.writeln('$path: $error');
      failed = true;
    }
  }
  // Without this, a wrong working directory would pass.
  if (excerpts == 0) {
    stderr.writeln('error: no excerpt found; run it from the repository root');
    failed = true;
  }
  if (failed) {
    exitCode = 1;
  } else {
    stdout.writeln('ok: $excerpts excerpts');
  }
}
