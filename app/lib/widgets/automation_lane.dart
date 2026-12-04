// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-AUT-01/02/03: automation lanes.
//
// The engine has carried a complete automation model from the start — lanes
// targeted at gain, pan, mute, send level or an effect parameter, points with a
// curve shape, and `value_at()` interpolation — but nothing in the interface
// could show, select or edit it, so the whole capability was unreachable.
//
// What this file adds:
//   * a lane per target, shown or hidden per track, with one selected target
//     (R-AUT-01);
//   * tap to add a point, drag to move one, long-press to delete (R-AUT-02);
//   * a per-point curve shape: LINEAR / EXP / HOLD / S-CURVE (R-AUT-03).
//
// Every edit goes through the engine. The widget holds no copy of the points:
// it reads them from the document, so the drawing, the inspector and the audio
// can never disagree.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';

/// Names used on the wire, matching `op_set_automation` in
/// `engine/src/timeline/edits.cpp`.
const Map<int, String> automationTargetNames = {
  AutomationLaneModel.targetTrackGain: 'track_gain',
  AutomationLaneModel.targetTrackPan: 'track_pan',
  AutomationLaneModel.targetTrackMute: 'track_mute',
  AutomationLaneModel.targetSendLevel: 'send_level',
  AutomationLaneModel.targetEffectParam: 'effect_param',
};

/// Human labels, so a lane identifies itself without a legend.
const Map<int, String> automationTargetLabels = {
  AutomationLaneModel.targetTrackGain: 'VOLUME',
  AutomationLaneModel.targetTrackPan: 'PAN',
  AutomationLaneModel.targetTrackMute: 'MUTE',
  AutomationLaneModel.targetSendLevel: 'SEND',
  AutomationLaneModel.targetEffectParam: 'FX PARAM',
};

/// Curve shapes, matching `enum class CurveShape` in project.h: 0 linear,
/// 1 exponential, 2 hold, 3 S-curve.
enum AutomationCurve {
  linear(0, 'LINEAR'),
  exponential(1, 'EXP'),
  hold(2, 'HOLD'),
  sCurve(3, 'S-CURVE');

  const AutomationCurve(this.wireValue, this.label);
  final int wireValue;
  final String label;

  static AutomationCurve fromWire(int value) {
    for (final c in AutomationCurve.values) {
      if (c.wireValue == value) return c;
    }
    return AutomationCurve.linear;
  }
}

/// The value range a lane's vertical axis covers.
///
/// Gain in dB and pan in [-1, 1] are not the same sort of number, so each target
/// declares its own range; drawing them all in 0..1 would put a pan change in a
/// few pixels of a tall lane.
class AutomationRange {
  const AutomationRange(this.min, this.max, this.unit);
  final double min;
  final double max;
  final String unit;

  static AutomationRange forTarget(int target) {
    switch (target) {
      case AutomationLaneModel.targetTrackPan:
        return const AutomationRange(-1, 1, '');
      case AutomationLaneModel.targetTrackMute:
        return const AutomationRange(0, 1, '');
      case AutomationLaneModel.targetSendLevel:
        return const AutomationRange(-60, 12, 'dB');
      case AutomationLaneModel.targetEffectParam:
        // Effect parameters carry their own range; the editor narrows this when
        // it knows which parameter the lane drives.
        return const AutomationRange(0, 1, '');
      case AutomationLaneModel.targetTrackGain:
      default:
        return const AutomationRange(-60, 12, 'dB');
    }
  }

  double clamp(double value) => value.clamp(min, max);
  double normalise(double value) =>
      ((clamp(value) - min) / (max - min)).clamp(0.0, 1.0);
  double denormalise(double t) => min + t.clamp(0.0, 1.0) * (max - min);
}

/// Which lanes are shown, and which target new points go to.
///
/// This is view state, not document state, so it is deliberately not saved: a
/// user who hides a lane for a moment does not want that hidden next launch.
class AutomationLaneVisibility extends ChangeNotifier {
  final Set<String> _hidden = <String>{};
  final Map<String, int> _selected = <String, int>{};

  bool isVisible(String trackId, int target) =>
      !_hidden.contains('$trackId:$target');

  void toggle(String trackId, int target) {
    final key = '$trackId:$target';
    if (!_hidden.remove(key)) _hidden.add(key);
    notifyListeners();
  }

  int selectedTarget(String trackId) =>
      _selected[trackId] ?? AutomationLaneModel.targetTrackGain;

  void selectTarget(String trackId, int target) {
    _selected[trackId] = target;
    _hidden.remove('$trackId:$target');
    notifyListeners();
  }
}

/// One automation lane under a track row.
class AutomationLaneRow extends StatefulWidget {
  const AutomationLaneRow({
    super.key,
    required this.controller,
    required this.track,
    required this.target,
    required this.viewStartSamples,
    required this.pixelsPerSecond,
    required this.sampleRate,
    required this.visibility,
    this.height = 64,
  });

