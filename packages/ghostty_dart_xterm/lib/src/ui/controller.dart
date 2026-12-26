// Ported from package:xterm 4.0.0 (lib/src/ui/controller.dart).
// Copyright (c) 2020 xuty. MIT License, see LICENSE.xterm.
// Changed: while a TerminalView shows it, the controller mirrors the
// view's terminal: setSelection, setSelectionMode and clearSelection
// change libghostty-vt's selection, `selection` reads it (so selections
// made with the mouse show here), and highlights are painted by
// ghostty_dart_flutter over the text and the selection (ADR 0013). It has
// xterm2's search highlights and underlines (ADR 0016).

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:ghostty_dart/ghostty_dart.dart'
    show GridPoint, PointSpace, TerminalScreen, VtTerminalSelection;
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart'
    show VtTerminalController, VtTerminalHighlight, VtTerminalTheme;

import '../base/disposable.dart';
import '../core/buffer/buffer.dart';
import '../core/buffer/cell_offset.dart';
import '../core/buffer/line.dart';
import '../core/buffer/range.dart';
import '../core/buffer/range_block.dart';
import '../core/buffer/range_line.dart';
import '../core/buffer/terminal_engine.dart';
import '../core/buffer/tracked_anchor.dart';
import '../terminal.dart';
import 'controller_binding.dart';
import 'pointer_input.dart';
import 'selection_mode.dart';

/// The selection, highlights and pointer settings of a `TerminalView`.
///
/// Create one and pass it to `TerminalView.controller` to read or change
/// the selection, highlight ranges, or choose which pointer events reach
/// the program; listen to it to learn when the selection changes. Dispose
/// it when done (a view disposes only the controller it created itself).
///
/// ```dart
/// final controller = TerminalController();
/// // TerminalView(terminal, controller: controller)
/// final range = controller.selection;
/// if (range != null) print(terminal.buffer.getText(range));
/// ```
///
/// While a `TerminalView` shows it, [selection] is the selection on the
/// screen, including the one the user makes with the mouse, and
/// [setSelection], [setSelectionMode] and [clearSelection] change it.
/// Use one controller per view.
///
/// {@category migrating-from-xterm}
class TerminalController with ChangeNotifier {
  /// A controller with the given selection mode and pointer settings.
  TerminalController({
    SelectionMode selectionMode = SelectionMode.line,
    PointerInputs pointerInputs = const PointerInputs({PointerInput.tap}),
    bool suspendPointerInput = false,
  }) : _selectionMode = selectionMode,
       _pointerInputs = pointerInputs,
       _suspendPointerInputs = suspendPointerInput {
    bindTerminalController(this, _Binding(this));
  }

  CellAnchor? _selectionBase;
  CellAnchor? _selectionExtent;

  /// How selections cover cells: running text ([SelectionMode.line], the
  /// default) or a rectangle ([SelectionMode.block]).
  ///
  /// A view also makes a plain mouse drag select a rectangle in
  /// [SelectionMode.block].
  SelectionMode get selectionMode => _selectionMode;
  SelectionMode _selectionMode;

  /// The set of pointer events which will be used as mouse input for the terminal.
  PointerInputs get pointerInput => _pointerInputs;
  PointerInputs _pointerInputs;

  /// Whether sending pointer events to the terminal is suspended.
  bool get suspendedPointerInputs => _suspendPointerInputs;
  bool _suspendPointerInputs;

  /// The live highlights, in creation order (see [highlight]).
  List<TerminalHighlight> get highlights => _highlights;
  final _highlights = <TerminalHighlight>[];

  /// The matches that [setSearchHighlights] shows.
  ///
  /// From xterm2.
  List<TerminalSearchHighlight> get searchHighlights => _searchHighlights;
  final _searchHighlights = <TerminalSearchHighlight>[];

  /// The index in [searchHighlights] of the current match, or -1 if there are
  /// none.
  ///
  /// From xterm2.
  int get currentSearchHighlight => _currentSearchHighlight;
  int _currentSearchHighlight = -1;

  /// The live underlines, in creation order (see [underline]).
  ///
  /// From xterm2.
  List<TerminalUnderline> get underlines => _underlines;
  final _underlines = <TerminalUnderline>[];

  // The engine of the terminal of the view that shows this controller.
  VtTerminalController? _vt;

