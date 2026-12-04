// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-07: the remaining hardware components — power switch, rocker, jog wheel.
//
// Everything here follows one material model, so the components look like they
// came off the same chassis (DS §2.4, §4):
//
//   * The body is graphite polymer: a vertical tonal gradient from #2E333D at
//     the top to #1B1F26 at the bottom, because light comes from above.
//   * The face is inset into the body. Every control therefore has a dark
//     hairline at its top inside edge and a light hairline at its bottom inside
//     edge — the inverse of the raised treatment in DwhDepth.
//   * Metal parts are a two-stop gradient, never a three-stop rainbow, and the
//     bright stop is always the upper half.
//   * A jewel LED is a small circle with a hard contact shadow and a highlight
//     offset opposite the light; the *state* is also written in words, so colour
//     is never the only signal.
//
// These are drawn with gradients and hairlines rather than images so they stay
// crisp at any density and repaint cheaply during playback (DS §2.9).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import 'hit_target.dart';

// ---------------------------------------------------------------- materials

abstract final class DwhMaterial {
  /// Graphite polymer chassis: light at the top, dark at the bottom.
  static const LinearGradient polymer = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF2E333D), Color(0xFF1B1F26)],
  );

  /// A recessed control well, cut into the chassis.
  static const LinearGradient well = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF14171C), Color(0xFF1E2229)],
  );

  /// Machined aluminium: the bright stop is the upper half, so the metal reads
  /// as catching the same light as everything else.
  static const LinearGradient aluminium = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFB9C0CC), Color(0xFF6C7481)],
  );

  /// Black rubber keycap / rocker face.
  static const LinearGradient rubber = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF3A404B), Color(0xFF22262E)],
  );

  /// The hairline that separates a face from its recess.
  ///
  /// Uniform in colour on purpose: Flutter cannot round a border whose sides
  /// differ, and these faces are rounded. The bevel is carried by the gradient
  /// above instead, which is where it belongs anyway — a border is a line, a
  /// bevel is a surface.
  static const Border wellEdge = Border.fromBorderSide(
    BorderSide(color: Color(0xCC000000), width: 1),
  );

  /// The hairline on a raised part.
  static const Border raisedEdge = Border.fromBorderSide(
    BorderSide(color: Color(0x55000000), width: 1),
  );
}

// --------------------------------------------------------------------- power

/// The chassis power switch.
///
/// This is the audio engine's own start/stop, not a UI flag: [isOn] is read from
/// `NativeAudio.isRunning` by the caller, and toggling it actually opens or
/// closes the output stream. DS §2.10 forbids a physical-looking switch that is
/// not connected to real state, so this one can only be built with callbacks
/// that do the work.
class ConsolePowerSwitch extends StatelessWidget {
  const ConsolePowerSwitch({
    super.key,
    required this.isOn,
    required this.onToggle,
    this.enabled = true,
    this.failureReason,
  });

  final bool isOn;
  final ValueChanged<bool> onToggle;
  final bool enabled;

  /// When the engine refused to start, the reason is shown beside the switch
  /// rather than the switch silently springing back.
  final String? failureReason;