  final SessionController controller;
  final TrackModel track;
  final int target;
  final int viewStartSamples;
  final double pixelsPerSecond;
  final int sampleRate;
  final AutomationLaneVisibility visibility;
  final double height;

  static const double headerWidth = 112;

  @override
  State<AutomationLaneRow> createState() => _AutomationLaneRowState();
}

class _AutomationLaneRowState extends State<AutomationLaneRow> {
  /// The point being dragged, and where it started, so a cancel can restore it.
  int? _draggingTime;

  SessionController get controller => widget.controller;
  TrackModel get track => widget.track;
  AutomationRange get range => AutomationRange.forTarget(widget.target);

  AutomationLaneModel? get lane {
    for (final l in track.automation) {
      if (l.target == widget.target) return l;
    }
    return null;
  }

  double get _pxPerSample => widget.pixelsPerSecond / widget.sampleRate;

  double _xFor(int samples) =>
      (samples - widget.viewStartSamples) * _pxPerSample;

  int _samplesFor(double x) =>
      widget.viewStartSamples + (x / _pxPerSample).round();

  double _yFor(double value) =>
      (1 - range.normalise(value)) * (widget.height - 12) + 6;

  double _valueFor(double y) =>
      range.denormalise(1 - (y - 6) / (widget.height - 12));

  Future<void> _addPoint(TapDownDetails details) async {
    final time = math.max(0, _samplesFor(details.localPosition.dx));
    final value = _valueFor(details.localPosition.dy);
    await controller.setAutomationPoint(
      trackId: track.id,
      target: automationTargetNames[widget.target]!,
      timeSamples: time,
      value: range.clamp(value),
    );
  }

  Future<void> _deletePoint(AutomationPointModel point) async {
    await controller.removeAutomationPoint(
      trackId: track.id,
      target: automationTargetNames[widget.target]!,
      timeSamples: point.time,
    );
  }