  // Whether the selection on the screen is the one [setSelection] made
  // from [_selectionBase] and [_selectionExtent]; false once the user (or
  // anything else) changed it.
  bool _anchorSelection = false;

  // The screen selection last seen, to notice changes made elsewhere.
  _ScreenSelection? _lastSeen;

  // Set while this controller changes the engine's selection.
  bool _changingEngine = false;

  // What the widget paints for each TerminalHighlight, TerminalUnderline and
  // TerminalSearchHighlight, and the anchors it was made from.
  final _nativeHighlights = <Object, _NativeHighlight>{};

  // The screen last seen: highlights of the other one are not painted.
  TerminalScreen? _screen;

  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // The theme that the search highlights are painted in.
  VtTerminalTheme? _searchTheme;

  /// The selected range, or `null` when nothing is selected (or the anchors of
  /// the selection left the buffer).
  ///
  /// Its end is exclusive, as in xterm: a selection of one cell at (x, y) ends
  /// at (x + 1, y).
  BufferRange? get selection {
    final vt = _liveEngine;
    if (vt != null && !_anchorSelection) {
      final current = _readScreenSelection(vt);
      if (current == null) return null;
      final begin = CellOffset(current.start.x, current.start.y);
      final end = CellOffset(current.end.x + 1, current.end.y);
      return current.rectangle
          ? BufferRangeBlock(begin, end)
          : BufferRangeLine(begin, end);
    }

    final base = _selectionBase;
    final extent = _selectionExtent;

    if (base == null || extent == null) {
      return null;
    }

    if (!base.attached || !extent.attached) {
      return null;
    }

    return _createRange(base.offset, extent.offset);
  }

  /// The [selection] if it is in [buffer], else `null`: after the program
  /// switches screens, the other buffer has none.
  ///
  /// From xterm2.
  BufferRange? selectionFor(Buffer buffer) {
    final vt = _liveEngine;
    if (vt != null) {
      final terminal = buffer.terminal;
      final shown =
          terminal is Terminal &&
          identical(terminalEngineOf(terminal)?.controller, vt) &&
          terminal.isUsingAltBuffer == buffer.isAltBuffer;
      return shown ? selection : null;
    }
    final base = _selectionBase;
    final extent = _selectionExtent;
    if (base == null || extent == null) return null;
    return buffer.ownsAnchor(base) && buffer.ownsAnchor(extent)
        ? selection
        : null;
  }

  /// Set selection on the terminal from [base] to [extent].
  ///
  /// This method takes the ownership of [base] and [extent] and will dispose
  /// them when the selection is cleared or changed.
  void setSelection(CellAnchor base, CellAnchor extent, {SelectionMode? mode}) {
    _selectionBase?.dispose();
    _selectionBase = base;

    _selectionExtent?.dispose();
    _selectionExtent = extent;

    if (mode != null) {
      _selectionMode = mode;
    }

    _pushAnchorSelection();
    notifyListeners();
  }

  BufferRange _createRange(CellOffset begin, CellOffset end) {
    switch (selectionMode) {
      case SelectionMode.line:
        return BufferRangeLine(begin, end);
      case SelectionMode.block:
        return BufferRangeBlock(begin, end);
    }
  }

  /// Controls how the terminal behaves when the user selects a range of text.
  ///
  /// The default is [SelectionMode.line]. Setting this to [SelectionMode.block]
  /// enables block selection mode.
  void setSelectionMode(SelectionMode newSelectionMode) {
    // If the new mode is the same as the old mode,
    // nothing has to be changed.
    if (_selectionMode == newSelectionMode) {
      return;
    }
    // Set the new mode.
    _selectionMode = newSelectionMode;
    if (_anchorSelection) {
      _pushAnchorSelection();
    } else {
      _reshapeScreenSelection();
    }
    notifyListeners();
  }

  /// Clears the current selection.
  void clearSelection() {
    _disposeSelectionAnchors();
    _anchorSelection = false;
    final vt = _liveEngine;
    if (vt != null) _changeEngine(vt, vt.clearSelection);
    notifyListeners();
  }

  /// Selects which pointer events are reported to the program while it
  /// tracks the mouse.
  void setPointerInputs(PointerInputs pointerInput) {
    _pointerInputs = pointerInput;
    notifyListeners();
  }

  /// Turns reporting pointer events to the program off (`true`) or back on.
  void setSuspendPointerInput(bool suspend) {
    _suspendPointerInputs = suspend;
    notifyListeners();
  }

