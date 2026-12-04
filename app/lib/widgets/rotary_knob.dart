// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Functional rotary encoder (Release Spec §UI: "functional rotary encoders").
//
// Behaviour mirrors a hardware pot rather than a slider:
//   * vertical drag rotates; the centre detent (default 0.0) is spring-loaded
//     and snaps when the user lets go, the way a pan pot centres;
//   * the arc sweep is 270°, matching a real pot's mechanical travel, so the
//     indicator never wraps past the gap at the bottom;
//   * a drag begins an edit group and the release ends it, so one gesture is
//     one undo step;
//   * a double-tap returns to the detent and reports it through [onReset].
//
// The widget holds no authoritative value: it paints what it is given. Local
// state exists only to anchor the drag.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/adaptive.dart';
import '../theme/tokens.dart';

class RotaryKnob extends StatefulWidget {
  const RotaryKnob({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = -1.0,
    this.max = 1.0,
    this.detent,
    this.size = 40,
    this.label,
    this.valueLabel,
    this.onChangeStart,
    this.onChangeEnd,
    this.onReset,
    this.enabled = true,
    this.sensitivity = 220.0,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;

  /// Value the knob centres to on release. Null means "no detent".
  final double? detent;
  final double size;
  final String? label;

  /// Formatted value shown under the knob. Defaults to a pan-style L/R readout.
  final String? valueLabel;
  final VoidCallback? onChangeStart;
  final VoidCallback? onChangeEnd;
  final VoidCallback? onReset;
  final bool enabled;

  /// Pixels of vertical travel for the full range.
  final double sensitivity;

  @override
  State<RotaryKnob> createState() => _RotaryKnobState();
}

class _RotaryKnobState extends State<RotaryKnob> {
  /// Absolute drag position, in pixels.
  ///
  /// Deliberately position-based rather than accumulating `details.delta`:
  /// Flutter does not deliver the first ~18 px of a drag (touch slop), so a
  /// delta-summed knob silently loses a chunk of every gesture — and a small
  /// nudge is exactly what a pan pot is used for. The raw touchdown point is
  /// captured by the Listener so the whole gesture counts.
  double? _startY;
  double _startValue = 0;
  double? _lastSent;

  double get _range => widget.max - widget.min;

  double _valueFor(double dy) {
    // Up (negative dy) increases, like a hardware pot turned clockwise.
    final delta = (-dy / widget.sensitivity) * _range;
    return (_startValue + delta).clamp(widget.min, widget.max);
  }

  void _emit(double value) {
    _lastSent = value;
    widget.onChanged(value);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    _startY = event.position.dy;
    _startValue = widget.value;
  }

  void _onVerticalStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _startY ??= details.globalPosition.dy;
    widget.onChangeStart?.call();
  }

  void _onVerticalUpdate(DragUpdateDetails details) {
    if (!widget.enabled || _startY == null) return;
    _emit(_valueFor(details.globalPosition.dy - _startY!));
  }

  void _onVerticalEnd(DragEndDetails _) {
    if (!widget.enabled) return;
    final detent = widget.detent;
    final current = _lastSent ?? widget.value;
    if (detent != null && (current - detent).abs() < _range * 0.08) {
      // Spring back to centre, exactly like a pan pot with a detent.
      _emit(detent);
    }
    setState(() {
      _startY = null;
      _lastSent = null;
    });
    widget.onChangeEnd?.call();
  }

  void _reset() {
    if (!widget.enabled) return;
    _emit(widget.detent ?? widget.value);
    widget.onReset?.call();
  }

  @override
  Widget build(BuildContext context) {
    final normalised = _range == 0
        ? 0.0
        : ((widget.value.clamp(widget.min, widget.max)) - widget.min) / _range;
    final label = widget.valueLabel ?? _format(widget.value);
    return Listener(
      onPointerDown: _onPointerDown,
      // R-DS-08: a 32 lp knob is still a 44 lp target. The Column below keeps
      // its own size; this only enlarges what answers a finger.
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: dwhMinTouchTarget,
          minHeight: dwhMinTouchTarget,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _onVerticalStart,
          onVerticalDragUpdate: _onVerticalUpdate,
          onVerticalDragEnd: _onVerticalEnd,
          onDoubleTap: _reset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: widget.size,
                height: widget.size,
                child: CustomPaint(
                  painter: _KnobPainter(
                    normalised: normalised,
                    enabled: widget.enabled,
                    hasDetent: widget.detent != null,
                  ),
                ),
              ),
              if (widget.label != null)
                Text(
                  widget.label!,
                  style: DwhTypography.labelMd.copyWith(
                    fontSize: dwhMinFontSize,
                    color: DwhColors.textSecondary,
                  ),
                ),
              Text(
                label,
                style: DwhTypography.monoSm.copyWith(
                  fontSize: dwhMinFontSize,
                  color: widget.enabled
                      ? DwhColors.textPrimary
                      : DwhColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _format(double value) {
    if (value == 0) return 'C';
    final pct = (value.abs() * 100).round();
    return value < 0 ? 'L$pct' : 'R$pct';
  }
}

class _KnobPainter extends CustomPainter {
  _KnobPainter({
    required this.normalised,
    required this.enabled,
    required this.hasDetent,
  });

  final double normalised;
  final bool enabled;
  final bool hasDetent;

  // 270° sweep with the gap at the bottom, like a physical pot.
  static const double _startAngle = math.pi * 0.75;
  static const double _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final bezelRect = Rect.fromCircle(center: centre, radius: radius);

    // Recessed bezel: darker rim, then the machined body inboard of it.
    canvas.drawArc(
      bezelRect,
      _startAngle,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = DwhColors.background,
    );
    canvas.drawCircle(
      centre,
      radius - 2,
      Paint()..color = enabled ? DwhColors.graphite : DwhColors.steel,
    );
    canvas.drawCircle(
      centre,
      radius - 4,
      Paint()..color = enabled ? DwhColors.surface : DwhColors.steel,
    );

    // Detent notch marking the centre position.
    if (hasDetent) {
      final mid = _startAngle + _sweep / 2;
      canvas.drawArc(
        bezelRect,
        mid - 0.03,
        0.06,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = DwhColors.textSecondary.withValues(alpha: 0.55),
      );
    }

    // Value arc.
    if (normalised > 0) {
      canvas.drawArc(
        bezelRect,
        _startAngle,
        _sweep * normalised,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = enabled ? DwhColors.primaryBlue : DwhColors.textSecondary,
      );
    }

    // Indicator line, the thing a hand actually reads.
    final angle = _startAngle + _sweep * normalised;
    final inner = Offset(
      centre.dx + math.cos(angle) * (radius * 0.28),
      centre.dy + math.sin(angle) * (radius * 0.28),
    );
    final outer = Offset(
      centre.dx + math.cos(angle) * (radius - 7),
      centre.dy + math.sin(angle) * (radius - 7),
    );
    canvas.drawLine(
      inner,
      outer,
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = enabled ? DwhColors.textPrimary : DwhColors.textSecondary,
    );

    // Hub highlight so the knob reads as machined rather than printed.
    canvas.drawCircle(
      Offset(centre.dx, centre.dy - radius * 0.35),
      radius * 0.16,
      Paint()..color = DwhColors.textSecondary.withValues(alpha: 0.12),
    );
    canvas.drawCircle(
      centre,
      1.4,
      Paint()..color = DwhColors.textSecondary.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(covariant _KnobPainter old) =>
      old.normalised != normalised ||
      old.enabled != enabled ||
      old.hasDetent != hasDetent;
}
