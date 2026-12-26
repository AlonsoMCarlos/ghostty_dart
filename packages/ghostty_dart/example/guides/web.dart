// The code of doc/web.md.
import 'dart:convert';

import 'package:ghostty_dart/ghostty_dart.dart';

// #region main
Future<void> main() async {
  await loadVtLibrary(url: Uri.parse('ghostty-vt.wasm'));

  final terminal = VtTerminal(cols: 80, rows: 24);
  terminal.write(utf8.encode('Hello from the browser'));
  print(TerminalFormatter(terminal).formatText());
  terminal.dispose();
}
// #endregion main