  /// Whether [pointerInput] events are reported to the program: they are
  /// in the controller's [PointerInputs] and reporting is not suspended.
  @internal
  bool shouldSendPointerInput(PointerInput pointerInput) {
    // Always return false if pointer input is suspended.
    return _suspendPointerInputs
        ? false
        : _pointerInputs.inputs.contains(pointerInput);
  }

  /// Creates a new highlight on the terminal from [p1] to [p2] with the given
  /// [color].
  ///
  /// The highlight will be removed when the returned object is disposed.
  ///
  /// [p2] is exclusive, as a selection's end. A view paints highlights
  /// over the text and over the selection (xterm paints the selection
  /// last).
  TerminalHighlight highlight({
    required CellAnchor p1,
    required CellAnchor p2,
    required Color color,
  }) {
    final highlight = TerminalHighlight(this, p1: p1, p2: p2, color: color);

    _highlights.add(highlight);
    _addNativeHighlight(highlight);
    // Before a listener gets the chance to dispose it.
    highlight.registerCallback(() {
      _highlights.remove(highlight);
      _removeNative(highlight);
      _notify();
    });
    notifyListeners();

    return highlight;
  }

  /// Underlines the cells from [p1] to [p2] (exclusive) with [color], until the
  /// returned object is disposed.
  ///
  /// It takes the ownership of both anchors. From xterm2.
  TerminalUnderline underline({
    required CellAnchor p1,
    required CellAnchor p2,
    required Color color,
  }) {
    final underline = TerminalUnderline(this, p1: p1, p2: p2, color: color);
    _underlines.add(underline);
    _addNativeUnderline(underline);
    underline.registerCallback(() {
      _underlines.remove(underline);
      _removeNative(underline);
      _notify();
    });
    notifyListeners();
    return underline;
  }

  /// Shows [ranges] of [buffer] as the matches of a search, instead of those it
  /// showed before, and the one at [currentIndex] as the current match.
  ///
  /// A view paints them in the search colours of its theme. They follow their
  /// text. From xterm2.
  ///
  /// Use it with `Terminal.search`.
  void setSearchHighlights(
    Buffer buffer,
    List<BufferRangeLine> ranges, {
    int currentIndex = 0,
  }) {
    _disposeSearchHighlights();
    final height = buffer.height;
    for (final range in ranges) {
      final BufferRange(:begin, :end) = range.normalized;
      if (begin.y < 0 || end.y >= height) continue;
      _searchHighlights.add(
        TerminalSearchHighlight(
          p1: buffer.createAnchorFromOffset(begin),
          p2: buffer.createAnchorFromOffset(end),
        ),
      );
    }
    _currentSearchHighlight = _searchHighlights.isEmpty
        ? -1
        : currentIndex.clamp(0, _searchHighlights.length - 1);
    _searchHighlights.forEach(_addNativeSearchHighlight);
    notifyListeners();
  }

  /// Makes the match at [index] of [searchHighlights] the current one.
  ///
  /// From xterm2.
  void setCurrentSearchHighlight(int index) {
    if (_searchHighlights.isEmpty) return;
    final next = index.clamp(0, _searchHighlights.length - 1);
    final previous = _currentSearchHighlight;
    if (next == previous) return;
    _currentSearchHighlight = next;
    _repaintSearchHighlight(_searchHighlights[previous]);
    _repaintSearchHighlight(_searchHighlights[next]);
    notifyListeners();
  }

  /// Removes the highlights of [setSearchHighlights].
  ///
  /// From xterm2.
  void clearSearchHighlights() {
    if (_searchHighlights.isEmpty) return;
    _disposeSearchHighlights();
    notifyListeners();
  }

  void _disposeSearchHighlights() {
    final highlights = List.of(_searchHighlights);
    _searchHighlights.clear();
    _currentSearchHighlight = -1;
    for (final highlight in highlights) {
      _removeNative(highlight);
      highlight.dispose();
    }
  }

  /// Removes the highlights and the underlines, and frees the anchors that the
  /// controller owns.
  ///
  /// The selection on the screen stays.
  @override
  void dispose() {
    _disposed = true;
    for (final range in [..._highlights, ..._underlines]) {
      range.dispose();
    }
    _disposeSearchHighlights();
    _disposeSelectionAnchors();
    final vt = _vt;
    if (vt != null) _detach(vt);
    super.dispose();
  }

  /* Engine binding (TerminalView) */

