/// Deterministic per-frame VT byte streams for the frame benchmarks.
///
/// Every widget gets exactly the same bytes. Content is printable ASCII
/// with SGR styling (16, 256 and truecolor, bold, italic, underline,
/// backgrounds), so text shaping and Unicode width rules cannot make the
/// widgets do different work.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Grid width of the desktop benchmarks (ADR 0011: 200×60).
const benchCols = 200;

/// Grid height of the desktop benchmarks.
const benchRows = 60;

/// The cells of a benchmark's screen.
typedef BenchGrid = ({int cols, int rows});

/// The grid of the desktop benchmarks.
const BenchGrid desktopGrid = (cols: benchCols, rows: benchRows);

/// About what a phone held upright shows at a readable size.
const BenchGrid phoneGrid = (cols: 50, rows: 40);

/// The frame scenarios: ADR 0011's performance targets plus the scroll,
/// htop-like and cache-replay workloads.
enum Scenario {
  /// No output: frames that only recomposite the unchanged screen.
  idle('idle'),

  /// Three rows rewritten per frame, the rest unchanged.
  dirtyRows('3 dirty rows'),

  /// Every row rewritten per frame with new text that never repeats.
  fullScreenFresh('full screen, fresh'),

  /// `cat` of a large text file: a tenth of a screen of new lines arrives at
  /// the bottom each frame and the screen scrolls.
  scroll('scroll (cat)'),

  /// A fixed layout (the setup screen) in which numeric fields
  /// ([htopFields]) get new values every frame: 20 % of the cells, every row
  /// changed.
  htop('htop-like (20 % of cells)'),

  /// Every row rewritten per frame, from a repeating set of
  /// [fullScreenCycle] screens: after the warm-up every frame repeats one
  /// already drawn, so it measures replaying caches, not rendering new
  /// text (a view that caches whole rows by content draws no text at all).
  fullScreen('full screen, warm (cache replay)');

  const Scenario(this.label);

  /// The name used in reports.
  final String label;
}

/// How many different screens the full-screen scenario cycles through.
const fullScreenCycle = 8;

/// New lines per frame in the scroll scenario (a tenth of the screen).
int scrollLinesPerFrame(BenchGrid grid) => grid.rows ~/ 10;

/// The numeric fields rewritten in every row and frame of the htop-like
/// scenario: the first column (1-based) of each, evenly spread, one per 40
/// columns, and their width in cells. Together they are 20 % of the row.
({List<int> columns, int width}) htopFields(BenchGrid grid) {
  final count = grid.cols ~/ 40;
  return (
    columns: [for (var i = 0; i < count; i++) 1 + i * grid.cols ~/ count + 12],
    width: grid.cols ~/ 5 ~/ count,
  );
}

const _textWords = [
  'the',
  'of',
  'and',
  'to',
  'in',
  'a',
  'is',
  'that',
  'for',
  'it',
  'as',
  'with',
  'was',
  'on',
  'be',
  'by',
  'this',
  'are',
  'from',
  'or',
  'which',
  'return',
  'final',
  'const',
  'void',
  'class',
  'int',
  'String',
  '{',
  '}',
  '(',
  ');',
  '=',
  '==',
  '//',
  'if',
  'else',
  'null',
  'true',
  'false',
  'terminal',
  'buffer',
  'render',
  'value',
  'error:',
  'warning:',
  '0x1f',
  '2026-11-10T09:15:56Z',
  'INFO',
  'DEBUG',
  '[ok]',
  'path/to/file.dart',
];

/// One line of a plain text file (no escape sequences), 0 to 80 % of
/// [cols]: shorter than the screen, so nothing wraps.
String _textLine(Random random, int cols) {
  final longest = cols * 4 ~/ 5;
  final target = random.nextInt(8) == 0 ? 0 : 10 + random.nextInt(longest - 10);
  final out = StringBuffer(' ' * (random.nextInt(4) * 2));
  while (out.length < target) {
    if (out.isNotEmpty) out.write(' ');
    out.write(_textWords[random.nextInt(_textWords.length)]);
  }
  final line = out.toString();
  return line.length > longest ? line.substring(0, longest) : line;
}

const _htopSgrs = ['32', '31', '33', '36', '1;37', '34'];

const _sgrs = [
  '', // default colours
  '31', '32', '33', '34', '35', '36', '91', '94', // 16 colours
  '1', '3', '4', '1;33', // attributes
  '38;5;208', '38;5;45', '38;5;141', // 256 colours
  '38;2;255;121;198', '38;2;80;250;123', // truecolor
  '30;42', '97;44', '48;5;236', '48;2;40;42;54', // backgrounds
];

