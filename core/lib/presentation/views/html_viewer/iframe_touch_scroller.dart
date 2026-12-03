import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// rf22: scrolls a [ScrollController] with a finger the page cannot see itself: one on the message body, an
/// iframe whose document reports where the finger is and when (see `HtmlInteraction.scriptsTouchEventListener`).
///
/// It takes the steps Flutter's own scrollables take for a finger on them: touching holds a running fling,
/// moving drags the content by exactly as much as the finger moved, lifting hands the finger's speed (measured
/// the way the app's scroll behavior measures a finger) to the scroll physics, which fling, bounce or stop as
/// they do anywhere else in the app.
///
/// Upstream instead started a 50 ms animation towards every step: with steps coming once a frame, each one
/// replaced the last before its first frame had moved anything, so the content stood still under a moving
/// finger, then jumped on lift by a guess from the last step alone.
///
/// Positions are the finger's vertical position in the page (logical pixels), times are milliseconds on the
/// body document's clock; only differences of either are used.
class IframeTouchScroller {
  IframeTouchScroller({required this.velocityTrackerBuilder});

  /// The messages the body document posts for a finger (type `toDart: <name>`, with `y` and `t`).
  static const String startEvent = 'onTouchDragStart';
  static const String moveEvent = 'onTouchDragMove';
  static const String endEvent = 'onTouchDragEnd';
  static const String cancelEvent = 'onTouchDragCancel';

  /// A new velocity tracker for one touch.
  final VelocityTracker Function() velocityTrackerBuilder;

  /// Handles one message from the body document. Returns whether it was a finger's (then nobody else needs
  /// it), whatever it carried; a malformed one, or one without a [controller], does nothing.
  bool handleMessage(ScrollController? controller, dynamic type, dynamic data) {
    if (type is! String || !type.startsWith('toDart: onTouchDrag')) return false;
    final y = data is Map ? data['y'] : null;
    final t = data is Map ? data['t'] : null;
    if (y is! num || t is! num || controller == null) return true;
    if (type == 'toDart: $startEvent') {
      start(controller, y: y.toDouble(), timeMs: t.toDouble());
    } else if (type == 'toDart: $moveEvent') {
      move(y: y.toDouble(), timeMs: t.toDouble());
    } else if (type == 'toDart: $endEvent') {
      end(timeMs: t.toDouble());
    } else if (type == 'toDart: $cancelEvent') {
      end(timeMs: t.toDouble(), cancelled: true);
    }
    return true;
  }

  /// A finger that has not moved for longer than this before lifting is not flinging (Flutter's own rule,
  /// applied here to the body document's event times, which the page's own delays cannot shift).
  static const double stoppedMs = 40;

  ScrollController? _controller;
  ScrollPosition? _position;
  ScrollHoldController? _hold;
  Drag? _drag;
  VelocityTracker? _tracker;
  double? _lastY;
  double? _lastMoveMs;

  /// Whether a finger is down on the body and drives [ScrollController] now.
  bool get isTracking => _attached;

  bool get _attached {
    final controller = _controller;
    return controller != null && controller.hasClients && controller.positions.contains(_position);
  }

  /// A finger touched the body at [y]: stop a running fling, as a touch on a scroll view does.
  void start(ScrollController controller, {required double y, required double timeMs}) {
    cancel();
    if (!controller.hasClients || controller.positions.length != 1) return;
    final position = controller.position;
    if (!position.physics.shouldAcceptUserOffset(position)) return;
    _controller = controller;
    _position = position;
    _lastY = y;
    _tracker = velocityTrackerBuilder()..addPosition(_time(timeMs), Offset(0, y));
    _hold = position.hold(_onHoldCanceled);
  }

  /// The finger moved to [y]: move the content with it, as much as it moved.
  void move({required double y, required double timeMs}) {
    final lastY = _lastY;
    if (lastY == null) return;
    if (!_attached) {
      _clear();
      return;
    }
    final time = _time(timeMs);
    _tracker?.addPosition(time, Offset(0, y));
    final delta = y - lastY;
    _lastY = y;
    if (delta == 0) return;
    _lastMoveMs = timeMs;
    _drag ??= _position!.drag(
      DragStartDetails(sourceTimeStamp: time, globalPosition: Offset(0, lastY)),
      _onDragCanceled,
    );
    _drag?.update(DragUpdateDetails(
      sourceTimeStamp: time,
      delta: Offset(0, delta),
      primaryDelta: delta,
      globalPosition: Offset(0, y),
    ));
  }

  /// The finger lifted (or the browser took the touch over: [cancelled], no fling then).
  void end({required double timeMs, bool cancelled = false}) {
    if (!_attached) {
      _clear();
      return;
    }
    final position = _position!;
    final drag = _drag;
    final hold = _hold;
    final tracker = _tracker;
    final lastMoveMs = _lastMoveMs;
    _clear();
    if (drag == null) {
      hold?.cancel();
      return;
    }
    var velocity = 0.0;
    final stopped = lastMoveMs == null || timeMs - lastMoveMs > stoppedMs;
    final estimate = cancelled || stopped ? null : tracker?.getVelocityEstimate();
    final physics = position.physics;
    if (estimate != null &&
        estimate.pixelsPerSecond.dy.abs() > physics.minFlingVelocity &&
        estimate.offset.dy.abs() > physics.minFlingDistance) {
      velocity = estimate.pixelsPerSecond.dy.clamp(-physics.maxFlingVelocity, physics.maxFlingVelocity);
    }
    drag.end(DragEndDetails(
      velocity: Velocity(pixelsPerSecond: Offset(0, velocity)),
      primaryVelocity: velocity,
    ));
  }

  /// Lets go without a fling (a new touch begins, or the body went away: then call it after the frame, when
  /// a scroll view going away with the body is detached and is left alone).
  void cancel() {
    final attached = _attached;
    final drag = _drag;
    final hold = _hold;
    _clear();
    if (!attached) return;
    if (drag != null) {
      drag.cancel();
    } else {
      hold?.cancel();
    }
  }

  void _onHoldCanceled() => _hold = null;

  void _onDragCanceled() => _drag = null;

  void _clear() {
    _controller = null;
    _position = null;
    _hold = null;
    _drag = null;
    _tracker = null;
    _lastY = null;
    _lastMoveMs = null;
  }

  static Duration _time(double timeMs) => Duration(microseconds: (timeMs * 1000).round());
}
