import 'package:ghostty_dart/ghostty_dart.dart'
    show CellWidth, GridPoint, TerminalFormatter, VtTerminal, VtTerminalGrid;

import 'core/buffer/cell_offset.dart';
import 'core/buffer/range_line.dart';
import 'core/buffer/terminal_engine.dart';
import 'terminal.dart';

/// A place where [TerminalSearch.search] found the text.
///
/// From xterm2.
final class TerminalSearchMatch {
  /// A match of [text] at [range].
  const TerminalSearchMatch({required this.range, required this.text});

  /// The cells of the match; the end is exclusive.
  final BufferRangeLine range;

  /// The text found there.
  final String text;
}

/// Finds text in the screen and the scrollback of a [Terminal].
///
/// From xterm2.
extension TerminalSearch on Terminal {
  /// Finds [query] in the active buffer, from the oldest line on.
  ///
  /// A line that is wrapped over several rows is searched as one. Without
  /// [caseSensitive], letters match in either case. [wholeWord] leaves out the
  /// matches inside a longer word. With [useRegex], [query] is a regular
  /// expression ([RegExp] with `unicode`), which throws [FormatException] if
  /// it is not valid. No more than [maxResults] matches are returned.
  ///
  /// ```dart
  /// final matches = terminal.search('error');
  /// controller.setSearchHighlights(
  ///   terminal.buffer,
  ///   [for (final match in matches) match.range],
  /// );
  /// ```
  List<TerminalSearchMatch> search(
    String query, {
    bool caseSensitive = false,
    bool wholeWord = false,
    bool useRegex = false,
    int maxResults = 1000,
  }) {
    if (query.isEmpty || maxResults <= 0) return const [];
    const wordCharacter = r'[\p{L}\p{M}\p{N}\p{Pc}\u200C\u200D]';
    final pattern = useRegex ? query : RegExp.escape(query);
    final expression = RegExp(
      wholeWord ? '(?<!$wordCharacter)(?:$pattern)(?!$wordCharacter)' : pattern,
      caseSensitive: caseSensitive,
      unicode: true,
    );

    // Reading a row cell by cell is slow. One call reads the text of every
    // row, and only the lines that match are read by cells.
    final vt = terminalEngineOf(this)!.vt;
    final formatter = TerminalFormatter(vt, trim: false);
    final List<String> rows;
    try {
      rows = formatter.formatText().split('\n');
    } finally {
      formatter.dispose();
    }
    bool isWrapped(int y) =>
        vt.gridRef(GridPoint.screen(0, y))?.row.isWrapContinuation ?? false;

    // The text of a row lacks the empty cells at its end, which matter if the
    // line goes on in the next row. A row of narrow characters that is as long
    // as the screen is wide has none.
    final fullRow = RegExp('^[ -~\u00A0-\u00AC\u00AE-\u02FF]{$viewWidth}\$');

    final results = <TerminalSearchMatch>[];
    for (var next = 0; next < rows.length;) {
      final first = next;
      final text = StringBuffer(rows[next++]);
      var isExact = true;
      while (next < rows.length && isWrapped(next)) {
        isExact = isExact && fullRow.hasMatch(rows[next - 1]);
        text.write(rows[next++]);
      }
      // Blanks at the end may be cells that were erased, not written.
      isExact = isExact && !rows[next - 1].endsWith(' ');
      if (isExact && !expression.hasMatch(text.toString())) continue;
      final line = _LogicalLine(this, vt, first, next);
      for (final match in expression.allMatches(line.text)) {
        if (match.start == match.end) continue;
        results.add(
          TerminalSearchMatch(
            range: line.rangeOf(match.start, match.end),
            text: match[0]!,
          ),
        );
        if (results.length == maxResults) return results;
      }
    }
    return results;
  }
}

/// The text of rows [first] to [end] (exclusive), and the cell of each of its
/// characters.
final class _LogicalLine {
  _LogicalLine(Terminal terminal, VtTerminal vt, int first, int end) {
    final buffer = StringBuffer();
    var written = 0;
    for (var y = first; y < end; y++) {
      final row = terminal.lines[y];
      for (var x = 0; x < row.length; x++) {
        final width = row.getWidth(x);
        if (width == 0 && x > 0 && row.getWidth(x - 1) == 2) continue;
        final char = row.getCodePoint(x);
        // A wide character that did not fit leaves the last cell unused.
        if (char == 0 &&
            x == row.length - 1 &&
            y + 1 < end &&
            vt.gridRef(GridPoint.screen(x, y))?.cell.width ==
                CellWidth.spacerHead) {
          continue;
        }
        final cell = (x: x, y: y, width: width == 2 ? 2 : 1);
        buffer
          ..writeCharCode(char == 0 ? 0x20 : char)
          ..write(row.getCombiningCharacters(x) ?? '');
        while (_cells.length < buffer.length) {
          _cells.add(cell);
        }
        if (char != 0) written = buffer.length;
      }
    }
    text = buffer.toString().substring(0, written);
  }

  /// The cell of each code unit of [text], and of the blanks after it.
  final _cells = <({int x, int y, int width})>[];

  /// The text up to the last cell that was written.
  late final String text;

  BufferRangeLine rangeOf(int start, int end) {
    final first = _cells[start];
    final last = _cells[end - 1];
    return BufferRangeLine(
      CellOffset(first.x, first.y),
      CellOffset(last.x + last.width, last.y),
    );
  }
}
