// The code of doc/without_a_terminal.md.
import 'dart:convert';

import 'package:ghostty_dart/ghostty_dart.dart';

void widths() {
  // #region width
  print(textCellWidth('hello')); // 5
  print(textCellWidth('日本語')); // 6
  print(textCellWidth('👍🏽')); // 2
  // #endregion width
}

void colors() {
  // #region color
  print(parseColor('#1e90ff')); // RgbColor(30, 144, 255)
  print(tryParseColor('no such colour')); // null
  // #endregion color
}

void parsers() {
  // #region parsers
  final sgr = SgrParser();
  for (final attribute in sgr.parseString('1;38;5;196')) {
    print(attribute); // bold, then a foreground from the palette
  }
  sgr.dispose();

  final osc = OscParser();
  final command = osc.parse(utf8.encode('2;hello')); // the title "hello"
  osc.dispose();
  // #endregion parsers
  print(command);
}

void logs() {
  // #region logs
  setVtLogHandler(
    (level, scope, message) => print('${level.name} $scope: $message'),
  );
  // #endregion logs
  setVtLogHandler(null);
}
