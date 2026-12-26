import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

import '../../scroll/row_accumulator.dart';
import '../../scroll/scroll_inertia.dart';
import '../../scroll/terminal_scroll_router.dart';
import '../../seams/terminal_geometry.dart';
import '../../seams/terminal_seams.dart';
import '../input_hooks.dart';
import 'mouse_reports.dart';
import 'pointer_mapping.dart';

/// Called with the details of a primary tap or a secondary release and the
/// viewport cell under it (see [TerminalPointerScope.onTapUp]), the shape of
/// xterm 4.0.0's `onTapUp` with a [GridPoint] for its `CellOffset`.
///
/// Never exported.
typedef TerminalTapUpCallback =
    void Function(TapUpDetails details, GridPoint cell);

/// Called with the details of a secondary press and the viewport cell under it
/// (see [TerminalPointerScope.onSecondaryTapDown]).
///
/// Never exported.
typedef TerminalTapDownCallback =
    void Function(TapDownDetails details, GridPoint cell);

/// The devices that go through gesture recognizers (and so compete in the
/// gesture arena with enclosing scrollables, page views and drawers).
const _arenaDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  // Android's Voice Access scrolls with it.
  PointerDeviceKind.unknown,
};

/// Mouse, touch, stylus, trackpad and wheel input for the view (ADR 0011).
///
/// Never exported.
///
/// **Mouse** (raw pointer events, so reports never wait for the gesture
/// arena). While the program tracks the mouse (DEC 9, 1000, 1002, 1003),
/// presses, releases and motion are reported to it through
/// [TerminalPointerSink.sendMouse]. Holding Shift bypasses the reports and
/// selects instead, unless the program asked for those events too
/// ([TerminalPointerSink.tracksShiftedMouse]), as in Ghostty by default.
/// Otherwise the primary button selects through a [SelectionGesture] that
/// this widget creates and disposes:
/// - drag selects cells; a double click selects words and a triple click
///   lines (the drag then extends by words or lines);
/// - a block (rectangle) selection is made while Option is held on Apple
///   platforms and Ctrl+Alt (or Super+Alt) elsewhere, re-read on every
///   drag event, as Ghostty does (Alt+drag usually moves the window on
///   Linux and Windows);
/// - dragging past the top or bottom edge autoscrolls every 15 ms
///   (Ghostty's `selection_scroll_ms`);
/// - Shift+click (and Shift+drag) extends the current selection to the
///   pointer, reading the selection again every time.
///
/// **Wheel.** Pixel deltas are accumulated into rows of the cell height
/// and routed by [TerminalScrollRouter]: wheel reports while the program
/// tracks the mouse, raw cursor keys on the alternate screen with DEC
/// 1007, otherwise the viewport. libghostty keeps a scrolled-back viewport
/// anchored while output arrives. A macOS mouse wheel scrolls at least one
/// line of three rows per discrete notch, as Ghostty does
/// ([wheelScrollExtent]).
///
/// **Touch, stylus and trackpad** go through gesture recognizers, so they
/// compete fairly with enclosing scrollables: a vertical drag (a
/// two-finger trackpad pan included) scrolls like the wheel, but is only
/// claimed while there is something to scroll
/// ([TerminalScrollRouter.canScroll]); a long press selects the word
/// under it and a drag extends it (keeping the word); a tap clears the
/// selection, or is reported as a left click while the program tracks
/// the mouse. A tap that does not clear a selection opens the soft
/// keyboard ([onKeyboardTap]).
///
/// **Cursor.** The I-beam over text, the arrow while the program tracks
/// the mouse, the program's OSC 22 shape when it set one, and a crosshair
/// while a drag would select a block.
///
/// **Report hooks** ([reports]). The filter is asked for each press (mouse
/// and touch tap), wheel step and motion event that would be reported;
/// a refused press handles its whole gesture as if the program did not
/// track the mouse, a refused wheel step scrolls as if untracked, and
/// refused motion is dropped. The release of a reported press is never
/// filtered. Every report that passes goes through [MouseReports.send].
///
/// [pointer] must stay the same object while the view shows the same
/// controller: a different one ends the press in progress and drops the
/// click sequence.
class TerminalPointerScope extends StatefulWidget {
  /// Pointer input over [child].
  const TerminalPointerScope({
    super.key,
    required this.pointer,
    required this.viewport,
    required this.keys,
    required this.geometry,
    required this.child,
    this.text,
    this.mouseCursor,
    this.onPointerDown,
    this.onKeyboardTap,
    this.onTapUp,
    this.onSecondaryTapDown,
    this.onSecondaryTapUp,
    this.onLongPressStart,
    this.reports = MouseReports.none,
    this.onScroll,
    this.physics,
    this.maxProgramInertiaRows,
    this.touchSelection,
    this.wordBoundaryCodepoints,
    this.rectangleSelection = false,
  });

  /// Where mouse reports and selections go.
  final TerminalPointerSink pointer;

  /// The scrollback position, for wheel scrolling.
  final TerminalViewport viewport;

  /// Fallback for alternate-scroll arrow keys when [text] is not given.
  final TerminalKeySink keys;

