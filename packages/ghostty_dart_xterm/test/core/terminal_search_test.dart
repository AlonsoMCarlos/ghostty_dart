import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_xterm/core.dart';

void main() {
  late Terminal terminal;
  setUp(() => terminal = Terminal());
  tearDown(() => terminal.dispose());

  List<String> found(List<TerminalSearchMatch> matches) => [
    for (final TerminalSearchMatch(:range, :text) in matches)
      '${range.begin.x},${range.begin.y}-${range.end.x},${range.end.y} $text',
  ];

  test('finds text in either case, from the oldest line on', () {
    terminal.write('one Error\r\n${'x\r\n' * 40}error two');

    expect(terminal.buffer.scrollBack, greaterThan(0));
    expect(found(terminal.search('error')), [
      '4,0-9,0 Error',
      '0,41-5,41 error',
    ]);
    expect(found(terminal.search('error', caseSensitive: true)), [
      '0,41-5,41 error',
    ]);
    expect(found(terminal.search('error', maxResults: 1)), ['4,0-9,0 Error']);
    expect(terminal.search('missing'), isEmpty);
    expect(terminal.search(''), isEmpty);
  });

  test('a wrapped line is one line', () {
    terminal
      ..resize(10, 5)
      ..write('12345678needle\r\nnext');

    expect(found(terminal.search('needle')), ['8,0-4,1 needle']);
    expect(terminal.search('needlenext'), isEmpty);
  });

  test('ranges cover wide characters and combining marks', () {
    terminal.write('a中文b e\u0301x');

    expect(found(terminal.search('中文')), ['1,0-5,0 中文']);
    expect(found(terminal.search('b')), ['5,0-6,0 b']);
    expect(found(terminal.search('e\u0301x')), ['7,0-9,0 e\u0301x']);
  });

  test('a wide character that goes to the next row leaves no blank', () {
    terminal
      ..resize(5, 4)
      ..write('abcd中e');

    expect(found(terminal.search('d中e')), ['3,0-3,1 d中e']);
    expect(terminal.search('d '), isEmpty);
  });

  test('blanks at the end count if they were written', () {
    terminal.write('ab \r\ncd\u3000\r\nef\x1b[41m\x1b[K\x1b[m\r\ngh');

    expect(found(terminal.search('ab ')), ['0,0-3,0 ab ']);
    expect(found(terminal.search('d\u3000')), ['1,1-4,1 d\u3000']);
    expect(terminal.search('gh '), isEmpty);
    expect(found(terminal.search(r'f$', useRegex: true)), ['1,2-2,2 f']);
  });

  test('whole words', () {
    terminal.write('cat concat cat_ cat. ñcat (cat)');

    expect(found(terminal.search('cat', wholeWord: true)), [
      '0,0-3,0 cat',
      '16,0-19,0 cat',
      '27,0-30,0 cat',
    ]);
  });

  test('regular expressions', () {
    terminal.write('a1 b22 c333\r\na.c');

    expect(found(terminal.search(r'\d{2,}', useRegex: true)), [
      '4,0-6,0 22',
      '8,0-11,0 333',
    ]);
    expect(found(terminal.search('a.c')), ['0,1-3,1 a.c']);
    expect(terminal.search('x*', useRegex: true), isEmpty);
    expect(() => terminal.search('(', useRegex: true), throwsFormatException);
  });

  test('reads the screen in use', () {
    terminal
      ..write('main')
      ..write('\x1b[?1049h')
      ..write('alternate');

    expect(terminal.search('main'), isEmpty);
    expect(terminal.search('alternate'), hasLength(1));
  });

  test('finds what a search of every row by cells finds', () {
    const pieces = [
      'ab', 'a', 'b', ' ', '   ', '中', '\u{1F600}', 'e\u0301', '\t', //
      '\r\n', '\x1b[3C', '\x1b[K', '\x1b[A', '\x1b[1m',
    ];
    for (var seed = 0; seed < 60; seed++) {
      final random = Random(seed);
      final terminal = Terminal()..resize(7 + random.nextInt(9), 6);
      for (var i = 0; i < 200; i++) {
        terminal.write(pieces[random.nextInt(pieces.length)]);
      }
      for (final query in ['ab', 'b +a', r'中\s*a', '\u0301', r'b\s*$']) {
        expect(
          found(terminal.search(query, useRegex: true, maxResults: 100000)),
          _searchByCells(terminal, RegExp(query, unicode: true)),
          reason: 'seed $seed, "$query"',
        );
      }
      terminal.dispose();
    }
  });
}

/// The reference: joins the wrapped rows and maps each match to its cells.
List<String> _searchByCells(Terminal terminal, RegExp expression) {
  final results = <String>[];
  final lines = terminal.lines;
  for (var y = 0; y < lines.length;) {
    final cells = <(int, int, int)>[];
    var text = '';
    var written = 0;
    do {
      final line = lines[y];
      for (var x = 0; x < line.length; x += max(line.getWidth(x), 1)) {
        final char = line.getCodePoint(x);
        // A character too wide for the last cell goes to the next row.
        final wraps = y + 1 < lines.length && lines[y + 1].isWrapped;
        if (char == 0 &&
            x == line.length - 1 &&
            wraps &&
            lines[y + 1].getWidth(0) == 2) {
          continue;
        }
        text += String.fromCharCode(char == 0 ? 0x20 : char);
        text += line.getCombiningCharacters(x) ?? '';
        while (cells.length < text.length) {
          cells.add((x, y, max(line.getWidth(x), 1)));
        }
        if (char != 0) written = text.length;
      }
      y++;
    } while (y < lines.length && lines[y].isWrapped);
    for (final match in expression.allMatches(text.substring(0, written))) {
      final (x1, y1, _) = cells[match.start];
      final (x2, y2, width) = cells[match.end - 1];
      results.add('$x1,$y1-${x2 + width},$y2 ${match[0]}');
    }
  }
  return results;
}