/// One styled row of exactly [cols] printable columns.
String _row(Random random, int cols) {
  final out = StringBuffer();
  var columns = 0;
  while (columns < cols) {
    var len = min(1 + random.nextInt(14), cols - columns);
    // Never end a row on the separator space (trimmed when compared).
    if (cols - columns - len == 1) len++;
    final word = String.fromCharCodes([
      for (var i = 0; i < len; i++) 0x21 + random.nextInt(94),
    ]);
    final sgr = _sgrs[random.nextInt(_sgrs.length)];
    out.write(sgr.isEmpty ? '\x1b[0m$word' : '\x1b[0;${sgr}m$word');
    columns += len;
    if (columns < cols) {
      out.write('\x1b[0m ');
      columns++;
    }
  }
  out.write('\x1b[0m');
  return out.toString();
}

/// A whole screen: every row drawn at its own position (CUP), so nothing
/// scrolls.
String _screen(Random random, BenchGrid grid) {
  final out = StringBuffer('\x1b[H');
  for (var row = 1; row <= grid.rows; row++) {
    out.write('\x1b[$row;1H${_row(random, grid.cols)}');
  }
  return out.toString();
}

/// The bytes written once before a scenario: reset, clear, hide the cursor
/// (no blink differences between widgets), fill every row.
Uint8List setupBytes({int seed = 42, BenchGrid grid = desktopGrid}) =>
    utf8.encode('\x1bc\x1b[2J\x1b[?25l${_screen(Random(seed), grid)}');

/// [count] per-frame writes for [scenario]; an empty list element means
/// "write nothing this frame". The same arguments always give the same
/// bytes.
List<Uint8List> frameWrites(
  Scenario scenario,
  int count, {
  int seed = 42,
  BenchGrid grid = desktopGrid,
}) {
  final random = Random(seed + scenario.index);
  switch (scenario) {
    case Scenario.idle:
      return List.filled(count, Uint8List(0));
    case Scenario.dirtyRows:
      return [
        for (var i = 0; i < count; i++)
          utf8.encode(
            [
              // Three distinct rows, spread over the screen, moving each frame.
              for (var third = 0; third < 3; third++)
                '\x1b[${(i + third * (grid.rows ~/ 3)) % grid.rows + 1};1H'
                    '${_row(random, grid.cols)}',
            ].join(),
          ),
      ];
    case Scenario.fullScreenFresh:
      return [
        for (var i = 0; i < count; i++) utf8.encode(_screen(random, grid)),
      ];
    case Scenario.scroll:
      return [
        for (var i = 0; i < count; i++)
          utf8.encode(
            [
              for (var l = 0; l < scrollLinesPerFrame(grid); l++)
                '\r\n${_textLine(random, grid.cols)}',
            ].join(),
          ),
      ];
    case Scenario.htop:
      final (:columns, :width) = htopFields(grid);
      return [
        for (var i = 0; i < count; i++)
          utf8.encode(
            [
              for (var row = 1; row <= grid.rows; row++)
                for (final column in columns)
                  '\x1b[$row;${column}H'
                      '\x1b[0;${_htopSgrs[random.nextInt(_htopSgrs.length)]}m'
                      '${random.nextInt(100000000).toString().padLeft(width)}',
            ].join(),
          ),
      ];
    case Scenario.fullScreen:
      final screens = [
        for (var i = 0; i < fullScreenCycle; i++)
          utf8.encode(_screen(random, grid)),
      ];
      return [for (var i = 0; i < count; i++) screens[i % fullScreenCycle]];
  }
}

/// One stream of `warmUp + count` frames for [scenario], split into the
/// untraced warm-up and the measured continuation. Both come from the same
/// seed, so in the full-screen scenario every measured screen was already
/// drawn during the warm-up (when [warmUp] ≥ [fullScreenCycle]).
({List<Uint8List> warmUp, List<Uint8List> measured}) warmUpAndMeasured(
  Scenario scenario, {
  required int warmUp,
  required int count,
  int seed = 42,
  BenchGrid grid = desktopGrid,
}) {
  final all = frameWrites(scenario, warmUp + count, seed: seed, grid: grid);
  return (warmUp: all.sublist(0, warmUp), measured: all.sublist(warmUp));
}
