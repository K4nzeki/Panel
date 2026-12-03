import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/motion.dart';

/// Keeps the content point under [focal] in place while the zoom changes
/// from [fromScale] (shown at [offset]) to [toScale]: the new offset.
/// Pure, for tests.
Offset zoomOffsetFor({
  required Offset focal,
  required Offset offset,
  required double fromScale,
  required double toScale,
}) {
  final content = (focal - offset) / fromScale;
  return focal - content * toScale;
}

/// [offset] kept so content [scale] times the size of [viewport] still
/// covers it (no empty edge shows). [lockY]: the long strip moves up and
/// down by scrolling, so its offset stays at 0 vertically. Pure, for tests.
Offset clampZoomOffset(Offset offset, double scale, Size viewport,
    {bool lockY = false}) {
  final minX = math.min(0.0, viewport.width - viewport.width * scale);
  final minY = math.min(0.0, viewport.height - viewport.height * scale);
  return Offset(
    offset.dx.clamp(minX, 0.0).toDouble(),
    lockY ? 0.0 : offset.dy.clamp(minY, 0.0).toDouble(),
  );
}

/// What [ReaderZoom] is doing, for the reader: [zoomed] (pages can't be
/// swiped while you pan around one) and [pinching] (two fingers down: the
/// list mustn't scroll meanwhile).
typedef ZoomChanged = void Function({required bool zoomed, required bool pinching});

/// Pinch-to-zoom and panning for the whole reader, on top of its page view
/// or long strip — one zoom for all pages instead of one per page, so
/// gestures don't fight:
///
/// - It reads raw pointers ([Listener]) and never enters the gesture
///   arena: one-finger swipes and scrolls, and taps on buttons, work
///   exactly as without it. Two fingers pinch; [ZoomChanged.pinching]
///   lets the reader stop the list from scrolling meanwhile.
/// - Zoomed in paged modes, one finger pans the page (with an inertial
///   glide after a flick); the reader turns swiping off until you zoom out.
/// - In the long strip, zoom keeps scrolling: vertical moves still scroll
///   the list (the zoom adjusts the scroll so the spot under your fingers
///   stays put) and one finger pans sideways.
/// - [toggleAt] (double tap): zooms to [doubleTapScale] around the tapped
///   point, or back to the normal view when already zoomed.
///
/// Changes animate with springs that can be interrupted at any time (a new
/// pinch or pan takes over from where the animation is), or jump when the
/// system asks for reduced motion.
class ReaderZoom extends StatefulWidget {
  const ReaderZoom({
    super.key,
    required this.child,
    required this.paged,
    this.scroll,
    this.onChanged,
    this.maxScale = 4.0,
    this.doubleTapScale = 2.0,
  });

  final Widget child;

  /// Paged modes (pan both ways) or the long strip (scroll + pan sideways).
  final bool paged;

  /// The long strip's scroll controller.
  final ScrollController? scroll;
  final ZoomChanged? onChanged;
  final double maxScale;
  final double doubleTapScale;

  @override
  State<ReaderZoom> createState() => ReaderZoomState();
}

