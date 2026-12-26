// The code of doc/drawing_the_screen.md.
import 'package:ghostty_dart/ghostty_dart.dart';

/// What a renderer has to draw; an app would call its graphics library.
abstract interface class Canvas {
  void clearRow(int y);
  void drawText(int x, int y, String text, RgbColor color, RgbColor background);

  /// Shows the cursor, on a layer above the text.
  void moveCursor(RenderCursor cursor);
}

// #region frame
class ScreenPainter {
  final RenderState _state = RenderState(); // one per screen, kept
  RenderCursor? _cursor;

  void paint(VtTerminal terminal, Canvas canvas) {
    _state.update(terminal);
    for (final row in _state.dirtyRows) {
      _paintRow(row, canvas);
    }
    if (!identical(_state.cursor, _cursor)) {
      canvas.moveCursor(_cursor = _state.cursor);
    }
    _state.markClean(); // the frame is drawn
  }
  // #endregion frame

  // #region row
  void _paintRow(RenderRow row, Canvas canvas) {
    final colors = _state.colors;
    canvas.clearRow(row.viewportY);
    for (var x = 0; x < row.length;) {
      final end = row.styleRunEnd(x); // cells x..end-1 share one style
      final text = StringBuffer();
      for (var i = x; i < end; i++) {
        if (row.widthAt(i).isSpacer) continue; // the tail of a wide character
        row.hasTextAt(i) ? row.writeTextTo(i, text) : text.write(' ');
      }

      var foreground = row.foregroundRgbAt(x) ?? colors.foreground;
      var background = row.backgroundRgbAt(x) ?? colors.background;
      if (row.styleAt(x).inverse) {
        (foreground, background) = (background, foreground);
      }
      canvas.drawText(x, row.viewportY, '$text', foreground, background);
      x = end;
    }
  }
  // #endregion row

  void dispose() => _state.dispose();
}