  VtTerminalController? get _liveEngine {
    final vt = _vt;
    return vt == null || vt.isDisposed ? null : vt;
  }

  void _attach(VtTerminalController vt) {
    if (identical(_vt, vt)) return;
    final old = _vt;
    if (old != null) _detach(old);
    _vt = vt;
    if (vt.isDisposed) return;
    vt.addListener(_onEngineChanged);
    if (_isShown(_selectionBase, vt) && _isShown(_selectionExtent, vt)) {
      _pushAnchorSelection();
    } else {
      _anchorSelection = false;
      _lastSeen = _readScreenSelection(vt);
    }
    _searchTheme = vt.theme;
    _screen = vt.terminal.activeScreen;
    _addNativeHighlights();
  }

  void _addNativeHighlights() {
    _highlights.forEach(_addNativeHighlight);
    _underlines.forEach(_addNativeUnderline);
    _searchHighlights.forEach(_addNativeSearchHighlight);
  }

  /// Follows what the anchors cannot tell: stops painting the ranges that
  /// `Buffer.clear` detached, and paints those of a screen that is back.
  void _updateNativeHighlights(VtTerminalController vt) {
    final screen = vt.terminal.activeScreen;
    final isOtherScreen = screen != _screen;
    _screen = screen;
    final detached = [
      for (final MapEntry(key: owner, value: native)
          in _nativeHighlights.entries)
        if (_isReleased(native.p1) || _isReleased(native.p2)) owner,
    ];
    detached.forEach(_removeNative);
    if (isOtherScreen) _addNativeHighlights();
  }

  void _detach(VtTerminalController vt) {
    if (!identical(_vt, vt)) return;
    vt.removeListener(_onEngineChanged);
    for (final native in _nativeHighlights.values) {
      native.highlight.dispose();
    }
    _nativeHighlights.clear();
    _vt = null;
    _anchorSelection = false;
    _lastSeen = null;
  }

  void _onEngineChanged() {
    if (_changingEngine) return;
    final vt = _liveEngine;
    if (vt == null) return;
    _updateNativeHighlights(vt);
    if (_searchHighlights.isNotEmpty && vt.theme != _searchTheme) {
      _searchTheme = vt.theme;
      _searchHighlights.forEach(_repaintSearchHighlight);
    }
    final current = _readScreenSelection(vt);
    if (current == _lastSeen) return;
    _lastSeen = current;
    if (_anchorSelection) {
      // Someone else replaced the selection (the user, select all): it
      // is no longer the one the anchors describe.
      _anchorSelection = false;
      _disposeSelectionAnchors();
    }
    notifyListeners();
  }

  void _disposeSelectionAnchors() {
    _selectionBase?.dispose();
    _selectionBase = null;
    _selectionExtent?.dispose();
    _selectionExtent = null;
  }

  /// Runs [change] on [vt] without treating its notification as an
  /// outside change, then records the resulting selection.
  void _changeEngine(VtTerminalController vt, void Function() change) {
    _changingEngine = true;
    try {
      change();
    } finally {
      _changingEngine = false;
    }
    _lastSeen = _readScreenSelection(vt);
  }

  /// Shows the anchors' selection on the bound terminal.
  void _pushAnchorSelection() {
    final vt = _liveEngine;
    if (vt == null) return;
    final base = _selectionBase;
    final extent = _selectionExtent;
    // Anchors of another terminal or screen select nothing here.
    _anchorSelection = _isShown(base, vt) && _isShown(extent, vt);
    final cells = _anchorSelection && base!.attached && extent!.attached
        ? _inclusiveCells(_createRange(base.offset, extent.offset), vt.cols)
        : null;
    _changeEngine(vt, () {
      vt.selection = cells == null
          ? null
          : vt.terminal.selectRange(
              GridPoint.screen(cells.$1.x, cells.$1.y),
              GridPoint.screen(cells.$2.x, cells.$2.y),
              rectangle: selectionMode == SelectionMode.block,
            );
    });
  }

  /// Re-selects the screen selection in the current [selectionMode].
  void _reshapeScreenSelection() {
    final vt = _liveEngine;
    if (vt == null) return;
    final current = _readScreenSelection(vt);
    final rectangle = selectionMode == SelectionMode.block;
    if (current == null || current.rectangle == rectangle) return;
    _changeEngine(vt, () {
      vt.selection = vt.terminal.selectRange(
        current.start,
        current.end,
        rectangle: rectangle,
      );
    });
  }