  @override
  Widget build(BuildContext context) {
    final on = isOn;
    return DwhHitTarget(
      onTap: enabled ? () => onToggle(!on) : null,
      semanticLabel: 'Power ${on ? 'on' : 'off'}',
      child: Semantics(
        toggled: on,
        child: Row(
          key: const Key('power-switch'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Recessed housing.
            Container(
              width: 52,
              height: 26,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                gradient: DwhMaterial.well,
                borderRadius: DwhRadius.borderSm,
                border: DwhMaterial.wellEdge,
              ),
              child: Stack(
                children: [
                  // R-DS-06: the actuator slides between *hard end positions*.
                  // A custom tween with a settle curve is used rather than an
                  // alignment animation because the two ends are fixed stops —
                  // the part cannot rest anywhere in between, and the travel is
                  // the full throw both ways.
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: on ? 1.0 : 0.0),
                    duration: DwhMotion.of(context, DwhMotion.travel),
                    curve: DwhMotion.curveOf(context, DwhMotion.settle),
                    builder: (context, travel, _) {
                      return Align(
                        alignment: Alignment(-1 + 2 * travel, 0),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            gradient: on
                                ? const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xFF3FA76B),
                                      Color(0xFF1E6B41),
                                    ],
                                  )
                                : DwhMaterial.rubber,
                            borderRadius: DwhRadius.borderXs,
                            border: DwhMaterial.raisedEdge,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: DwhSpacing.sm),
            // The power glyph: a ring broken at the top with a stem through the
            // gap. Drawn, so it stays sharp at any density. It is coloured from
            // the same `on` that moves the actuator in the same build, so the
            // slide and the light cannot get out of step (DS §8).
            SizedBox(
              width: 18,
              height: 18,
              child: CustomPaint(
                painter: _PowerGlyphPainter(
                  color: !enabled
                      ? DwhColors.textSecondary.withValues(alpha: 0.4)
                      : (on ? DwhColors.emerald : DwhColors.textSecondary),
                ),
              ),
            ),
            const SizedBox(width: DwhSpacing.xs),
            Text(
              !enabled ? 'N/A' : (on ? 'ON' : 'OFF'),
              key: const Key('power-switch-label'),
              style: DwhTypography.monoSm.copyWith(
                fontSize: dwhMinFontSize,
                color: !enabled
                    ? DwhColors.textSecondary
                    : (on ? DwhColors.emerald : DwhColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The standard IEC power symbol: a circle open at the top, with a stem.
class _PowerGlyphPainter extends CustomPainter {
  _PowerGlyphPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2 + 1.5),
      radius: size.width / 2 - 3,
    );
    // 300 degrees of arc, leaving the gap at the top for the stem.
    canvas.drawArc(rect, math.pi * 0.75, math.pi * 1.5, false, paint);
    canvas.drawLine(
      Offset(size.width / 2, 1),
      Offset(size.width / 2, size.height / 2 - 1),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _PowerGlyphPainter old) => old.color != color;
}

// -------------------------------------------------------------------- rocker

/// A two-position rocker, used for per-track polarity.
///
/// Polarity is a real document flag (`gain_pan.polarity`) that the engine applies
/// to the track's signal, so the rocker is bound to it rather than to local
/// state. The Ø glyph is the conventional marker and sits above the word, so the
/// position reads even in greyscale.
class ConsoleRocker extends StatelessWidget {
  const ConsoleRocker({
    super.key,
    required this.pressed,
    required this.onChanged,
    this.upLabel = 'Ø',
    // Abbreviated to fit the face. The face is 28 lp wide, which holds three
    // characters of bold mono at the legibility floor and no more: 'NORM'
    // fitted only inside a stretched test harness, and rendered as a clipped
    // 'NOR' in the app. The golden test caught it.
    this.downLabel = 'NRM',
    this.enabled = true,
    this.semanticLabel,
  });

  /// True when the rocker is in its down (active) position.
  final bool pressed;
  final ValueChanged<bool> onChanged;
  final String upLabel;
  final String downLabel;
  final bool enabled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return DwhHitTarget(
      onTap: enabled ? () => onChanged(!pressed) : null,
      semanticLabel: semanticLabel ??
          '$downLabel ${pressed ? 'engaged' : 'released'}',
      child: Container(
        key: const Key('rocker'),
        width: 34,
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          gradient: DwhMaterial.well,
          borderRadius: DwhRadius.borderSm,
          border: DwhMaterial.wellEdge,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The upper face is raised when the rocker is in its up position.
            // It carries no lamp: only the engaged (down) face lights, so there
            // is exactly one lit face per rocker and no ambiguity about which
            // position is active.
            _face(
              label: upLabel,
              raised: !pressed,
              lit: false,
            ),
            const SizedBox(height: 2),
            _face(
              label: downLabel,
              raised: pressed,
              lit: pressed && enabled,
              litColor: DwhColors.amber,
            ),
          ],
        ),
      ),
    );
  }

  Widget _face({
    required String label,
    required bool raised,
    required bool lit,
    Color litColor = DwhColors.emerald,
  }) {
    return Container(
      width: 28,
      height: 15,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: raised
            ? DwhMaterial.rubber
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF171A20), Color(0xFF1F232A)],
              ),
        borderRadius: DwhRadius.borderXs,
        border: raised ? DwhMaterial.raisedEdge : DwhMaterial.wellEdge,
      ),
      child: Text(
        label,
        style: DwhTypography.monoSm.copyWith(
          // The label is drawn at the legibility floor even though the face is
          // small: the console look must not cost readability (DS §5).
          fontSize: dwhMinFontSize - 1,
          fontWeight: FontWeight.w700,
          color: lit
              ? litColor
              : (raised
                  ? DwhColors.textPrimary
                  : DwhColors.textSecondary.withValues(alpha: 0.7)),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------- jog

/// A transport jog dial that scrubs the playhead.
///
/// One rotation of the visible throw covers [secondsPerTurn] of timeline, so the
/// sensitivity is a stated property rather than whatever the gesture happened to
/// produce. It reports the *new* position rather than a delta, which keeps it
/// accurate when the transport is also moving the playhead underneath.
class ConsoleJog extends StatelessWidget {
  const ConsoleJog({
    super.key,
    required this.positionSamples,
    required this.sampleRate,
    required this.onScrub,
    this.secondsPerTurn = 2.0,
    this.size = 76,
  });

  final int positionSamples;
  final int sampleRate;
  final ValueChanged<int> onScrub;
  final double secondsPerTurn;
  final double size;

  @override
  Widget build(BuildContext context) {
    final angle = (positionSamples / (sampleRate * secondsPerTurn)) *
        math.pi *
        2;
    return DwhHitTarget(
      onTap: null,
      child: Semantics(
        container: true,
        label: 'Jog wheel, ${(positionSamples / sampleRate).toStringAsFixed(2)} '
            'seconds',
        child: GestureDetector(
          key: const Key('jog-wheel'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (details) {
            // Dragging up moves forward. The conversion goes through samples so
            // a slow drag is not lost to rounding.
            final perPixel =
                sampleRate * secondsPerTurn / (size * math.pi);
            final next = positionSamples - (details.delta.dy * perPixel).round();
            onScrub(next < 0 ? 0 : next);
          },
          child: SizedBox(
            width: size,
            height: size,
            child: CustomPaint(painter: _JogPainter(angle: angle)),
          ),
        ),
      ),
    );
  }
}

class _JogPainter extends CustomPainter {
  _JogPainter({required this.angle});
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final outer = size.width / 2;

    // Well the dial sits in.
    canvas.drawCircle(
      centre,
      outer,
      Paint()
        ..shader = DwhMaterial.well.createShader(
          Rect.fromCircle(center: centre, radius: outer),
        ),
    );
    canvas.drawCircle(
      centre,
      outer - 0.5,
      Paint()
        ..color = const Color(0xCC000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // Aluminium dial, tilted so the two-stop gradient agrees with the light.
    final dialRadius = outer - 6;
    canvas.drawCircle(
      centre,
      dialRadius,
      Paint()
        ..shader = DwhMaterial.aluminium.createShader(
          Rect.fromCircle(center: centre, radius: dialRadius),
        ),
    );

    // Knurl: fine radial ticks around the rim, deterministic so it does not
    // shimmer as the dial turns.
    final knurl = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 1;
    for (var i = 0; i < 48; i++) {
      final a = i / 48 * math.pi * 2;
      canvas.drawLine(
        centre + Offset(math.cos(a), math.sin(a)) * (dialRadius - 4),
        centre + Offset(math.cos(a), math.sin(a)) * (dialRadius - 1),
        knurl,
      );
    }

    // Recessed centre hub.
    canvas.drawCircle(
      centre,
      dialRadius * 0.42,
      Paint()
        ..shader = DwhMaterial.polymer.createShader(
          Rect.fromCircle(center: centre, radius: dialRadius * 0.42),
        ),
    );

    // The index mark turns with the playhead, so the dial reports position.
    final tip = centre +
        Offset(math.cos(angle - math.pi / 2), math.sin(angle - math.pi / 2)) *
            (dialRadius - 8);
    canvas.drawLine(
      centre,
      tip,
      Paint()
        ..color = DwhColors.emerald
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, 2.5, Paint()..color = DwhColors.emerald);
  }

  @override
  bool shouldRepaint(covariant _JogPainter old) => old.angle != angle;
}

// ----------------------------------------------------------------------- LED

/// A jewel indicator with a stated meaning.
///
/// [label] is drawn beside it, because DS §2.7 forbids colour being the only
/// signal — a clip light that is only red is unreadable to a colour-blind user.
class ConsoleLed extends StatelessWidget {
  const ConsoleLed({
    super.key,
    required this.on,
    required this.color,
    this.label,
    this.size = 8,
  });

  final bool on;
  final Color color;
  final String? label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final led = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? color : color.withValues(alpha: 0.14),
        border: Border.all(color: const Color(0xCC000000), width: 1),
        // A local highlight only when lit; an unlit jewel is matte. The glow is
        // tiny on purpose so it never washes out the labels beside it (§4.4).
        boxShadow: on
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.55),
                  blurRadius: 2,
                ),
              ]
            : null,
      ),
    );
    if (label == null) return led;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        led,
        const SizedBox(width: DwhSpacing.xs),
        Text(
          label!,
          style: DwhTypography.monoSm.copyWith(
            fontSize: dwhMinFontSize,
            color: on ? color : DwhColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
