// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-06: the motion language — mechanical, state-synchronised.
//
// DS §8 states the rules the components must follow:
//   * power switch: a mechanical slide between *hard end positions*, with the
//     state change and the LED transition synchronised;
//   * rocker: a short pivot/translation with a clear settle;
//   * push button: small physical travel and spring return for momentary
//     actions, persistent displacement for latched ones;
//   * rotary: continuous angular response, no pointer discontinuity at
//     wraparound;
//   * fader: direct tracking, no artificial inertia that harms precision;
//   * panels: restrained, nothing ornamental;
//   * respect reduced-animation;
//   * never animate a value independently of its data model.
//
// Two of those are easy to violate without noticing, so they are enforced in
// code rather than trusted to each call site:
//
//   1. **Reduced animation.** `MediaQuery.disableAnimationsOf(context)` is what
//      Android's "Remove animations" sets. Every duration in the system passes
//      through [DwhMotion.of], which returns zero when it is set — the control
//      still changes state, it just arrives instead of travelling.
//   2. **State synchronisation.** A component must not animate towards a value
//      it invented. [DwhMechanical] animates from the previous *document* value
//      to the new one and is rebuilt from the model, and its curve is a settle
//      (fast out, no overshoot) rather than a spring, because an overshooting
//      control reads as a value that went past where it is.
import 'package:flutter/material.dart';

abstract final class DwhMotion {
  /// A mechanical settle: the part leaves quickly and arrives without
  /// overshoot. 80 ms is short enough to read as a mechanism and long enough to
  /// see which way the part moved.
  static const Duration stateChange = Duration(milliseconds: 80);

  /// A longer travel, for parts that move a real distance (the power slide).
  static const Duration travel = Duration(milliseconds: 120);

  /// Panel transitions, deliberately restrained (DS §8).
  static const Duration panelSlide = Duration(milliseconds: 180);

  /// The settle curve. No overshoot: `easeOutCubic` never passes its target, so
  /// the part never appears to overshoot the value it represents.
  static const Curve settle = Curves.easeOutCubic;

  /// Alias kept for the state-change call sites written before this file
  /// existed; it is the same settle, so nothing animates on two different
  /// curves for the same kind of movement.
  static const Curve stateCurve = settle;

  /// Panel transitions: a restrained ease with no overshoot, matching the
  /// stated "no ornamental animation" rule.
  static const Curve panelCurve = Cubic(0.2, 0, 0, 1);

  /// Direct-tracking curve for a fader or dial following a finger: linear, so
  /// the cap stays under the finger. An eased fader lags the touch, which the
  /// DS calls out as harming precision.
  static const Curve tracking = Curves.linear;

  /// The durations a component should use, respecting the platform's
  /// reduced-animation setting.
  ///
  /// Returns [Duration.zero] when animations are disabled, so a control still
  /// reaches its new state instantly — the state change is never suppressed,
  /// only the travel.
  static Duration of(BuildContext context, Duration preferred) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return Duration.zero;
    }
    return preferred;
  }

  /// The curve to use, flattened to linear when animations are disabled so a
  /// zero-duration animation cannot still be stepped through a curve.
  static Curve curveOf(BuildContext context, Curve preferred) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return Curves.linear;
    }
    return preferred;
  }
}

/// Animates a mechanical part towards a value that comes from the document.
///
/// The builder receives the *displayed* value, which for a moment after a change
/// may still be travelling to the real one. It is never asked to display a value
/// the model does not hold: [target] is the only input, so a component cannot
/// drift out of step with its data.
class DwhMechanical extends StatefulWidget {
  const DwhMechanical({
    super.key,
    required this.target,
    required this.builder,
    this.duration,
    this.curve,
  });

  /// The value the document holds, in whatever unit the part moves in.
  final double target;
  final Widget Function(BuildContext context, double value) builder;
  final Duration? duration;
  final Curve? curve;

  @override
  State<DwhMechanical> createState() => _DwhMechanicalState();
}

class _DwhMechanicalState extends State<DwhMechanical>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration ?? DwhMotion.stateChange,
  );
  late double _from;
  late double _to;

  @override
  void initState() {
    super.initState();
    _from = widget.target;
    _to = widget.target;
  }

  @override
  void didUpdateWidget(covariant DwhMechanical old) {
    super.didUpdateWidget(old);
    if (widget.target != _to) {
      _from = _value;
      _to = widget.target;
      _controller
        ..duration = widget.duration ?? DwhMotion.stateChange
        ..forward(from: 0);
    }
  }

  double get _value {
    final t = _controller.isAnimating || _controller.isCompleted
        ? _controller.value
        : 1.0;
    return _from + (_to - _from) * t;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reduced animation: show the real value at once, never a half-travelled
    // one, so the display can never disagree with the document.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return widget.builder(context, widget.target);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => widget.builder(context, _value),
    );
  }
}

/// Wraps a latching control so a press shows physical travel.
///
/// A momentary button springs back; a latched one stays displaced. DS §8 wants
/// both, and the difference is what tells a user whether a press took effect.
class DwhPressTravel extends StatefulWidget {
  const DwhPressTravel({
    super.key,
    required this.child,
    required this.latched,
    this.travel = 1.0,
    this.onPressed,
  });

  final Widget child;

  /// True when the press produces a persistent state change (a latch). The part
  /// then stays displaced while [latched] is true.
  final bool latched;
  final double travel;
  final VoidCallback? onPressed;

  @override
  State<DwhPressTravel> createState() => _DwhPressTravelState();
}

class _DwhPressTravelState extends State<DwhPressTravel> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final displaced = widget.latched || _pressed;
    final ink = widget.travel * (displaced ? 1 : 0);
    // A raw pointer listener, not a tap gesture: the press travel must show for
    // every touch including a drag that starts on the control, and it must not
    // compete in the gesture arena with the control's own callback.
    return Listener(
      // Opaque: a bare child (a drawn face with no opaque background) still
      // receives the pointer, so press travel works on every control.
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) {
        setState(() => _pressed = false);
        widget.onPressed?.call();
      },
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedPadding(
        duration: DwhMotion.of(context, DwhMotion.stateChange),
        curve: DwhMotion.curveOf(context, DwhMotion.settle),
        // A press moves the part *down* into its recess, on one axis, by a
        // fraction of a logical pixel — enough to see, not enough to shift the
        // layout of its neighbours.
        padding: EdgeInsets.only(top: ink, bottom: ink * 0.5),
        child: widget.child,
      ),
    );
  }
}
