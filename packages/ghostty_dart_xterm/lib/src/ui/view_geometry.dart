import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart' show GridPoint;
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart'
    show VtTerminalViewState;

import '../core/buffer/cell_offset.dart';
import '../internal/terminal_internals.dart';
import '../terminal.dart';

/// Where the cells of a `TerminalView` are, from
/// `TerminalViewState.renderTerminal`: the part of xterm2's `RenderTerminal`
/// that apps use to place things over the text. It is not a render object.
///
/// Offsets are logical pixels from the view's top-left corner, its padding
/// included; cells are buffer positions (row 0 is the oldest scrollback
/// line). Before the first layout every size and offset is zero.
///
/// ```dart
/// final cells = viewKey.currentState!.renderTerminal;
/// final cell = cells.getCellOffset(cells.globalToLocal(globalPosition));
/// ```
final class TerminalViewGeometry {
  /// The geometry of the view [_viewKey] shows [_terminal] in.
  TerminalViewGeometry.internal(this._terminal, this._viewKey);

  final Terminal _terminal;
  final GlobalKey<VtTerminalViewState> _viewKey;

  /// The size of one cell.
  Size get cellSize => _viewKey.currentState?.cellSize ?? Size.zero;

  /// The top-left corner of the cursor's cell. It is outside the view while
  /// the cursor is scrolled away.
  Offset get cursorOffset {
    final buffer = _terminal.buffer;
    return getOffset(CellOffset(buffer.cursorX, buffer.absoluteCursorY));
  }

  /// The top-left corner of the cell at [cellOffset].
  Offset getOffset(CellOffset cellOffset) {
    final size = cellSize;
    return _origin +
        Offset(
          cellOffset.x * size.width,
          (cellOffset.y - _firstRow) * size.height,
        );
  }

  /// The cell at [offset], or the nearest one when there is none.
  CellOffset getCellOffset(Offset offset) {
    final size = cellSize;
    if (size.isEmpty) return const CellOffset(0, 0);
    final position = offset - _origin;
    final col = (position.dx / size.width).floor();
    final row = (position.dy / size.height).floor() + _firstRow;
    return CellOffset(
      col.clamp(0, _terminal.viewWidth - 1),
      row.clamp(0, _terminal.buffer.height - 1),
    );
  }

  /// [global], a position on the screen, in the view's coordinates.
  Offset globalToLocal(Offset global) =>
      _box?.globalToLocal(global) ?? Offset.zero;

  /// [local], a position in the view, on the screen.
  Offset localToGlobal(Offset local) =>
      _box?.localToGlobal(local) ?? Offset.zero;

  RenderBox? get _box {
    final box = _viewKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// The corner of the first visible cell: the padding.
  Offset get _origin {
    final view = _viewKey.currentState;
    if (view == null) return Offset.zero;
    // From the centre: a turned cell's rectangle has another top-left corner.
    final cell = view.globalCellRect(const GridPoint.viewport(0, 0));
    return globalToLocal(cell.center) - cellSize.center(Offset.zero);
  }

  /// The buffer row at the top of the view.
  int get _firstRow =>
      terminalInternals(_terminal).vtController.scrollbar.offset;
}
