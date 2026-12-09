import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Tactile, iOS-inspired motion primitives and continuous-curvature shapes.
///
/// Every helper checks [MediaQuery.disableAnimationsOf] so users with
/// `prefers-reduced-motion` / "Remove animations" enabled get instant,
/// non-overshooting transitions (or a gentle cross-fade via [AppMotion.fadeDur]).
/// A critically damped spring as a [Curve]: a fast start that settles
/// without overshoot (a sheet must not rise past its top edge).
class SpringCurve extends Curve {
  const SpringCurve({
    this.stiffness = 700,
    this.dampingRatio = 1.0,
    this.span = 0.6,
  });

  final double stiffness;
  final double dampingRatio;
  final double span;

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final sim = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: dampingRatio,
      ),
      0,
      1,
      0,
    );
    final end = sim.x(span);
    return end == 0 ? t : (sim.x(t * span) / end).clamp(0.0, 1.15);
  }
}

abstract final class AppMotion {
  /// Spring open, quick ease-out close for every modal bottom sheet.
  static const AnimationStyle sheetStyle = AnimationStyle(
    curve: SpringCurve(dampingRatio: 1.0),
    duration: Duration(milliseconds: 320),
    reverseCurve: SpringCurve(dampingRatio: 1.0),
    reverseDuration: Duration(milliseconds: 260),
  );

  /// [sheetStyle], or instant under reduced motion.
  static AnimationStyle sheet(BuildContext context) =>
      reduceMotion(context) ? AnimationStyle.noAnimation : sheetStyle;

  /// One timing vocabulary for non-spring transitions (fades, page turns).
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 220);
  static const Curve ease = Curves.easeOutCubic;

  /// [d], or zero when the user asked for reduced motion (slides, scrolls).
  static Duration dur(BuildContext context, [Duration d = base]) =>
      reduceMotion(context) ? Duration.zero : d;

  /// Soft opacity cross-fade duration, shortened instead of zeroed under
  /// reduced motion so state changes stay legible without vestibular motion.
  static Duration fadeDur(BuildContext context, [Duration d = fast]) =>
      reduceMotion(context) ? const Duration(milliseconds: 120) : d;

  /// Brisk start with ~1.5% natural overshoot (`zeta = 0.8` -> `e^(-pi*0.8/0.6) ≈ 1.52%`).
  static const SpringDescription spring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 38.99, // critically damped: 2 * sqrt(380)
  );

  /// Slightly softer spring for sheets, panels, and larger surfaces (~1.5% overshoot).
  static const SpringDescription sheetSpring = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 34.64, // critically damped: 2 * sqrt(300)
  );

  /// Critically damped spring for zoom reset, HUD settle, and scroll settle (zero oscillation).
  static const SpringDescription settleSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 41.0, // ~1.0 damping ratio
  );

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Continuous-curvature (squircle) border: the curve eases into the
  /// straight edge instead of meeting it with a circular arc's jump in
  /// curvature (iOS-style corners). Same [radius] scale as a rounded
  /// rectangle, so it can replace one directly.
  static RoundedSuperellipseBorder squircle(
    double radius, {
    BorderSide side = BorderSide.none,
  }) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      );

  /// [squircle] with its own [borderRadius] per corner.
  static RoundedSuperellipseBorder squircleBorder(
    BorderRadiusGeometry borderRadius, {
    BorderSide side = BorderSide.none,
  }) =>
      RoundedSuperellipseBorder(
        borderRadius: borderRadius,
        side: side,
      );
}

/// Fades and slides a first-page list item in once, without delaying input.
class StaggerIn extends StatefulWidget {
  const StaggerIn({
    super.key,
    required this.index,
    required this.child,
    this.animate = true,
  });

  final int index;
  final Widget child;
  final bool animate;

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _delay;
  bool? _reducedMotion;

  bool get _eligible => widget.animate && widget.index >= 0 && widget.index < 10;

  void _createController() {
    _controller = AnimationController(vsync: this, duration: AppMotion.base);
  }

