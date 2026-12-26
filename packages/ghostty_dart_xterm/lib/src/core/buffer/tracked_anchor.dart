import 'package:ghostty_dart/ghostty_dart.dart';

import '../../utils/circular_buffer.dart';
import 'buffer_lines.dart';
import 'cell_offset.dart';
import 'line.dart';

/// An anchor created on a line read from a terminal: libghostty-vt tracks its
/// cell (a [TrackedGridRef]), so it follows the cell through scrolling and
/// reflow until the cell leaves the scrollback.
///
/// Never exported; `TerminalController` reads [ref] and [terminal].
final class TrackedCellAnchor extends CellAnchor {
  /// Creates an anchor at cell [offset] of [owner], tracked by [ref], for
  /// the buffer whose lines are [lines].
  TrackedCellAnchor(
    super.offset, {
    required BufferLine super.owner,
    required this.ref,
    required this.lines,
  }) : _past = lines.isRowEnd(offset) ? 1 : 0;

  /// The tracked reference; disposed with the anchor or the terminal.
  final TrackedGridRef ref;

  /// The lines of the buffer the anchor was created in.
  final BufferLines lines;

  /// How many columns the anchor is after the tracked cell. 1 at the end of a
  /// row, where there is no cell: the exclusive end of a range that takes the
  /// whole row. Any number after a move while the screen of [lines] was not
  /// the active one, which is the only one whose cells can be tracked anew.
  int _past;

  // After a reflow the distance may not fit in the row any more.
  int _columnOf(GridPoint point) =>
      _past == 0 ? point.x : (point.x + _past).clamp(0, lines.buffer.viewWidth);

  /// The `Terminal` the anchor belongs to.
  Object get terminal => lines.buffer.terminal;

  /// The tracked cell's position (screen space: row 0 is the oldest
  /// scrollback row), or `null` when it left the scrollback, the anchor
  /// was disposed or the terminal was disposed.
  GridPoint? get point {
    if (ref.isDisposed || (lines.engine?.isDisposed ?? true)) return null;
    return ref.pointIn(PointSpace.screen);
  }

  @override
  int get x {
    final point = this.point;
    return point == null ? super.x : _columnOf(point);
  }

  @override
  int get y {
    final point = this.point;
    if (point == null) {
      throw StateError('the anchor is not attached');
    }
    return point.y;
  }

  @override
  CellOffset get offset {
    final point = this.point;
    if (point == null) {
      throw StateError('the anchor is not attached');
    }
    return CellOffset(_columnOf(point), point.y);
  }

  /// The current line of the anchored cell (a fresh snapshot), or `null`
  /// when the anchor is not attached.
  @override
  BufferLine? get line {
    final point = this.point;
    if (point == null) return null;
    final length = lines.length;
    return point.y < length ? lines.itemAt(point.y) : null;
  }

  @override
  bool get attached => point != null;

  @override
  void reparent(BufferLine owner, int offset) {
    super.reparent(owner, offset);
    if (ref.isDisposed) return;
    if (owner.attached &&
        identical(indexedItemOwner(owner), lines) &&
        lines.isActive) {
      _moveTo(offset, owner.index);
    } else {
      ref.dispose();
    }
  }

  @override
  void reposition(int offset) {
    super.reposition(offset);
    final point = this.point;
    if (point == null) return;
    if (lines.isActive) {
      _moveTo(offset, point.y);
    } else {
      _past = offset - point.x;
    }
  }

  void _moveTo(int offset, int row) {
    _past = lines.isRowEnd(offset) ? 1 : 0;
    ref.moveTo(GridPoint.screen(offset - _past, row));
  }

  @override
  void dispose() {
    super.dispose();
    if (!ref.isDisposed) ref.dispose();
  }
}

/// The lines of the buffer that [anchor] is in, or `null` if it is detached.
BufferLines? bufferLinesOf(CellAnchor anchor) {
  if (anchor is TrackedCellAnchor) return anchor.lines;
  final line = anchor.line;
  final owner = line == null ? null : indexedItemOwner(line);
  return owner is BufferLines ? owner : null;
}

/// A tracked anchor at cell [offset] of [line] when [line] is a current
/// line read from a terminal, else `null` (the caller makes xterm's plain
/// anchor).
CellAnchor? createTrackedAnchor(BufferLine line, int offset) {
  final owner = indexedItemOwner(line);
  return owner is BufferLines ? owner.track(line, offset) : null;
}