  void _addNativeHighlight(TerminalHighlight highlight) => _addNative(
    highlight,
    (highlight.p1, highlight.p2),
    (vt, start, end) => vt.addHighlight(start, end, color: highlight.color),
  );

  void _addNativeUnderline(TerminalUnderline underline) => _addNative(
    underline,
    (underline.p1, underline.p2),
    (vt, start, end) => vt.addUnderline(start, end, color: underline.color),
  );

  void _addNativeSearchHighlight(TerminalSearchHighlight highlight) =>
      _addNative(highlight, (highlight.p1, highlight.p2), (vt, start, end) {
        final theme = vt.theme;
        final isCurrent = identical(
          highlight,
          _searchHighlights[_currentSearchHighlight],
        );
        return vt.addHighlight(
          start,
          end,
          color: isCurrent
              ? theme.searchHitBackgroundCurrent
              : theme.searchHitBackground,
          textColor: theme.searchHitForeground,
        );
      });

  void _repaintSearchHighlight(TerminalSearchHighlight highlight) {
    _removeNative(highlight);
    _addNativeSearchHighlight(highlight);
  }

  void _removeNative(Object owner) {
    final native = _nativeHighlights.remove(owner);
    if (native == null) return;
    final vt = _liveEngine;
    if (vt == null) return native.highlight.dispose();
    _changeEngine(vt, native.highlight.dispose);
  }

  /// Has the widget paint the cells between [anchors] for [owner] as [add]
  /// does, if they are on the screen.
  void _addNative(
    Object owner,
    (CellAnchor, CellAnchor) anchors,
    VtTerminalHighlight Function(VtTerminalController, GridPoint, GridPoint)
    add,
  ) {
    final vt = _liveEngine;
    if (vt == null || _nativeHighlights.containsKey(owner)) return;
    final (p1, p2) = anchors;
    if (!_isShown(p1, vt) || !_isShown(p2, vt)) return;
    if (!p1.attached || !p2.attached) return;
    // An empty range paints nothing, as in xterm.
    final cells = _inclusiveCells(
      BufferRangeLine(p1.offset, p2.offset),
      vt.cols,
    );
    if (cells == null) return;
    _changeEngine(vt, () {
      final highlight = add(
        vt,
        GridPoint.screen(cells.$1.x, cells.$1.y),
        GridPoint.screen(cells.$2.x, cells.$2.y),
      );
      _nativeHighlights[owner] = (p1: p1, p2: p2, highlight: highlight);
    });
  }
}

typedef _NativeHighlight = ({
  CellAnchor p1,
  CellAnchor p2,
  VtTerminalHighlight highlight,
});

/// Whether [anchor] is in the buffer that [vt] shows now.
bool _isShown(CellAnchor? anchor, VtTerminalController vt) {
  final lines = anchor == null ? null : bufferLinesOf(anchor);
  return lines != null &&
      identical(lines.engine?.controller, vt) &&
      lines.isActive;
}

/// Whether [anchor] no longer follows any cell. Cheap: it asks nothing of the
/// engine, whose own highlight already follows a cell that left the scrollback.
bool _isReleased(CellAnchor anchor) =>
    anchor is TrackedCellAnchor && anchor.ref.isDisposed;

/// The first and last cell (both inclusive) of xterm's [range], whose end
/// is exclusive, on a screen [cols] wide; `null` for an empty range.
(CellOffset, CellOffset)? _inclusiveCells(BufferRange range, int cols) {
  final normalized = range.normalized;
  final begin = normalized.begin;
  final end = normalized.end;
  if (cols <= 0) return null;
  if (normalized is BufferRangeBlock) {
    final left = begin.x < end.x ? begin.x : end.x;
    final right = (begin.x < end.x ? end.x : begin.x).clamp(0, cols);
    if (right <= left) return null;
    final top = begin.y < end.y ? begin.y : end.y;
    final bottom = begin.y < end.y ? end.y : begin.y;
    return (CellOffset(left, top), CellOffset(right - 1, bottom));
  }
  if (!begin.isBefore(end)) return null;
  final last = end.x > 0
      ? CellOffset(end.x.clamp(1, cols) - 1, end.y)
      : CellOffset(cols - 1, end.y - 1);
  final first = CellOffset(begin.x.clamp(0, cols - 1), begin.y);
  if (last.isBefore(first)) return null;
  return (first, last);
}