  void _start({required bool reducedMotion}) {
    final controller = _controller;
    if (controller == null || controller.isAnimating || controller.isCompleted) {
      return;
    }
    controller.duration = reducedMotion ? AppMotion.fadeDur(context) : AppMotion.base;
    if (reducedMotion || widget.index == 0) {
      controller.forward();
    } else {
      _delay = Timer(Duration(milliseconds: widget.index * 35), () {
        if (mounted) controller.forward();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (_eligible) _createController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = AppMotion.reduceMotion(context);
    if (_reducedMotion == reducedMotion) return;
    final wasInitialized = _reducedMotion != null;
    _reducedMotion = reducedMotion;
    if (!wasInitialized) {
      _start(reducedMotion: reducedMotion);
    } else if (_controller case final controller?) {
      _delay?.cancel();
      controller.duration = reducedMotion ? AppMotion.fadeDur(context) : AppMotion.base;
      controller.forward();
    }
  }

  @override
  void didUpdateWidget(StaggerIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller == null && _eligible) {
      _createController();
      _start(reducedMotion: _reducedMotion ?? false);
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    final slideDirection =
        Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return AnimatedBuilder(
      key: const ValueKey('stagger-in-animation'),
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        final value = AppMotion.ease.transform(controller.value);
        final reduceMotion = AppMotion.reduceMotion(context);
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(
              reduceMotion ? 0 : slideDirection * 16 * (1 - value),
              0,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

/// Clips its child using a continuous-curvature superellipse (squircle)
/// instead of a circular arc.
class SquircleClip extends StatelessWidget {
  const SquircleClip({
    super.key,
    required this.radius,
    required this.child,
  });

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (radius <= 0) return child;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: child,
    );
  }
}

/// Immediate 0 ms touchdown press feedback with interruptible spring release.
///
/// Triggers on [Listener.onPointerDown] (zero tap-timeout delay) and
/// immediately retargets mid-flight on release or cancel. Respects
/// [MediaQuery.disableAnimationsOf] by falling back to a quiet opacity dip.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.pressedOpacity = 1.0,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final double pressedOpacity;
  final bool enabled;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  bool _down = false;
  Offset? _downAt;

  @override
  void didUpdateWidget(TactilePress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _down) _onUp();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The finger moved off like a scroll or swipe: let go of the press, so a
  /// card doesn't stay pushed in while the list scrolls under the finger.
  void _onMove(PointerMoveEvent e) {
    final at = _downAt;
    if (!_down || at == null) return;
    if ((e.position - at).distance > kTouchSlop) _onUp();
  }

  void _animateTo(double target) {
    if (!mounted) return;
    if (AppMotion.reduceMotion(context)) {
      _controller.value = target;
      return;
    }
    // Interruptible: immediately start spring from current position & velocity.
    final sim = SpringSimulation(
      AppMotion.spring,
      _controller.value,
      target,
      _controller.velocity,
    );
    _controller.animateWith(sim);
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.enabled || _down) return;
    _down = true;
    _downAt = e.position;
    _animateTo(widget.pressedScale);
  }

  void _onUp() {
    if (!_down) return;
    _down = false;
    _animateTo(1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: (_) => _onUp(),
      onPointerCancel: (_) => _onUp(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final s = _controller.value.clamp(0.85, 1.05);
          final range = (1.0 - widget.pressedScale).abs();
          final t = range > 0
              ? ((1.0 - s) / range).clamp(0.0, 1.0)
              : 0.0;
          if (AppMotion.reduceMotion(context)) {
            final op = widget.pressedOpacity < 1.0
                ? widget.pressedOpacity
                : 0.82;
            return Opacity(opacity: t > 0.2 ? op : 1.0, child: child);
          }
          // Scale only by default: a fade forces an offscreen layer per frame.
          final scaled = Transform.scale(
              scale: s, alignment: Alignment.center, child: child);
          if (widget.pressedOpacity >= 1.0) return scaled;
          return Opacity(
              opacity: 1.0 - t * (1.0 - widget.pressedOpacity), child: scaled);
        },
        child: widget.child,
      ),
    );
  }
}

/// Interruptible spring-driven value widget (replaces fixed-duration
/// `TweenAnimationBuilder` / `AnimatedContainer` transitions).
class SpringValue extends StatefulWidget {
  const SpringValue({
    super.key,
    required this.value,
    required this.builder,
    this.spring = AppMotion.spring,
    this.child,
  });

  final double value;
  final Widget Function(BuildContext context, double value, Widget? child) builder;
  final SpringDescription spring;
  final Widget? child;

  @override
  State<SpringValue> createState() => _SpringValueState();
}

class _SpringValueState extends State<SpringValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: widget.value,
  );

