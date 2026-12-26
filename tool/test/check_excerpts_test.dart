// Tests for tool/check_excerpts.dart. Run with
// `dart tool/test/check_excerpts_test.dart` from the repository root.
import 'dart:io';

import '../check_excerpts.dart';

var _failed = 0;

void expect(String name, Object? actual, Object? expected) {
  final ok = '$actual' == '$expected';
  stdout.writeln('${ok ? 'ok  ' : 'FAIL'} $name');
  if (ok) return;
  _failed++;
  stdout.writeln('  expected: $expected\n  actual:   $actual');
}

const _source = '''
void main() {
  // #region outer
  final a = 1;
  final hidden = 2; // #hide

  // #region inner
  if (a == 1) {
    print(a);
  }
  // #endregion inner
  // #endregion outer
}
''';

void main() {
  final source = _source.split('\n');
  expect(
    'a region loses its shared indentation, hidden lines and other markers',
    excerptOf(source, 'outer').join('\n'),
    'final a = 1;\n\nif (a == 1) {\n  print(a);\n}',
  );

  (String, List<String>) update(List<String> markdown, {bool guide = false}) {
    final errors = <String>[];
    final out = updateExcerpts(
      markdown,
      read: (path) => path == 'a.dart' ? source : throw FileSystemException(),
      errors: errors,
      requireExcerpts: guide,
    );
    return (out.join('\n'), errors);
  }

  const pragma = '<?code-excerpt "a.dart (inner)"?>';
  final (text, errors) = update(['# T', pragma, '```dart', 'old', '```', 'x']);
  expect(
    'a block is replaced, and the rest is kept',
    text,
    '# T\n$pragma\n```dart\nif (a == 1) {\n  print(a);\n}\n```\nx',
  );
  expect('without errors', errors, <String>[]);

  for (final (name, markdown) in [
    (
      'an unknown region',
      ['<?code-excerpt "a.dart (none)"?>', '```dart', '```'],
    ),
    (
      'an unknown file',
      ['<?code-excerpt "b.dart (inner)"?>', '```dart', '```'],
    ),
    ('no block under it', [pragma, 'text']),
    ('no block at the end', [pragma]),
    ('a malformed excerpt', ['<?code-excerpt a.dart?>', '```dart', '```']),
  ]) {
    final (text, errors) = update(markdown);
    expect('$name is an error', errors.length, 1);
    expect('$name changes nothing', text, markdown.join('\n'));
  }

  const loose = ['```dart', 'code();', '```'];
  expect('a loose block is fine in a README', update(loose).$2.length, 0);
  expect('but not in a guide', update(loose, guide: true).$2.length, 1);

  if (_failed > 0) exitCode = 1;
}
