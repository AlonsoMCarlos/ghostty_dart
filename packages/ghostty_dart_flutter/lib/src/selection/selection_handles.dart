import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

import '../seams/terminal_geometry.dart';
import '../seams/terminal_seams.dart';

/// The handles at both ends of a selection made by touch (ADR 0011).
///
/// Drag one to move its end; past the top or the bottom of the grid the
/// viewport scrolls. Never exported.
///
/// They are children of the view, not of an `Overlay`, so they need no
/// ancestor, and scale and move with it. A handle that would hang out of the
/// view (below the last row, left of the first column) is moved inside, where
/// it can be touched.
class TerminalSelectionHandles extends StatefulWidget {
  /// Handles over [source]'s terminal, shown while [active] is `true` and
  /// something is selected.
  const TerminalSelectionHandles({
    super.key,
    required this.source,
    required this.pointer,
    required this.viewport,
    required this.geometry,
    required this.active,
    required this.controls,
    required this.onPointerDown,
  });

  /// Notifies when the selection or the viewport may have moved, and gives
  /// the theme.
  final TerminalFrameSource source;

  /// The selection.
  final TerminalPointerSink pointer;

  /// What scrolls when a handle leaves the grid.
  final TerminalViewport viewport;

  /// Where the cells are.
  final TerminalGeometry geometry;

  /// Whether the selection was made by touch.
  ///
  /// Set to `false` here once nothing is selected.
  final ValueNotifier<bool> active;

  /// The look of the handles; `null` for drops in the cursor's colour.
  final TextSelectionControls? controls;

  /// A handle was pressed.
  final ValueChanged<PointerDownEvent> onPointerDown;

  @override
  State<TerminalSelectionHandles> createState() =>
      _TerminalSelectionHandlesState();
}

/// The viewport cells at the ends of the selection (`null` when out of view)
/// and the default handles' colour.
typedef _Handles = ({GridPoint? start, GridPoint? end, Color color});

class _TerminalSelectionHandlesState extends State<TerminalSelectionHandles> {
  /// How often a handle past the edge scrolls a row.
  static const _scrollInterval = Duration(milliseconds: 50);

  /// Flutter's `kMinInteractiveDimension`.
  static const _minTouchExtent = 48.0;

  _Handles? _shown;