  /// Where the raw alternate-scroll (DEC 1007) sequences go, byte for byte what
  /// Ghostty sends.
  ///
  /// Without it they go through [keys], whose encoder differs from Ghostty
  /// under the Kitty keyboard protocol.
  final TerminalTextSink? text;

  /// Where the grid is, to map pointer positions to cells.
  final TerminalGeometry geometry;

  /// The rest of the view.
  final Widget child;

  /// The cursor shown instead of the I-beam over text, or `null` for
  /// [SystemMouseCursors.text].
  ///
  /// The program's OSC 22 shapes and the arrow while it tracks the mouse still
  /// apply.
  final MouseCursor? mouseCursor;

  /// Called first for every pointer press of any device, whether it is
  /// reported to the program, selects or scrolls; for example to request
  /// focus or show the soft keyboard.
  final ValueChanged<PointerDownEvent>? onPointerDown;

  /// A touch or stylus tap that should open the soft keyboard.
  ///
  /// Not one that clears the selection or stops the inertia, nor a finger
  /// that was down together with another. Called before [onTapUp].
  final VoidCallback? onKeyboardTap;

  /// A primary click or tap that selected nothing (no drag, no double
  /// click) and was not reported to the program, with its viewport cell.
  final TerminalTapUpCallback? onTapUp;

  /// A secondary (right) mouse press that was not reported to the
  /// program, with its viewport cell.
  final TerminalTapDownCallback? onSecondaryTapDown;

  /// The release of a secondary press passed to [onSecondaryTapDown].
  final TerminalTapUpCallback? onSecondaryTapUp;

  /// Called for a long press instead of selecting the word under it.
  final void Function(LongPressStartDetails details, GridPoint cell)?
  onLongPressStart;

  /// The view's mouse report filter and hook (see the class docs).
  final MouseReports reports;

  /// The app's `VtTerminalView.onTerminalScroll`.
  final VtTerminalScrollHook? onScroll;

  /// The inertia of a drag, over the ambient [ScrollBehavior]'s physics.
  final ScrollPhysics? physics;

  /// The most rows one drag's inertia sends to the program; `null` for as
  /// many as the grid has.
  final int? maxProgramInertiaRows;

  /// Set to whether the last selection gesture was a touch (or stylus) long
  /// press rather than a mouse.
  final ValueNotifier<bool>? touchSelection;

  /// The codepoints that end a word for double-click and long-press word
  /// selection; `null` uses libghostty's default set.
  ///
  /// Changing it creates a new selection gesture.
  final List<int>? wordBoundaryCodepoints;

  /// Whether a plain primary drag selects a block (rectangle).
  ///
  /// When `false`, the modifier rule still selects one.
  final bool rectangleSelection;

  @override
  State<TerminalPointerScope> createState() => TerminalPointerScopeState();
}

/// What the mouse button that is down is doing.
enum _Route {
  /// No button is down (or the press is ignored).
  none,

  /// Mouse buttons are reported to the program.
  report,

  /// The primary button drives the selection gesture.
  select,

  /// Shift+click: the end of the selection follows the pointer.
  extend,

  /// A secondary press that was not reported.
  secondary,
}

/// A vertical drag recognizer that only takes part while [canScroll] says
/// a scroll would do something, so an enclosing scrollable keeps the drag
/// over a terminal with nothing to scroll.
class _TerminalDragRecognizer extends VerticalDragGestureRecognizer {
  _TerminalDragRecognizer({
    required this.canScroll,
    super.debugOwner,
    super.supportedDevices,
  });

  final bool Function() canScroll;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      canScroll() && super.isPointerAllowed(event);

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) =>
      canScroll() && super.isPointerPanZoomAllowed(event);
}

