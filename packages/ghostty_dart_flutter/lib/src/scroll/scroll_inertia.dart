import 'package:flutter/widgets.dart';

/// Keeps a scroll moving after the finger lifts, with the platform's
/// [ScrollPhysics].
///
/// Never exported.
///
/// It only produces distances. The simulation has no edges, because how far
/// a terminal can scroll changes with its output, and a program that takes
/// the rows has no edges at all: whoever moves the content stops it there.
final class ScrollInertia {
  /// Inertia that reports each frame's distance to [onMove] (in logical
  /// pixels, positive is down) and calls [onDone] when it runs out, but not
  /// after [stop].
  ScrollInertia({
    required TickerProvider vsync,
    required this.onMove,
    required this.onDone,
  }) : _animation = AnimationController.unbounded(vsync: vsync) {
    _animation.addListener(_tick);
  }

  /// Receives the distance moved in a frame.
  final ValueChanged<double> onMove;

  /// Called when the inertia ran out by itself.
  final VoidCallback onDone;

  final AnimationController _animation;
  double _last = 0;

  /// Whether the content is still moving.
  bool get isActive => _animation.isAnimating;

  /// Starts at [velocity] logical pixels per second (positive is down).
  ///
  /// Returns whether [physics] finds it fast enough to move at all.
  bool start(
    double velocity, {
    required ScrollPhysics physics,
    required double viewportHeight,
    required double devicePixelRatio,
  }) {
    final simulation = physics.createBallisticSimulation(
      FixedScrollMetrics(
        minScrollExtent: double.negativeInfinity,
        maxScrollExtent: double.infinity,
        pixels: 0,
        viewportDimension: viewportHeight,
        axisDirection: AxisDirection.down,
        devicePixelRatio: devicePixelRatio,
      ),
      velocity,
    );
    if (simulation == null) return false;
    _last = 0;
    _animation.animateWith(simulation).whenComplete(onDone);
    return true;
  }

  /// Stops where it is.
  void stop() => _animation.stop();

  /// Releases the ticker.
  void dispose() => _animation.dispose();

  void _tick() {
    final delta = _animation.value - _last;
    _last = _animation.value;
    onMove(delta);
  }
}