  // The drag in progress: its pointer, where the centre of the dragged cell
  // would be, and whether it has moved the selection yet.
  int? _dragPointer;
  Offset _dragCell = Offset.zero;
  TextSelectionHandleType? _dragFrom;
  Timer? _scrollTimer;

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_onChanged);
    widget.active.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(TerminalSelectionHandles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.source, widget.source)) {
      oldWidget.source.removeListener(_onChanged);
      widget.source.addListener(_onChanged);
      _endDrag();
    }
  }

  @override
  void dispose() {
    widget.source.removeListener(_onChanged);
    widget.active.removeListener(_onChanged);
    // The pointer still reports here after the view is gone.
    _endDrag();
    super.dispose();
  }

  void _onChanged() {
    if (!widget.active.value && _shown == null) return;
    // A notification can come while the tree is being built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _refresh());
    } else {
      _refresh();
    }
  }

  void _refresh() {
    if (!mounted) return;
    final handles = _read();
    if (handles == null) widget.active.value = false;
    if (handles != _shown) setState(() {});
  }

  _Handles? _read() {
    if (!widget.active.value || widget.pointer.isDisposed) return null;
    final selection = widget.pointer.selection?.ordered();
    if (selection == null) return null;
    GridPoint? visible(GridRef ref) {
      final point = ref.pointIn(PointSpace.viewport);
      return point != null && point.y < widget.geometry.rows ? point : null;
    }

    return (
      start: visible(selection.start),
      end: visible(selection.end),
      color: widget.source.theme.cursor.withValues(alpha: 1),
    );
  }

  void _onDown(
    PointerDownEvent event,
    TextSelectionHandleType type,
    GridPoint cell,
  ) {
    widget.onPointerDown(event);
    if (_dragPointer != null) return;
    _dragPointer = event.pointer;
    _dragFrom = type;
    _dragCell = widget.geometry.cellRect(cell.x, cell.y).center;
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _dragPointer) return;
    _dragCell += event.localDelta;
    _moveEnd();
    final grid = widget.geometry.gridRect;
    if (_dragCell.dy >= grid.top && _dragCell.dy < grid.bottom) {
      _scrollTimer?.cancel();
      _scrollTimer = null;
    } else {
      _scrollTimer ??= Timer.periodic(_scrollInterval, (_) => _scroll());
    }
  }

  void _onUp(PointerEvent event) {
    if (event.pointer == _dragPointer) _endDrag();
  }

  void _endDrag() {
    _dragPointer = null;
    _scrollTimer?.cancel();
    _scrollTimer = null;
  }

  void _scroll() {
    if (widget.viewport.isDisposed) return _endDrag();
    final up = _dragCell.dy < widget.geometry.gridRect.top;
    widget.viewport.scrollViewport(ViewportScroll.delta(up ? -1 : 1));
    _moveEnd();
  }

  /// Moves the dragged end of the selection to the cell under [_dragCell].
  void _moveEnd() {
    final pointer = widget.pointer;
    final selection = pointer.isDisposed ? null : pointer.selection;
    if (selection == null) return _endDrag();
    final cell = widget.geometry.viewportCellAt(_dragCell);
    // From the first move on, the selection starts at the end that stays, so
    // the terminal keeps track of it while output scrolls the text.
    final from = _dragFrom;
    final fixed = switch (from) {
      null => selection.start,
      TextSelectionHandleType.left => selection.ordered().end,
      _ => selection.ordered().start,
    }.pointIn(PointSpace.screen);
    if (fixed == null) return _endDrag();
    if (from == null && selection.end.pointIn(PointSpace.viewport) == cell) {
      return;
    }
    final moved = pointer.terminal.selectRange(
      fixed,
      cell,
      rectangle: selection.isRectangle,
    );
    if (moved == null) return;
    _dragFrom = null;
    pointer.selection = moved;
  }

  @override
  Widget build(BuildContext context) {
    final handles = _shown = _read();
    if (handles == null) return const SizedBox.shrink();
    final controls = widget.controls ?? _DropHandles(handles.color);
    return Stack(
      children: [
        for (final (type, cell) in [
          (TextSelectionHandleType.left, handles.start),
          (TextSelectionHandleType.right, handles.end),
        ])
          if (cell != null) ?_handle(context, controls, type, cell),
      ],
    );
  }

  Widget? _handle(
    BuildContext context,
    TextSelectionControls controls,
    TextSelectionHandleType type,
    GridPoint cell,
  ) {
    final geometry = widget.geometry;
    final lineHeight = geometry.metrics.height;
    final size = controls.getHandleSize(lineHeight);
    if (size.isEmpty) return null;
    final rect = geometry.cellRect(cell.x, cell.y);
    final corner = type == TextSelectionHandleType.left
        ? rect.bottomLeft
        : rect.bottomRight;
    final origin = corner - controls.getHandleAnchor(type, lineHeight);
    final view = geometry.viewSize;
    final handle =
        Offset(
          clampDouble(origin.dx, 0, math.max(0, view.width - size.width)),
          clampDouble(origin.dy, 0, math.max(0, view.height - size.height)),
        ) &
        size;
    // A finger needs more room than the drawing, as in Flutter's own handles.
    final touch = handle.expandToInclude(
      Rect.fromCircle(center: handle.center, radius: _minTouchExtent / 2),
    );
    return Positioned.fromRect(
      key: ValueKey(type),
      rect: touch,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        // Takes the drag from an enclosing scrollable or page view.
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
        },
        child: Listener(
          onPointerDown: (event) => _onDown(event, type, cell),
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onUp,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              handle.left - touch.left,
              handle.top - touch.top,
              touch.right - handle.right,
              touch.bottom - handle.bottom,
            ),
            child: controls.buildHandle(context, type, lineHeight),
          ),
        ),
      ),
    );
  }
}

/// The default handles: a drop that hangs from the corner of the cell.
class _DropHandles extends EmptyTextSelectionControls {
  _DropHandles(this.color);

  static const _size = 22.0;

  final Color color;

  @override
  Size getHandleSize(double textLineHeight) => const Size.square(_size);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      type == TextSelectionHandleType.left
      ? const Offset(_size, 0)
      : Offset.zero;

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    const round = Radius.circular(_size / 2);
    final left = type == TextSelectionHandleType.left;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.only(
          topLeft: left ? round : Radius.zero,
          topRight: left ? Radius.zero : round,
          bottomLeft: round,
          bottomRight: round,
        ),
      ),
      child: const SizedBox.square(dimension: _size),
    );
  }
}
