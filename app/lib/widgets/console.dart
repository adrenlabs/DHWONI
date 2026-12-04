// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Console chrome primitives: hairline-separated panels, tight labels, hardware
// toggles, meters and fader caps. Every widget here is stateless and takes its
// data as plain values so it can be reused by every screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import 'hit_target.dart';

/// Full-bleed console panel: tonal fill, 1 px graphite hairline border.
class ConsolePanel extends StatelessWidget {
  const ConsolePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(DwhSpacing.md),
    this.fill = DwhColors.surface,
    this.border = true,
    this.header,
    this.trailing,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color fill;
  final bool border;
  final Widget? header;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: fill,
        border: border ? Border.all(color: DwhColors.graphite, width: 1) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null)
            ConsolePanelHeader(title: header!, trailing: trailing),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class ConsolePanelHeader extends StatelessWidget {
  const ConsolePanelHeader({super.key, required this.title, this.trailing});

  final Widget title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: DwhColors.graphite)),
      ),
      child: Row(
        children: [
          Flexible(child: title),
          if (trailing != null) ...[
            const SizedBox(width: DwhSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Small all-caps mono label used above values everywhere in the console.
class ConsoleLabel extends StatelessWidget {
  const ConsoleLabel(
    this.text, {
    super.key,
    this.color = DwhColors.textSecondary,
  });

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: DwhTypography.monoSm.copyWith(
      // R-MIX-10: console labels are read at arm's length on a phone; 10 lp was
      // below the legibility floor.
      fontSize: dwhMinFontSize,
      letterSpacing: 0.8,
      color: color,
      fontWeight: FontWeight.w500,
    ),
  );
}

/// Section title in Space Grotesk (headings only, per the design system).
class ConsoleHeading extends StatelessWidget {
  const ConsoleHeading(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(text, style: DwhTypography.titleMd)),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Latched hardware key: M / S / R style toggles, 80 ms state change.
class ConsoleToggle extends StatelessWidget {
  const ConsoleToggle({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
    this.activeColor = DwhColors.primaryBlue,
    this.size = DwhSpacing.toggleSize,
    this.enabled = true,
    this.tooltip,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onChanged;
  final Color activeColor;
  final double size;
  final bool enabled;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    // A disabled toggle must be visibly unavailable, not merely untappable.
    // DHWONI_DESIGN_SYSTEM.md §2.7 requires "disabled and unavailable" to be
    // distinguishable states and forbids colour being the only signal, so a
    // disabled control loses its fill, dims its label and drops to a hairline
    // border. Otherwise it would read as an active, ready control.
    final fill = !enabled
        ? Colors.transparent
        : (selected ? activeColor : DwhColors.graphite);
    final borderColor = !enabled
        ? DwhColors.graphite.withValues(alpha: 0.45)
        : (selected ? activeColor : DwhColors.graphite);
    final labelColor = !enabled
        ? DwhColors.textSecondary.withValues(alpha: 0.38)
        : (selected ? DwhColors.onPrimary : DwhColors.textSecondary);

    // R-DS-08: the key is drawn at `size` (16 lp by default) because that is
    // what a console key looks like, but it is *hit* across the touch minimum.
    // The drawn size is unchanged; only the responsive area grows.
    final body = DwhHitTarget(
      onTap: enabled ? () => onChanged(!selected) : null,
      semanticLabel: '$label ${selected ? 'on' : 'off'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(!selected) : null,
        child: AnimatedContainer(
          duration: DwhMotion.stateChange,
          curve: DwhMotion.stateCurve,
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(DwhRadius.sm),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Text(
            label,
            style: DwhTypography.monoSm.copyWith(
              // R-MIX-10: a toggle label is read, not merely seen. The old rule
              // shrank small glyphs to a 9 lp label, which is unreadable on a
              // phone. The glyph keeps its console size; the label meets the
              // legibility floor (it still fits, being one character wide).
              fontSize: dwhMinFontSize,
              fontWeight: FontWeight.w700,
              color: labelColor,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return body;
    return Tooltip(message: tooltip!, child: body);
  }
}

enum ConsoleButtonStyle { primary, secondary, ghost, danger }

class ConsoleButton extends StatelessWidget {
  const ConsoleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = ConsoleButtonStyle.secondary,
    this.expand = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ConsoleButtonStyle style;
  final bool expand;
  final bool busy;

  Color get _fill {
    switch (style) {
      case ConsoleButtonStyle.primary:
        return DwhColors.primary;
      case ConsoleButtonStyle.secondary:
        return DwhColors.steel;
      case ConsoleButtonStyle.ghost:
        return Colors.transparent;
      case ConsoleButtonStyle.danger:
        return DwhColors.crimson;
    }
  }

  Color get _foreground {
    switch (style) {
      case ConsoleButtonStyle.primary:
      case ConsoleButtonStyle.danger:
        return DwhColors.onPrimary;
      case ConsoleButtonStyle.secondary:
        return DwhColors.textPrimary;
      case ConsoleButtonStyle.ghost:
        return DwhColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _foreground,
            ),
          )
        else if (icon != null)
          Icon(
            icon,
            size: 14,
            color: enabled ? _foreground : DwhColors.textSecondary,
          ),
        if ((icon != null || busy) && label.isNotEmpty)
          const SizedBox(width: DwhSpacing.xs),
        if (label.isNotEmpty)
          Flexible(
            child: Text(
              this.label,
              overflow: TextOverflow.ellipsis,
              style: DwhTypography.labelMd.copyWith(
                color: enabled ? _foreground : DwhColors.textSecondary,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: _fill,
        borderRadius: BorderRadius.circular(DwhRadius.md),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(DwhRadius.md),
          child: Container(
            // R-DS-08: a 32 lp key is drawn, but the button reserves the touch
            // minimum, so it is hittable with a thumb while still reading as a
            // console key rather than a platform button.
            height: dwhMinTouchTarget,
            padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DwhRadius.md),
              border: style == ConsoleButtonStyle.ghost
                  ? Border.all(color: DwhColors.graphite)
                  : null,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Thin horizontal meter with a peak marker; values are dBFS.
class ConsoleMeter extends StatelessWidget {
  const ConsoleMeter({
    super.key,
    required this.peakDb,
    this.rmsDb,
    this.height = 4,
    this.minDb = -60,
    this.vertical = false,
    this.clipped = false,
    this.peakHoldDb,
  });

  final double peakDb;
  final double? rmsDb;
  final double height;
  final double minDb;
  final bool vertical;
  final bool clipped;

  /// Held peak drawn as a marker line. Null draws no marker, so a meter with
  /// no hold information does not imply one.
  final double? peakHoldDb;

  double _normalise(double db) {
    final clamped = db.clamp(minDb, 0.0);
    return (clamped - minDb) / (0 - minDb);
  }

  @override
  Widget build(BuildContext context) {
    final peak = _normalise(peakDb);
    // RMS is drawn only when the engine actually reported one (A-08). Falling
    // back to peak used to paint an RMS bar that was really the peak value, which
    // is exactly the conflation the design system forbids: a loud, sparse signal
    // then looked loud by its average level too. No RMS means no RMS bar.
    final rms = rmsDb == null ? null : _normalise(rmsDb!);
    final color = clipped ? DwhColors.crimson : DwhColors.meterFor(peakDb);
    // The hold marker only appears when the engine reported a real hold.
    final hold = peakHoldDb == null ? null : _normalise(peakHoldDb!);
    if (vertical) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          return Stack(
            children: [
              Container(
                width: height,
                color: DwhColors.background,
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: height * (1 - peak),
                      color: Colors.transparent,
                    ),
                    Container(
                      height: height * peak * 0.35,
                      color: color.withValues(alpha: 0.45),
                    ),
                    Container(height: height * peak * 0.65, color: color),
                  ],
                ),
              ),
              if (hold != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: height * hold.clamp(0.0, 1.0),
                  child: Container(height: 1, color: DwhColors.textSecondary),
                ),
            ],
          );
        },
      );
    }
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Container(color: DwhColors.background),
          FractionallySizedBox(
            widthFactor: peak.clamp(0.0, 1.0),
            child: Container(color: color),
          ),
          if (rms != null)
            FractionallySizedBox(
              widthFactor: rms.clamp(0.0, 1.0),
              child: Container(color: color.withValues(alpha: 0.35)),
            ),
          if (hold != null)
            Align(
              alignment: Alignment(hold.clamp(0.0, 1.0) * 2 - 1, 0),
              child: Container(width: 1, color: DwhColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

/// Vertical fader with a dB readout; drag or tap to set.
/// A hardware-style channel fader.
///
/// Two things make this a fader rather than a slider:
///  * the travel is a **console taper**, not linear in dB. The bottom quarter
///    of the throw is -60…-30, then -30…-12, and unity sits at 78 %, so the
///    region where mix decisions actually happen is where the hand is;
///  * it has a **unity detent**: releasing within 0.7 dB of 0 dB lands on
///    exactly 0 dB, so "fader at unity" is reachable by hand and the engine
///    sees a real zero rather than -0.04.
///
/// The cap is drawn wider than the slot and its centre line is the read point.
/// It is stateful only so its detent acts on the value the gesture produced,
/// not on the value captured when the frame was built.
class ConsoleFader extends StatefulWidget {
  const ConsoleFader({
    super.key,
    required this.valueDb,
    required this.onChanged,
    this.minDb = -60,
    this.maxDb = 12,
    this.height = 160,
    this.onChangeEnd,
    this.onChangeStart,
    this.onReset,
    this.enabled = true,
    this.width = 32,
  });

  final double valueDb;
  final ValueChanged<double> onChanged;
  final double minDb;
  final double maxDb;
  final double height;
  final VoidCallback? onChangeEnd;
  final VoidCallback? onChangeStart;
  final VoidCallback? onReset;
  final bool enabled;
  final double width;

  /// Console taper knots: travel position → dB.
  static const List<(double, double)> _knots = [
    (0.00, -60.0),
    (0.25, -30.0),
    (0.50, -12.0),
    (0.60, -6.0),
    (0.78, 0.0),
    (0.90, 6.0),
    (1.00, 12.0),
  ];

  /// Travel position (0 bottom, 1 top) for a dB value, with the taper applied.
  static double normaliseFor(double db, double minDb, double maxDb) {
    final clamped = db.clamp(minDb, maxDb);
    final scaled = _scaleKnots(minDb, maxDb);
    for (var i = 1; i < scaled.length; i++) {
      final (p1, d1) = scaled[i];
      final (p0, d0) = scaled[i - 1];
      if (clamped <= d1 || i == scaled.length - 1) {
        if (d1 == d0) return p1;
        final t = (clamped - d0) / (d1 - d0);
        return p0 + t.clamp(0.0, 1.0) * (p1 - p0);
      }
    }
    return scaled.last.$1;
  }

  /// Inverse of [normaliseFor].
  static double denormaliseFor(double position, double minDb, double maxDb) {
    final p = position.clamp(0.0, 1.0);
    final scaled = _scaleKnots(minDb, maxDb);
    for (var i = 1; i < scaled.length; i++) {
      final (p1, d1) = scaled[i];
      final (p0, d0) = scaled[i - 1];
      if (p <= p1 || i == scaled.length - 1) {
        if (p1 == p0) return d1;
        final t = (p - p0) / (p1 - p0);
        return d0 + t.clamp(0.0, 1.0) * (d1 - d0);
      }
    }
    return scaled.last.$2;
  }

  /// Maps the built-in knots onto a caller-supplied dB range, so a range other
  /// than -60…+12 still behaves like a fader rather than a raw slider.
  static List<(double, double)> _scaleKnots(double minDb, double maxDb) {
    if (minDb == -60 && maxDb == 12) return _knots;
    final span = maxDb - minDb;
    return [
      for (final (p, d) in _knots)
        (p, (minDb + (d + 60) / 72 * span).clamp(minDb, maxDb)),
    ];
  }

  @override
  State<ConsoleFader> createState() => _ConsoleFaderState();
}

class _ConsoleFaderState extends State<ConsoleFader> {

  /// The pointer that currently owns this fader, if any (R-EDT-12).
  int? _pointer;
  /// The value this fader last sent, so the detent acts on the live value.
  double? _lastSent;

  double get _value => _lastSent ?? widget.valueDb;

  void _emit(double db) {
    _lastSent = db;
    widget.onChanged(db);
  }

  void _setFromOffset(double dy) {
    if (!widget.enabled) return;
    final position = (1 - (dy / widget.height)).clamp(0.0, 1.0);
    _emit(ConsoleFader.denormaliseFor(position, widget.minDb, widget.maxDb));
  }

  void _end() {
    final db = _value;
    if (db != 0 && (db - 0).abs() <= 0.7) _emit(0);
    _lastSent = null;
    widget.onChangeEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final normalised = ConsoleFader.normaliseFor(
      _value,
      widget.minDb,
      widget.maxDb,
    );
    final db = _value.clamp(widget.minDb, widget.maxDb);
    return Semantics(
      slider: true,
      label: 'Fader',
      value: '${db.toStringAsFixed(1)} dB',
      // R-EDT-12: a fader is driven by the finger that grabbed it and by nothing
      // else. GestureDetector cannot tell pointers apart, so the owning pointer
      // is captured on the way down and every gesture is matched against it. A
      // second finger landing anywhere on the track — a stray thumb, a second
      // hand — must not move a control that is already under a finger.
      child: Listener(
        // Pointer handling lives here rather than in GestureDetector because the
        // tap and drag recognisers cannot tell pointers apart: each pointer gets
        // its own arena, so a second finger would win its own drag and drive the
        // fader. Filtering in the Listener is the only place the identity is
        // available. GestureDetector is kept only for the double-tap reset, which
        // does not move the fader continuously and so cannot fight a drag.
        onPointerDown: (event) {
          if (_pointer == null) {
            _pointer = event.pointer;
            widget.onChangeStart?.call();
            _setFromOffset(event.localPosition.dy);
          }
        },
        onPointerMove: (event) {
          if (_pointer == event.pointer) _setFromOffset(event.localPosition.dy);
        },
        onPointerUp: (event) {
          if (_pointer == event.pointer) {
            _pointer = null;
            _end();
          }
        },
        onPointerCancel: (event) {
          if (_pointer == event.pointer) _pointer = null;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onReset,
          // R-DS-08: the slot is drawn at `widget.width` (32 lp); the area that
          // responds is the touch minimum, widened symmetrically so the outer
          // half of the track is as grabbable as the centre.
          child: SizedBox(
            height: widget.height,
            width: math.max(widget.width, dwhMinTouchTarget),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Recessed slot: a dark channel with a highlight on one edge.
                Positioned(
                  left: widget.width / 2 - 3,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 6,
                    decoration: BoxDecoration(
                      color: DwhColors.background,
                      borderRadius: DwhRadius.borderXs,
                    ),
                  ),
                ),
                // Unity tick, so 0 dB is findable by eye and by feel.
                Positioned(
                  bottom: widget.height *
                          ConsoleFader.normaliseFor(
                            0,
                            widget.minDb,
                            widget.maxDb,
                          ) -
                      0.5,
                  left: 2,
                  right: 2,
                  child: Container(
                    height: 1,
                    color: widget.enabled
                        ? DwhColors.primaryBlue.withValues(alpha: 0.7)
                        : DwhColors.graphite,
                  ),
                ),
                Positioned(
                  bottom: (widget.height * normalised - 6).clamp(
                    0.0,
                    widget.height - 12,
                  ),
                  child: Container(
                    width: widget.width - 2,
                    height: 12,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: widget.enabled
                            ? const [Color(0xFF5A6373), Color(0xFF2B313B)]
                            : const [Color(0xFF3A404A), Color(0xFF2B313B)],
                      ),
                      borderRadius: DwhRadius.borderXs,
                      border: Border.all(color: DwhColors.background, width: 1),
                    ),
                    child: Center(
                      child: Container(
                        height: 1,
                        color: widget.enabled
                            ? DwhColors.textPrimary
                            : DwhColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Value row: mono label on the left, tabular mono value on the right.
class ConsoleValueRow extends StatelessWidget {
  const ConsoleValueRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor = DwhColors.textPrimary,
    this.trailing,
  });

  final String label;
  final String value;
  final Color valueColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: ConsoleLabel(label)),
          if (trailing != null) ...[
            trailing!,
            const SizedBox(width: DwhSpacing.sm),
          ],
          Text(value, style: DwhTypography.monoSm.copyWith(color: valueColor)),
        ],
      ),
    );
  }
}

/// Compact segmented selector used for tools, tabs and formats.
class ConsoleSegmented<T> extends StatelessWidget {
  const ConsoleSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.labelBuilder,
  });

  final List<T> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T)? labelBuilder;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < options.length; ++i)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(options[i]),
              child: AnimatedContainer(
                duration: DwhMotion.stateChange,
                curve: DwhMotion.stateCurve,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: options[i] == value
                      ? DwhColors.primary
                      : DwhColors.steel,
                  border: Border.all(color: DwhColors.graphite),
                  borderRadius: BorderRadius.zero,
                ),
                child: Text(
                  (labelBuilder ?? (v) => '$v')(options[i]),
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: dwhMinFontSize,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w600,
                    color: options[i] == value
                        ? DwhColors.onPrimary
                        : DwhColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Empty state used by every list that can genuinely have no rows.
class ConsoleEmpty extends StatelessWidget {
  const ConsoleEmpty({super.key, required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(DwhSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: DwhTypography.bodySm),
          if (action != null) ...[
            const SizedBox(height: DwhSpacing.sm),
            action!,
          ],
        ],
      ),
    );
  }
}
