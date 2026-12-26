// The code of doc/selection_and_search.md.
import 'dart:convert';

import 'package:ghostty_dart/ghostty_dart.dart';

void selectAndCopy() {
  // #region select
  final terminal = VtTerminal(cols: 80, rows: 24)
    ..write(utf8.encode('error: file not found\r\n'));
  final formatter = TerminalFormatter(terminal, unwrap: true);

  // The word under the cell in column 8 of the first visible row.
  terminal.selection = terminal.selectWord(const GridPoint.viewport(8, 0));

  print(formatter.formatText(selection: terminal.selection)); // file
  terminal.selection = null;
  // #endregion select
  terminal.dispose();
}

void exportScreen(VtTerminal terminal) {
  // #region export
  final html = TerminalFormatter(terminal, format: TextFormat.html);
  final page = html.formatText(); // scrollback included, with its colours
  html.dispose();
  // #endregion export
  print(page.length);
}

void searchText(VtTerminal terminal) {
  // #region search
  final search = TerminalSearch(terminal, needle: 'error')..run();
  print('${search.totalMatches} matches');

  if (search.selectNext()) {
    // The newest match, scrolled into view. Show it as the selection.
    terminal.selection = search.selectedMatch;
  }
  search.dispose();
  // #endregion search
}

void searchInSteps(TerminalSearch search, void Function() later) {
  // #region steps
  // Once per frame or timer tick, so a long scrollback never blocks the app.
  if (search.step() != SearchStatus.complete) later();
  // #endregion steps
}

void followACell(VtTerminal terminal) {
  // #region tracked
  final mark = terminal.trackGridRef(const GridPoint.active(0, 0));
  terminal.write(utf8.encode('\r\n' * 100)); // the cell moves into history

  print(mark?.pointIn(PointSpace.screen)); // where it is now, null if dropped
  mark?.dispose();
  // #endregion tracked
}