  @override
  void didUpdateWidget(SpringValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (AppMotion.reduceMotion(context)) {
        _controller.value = widget.value;
      } else {
        _controller.animateWith(SpringSimulation(
          widget.spring,
          _controller.value,
          widget.value,
          _controller.velocity,
        ));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          widget.builder(context, _controller.value, child),
      child: widget.child,
    );
  }
}

/// iOS-inspired scroll physics with:
/// - **Inertial glide:** ~0.998 per-ms velocity decay (`0.998^1000 ≈ 0.135`
///   per second, carrying fast flicks smoothly up to ~1,000 px).
/// - **Rubber-band edge resistance:** damped stretch (~86 px for 200 px
///   over-pull) that springs back smoothly on release.
/// - **Reduced-motion fallback:** disables overscroll bounce when
///   `prefers-reduced-motion` is active.
class PanelScrollPhysics extends BouncingScrollPhysics {
  const PanelScrollPhysics({
    super.parent,
    this.reducedMotion = false,
  });

  final bool reducedMotion;

  /// Reference range `R` for rubber-band resistance: with `c = 0.55` and
  /// `R = 400`, a 200 px over-pull yields `0.55 * 200 * 400 / (400 + 110) ≈ 86.3 px`.
  static const double _rubberConstant = 0.55;
  static const double _rubberExtent = 400.0;

  /// Per-ms velocity decay `0.998` -> `0.998^1000 ≈ 0.13506` per second.
  static final double _dragPerSecond = math.pow(0.998, 1000).toDouble();

  @override
  PanelScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return PanelScrollPhysics(
      parent: buildParent(ancestor),
      reducedMotion: reducedMotion,
    );
  }

  @override
  double frictionFactor(double overscrollFraction) => _rubberConstant;

  /// Computes the rubber-banded displacement for an unconstrained over-pull [pull].
  static double rubberBand(double pull) {
    final abs = pull.abs();
    final d = (_rubberConstant * abs * _rubberExtent) /
        (_rubberExtent + _rubberConstant * abs);
    return pull.isNegative ? -d : d;
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (!position.outOfRange) return offset;

    final double overscrollPastStart =
        math.max(position.minScrollExtent - position.pixels, 0.0);
    final double overscrollPastEnd =
        math.max(position.pixels - position.maxScrollExtent, 0.0);
    final double overscrollPast =
        math.max(overscrollPastStart, overscrollPastEnd);

    // Dragging back towards the content.
    // When past start (pixels < minScrollExtent): offset > 0 increases pixels towards start.
    // When past end (pixels > maxScrollExtent): offset < 0 decreases pixels towards end.
    final bool easing = (overscrollPastStart > 0.0 && offset > 0.0) ||
        (overscrollPastEnd > 0.0 && offset < 0.0);

    // Coming back is never slowed down or blocked: a list that ends past
    // its edge (a section collapsed, a filter shortened it, or a fling hit
    // the end) must scroll straight back with the finger.
    if (easing) return offset;

    // Pulling further past the edge: no stretch at all with reduced
    // motion, otherwise more resistance the further it's pulled.
    if (reducedMotion) return 0.0;

    // Derivative of rubberBand(u) expressed in terms of current displacement y:
    // dy/du = c * (R - y)^2 / R^2 (clamped safely below R).
    final clampedY = overscrollPast.clamp(0.0, _rubberExtent * 0.95);
    final ratio = (_rubberExtent - clampedY) / _rubberExtent;
    final factor = (_rubberConstant * ratio * ratio).clamp(0.02, _rubberConstant);
    return offset * factor;
  }

  @override
  Simulation? createBallisticSimulation(
      ScrollMetrics position, double velocity) {
    if (reducedMotion) {
      return const ClampingScrollPhysics()
          .createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    if (velocity.abs() >= tolerance.velocity || position.outOfRange) {
      return BouncingScrollSimulation(
        spring: spring,
        position: position.pixels,
        velocity: velocity,
        leadingExtent: position.minScrollExtent,
        trailingExtent: position.maxScrollExtent,
        tolerance: tolerance,
        constantDeceleration: 0,
      );
    }
    return null;
  }

  @override
  double carriedMomentum(double existingVelocity) {
    return existingVelocity.sign *
        math.min(
          0.000816 * math.pow(existingVelocity.abs(), 1.967).toDouble(),
          40000.0,
        );
  }

  /// Exposes the configured per-second inertial drag factor (`0.998^1000`).
  static double get inertialDrag => _dragPerSecond;
}