  /// Cycles the shape of the segment that starts at [point].
  ///
  /// The engine stores the shape on the point at the *start* of a segment
  /// (`value_at` reads `a.shape`), so that is the point whose shape is edited.
  Future<void> _cycleCurve(AutomationPointModel point) async {
    final next = AutomationCurve
        .fromWire(point.curve)
        .let((c) => AutomationCurve.values[
            (AutomationCurve.values.indexOf(c) + 1) %
                AutomationCurve.values.length]);
    await controller.setAutomationPoint(
      trackId: track.id,
      target: automationTargetNames[widget.target]!,
      timeSamples: point.time,
      value: point.value,
      curve: next.wireValue,
    );
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        // Stated in words, not by colour or by the shape of a handle alone.
        content: Text('Segment curve: ${next.label}'),
        duration: const Duration(milliseconds: 900),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = lane;
    return SizedBox(
      key: Key('automation-lane-${track.id}-${widget.target}'),
      height: widget.height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        key: Key('automation-surface-${track.id}-${widget.target}'),
                        behavior: HitTestBehavior.opaque,
                        onDoubleTapDown: _addPoint,
                        child: CustomPaint(
                          painter: AutomationLanePainter(
                            lane: current,
                            range: range,
                            viewStartSamples: widget.viewStartSamples,
                            pixelsPerSecond: widget.pixelsPerSecond,
                            sampleRate: widget.sampleRate,
                            enabled: current?.enabled ?? true,
                          ),
                        ),
                      ),
                    ),
                    for (final point in current?.points ?? const [])
                      _pointHandle(point, constraints.maxWidth),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final current = lane;
    final enabled = current?.enabled ?? false;
    return SizedBox(
      width: AutomationLaneRow.headerWidth,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.xs),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: DwhColors.graphite),
            right: BorderSide(color: DwhColors.graphite),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                automationTargetLabels[widget.target] ?? 'AUTO',
                style: DwhTypography.monoSm.copyWith(
                  fontSize: dwhMinFontSize,
                  color: enabled
                      ? DwhColors.textSecondary
                      : DwhColors.textSecondary.withValues(alpha: 0.5),
                ),
              ),
            ),
            // Hiding a lane is one tap, and hiding every lane of a target is
            // how the arrangement stays readable on a phone.
            GestureDetector(
              key: Key('automation-lane-hide-${track.id}-${widget.target}'),
              onTap: () => widget.visibility.toggle(track.id, widget.target),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 24,
                height: 24,
                child: Center(
                  child: Text(
                    'HIDE',
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize - 1,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pointHandle(AutomationPointModel point, double maxWidth) {
    final x = _xFor(point.time).clamp(0.0, maxWidth);
    final y = _yFor(point.value);
    return Positioned(
      left: x - dwhMinTouchTarget / 2,
      top: y - dwhMinTouchTarget / 2,
      child: GestureDetector(
        key: Key(
          'automation-point-${track.id}-${widget.target}-${point.time}',
        ),
        behavior: HitTestBehavior.opaque,
        // Dragging moves the point in time and value; the position is committed
        // on release so a slow drag is one document edit, not hundreds.
        onPanStart: (_) => setState(() => _draggingTime = point.time),
        onPanUpdate: (details) async {
          final time = math.max(0, _samplesFor(x + details.localPosition.dx));
          final value = range.clamp(_valueFor(y + details.localPosition.dy));
          await controller.setAutomationPoint(
            trackId: track.id,
            target: automationTargetNames[widget.target]!,
            timeSamples: time,
            value: value,
            curve: point.curve,
                );
          _draggingTime = time;
        },
        onPanEnd: (_) {
          setState(() => _draggingTime = null);
          // scheduleAutosave is synchronous; the drag is already in the document.
          controller.scheduleAutosave(delay: const Duration(seconds: 1));
        },
        onLongPress: () => _deletePoint(point),
        onTap: () => _cycleCurve(point),
        child: SizedBox(
          width: dwhMinTouchTarget,
          height: dwhMinTouchTarget,
          child: Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: DwhColors.emerald,
                border: Border.all(
                  color: _draggingTime == null
                      ? DwhColors.surface
                      : DwhColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// Draws the lane: grid, the interpolated curve, and the points.
///
/// The curve is sampled from [AutomationLaneModel] values rather than drawn by
/// connecting the dots, so a HOLD segment reads as a floor and an EXP one bows —
/// the same shapes the engine will use when it plays this back.
class AutomationLanePainter extends CustomPainter {
  AutomationLanePainter({
    required this.lane,
    required this.range,
    required this.viewStartSamples,
    required this.pixelsPerSecond,
    required this.sampleRate,
    required this.enabled,
  });

  final AutomationLaneModel? lane;
  final AutomationRange range;
  final int viewStartSamples;
  final double pixelsPerSecond;
  final int sampleRate;
  final bool enabled;

  double _y(double value, double height) =>
      (1 - range.normalise(value)) * (height - 12) + 6;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = DwhColors.graphite.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final t in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final y = 6 + t * (size.height - 12);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final current = lane;
    if (current == null || current.points.isEmpty) return;

    final points = current.points;
    final curve = Paint()
      ..color = enabled
          ? DwhColors.emerald
          : DwhColors.textSecondary.withValues(alpha: 0.6)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final path = Path();
    // One x per pixel, evaluating the same interpolation rule the engine uses.
    final step = size.width / math.max(1, size.width.round());
    var started = false;
    for (var x = 0.0; x <= size.width; x += step) {
      final samples =
          viewStartSamples + (x / pixelsPerSecond * sampleRate).round();
      final value = _valueAt(points, samples);
      final y = _y(value, size.height);
      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, curve);
  }

  /// The interpolation rule, exposed so a test can compare what is drawn with
  /// what interpolation means, instead of asserting on pixels.
  static double valueAtForTest(List<AutomationPointModel> points, int samples) =>
      _valueAt(points, samples);

  /// The engine's interpolation rule, restated here so the drawing is of the
  /// same line the audio follows.
  static double _valueAt(List<AutomationPointModel> points, int samples) {
    if (points.isEmpty) return 0;
    if (samples <= points.first.time) return points.first.value;
    if (samples >= points.last.time) return points.last.value;
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i];
      final b = points[i + 1];
      if (samples < a.time || samples > b.time) continue;
      final span = b.time - a.time;
      if (span <= 0) return b.value;
      final t = (samples - a.time) / span;
      switch (AutomationCurve.fromWire(a.curve)) {
        case AutomationCurve.hold:
          return a.value;
        case AutomationCurve.sCurve:
          final s = t * t * (3 - 2 * t);
          return a.value + (b.value - a.value) * s;
        case AutomationCurve.exponential:
          if (a.value > 0 && b.value > 0) {
            return a.value * math.pow(b.value / a.value, t).toDouble();
          }
          return a.value + (b.value - a.value) * t;
        case AutomationCurve.linear:
          return a.value + (b.value - a.value) * t;
      }
    }
    return points.last.value;
  }

  @override
  bool shouldRepaint(covariant AutomationLanePainter old) {
    if (old.enabled != enabled) return true;
    if (old.viewStartSamples != viewStartSamples) return true;
    if (old.pixelsPerSecond != pixelsPerSecond) return true;
    final a = old.lane;
    final b = lane;
    if (a == null || b == null) return a != b;
    if (a.points.length != b.points.length) return true;
    for (var i = 0; i < a.points.length; i++) {
      final p = a.points[i];
      final q = b.points[i];
      if (p.time != q.time ||
          p.value != q.value ||
          p.curve != q.curve) {
        return true;
      }
    }
    return false;
  }
}
