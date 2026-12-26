import 'dart:ui' show SemanticsAction;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart' show ViewportScroll;
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart'
    show VtTerminalController;

/// Connects a [ScrollController] to the scrollback, which libghostty-vt owns:
/// moving the controller scrolls the terminal, and the controller's position
/// follows the terminal and sends the usual [ScrollNotification]s.
///
/// Never exported.
///
/// It is not a [Scrollable]: the view handles the wheel and touch itself, and
/// a scrollable around it would compete for them.
class ScrollBridge extends StatefulWidget {
  /// Connects [controller] to the terminal of [vt].
  const ScrollBridge({
    super.key,
    required this.controller,
    required this.vt,
    required this.rowHeight,
    required this.child,
  });

  /// The app's controller.
  final ScrollController controller;

  /// The controller of the terminal that scrolls.
  final VtTerminalController vt;

  /// The height of a row in logical pixels, or 0 before the first layout.
  final double Function() rowHeight;

  /// The view.
  final Widget child;

  @override
  State<ScrollBridge> createState() => _ScrollBridgeState();
}

class _ScrollBridgeState extends State<ScrollBridge>
    with TickerProviderStateMixin
    implements ScrollContext {
  ScrollPosition? _position;
  late double _devicePixelRatio;

  // Whether the position has been put where the terminal is.
  bool _placed = false;
  bool _followingTerminal = false;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.vt.addListener(_scheduleSync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.of(context).devicePixelRatio;
    // The text scale changes the height of a row.
    MediaQuery.maybeTextScalerOf(context);
    _position == null ? _attach() : _scheduleSync();
  }

  @override
  void didUpdateWidget(ScrollBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.vt, widget.vt)) {
      oldWidget.vt.removeListener(_scheduleSync);
      widget.vt.addListener(_scheduleSync);
      _placed = false;
    }
    if (oldWidget.controller != widget.controller) {
      final old = _position!;
      _detach(oldWidget.controller);
      _attach(old);
      old.dispose();
    }
    // The font or the size may have changed.
    _scheduleSync();
  }

  @override
  void dispose() {
    widget.vt.removeListener(_scheduleSync);
    _detach(widget.controller);
    _position?.dispose();
    super.dispose();
  }

  void _attach([ScrollPosition? old]) {
    final position = widget.controller.createScrollPosition(
      const ClampingScrollPhysics(),
      this,
      old,
    );
    _position = position;
    // First: the app may scroll as soon as the position is attached.
    position.addListener(_scrollTerminal);
    widget.controller.attach(position);
    _scheduleSync();
  }

  void _detach(ScrollController controller) {
    final position = _position!;
    position.removeListener(_scrollTerminal);
    controller.detach(position);
  }

  /// Follows the terminal once the view has painted the change. It asks for
  /// no frame: whatever moves the viewport makes the view paint.
  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (mounted && !widget.vt.isDisposed) _sync();
    });
  }

  void _sync() {
    final position = _position!;
    final rowHeight = widget.rowHeight();
    if (rowHeight <= 0) return;
    final terminal = widget.vt.scrollbar;
    final target = terminal.offset * rowHeight;
    // New output below moves the end, not the reader: like a list that grows,
    // that is not a scroll.
    final following =
        !_placed ||
        (terminal.isAtBottom && position.pixels >= position.maxScrollExtent);
    position.applyViewportDimension(terminal.length * rowHeight);
    if (following) position.correctPixels(target);
    position.applyContentDimensions(
      0,
      (terminal.total - terminal.length) * rowHeight,
    );
    _placed = true;
    // Between two rows the position is the app's: an animation passes there.
    if ((position.pixels / rowHeight).round() == terminal.offset) return;
    _followingTerminal = true;
    try {
      position.jumpTo(target);
    } finally {
      _followingTerminal = false;
    }
  }

  /// Scrolls the terminal to the position, which the app moved.
  void _scrollTerminal() {
    final position = _position!;
    final rowHeight = widget.rowHeight();
    if (_followingTerminal || !_placed || rowHeight <= 0) return;
    if (widget.vt.isDisposed) return;
    final row = (position.pixels / rowHeight).round();
    if (position.pixels >= position.maxScrollExtent) {
      // Its extent may be older than the output: the end is the end.
      widget.vt.scrollViewport(const ViewportScroll.bottom());
    } else if (row != widget.vt.scrollbar.offset) {
      widget.vt.scrollViewport(ViewportScroll.row(row < 0 ? 0 : row));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;

  /* ScrollContext */

  @override
  BuildContext? get notificationContext => mounted ? context : null;

  @override
  BuildContext get storageContext => context;

  @override
  TickerProvider get vsync => this;

  @override
  AxisDirection get axisDirection => AxisDirection.down;

  @override
  double get devicePixelRatio => _devicePixelRatio;

  @override
  void setIgnorePointer(bool value) {}

  @override
  void setCanDrag(bool value) {}

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) {}

  @override
  void saveOffset(double offset) {}
}
