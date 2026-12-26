// The code of doc/selection_and_clipboard.md.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

// #region copy
Future<void> copySelection(VtTerminalController controller) async {
  final text = controller.selectedText;
  if (text == null) return;
  controller.clearSelection();
  await Clipboard.setData(ClipboardData(text: text));
}
// #endregion copy

Widget confirmPaste(BuildContext context, VtTerminalController controller) =>
    // #region unsafe-paste
    VtTerminalView(
      controller: controller,
      onUnsafePaste: (text) async {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Paste several lines?'),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Paste'),
              ),
            ],
          ),
        );
        return accepted ?? false;
      },
    )
// #endregion unsafe-paste
;

void allowProgramCopies(VtTerminalController controller) {
  // #region program-copy
  controller.terminal.onClipboardWrite = (request) {
    for (final content in request.contents) {
      if (content.mimeType != 'text/plain') continue;
      unawaited(Clipboard.setData(ClipboardData(text: content.text)));
      return ClipboardWriteReply.success;
    }
    return ClipboardWriteReply.denied;
  };
  // #endregion program-copy
}

// #region search
class TerminalFinder {
  TerminalFinder(this._controller);

  final VtTerminalController _controller;
  final _hits = <VtTerminalHighlight>[];

  /// Highlights [text] wherever it is, shows the newest match and returns how
  /// many there are.
  int find(String text) {
    clear();
    final search = TerminalSearch(_controller.terminal, needle: text)..run();
    // Newest first. Read the places before anything changes the terminal.
    final places = [
      for (final match in search.matches)
        (
          match.start.pointIn(PointSpace.screen)!,
          match.end.pointIn(PointSpace.screen)!,
        ),
    ];
    search.dispose();

    final theme = _controller.theme;
    for (final (start, end) in places) {
      _hits.add(
        _controller.addHighlight(
          start,
          end,
          color: theme.searchHitBackground,
          textColor: theme.searchHitForeground,
        ),
      );
    }
    if (places.isNotEmpty) {
      _controller.scrollViewport(ViewportScroll.row(places.first.$1.y));
    }
    return places.length;
  }

  void clear() {
    for (final hit in _hits) {
      hit.dispose();
    }
    _hits.clear();
  }
}
// #endregion search
