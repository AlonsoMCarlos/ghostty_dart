// The code of doc/performance.md.
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

Widget thumbnail(VtTerminalController controller) =>
    // #region options
    VtTerminalView(
      controller: controller,
      floodPacing: VtFloodPacing.balanced,
      cacheBudget: 4 * 1024 * 1024,
    )
// #endregion options
;

VtTerminalController longHistory() {
  // #region scrollback
  final controller = VtTerminalController(
    scrollbackMaxBytes: 50 * 1024 * 1024,
    scrollbackMaxLines: 100000, // the first limit reached applies
  );
  // #endregion scrollback
  return controller;
}
