// The code of doc/terminal_basics.md.
import 'dart:convert';
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';

void createTerminal() {
  // #region create
  final terminal = VtTerminal(cols: 80, rows: 24);
  terminal.write(utf8.encode('\x1b]0;build\x07Hello, \x1b[1mworld\x1b[0m!'));

  print(terminal.title); // build
  print(terminal.cursorX); // 13
  print(TerminalFormatter(terminal).formatText()); // Hello, world!

  terminal.dispose();
  // #endregion create
}

void answerTheProgram() {
  // #region answer
  final toProgram = BytesBuilder();
  final terminal = VtTerminal(cols: 80, rows: 24);
  terminal.onWritePty = toProgram.add;
  terminal.onTitleChanged = (title) => print('title: $title');
  terminal.onBell = () => print('bell');

  // A title, a bell, and a query for the cursor position.
  terminal.write(utf8.encode('\x1b]2;vim\x07\x07\x1b[6n'));

  final reply = toProgram.takeBytes(); // ESC [ 1 ; 1 R: send it to the program
  // #endregion answer
  print(reply);
  terminal.dispose();
}

void scrollback() {
  // #region scrollback
  final terminal = VtTerminal(cols: 80, rows: 24)
    ..scrollbackMaxBytes = 10 * 1024 * 1024
    ..scrollbackMaxLines = 5000; // the first limit reached applies
  for (var i = 1; i <= 100; i++) {
    terminal.write(utf8.encode('line $i\r\n'));
  }

  terminal.scrollViewport(const ViewportScroll.delta(-10)); // 10 rows up
  final bar = terminal.scrollbar;
  print('${bar.offset} of ${bar.total}, ${bar.length} visible');

  terminal.scrollViewport(const ViewportScroll.bottom());
  // #endregion scrollback
  terminal.dispose();
}

void readCells() {
  final terminal = VtTerminal(cols: 80, rows: 24)
    ..write(
      utf8.encode('\x1b]8;;https://dart.dev\x1b\\\x1b[1mDart\x1b]8;;\x1b\\'),
    );
  // #region cells
  final cell = terminal.gridRef(const GridPoint.active(0, 0));
  if (cell != null) {
    print(cell.text); // D
    print(cell.style.bold); // true
    print(cell.hyperlinkUri); // https://dart.dev
  }
  // #endregion cells
  terminal.dispose();
}

void features() {
  // #region features
  print(libghosttyVtVersion); // for example 1.1.0
  if (libghosttyVtBuildInfo.supports(VtFeature.kittyGraphics)) {
    // The loaded library can show images.
  }
  // #endregion features
}