/// A selection on the screen: its first and last cell (screen space,
/// in line order) and whether it is a rectangle.
@immutable
final class _ScreenSelection {
  const _ScreenSelection(this.start, this.end, this.rectangle);

  final GridPoint start;
  final GridPoint end;
  final bool rectangle;

  @override
  bool operator ==(Object other) =>
      other is _ScreenSelection &&
      other.start == start &&
      other.end == end &&
      other.rectangle == rectangle;

  @override
  int get hashCode => Object.hash(start, end, rectangle);
}

_ScreenSelection? _readScreenSelection(VtTerminalController vt) {
  try {
    final current = vt.selection?.ordered();
    if (current == null) return null;
    final start = current.start.pointIn(PointSpace.screen);
    final end = current.end.pointIn(PointSpace.screen);
    if (start == null || end == null) return null;
    return _ScreenSelection(start, end, current.isRectangle);
  } on StateError {
    // Read from inside a terminal callback: nothing reliable to report.
    return null;
  }
}

final class _Binding implements TerminalControllerBinding {
  _Binding(this._controller);

  final TerminalController _controller;

  @override
  void attach(VtTerminalController vt) => _controller._attach(vt);

  @override
  void detach(VtTerminalController vt) => _controller._detach(vt);
}

/// A coloured range of a terminal, made by [TerminalController.highlight];
/// [dispose] removes it.
class TerminalHighlight with Disposable {
  /// The controller that made this highlight.
  final TerminalController owner;

  /// The first cell.
  final CellAnchor p1;

  /// The end, exclusive.
  final CellAnchor p2;

  /// The colour painted over the range (its alpha is kept).
  final Color color;

  /// A highlight of [owner] from [p1] to [p2]; use
  /// [TerminalController.highlight], which also shows it.
  TerminalHighlight(
    this.owner, {
    required this.p1,
    required this.p2,
    required this.color,
  });

  /// Returns the range of the highlight.
  ///
  /// May be null if the anchors that define the highlight are not attached to
  /// the terminal.
  BufferRange? get range {
    if (!p1.attached || !p2.attached) {
      return null;
    }
    return BufferRangeLine(p1.offset, p2.offset);
  }

  /// The [range] if it is in [buffer], else `null`.
  ///
  /// From xterm2.
  BufferRange? rangeFor(Buffer buffer) => _rangeIn(buffer, p1, p2);
}

/// An underlined range of a terminal, made by [TerminalController.underline];
/// [dispose] removes it.
///
/// From xterm2.
class TerminalUnderline with Disposable {
  /// An underline of [owner] from [p1] to [p2]; use
  /// [TerminalController.underline], which also shows it.
  TerminalUnderline(
    this.owner, {
    required this.p1,
    required this.p2,
    required this.color,
  }) {
    registerCallback(p1.dispose);
    registerCallback(p2.dispose);
  }

  /// The controller that made this underline.
  final TerminalController owner;

  /// The first cell.
  final CellAnchor p1;

  /// The end, exclusive.
  final CellAnchor p2;

  /// The colour of the line.
  final Color color;

  /// The underlined cells, or `null` once they left the buffer.
  BufferRange? get range =>
      p1.attached && p2.attached ? BufferRangeLine(p1.offset, p2.offset) : null;

  /// The [range] if it is in [buffer], else `null`.
  BufferRange? rangeFor(Buffer buffer) => _rangeIn(buffer, p1, p2);
}

/// A match shown by [TerminalController.setSearchHighlights].
///
/// From xterm2.
class TerminalSearchHighlight {
  /// A match from [p1] to [p2].
  TerminalSearchHighlight({required this.p1, required this.p2});

  /// The first cell.
  final CellAnchor p1;

  /// The end, exclusive.
  final CellAnchor p2;

  /// The cells of the match if they are in [buffer], else `null`.
  BufferRangeLine? rangeFor(Buffer buffer) => _rangeIn(buffer, p1, p2);

  /// Frees both anchors.
  ///
  /// The controller does it for the matches it shows.
  void dispose() {
    p1.dispose();
    p2.dispose();
  }
}

BufferRangeLine? _rangeIn(Buffer buffer, CellAnchor p1, CellAnchor p2) =>
    buffer.ownsAnchor(p1) && buffer.ownsAnchor(p2)
    ? BufferRangeLine(p1.offset, p2.offset)
    : null;