class ReaderZoomState extends State<ReaderZoom>
    with SingleTickerProviderStateMixin {
  static const _zoomedAt = 1.01;

  double _scale = 1.0;
  Offset _offset = Offset.zero;

  bool get zoomed => _scale > _zoomedAt;
  double get scale => _scale;

  final _pointers = <int, Offset>{};
  bool _pinching = false;
  double _pinchStartSpan = 1;
  double _pinchStartScale = 1;
  Offset _lastFocal = Offset.zero;
  VelocityTracker? _velocity;

  late final AnimationController _anim =
      AnimationController.unbounded(vsync: this)..addListener(_onTick);
  final ValueNotifier<Matrix4> _transformN =
      ValueNotifier<Matrix4>(Matrix4.identity());
  void Function(double t)? _tick;

  Size _size = Size.zero;
  bool _lastZoomed = false, _lastPinching = false;

  @override
  void dispose() {
    _anim.dispose();
    _transformN.dispose();
    super.dispose();
  }

  // ---- public ----

  /// Double tap: zooms in around [focal], or back out when zoomed.
  void toggleAt(Offset focal) {
    if (zoomed) {
      _animateTo(1.0, Offset(_size.width / 2, _size.height / 2));
    } else {
      _animateTo(widget.doubleTapScale, focal);
    }
  }

  /// Back to the normal view ([animate]: with a spring).
  void reset({bool animate = true}) {
    if (!zoomed && _offset == Offset.zero) return;
    if (animate) {
      _animateTo(1.0, Offset(_size.width / 2, _size.height / 2));
    } else {
      _anim.stop();
      _set(1.0, Offset.zero);
    }
  }

  // ---- state ----

  void _set(double scale, Offset offset) {
    _scale = scale;
    _offset = offset;
    // Column-major: scale, then the translation in the last column.
    _transformN.value = Matrix4(
      scale, 0, 0, 0,
      0, scale, 0, 0,
      0, 0, 1, 0,
      offset.dx, offset.dy, 0, 1,
    );
    _report();
  }

  void _report() {
    final z = zoomed, p = _pinching;
    if (z == _lastZoomed && p == _lastPinching) return;
    _lastZoomed = z;
    _lastPinching = p;
    widget.onChanged?.call(zoomed: z, pinching: p);
  }

  Offset _clamp(Offset o, double s) =>
      clampZoomOffset(o, s, _size, lockY: !widget.paged);

  /// Moves the long strip so the content under [focal] stays put while the
  /// zoom goes from [from] to [to] (its vertical part of [zoomOffsetFor]).
  void _keepStripFocal(double focalY, double from, double to) {
    final c = widget.scroll;
    if (widget.paged || c == null || !c.hasClients) return;
    final pos = c.position;
    final next = pos.pixels + focalY / from - focalY / to;
    pos.jumpTo(next.clamp(pos.minScrollExtent, pos.maxScrollExtent));
  }

  // ---- animation ----

  void _onTick() => _tick?.call(_anim.value);

  void _stop() {
    _anim.stop();
    _tick = null;
  }

  /// Animates to [target] scale around [focal] with a critically damped
  /// spring (no wobble on a zoom), or jumps with reduced motion.
  void _animateTo(double target, Offset focal) {
    _stop();
    final s0 = _scale, o0 = _offset;
    final s1 = target.clamp(1.0, widget.maxScale).toDouble();
    if (AppMotion.reduceMotion(context)) {
      _keepStripFocal(focal.dy, s0, s1);
      _set(s1, _clamp(zoomOffsetFor(
          focal: focal, offset: o0, fromScale: s0, toScale: s1), s1));
      return;
    }
    var last = s0;
    _tick = (t) {
      final s = s0 + (s1 - s0) * t.clamp(0.0, 1.0);
      _keepStripFocal(focal.dy, last, s);
      last = s;
      _set(s, _clamp(zoomOffsetFor(
          focal: focal, offset: o0, fromScale: s0, toScale: s), s));
    };
    _anim.value = 0;
    _anim.animateWith(SpringSimulation(AppMotion.settleSpring, 0, 1, 0));
  }

  /// Glide after a flick while panning a zoomed page: velocity decays by
  /// 0.998 per millisecond (iOS-like), stopping at the page's edges.
  void _fling(Offset velocity) {
    _stop();
    if (AppMotion.reduceMotion(context) || velocity.distance < 50) return;
    final drag = PanelScrollPhysics.inertialDrag;
    final o0 = _offset;
    // Stops once slower than 20 px/s (invisible), not after seconds of
    // sub-pixel frames.
    const tol = Tolerance(velocity: 20, distance: 0.5);
    final sx = FrictionSimulation(drag, o0.dx, velocity.dx, tolerance: tol);
    final sy = FrictionSimulation(drag, o0.dy, widget.paged ? velocity.dy : 0,
        tolerance: tol);
    _tick = (t) {
      final next = _clamp(Offset(sx.x(t), sy.x(t)), _scale);
      final stuck = t > 0.05 && next == _offset; // against both edges
      _set(_scale, next);
      if (stuck || (sx.isDone(t) && sy.isDone(t))) _stop();
    };
    _anim.value = 0;
    // Time runs in seconds from 0; the simulation above decides the path.
    _anim.animateWith(_Clock());
  }

  // ---- pointers ----

  Offset _focal() {
    final pts = _pointers.values.take(2).toList();
    return (pts[0] + pts[1]) / 2;
  }

  double _span() {
    final pts = _pointers.values.take(2).toList();
    return math.max(1.0, (pts[0] - pts[1]).distance);
  }

  void _down(PointerDownEvent e) {
    _stop(); // interruptible: a touch takes over from any animation
    _pointers[e.pointer] = e.localPosition;
    _velocity = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.localPosition);
    if (_pointers.length == 2) {
      _pinching = true;
      _pinchStartSpan = _span();
      _pinchStartScale = _scale;
      _lastFocal = _focal();
      _report();
    }
  }

  void _move(PointerMoveEvent e) {
    final before = _pointers[e.pointer];
    if (before == null) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pinching && _pointers.length >= 2) {
      final focal = _focal();
      // A little past the limits while pinching; springs back on release.
      final s = (_pinchStartScale * _span() / _pinchStartSpan)
          .clamp(0.85, widget.maxScale * 1.15)
          .toDouble();
      _keepStripFocal(_lastFocal.dy, _scale, s);
      // Under the fingers stays under the fingers (pinch and two-finger pan).
      var o = zoomOffsetFor(
          focal: _lastFocal, offset: _offset, fromScale: _scale, toScale: s);
      o += focal - _lastFocal;
      if (!widget.paged) {
        // Two fingers moving up / down scroll the strip.
        final c = widget.scroll;
        if (c != null && c.hasClients) {
          final pos = c.position;
          pos.jumpTo((pos.pixels - (focal.dy - _lastFocal.dy) / s)
              .clamp(pos.minScrollExtent, pos.maxScrollExtent));
        }
      }
      _lastFocal = focal;
      _set(s, s >= 1 ? _clamp(o, s) : o);
      return;
    }
    if (!zoomed || _pointers.length != 1) return;
    // One finger on a zoomed view: pan (sideways only in the long strip,
    // where the list scrolls up and down).
    _velocity?.addPosition(e.timeStamp, e.localPosition);
    final delta = e.localPosition - before;
    _set(_scale, _clamp(_offset + Offset(delta.dx, widget.paged ? delta.dy : 0), _scale));
  }

  void _up(PointerEvent e) {
    if (_pointers.remove(e.pointer) == null) return;
    if (_pinching && _pointers.length < 2) {
      _pinching = false;
      _report();
      // Past the limits: spring back to them.
      if (_scale < 1.0) {
        _animateTo(1.0, _lastFocal);
      } else if (_scale > widget.maxScale) {
        _animateTo(widget.maxScale, _lastFocal);
      } else if (_scale <= _zoomedAt) {
        _set(1.0, Offset.zero);
      }
      // The finger left on the screen pans from here.
      final rest = _pointers.values.firstOrNull;
      if (rest != null) {
        _velocity = VelocityTracker.withKind(e.kind)
          ..addPosition(e.timeStamp, rest);
      }
      return;
    }
    if (_pointers.isEmpty && zoomed && e is PointerUpEvent) {
      final v = _velocity?.getVelocity().pixelsPerSecond ?? Offset.zero;
      _fling(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      _size = box.biggest;
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: ClipRect(
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: _transformN,
            builder: (_, m, child) => Transform(
              transform: m,
              transformHitTests: true,
              child: child,
            ),
            child: widget.child,
          ),
        ),
      );
    });
  }
}

/// Elapsed time in seconds, for animations whose shape is computed
/// elsewhere (the glide). Never done by itself; the tick stops it.
class _Clock extends Simulation {
  @override
  double x(double time) => time;
  @override
  double dx(double time) => 1;
  @override
  bool isDone(double time) => time > 8;
}