/// The pointer layer's state: the press in progress, the selection
/// gesture, the accumulators and timers, and the cursor.
class TerminalPointerScopeState extends State<TerminalPointerScope>
    with SingleTickerProviderStateMixin {
  /// Ghostty's default `click-repeat-interval` off macOS
  /// (`src/config/Config.zig` at tag `vt-1.0.0`). Flutter exposes no OS
  /// double-click interval (`kDoubleTapTimeout` is a fixed 300 ms for
  /// touch).
  static const _repeatInterval = Duration(milliseconds: 500);

  /// Ghostty's `selection_scroll_ms` (`src/termio/Thread.zig` at tag
  /// `vt-1.0.0`).
  static const _autoscrollInterval = Duration(milliseconds: 15);

  SelectionGesture? _gesture;
  _Route _route = _Route.none;
  int? _activePointer;

  /// The buttons reported as pressed to the program.
  int _reportedButtons = 0;

  /// The buttons held during a reported gesture whose press the report
  /// filter refused: neither their press nor their release is reported.
  int _refusedButtons = 0;

  /// The last cell a motion report was sent for (motion de-duplication,
  /// done here because the controller's encoder keeps `trackLastCell`
  /// off).
  GridPoint? _lastMotionCell;
  int _lastMotionButtons = -1;

  final _wheelRows = RowAccumulator();
  final _wheelStream = WheelStream();
  final _wheelCols = RowAccumulator();
  final _dragRows = RowAccumulator();
  Offset _dragLocal = Offset.zero;
  PointerDeviceKind _dragKind = PointerDeviceKind.touch;

  late final ScrollInertia _inertia;
  late ScrollBehavior _scrollBehavior;
  late ScrollPhysics _physics;

  /// What the inertia in progress moves. It stops when any of it changes: a
  /// fling over the scrollback must not become arrows for the program that
  /// has just opened.
  late bool _inertiaToProgram;
  int _inertiaUserInputs = 0;

  /// The rows the inertia in progress sent to the program.
  int _inertiaSent = 0;

  /// Whether the press in progress (or the last one) stopped the inertia;
  /// that touch does nothing else, as in Flutter's scrollables.
  bool _pressStoppedInertia = false;
  final _pressed = <int>{};

  /// Whether two fingers were down at once since the last time none was.
  bool _fingersOverlapped = false;

  DeviceGestureSettings? _gestureSettings;

  Timer? _autoscrollTimer;
  Offset _lastLocal = Offset.zero;

  /// The word a touch long press selected, in screen coordinates, so a
  /// drag extends from whichever end keeps it.
  GridPoint? _wordStart;
  GridPoint? _wordEnd;

  MouseCursor _cursor = SystemMouseCursors.text;
  bool _cursorUpdateScheduled = false;

  late final Map<Type, GestureRecognizerFactory> _gestures = {
    _TerminalDragRecognizer:
        GestureRecognizerFactoryWithHandlers<_TerminalDragRecognizer>(
          () => _TerminalDragRecognizer(
            canScroll: () => _physics.allowUserScrolling && _router.canScroll,
            debugOwner: this,
            supportedDevices: {..._arenaDevices, PointerDeviceKind.trackpad},
          ),
          (recognizer) => recognizer
            ..gestureSettings = _gestureSettings
            // Report the slop distance too, so no scroll is lost.
            ..dragStartBehavior = DragStartBehavior.down
            ..minFlingDistance = _physics.minFlingDistance
            ..minFlingVelocity = _physics.minFlingVelocity
            ..maxFlingVelocity = _physics.maxFlingVelocity
            ..velocityTrackerBuilder = _scrollBehavior.velocityTrackerBuilder(
              context,
            )
            ..onStart = _onDragStart
            ..onUpdate = _onDragUpdate
            ..onEnd = _onDragEnd,
        ),
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(
            debugOwner: this,
            supportedDevices: _arenaDevices,
          ),
          (recognizer) => recognizer
            ..gestureSettings = _gestureSettings
            ..onLongPressStart = _onLongPressStart
            ..onLongPressMoveUpdate = _onLongPressMove,
        ),
    TapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(
            debugOwner: this,
            supportedDevices: _arenaDevices,
          ),
          (recognizer) => recognizer
            ..gestureSettings = _gestureSettings
            ..onTapUp = _onTouchTap,
        ),
  };

  TerminalPointerSink get _pointer => widget.pointer;
  TerminalGeometry get _geometry => widget.geometry;

  TerminalScrollRouter get _router => TerminalScrollRouter(
    viewport: widget.viewport,
    pointer: widget.pointer,
    keys: widget.keys,
    text: widget.text,
    reports: widget.reports,
    hook: widget.onScroll,
  );

  @override
  void initState() {
    super.initState();
    _inertia = ScrollInertia(
      vsync: this,
      onMove: _onInertiaMove,
      onDone: _endScroll,
    );
    widget.viewport.addListener(_onTerminalChanged);
    HardwareKeyboard.instance.addHandler(_onKey);
    _pushGeometry();
    _cursor = _computeCursor();
  }

  @override
  void didUpdateWidget(TerminalPointerScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewport, widget.viewport)) {
      oldWidget.viewport.removeListener(_onTerminalChanged);
      widget.viewport.addListener(_onTerminalChanged);
      if (_inertia.isActive) {
        _inertia.stop();
        // The app's hook may rebuild, which it cannot do from here.
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) _endScroll();
        });
      }
    }
    final pointerChanged = !identical(oldWidget.pointer, widget.pointer);
    if (pointerChanged ||
        oldWidget.geometry.metrics.widthPx != widget.geometry.metrics.widthPx ||
        !listEquals(
          oldWidget.wordBoundaryCodepoints,
          widget.wordBoundaryCodepoints,
        )) {
      // The repeat distance is one cell; a new terminal needs a new
      // gesture.
      _endPointer(cancelled: true, sink: oldWidget.pointer);
      _disposeGesture();
    }
    if (pointerChanged || oldWidget.geometry != widget.geometry) {
      _pushGeometry();
    }
    if (pointerChanged || oldWidget.mouseCursor != widget.mouseCursor) {
      _cursor = _computeCursor();
    }
  }

  @override
  void dispose() {
    widget.viewport.removeListener(_onTerminalChanged);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _endPointer(cancelled: true, sink: widget.pointer);
    _disposeGesture();
    _inertia.dispose();
    super.dispose();
  }

  void _pushGeometry() {
    if (!_pointer.isDisposed) {
      _pointer.setMouseGeometry(_geometry.mouseEncoderSize);
    }
  }

  void _disposeGesture() {
    _gesture?.dispose();
    _gesture = null;
  }

  /// The selection gesture, created on first use from the pointer sink's
  /// terminal; `null` once the controller is disposed.
  SelectionGesture? get _selectionGesture {
    if (_pointer.isDisposed) return null;
    final gesture = _gesture;
    if (gesture != null && !gesture.isDisposed) return gesture;
    return _gesture = SelectionGesture(
      _pointer.terminal,
      repeatInterval: _repeatInterval,
      // Ghostty uses one cell width (`max_distance` in `src/Surface.zig`).
      repeatDistance: _geometry.metrics.widthPx.toDouble(),
      wordBoundaryCodepoints: widget.wordBoundaryCodepoints,
    );
  }

  /// The viewport cell under [local], clamped to the geometry's grid and
  /// to the terminal's: after a public `resize` the terminal can be
  /// smaller than the last layout until the next one.
  GridPoint _cellAt(Offset local) {
    final cell = _geometry.viewportCellAt(local);
    final vt = _pointer.terminal;
    return GridPoint.viewport(
      math.min(cell.x, vt.cols - 1),
      math.min(cell.y, vt.rows - 1),
    );
  }

  /// Runs a gesture or selection call, dropping the event if the grid
  /// changed under it (the library rejects cells or geometry that no
  /// longer fit with [ArgumentError] or [RangeError]).
  T? _guarded<T>(T Function() call) {
    try {
      return call();
    } on ArgumentError {
      return null;
    }
  }

  // -------------------------------------------------------------------
  // Cursor
  // -------------------------------------------------------------------

  MouseCursor _computeCursor() {
    final text = widget.mouseCursor ?? SystemMouseCursors.text;
    if (_pointer.isDisposed) return text;
    return terminalMouseCursor(
      tracking: _pointer.isMouseTracking,
      tracksShifted: _pointer.tracksShiftedMouse,
      shape: _pointer.mouseShape,
      modifiers: currentKeyModifiers(),
      platform: defaultTargetPlatform,
      text: text,
    );
  }

  /// Re-reads the cursor once per frame at most: the terminal notifies on
  /// every write, and modes and the OSC 22 shape have no notification of
  /// their own.
  void _scheduleCursorUpdate() {
    if (_cursorUpdateScheduled) return;
    _cursorUpdateScheduled = true;
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      _cursorUpdateScheduled = false;
      if (!mounted) return;
      final cursor = _computeCursor();
      if (cursor != _cursor) setState(() => _cursor = cursor);
    });
    if (!scheduler.hasScheduledFrame) scheduler.ensureVisualUpdate();
  }

  void _onTerminalChanged() => _scheduleCursorUpdate();

  static final _modifierKeys = {
    ...LogicalKeyboardKey.expandSynonyms({
      LogicalKeyboardKey.shift,
      LogicalKeyboardKey.alt,
      LogicalKeyboardKey.control,
      LogicalKeyboardKey.meta,
    }),
  };

  bool _onKey(KeyEvent event) {
    // Shift, Alt, Ctrl and Meta change what a click does, so they change
    // the cursor. Never consumes the event.
    if (_modifierKeys.contains(event.logicalKey)) _scheduleCursorUpdate();
    return false;
  }

  // -------------------------------------------------------------------
  // Mouse events (raw)
  // -------------------------------------------------------------------

  static bool _isMouse(PointerEvent event) =>
      event.kind == PointerDeviceKind.mouse;

  /// Whether mouse events go to the program now (it tracks the mouse, and
  /// Shift is not held or the program wants it).
  bool _reports(KeyModifiers modifiers) => modifiers.hasShift
      ? _pointer.tracksShiftedMouse
      : _pointer.isMouseTracking;

  void _onPointerDown(PointerDownEvent event) {
    widget.onPointerDown?.call(event);
    if (_pointer.isDisposed || !_isMouse(event)) return;
    if (_activePointer != null && _activePointer != event.pointer) return;
    widget.touchSelection?.value = false;
    _activePointer = event.pointer;
    _lastLocal = event.localPosition;
    final modifiers = currentKeyModifiers();

    if (_reports(modifiers)) {
      final allowed = _allowedPresses(event.buttons, event, modifiers);
      final lowest = event.buttons & -event.buttons;
      // A refused press: the whole gesture acts as if untracked.
      if (lowest == 0 || allowed & lowest != 0) {
        _route = _Route.report;
        _syncReportedButtons(event, modifiers, allowed: allowed);
        return;
      }
    }

    final cell = _cellAt(event.localPosition);
    if (event.buttons & kPrimaryButton != 0) {
      if (modifiers.hasShift && _pointer.selection != null) {
        _route = _Route.extend;
        _extendSelectionTo(cell);
        return;
      }
      _route = _Route.select;
      final gesture = _selectionGesture;
      if (gesture == null) return;
      final selection = _guarded(
        () => gesture.press(
          cell,
          position: _geometry.toSurface(event.localPosition),
          time: event.timeStamp,
        ),
      );
      _setSelection(selection);
      return;
    }
    if (event.buttons & kSecondaryButton != 0) {
      _route = _Route.secondary;
      widget.onSecondaryTapDown?.call(
        TapDownDetails(
          globalPosition: event.position,
          localPosition: event.localPosition,
          kind: event.kind,
        ),
        cell,
      );
      return;
    }
    _route = _Route.none;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointer.isDisposed || event.pointer != _activePointer) return;
    _lastLocal = event.localPosition;
    switch (_route) {
      case _Route.report:
        final modifiers = currentKeyModifiers();
        // Another button pressed or released while one is held arrives as
        // a move with different buttons; the press or release report
        // carries the position, so no motion report follows it.
        if (event.buttons != (_reportedButtons | _refusedButtons)) {
          _syncReportedButtons(event, modifiers);
        } else {
          _reportMotion(event, modifiers);
        }
      case _Route.select:
        _dragSelection();
      case _Route.extend:
        _extendSelectionTo(_cellAt(event.localPosition));
      case _Route.secondary || _Route.none:
        break;
    }
  }

  void _onPointerHover(PointerHoverEvent event) {
    if (_pointer.isDisposed || _activePointer != null || !_isMouse(event)) {
      return;
    }
    _lastLocal = event.localPosition;
    final modifiers = currentKeyModifiers();
    // Any-event tracking (DEC 1003) reports motion with no button; the
    // encoder drops it in the other modes.
    if (_reports(modifiers)) _reportMotion(event, modifiers);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    if (!_pointer.isDisposed) {
      final cell = _cellAt(event.localPosition);
      switch (_route) {
        case _Route.select:
          final gesture = _gesture;
          if (gesture != null && !gesture.isDisposed) {
            final tap = !gesture.hasDragged && gesture.clickCount == 1;
            _guarded(() => gesture.release(cell));
            if (tap) widget.onTapUp?.call(_tapUpDetails(event), cell);
          }
        case _Route.secondary:
          widget.onSecondaryTapUp?.call(_tapUpDetails(event), cell);
        case _Route.report:
          _syncReportedButtons(event, currentKeyModifiers());
        case _Route.extend || _Route.none:
          break;
      }
    }
    _endPointer(cancelled: false, sink: _pointer);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _endPointer(cancelled: true, sink: _pointer);
  }

  /// Ends the mouse press in progress: releases reported buttons (so the
  /// program never sees a button stuck down), stops autoscroll and resets
  /// the route.
  void _endPointer({
    required bool cancelled,
    required TerminalPointerSink sink,
  }) {
    _autoscrollTimer?.cancel();
    _autoscrollTimer = null;
    if (!sink.isDisposed) {
      if (_reportedButtons != 0) {
        final position = _geometry.toSurface(_lastLocal);
        final cell = _geometry.viewportCellAt(_lastLocal);
        for (final bit in buttonBits(_reportedButtons)) {
          widget.reports.send(
            sink,
            VtMouseEvent(
              action: MouseAction.release,
              button: mouseButtonOf(bit),
              x: position.x,
              y: position.y,
            ),
            cell,
          );
        }
        sink.setMouseButtonsPressed(anyPressed: false);
      }
      if (cancelled && _route == _Route.select) {
        final gesture = _gesture;
        if (gesture != null && !gesture.isDisposed) gesture.release();
      }
    }
    _reportedButtons = 0;
    _refusedButtons = 0;
    _route = _Route.none;
    _activePointer = null;
  }

  // -------------------------------------------------------------------
  // Mouse reports
  // -------------------------------------------------------------------

  /// The bits of [pressed] whose press the report filter allows (all of
  /// them without a filter; bits with no terminal button are never
  /// reported, so they count as allowed).
  int _allowedPresses(int pressed, PointerEvent event, KeyModifiers modifiers) {
    if (widget.reports.filter == null) return pressed;
    final position = _geometry.toSurface(event.localPosition);
    var allowed = pressed;
    for (final bit in buttonBits(pressed)) {
      final press = VtMouseEvent(
        action: MouseAction.press,
        button: mouseButtonOf(bit),
        modifiers: modifiers,
        x: position.x,
        y: position.y,
      );
      if (!widget.reports.allows(press)) allowed &= ~bit;
    }
    return allowed;
  }

  /// Sends a press for every button newly held in [event] and a release
  /// for every one let go, and keeps the encoder's "any button pressed"
  /// state current. [allowed] is the presses the report filter already
  /// allowed; `null` asks it for every new press.
  void _syncReportedButtons(
    PointerEvent event,
    KeyModifiers modifiers, {
    int? allowed,
  }) {
    final buttons = event is PointerUpEvent ? 0 : event.buttons;
    final held = _reportedButtons | _refusedButtons;
    final pressed = buttons & ~held;
    final released = _reportedButtons & ~buttons;
    _refusedButtons &= buttons;
    final reportedPresses =
        pressed & (allowed ?? _allowedPresses(pressed, event, modifiers));
    _refusedButtons |= pressed & ~reportedPresses;
    _reportedButtons = (_reportedButtons & buttons) | reportedPresses;
    _pointer.setMouseButtonsPressed(anyPressed: buttons != 0);
    final position = _geometry.toSurface(event.localPosition);
    final cell = _cellAt(event.localPosition);
    void send(MouseAction action, int bits) {
      for (final bit in buttonBits(bits)) {
        widget.reports.send(
          _pointer,
          VtMouseEvent(
            action: action,
            button: mouseButtonOf(bit),
            modifiers: modifiers,
            x: position.x,
            y: position.y,
          ),
          cell,
        );
      }
    }

    send(MouseAction.release, released);
    send(MouseAction.press, reportedPresses);
    _lastMotionCell = _geometry.viewportCellAt(event.localPosition);
    _lastMotionButtons = buttons;
  }

  /// Reports motion, dropping motion that stays in the same cell with the
  /// same buttons unless the program asked for pixel positions (SGR-Pixels,
  /// DEC 1016), and motion the report filter refuses.
  void _reportMotion(PointerEvent event, KeyModifiers modifiers) {
    final buttons = event is PointerHoverEvent ? 0 : _reportedButtons;
    final cell = _geometry.viewportCellAt(event.localPosition);
    if (cell == _lastMotionCell &&
        buttons == _lastMotionButtons &&
        !_pointer.isModeEnabled(TerminalMode.mouseFormatSgrPixels)) {
      return;
    }
    _lastMotionCell = cell;
    _lastMotionButtons = buttons;
    final position = _geometry.toSurface(event.localPosition);
    final motion = VtMouseEvent(
      action: MouseAction.motion,
      button: heldButtonOf(buttons),
      modifiers: modifiers,
      x: position.x,
      y: position.y,
    );
    if (!widget.reports.allows(motion)) return;
    widget.reports.send(_pointer, motion, _cellAt(event.localPosition));
  }

  // -------------------------------------------------------------------
  // Selection
  // -------------------------------------------------------------------

  void _setSelection(VtSelection? selection) {
    if (selection == null && _pointer.selection == null) return;
    _pointer.selection = selection;
  }

  bool get _rectangle =>
      widget.rectangleSelection ||
      isRectangleSelect(currentKeyModifiers(), defaultTargetPlatform);

  void _dragSelection() {
    final gesture = _gesture;
    if (gesture == null || gesture.isDisposed) return;
    final selection = _guarded(
      () => gesture.drag(
        _cellAt(_lastLocal),
        geometry: _geometry.selectionGeometry,
        position: _geometry.toSurface(_lastLocal),
        rectangle: _rectangle,
      ),
    );
    if (selection != null) _pointer.selection = selection;
    _updateAutoscroll(gesture);
  }

  void _updateAutoscroll(SelectionGesture gesture) {
    final wanted =
        gesture.autoscroll == SelectionAutoscroll.up ||
        gesture.autoscroll == SelectionAutoscroll.down;
    if (!wanted) {
      _autoscrollTimer?.cancel();
      _autoscrollTimer = null;
    } else {
      _autoscrollTimer ??= Timer.periodic(
        _autoscrollInterval,
        (_) => _autoscrollTick(),
      );
    }
  }

  void _autoscrollTick() {
    final gesture = _gesture;
    if (_pointer.isDisposed ||
        gesture == null ||
        gesture.isDisposed ||
        _route != _Route.select) {
      _autoscrollTimer?.cancel();
      _autoscrollTimer = null;
      return;
    }
    final selection = _guarded(
      () => gesture.autoscrollTick(
        _cellAt(_lastLocal),
        geometry: _geometry.selectionGeometry,
        position: _geometry.toSurface(_lastLocal),
        rectangle: _rectangle,
      ),
    );
    // The tick scrolled the terminal itself; setting the selection is what
    // notifies the view. `null` means nothing scrolled (top or bottom
    // reached, or the pressed cell left the screen).
    if (selection != null) _pointer.selection = selection;
    _updateAutoscroll(gesture);
  }

  /// Moves the end of the current selection to [cell], keeping its start
  /// (Shift+click). Reads the selection again every time: a snapshot goes
  /// stale on the next write or scroll.
  void _extendSelectionTo(GridPoint cell) {
    final current = _pointer.selection;
    if (current == null) return;
    final start = current.start.pointIn(PointSpace.screen);
    if (start == null) return;
    _select(start, cell, rectangle: current.isRectangle);
  }

  void _select(GridPoint from, GridPoint to, {bool rectangle = false}) {
    final selection = _guarded(
      () => _pointer.terminal.selectRange(from, to, rectangle: rectangle),
    );
    if (selection != null) _pointer.selection = selection;
  }

  // -------------------------------------------------------------------
  // Touch, stylus and trackpad (gesture recognizers)
  // -------------------------------------------------------------------

  void _onDragStart(DragStartDetails details) {
    _dragRows.reset();
    _dragLocal = details.localPosition;
    _dragKind = details.kind ?? PointerDeviceKind.unknown;
    _markScroll(VtTerminalScrollPhase.start);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_pointer.isDisposed) return;
    _dragLocal = details.localPosition;
    // Moving down drags the content down: it scrolls up.
    final rows = _dragRows.add(-details.delta.dy, _geometry.metrics.height);
    _scrollDrag(rows, VtTerminalScrollPhase.update);
  }

  void _onDragEnd(DragEndDetails details) {
    final nothingLeft =
        widget.onScroll == null &&
        _programInertiaRows == 0 &&
        _router.goesToProgram(currentKeyModifiers());
    final started =
        !_pointer.isDisposed &&
        !nothingLeft &&
        _inertia.start(
          -(details.primaryVelocity ?? 0),
          physics: _physics,
          viewportHeight: _geometry.viewSize.height,
          devicePixelRatio: _geometry.metrics.devicePixelRatio,
        );
    if (!started) return _endScroll();
    _inertiaToProgram = _router.goesToProgram(currentKeyModifiers());
    _inertiaUserInputs = widget.viewport.userInputs;
    _inertiaSent = 0;
  }

  void _onInertiaMove(double delta) {
    final viewport = widget.viewport;
    if (viewport.isDisposed ||
        viewport.userInputs != _inertiaUserInputs ||
        _router.goesToProgram(currentKeyModifiers()) != _inertiaToProgram) {
      return stopInertia();
    }
    final rows = _dragRows.add(delta, _geometry.metrics.height);
    if (rows == 0) return;
    // The view may have shrunk since, below what was sent.
    final left = math.max(0, _programInertiaRows - _inertiaSent);
    final before = viewport.scrollbar.offset;
    late final ScrollResult result;
    _keepingInertia(() {
      result = _scrollDrag(
        rows,
        VtTerminalScrollPhase.inertia,
        programLimit: left,
      );
    });
    _inertiaSent += result.toProgram;
    if (result.consumed || viewport.isDisposed) return;
    final moved = result.toProgram > 0
        ? result.toProgram < left
        : viewport.scrollbar.offset != before;
    if (!moved) stopInertia();
  }

  int get _programInertiaRows => widget.maxProgramInertiaRows ?? _geometry.rows;

  /// Runs [scroll], whose arrows count as user input, without stopping the
  /// inertia for it.
  void _keepingInertia(VoidCallback scroll) {
    final before = widget.viewport.userInputs;
    scroll();
    _inertiaUserInputs += widget.viewport.userInputs - before;
  }

  /// Stops the inertia where it is, if there is any.
  void stopInertia() {
    if (!_inertia.isActive) return;
    _inertia.stop();
    _endScroll();
  }

  /// [pointer] went down anywhere on the view: the selection handles and the
  /// scrollbar lie over this widget, which does not see their events.
  void pressed(int pointer) {
    if (_pressed.isEmpty) {
      _pressStoppedInertia = false;
      _fingersOverlapped = false;
    }
    _pressed.add(pointer);
    if (_pressed.length > 1) _fingersOverlapped = true;
    if (_inertia.isActive) _pressStoppedInertia = true;
    stopInertia();
  }

  /// [pointer] is up again.
  void released(int pointer) => _pressed.remove(pointer);

  void _endScroll() => _markScroll(VtTerminalScrollPhase.end);

  void _markScroll(VtTerminalScrollPhase phase) {
    if (_pointer.isDisposed) return;
    _router.mark(
      phase,
      cell: _cellAt(_dragLocal),
      kind: _dragKind,
      modifiers: currentKeyModifiers(),
    );
  }

  ScrollResult _scrollDrag(
    int rows,
    VtTerminalScrollPhase phase, {
    int? programLimit,
  }) => _router.scroll(
    rows,
    surface: _geometry.toSurface(_dragLocal),
    modifiers: currentKeyModifiers(),
    cell: _cellAt(_dragLocal),
    phase: phase,
    kind: _dragKind,
    programLimit: programLimit,
  );

  /// Scrolls by [rows] at the viewport [cell] as the wheel does with
  /// [modifiers] held, without asking [TerminalPointerScope.onScroll].
  void scrollRows(int rows, GridPoint cell, KeyModifiers modifiers) {
    if (_pointer.isDisposed) return;
    _keepingInertia(
      () =>
          TerminalScrollRouter(
            viewport: widget.viewport,
            pointer: widget.pointer,
            keys: widget.keys,
            text: widget.text,
            reports: widget.reports,
          ).scroll(
            rows,
            surface: _geometry.toSurface(
              _geometry.cellRect(cell.x, cell.y).center,
            ),
            modifiers: modifiers,
            cell: cell,
          ),
    );
  }

  void _onLongPressStart(LongPressStartDetails details) {
    _wordStart = _wordEnd = null;
    if (_pointer.isDisposed || _pressStoppedInertia) return;
    if (widget.onLongPressStart case final callback?) {
      callback(details, _cellAt(details.localPosition));
      return;
    }
    final word = _guarded(
      () => _pointer.terminal.selectWord(
        _cellAt(details.localPosition),
        boundaryCodepoints: widget.wordBoundaryCodepoints,
      ),
    );
    _wordStart = word?.start.pointIn(PointSpace.screen);
    _wordEnd = word?.end.pointIn(PointSpace.screen);
    if (word == null) return;
    _pointer.selection = word;
    widget.touchSelection?.value = true;
  }

  /// Extends the long-pressed word to the pointer, from the word's far end
  /// when the pointer is before the word, so the word stays selected.
  void _onLongPressMove(LongPressMoveUpdateDetails details) {
    final start = _wordStart, end = _wordEnd;
    if (_pointer.isDisposed || start == null || end == null) return;
    final target = _pointer.terminal
        .gridRef(_cellAt(details.localPosition))
        ?.pointIn(PointSpace.screen);
    if (target == null) return;
    bool precedes(GridPoint a, GridPoint b) =>
        a.y < b.y || (a.y == b.y && a.x < b.x);
    if (precedes(target, start)) {
      _select(end, target);
    } else {
      // A finger is never still: over the word, the word stays whole.
      _select(start, precedes(target, end) ? end : target);
    }
  }

  void _onTouchTap(TapUpDetails details) {
    if (_pointer.isDisposed || _pressStoppedInertia) return;
    final position = _geometry.toSurface(details.localPosition);
    final cell = _cellAt(details.localPosition);
    VtMouseEvent tap(MouseAction action) => VtMouseEvent(
      action: action,
      button: MouseButton.left,
      x: position.x,
      y: position.y,
    );
    final press = tap(MouseAction.press);
    // A refused tap acts as if the program did not track the mouse.
    final reported =
        _reports(KeyModifiers.none) && widget.reports.allows(press);
    final clearsSelection = !reported && _pointer.selection != null;
    if (!clearsSelection && !_fingersOverlapped) widget.onKeyboardTap?.call();
    if (reported) {
      _pointer.setMouseButtonsPressed(anyPressed: true);
      widget.reports.send(_pointer, press, cell);
      _pointer.setMouseButtonsPressed(anyPressed: false);
      widget.reports.send(_pointer, tap(MouseAction.release), cell);
      return;
    }
    _setSelection(null);
    widget.onTapUp?.call(details, cell);
  }

  static TapUpDetails _tapUpDetails(PointerEvent event) => TapUpDetails(
    kind: event.kind,
    globalPosition: event.position,
    localPosition: event.localPosition,
  );

  // -------------------------------------------------------------------
  // Wheel
  // -------------------------------------------------------------------

  void _onPointerSignal(PointerSignalEvent event) {
    if (_pointer.isDisposed) return;
    if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (resolved) => _onWheel(resolved as PointerScrollEvent),
      );
    } else if (event is PointerScrollInertiaCancelEvent) {
      _wheelRows.reset();
      _wheelCols.reset();
    }
  }

  /// Whether the program gets a step of the wheel with [modifiers]: it tracks
  /// the mouse, and the app does not keep the step from it.
  bool _reportsWheel(PointerScrollEvent event, KeyModifiers modifiers) {
    if (!_reports(modifiers)) return false;
    final position = _geometry.toSurface(event.localPosition);
    return widget.reports.allows(
      VtMouseEvent(
        action: MouseAction.press,
        button: MouseButton.four,
        modifiers: modifiers,
        x: position.x,
        y: position.y,
      ),
    );
  }

  void _onWheel(PointerScrollEvent event) {
    if (_pointer.isDisposed) return;
    final modifiers = currentKeyModifiers();
    var delta = event.scrollDelta;
    // Some platforms turn Shift+wheel into a horizontal scroll; with Shift
    // the wheel scrolls the scrollback, unless the program wants it.
    final shiftScrolls = modifiers.hasShift && !_reportsWheel(event, modifiers);
    if (shiftScrolls && delta.dy == 0) delta = Offset(0, delta.dx);
    final rowExtent = _geometry.metrics.height;
    final rows = _wheelRows.add(
      wheelScrollExtent(
        delta.dy,
        rowExtent,
        platform: defaultTargetPlatform,
        kind: event.kind,
        isolated: _wheelStream.isolated(event.timeStamp),
      ),
      rowExtent,
    );
    final cols = shiftScrolls
        ? 0
        : _wheelCols.add(delta.dx, _geometry.metrics.width);
    _router.scroll(
      rows,
      cols: cols,
      surface: _geometry.toSurface(event.localPosition),
      modifiers: modifiers,
      cell: _cellAt(event.localPosition),
      kind: event.kind,
    );
  }

  @override
  Widget build(BuildContext context) {
    _scrollBehavior = ScrollConfiguration.of(context);
    final ambient = _scrollBehavior.getScrollPhysics(context);
    _physics = widget.physics?.applyTo(ambient) ?? ambient;
    _gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    // The terminal owns its selection: an ancestor SelectionArea must not
    // take part in drags over it.
    return SelectionContainer.disabled(
      child: MouseRegion(
        cursor: _cursor,
        child: RawGestureDetector(
          gestures: _gestures,
          behavior: HitTestBehavior.opaque,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerHover: _onPointerHover,
            onPointerCancel: _onPointerCancel,
            onPointerSignal: _onPointerSignal,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
