// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Waveform painting from the engine's peak pyramid. The painter never reads
// audio directly: it is handed an immutable [AssetPeaks] slice plus the pixel
// window, so a repaint costs two polylines per channel.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../state/engine_service.dart';

/// What a waveform region is currently showing (R-EDT-02).
///
/// These are deliberately distinct: "no peaks yet" is a loading state, not a
/// missing file, and conflating the two sends a user off to relink media that is
/// perfectly fine. Silence is distinct again — a file that exists and is quiet
/// must not look like a file that failed to load.
enum WaveformEmptyState {
  /// Peaks have not arrived yet.
  loading,

  /// Peaks are present but every bin is at or near zero.
  silence,

  /// The engine reports the backing media as missing.
  missing,

  /// Nothing is known about the asset.
  none,
}

/// The label and tint for a state, extracted so it can be asserted without a
/// canvas. `TextPainter.paint` bypasses `Canvas`, so a painter-only assertion
/// would pass without proving anything.
({String? label, Color tint}) emptyPresentation(WaveformEmptyState state) {
  return switch (state) {
    WaveformEmptyState.loading => (
      label: 'LOADING',
      tint: const Color(0xFF94A3B8),
    ),
    WaveformEmptyState.silence => (
      label: 'SILENT',
      tint: const Color(0xFF64748B),
    ),
    WaveformEmptyState.missing => (
      label: 'MEDIA MISSING',
      tint: const Color(0xFFEF4444),
    ),
    WaveformEmptyState.none => (label: null, tint: const Color(0xFF94A3B8)),
  };
}

/// True when every visible bin is effectively zero.
///
/// A tolerance is used because float peak data never lands on exactly zero.
bool peaksAreSilent(AssetPeaks peaks, {double tolerance = 1e-4}) {
  if (peaks.binCount == 0) return false;
  for (var i = 0; i < peaks.minMax.length; i++) {
    if (peaks.minMax[i].abs() > tolerance) return false;
  }
  return true;
}

class WaveformPainter extends CustomPainter {
  WaveformPainter({
    required this.peaks,
    required this.visibleStartBin,
    required this.visibleBinCount,
    required this.color,
    this.background,
    this.playheadBin,
    this.emptyLabel,
    this.emptyState = WaveformEmptyState.none,
  });

  final AssetPeaks? peaks;
  final double visibleStartBin;
  final double visibleBinCount;
  final Color color;
  final Color? background;
  final double? playheadBin;
  final String? emptyLabel;
  final WaveformEmptyState emptyState;

  /// The label this painter will actually draw, if any (R-EDT-02).
  String? get effectiveLabel =>
      emptyLabel ?? emptyPresentation(emptyState).label;

  @override
  void paint(Canvas canvas, Size size) {
    if (background != null) {
      canvas.drawRect(Offset.zero & size, Paint()..color = background!);
    }
    final data = peaks;
    if (data == null ||
        data.binCount == 0 ||
        size.width <= 0 ||
        size.height <= 0) {
      final label = effectiveLabel;
      if (label != null) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              color: emptyPresentation(emptyState).tint,
              fontSize: 12,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: size.width);
        painter.paint(canvas, Offset(8, (size.height - painter.height) / 2));
      }
      return;
    }

    final binsPerPixel = visibleBinCount / size.width;
    final channelCount = data.channels;
    final laneHeight = size.height / channelCount;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..isAntiAlias = false;

    for (var channel = 0; channel < channelCount; ++channel) {
      final centreY = laneHeight * channel + laneHeight / 2;
      final halfHeight = (laneHeight / 2) - 1;
      final path = Path();
      var started = false;
      for (var x = 0; x < size.width.ceil(); ++x) {
        final bin = (visibleStartBin + x * binsPerPixel).floor();
        if (bin < 0 || bin >= data.binCount) continue;
        final base = bin * channelCount * 2 + channel * 2;
        final min = data.minMax[base];
        final max = data.minMax[base + 1];
        final top = centreY - max * halfHeight;
        final bottom = centreY - min * halfHeight;
        if (!started) {
          path.moveTo(x.toDouble(), top);
          started = true;
        } else {
          path.moveTo(x.toDouble(), top);
        }
        path.lineTo(x.toDouble(), math.max(bottom, top + 1));
      }
      canvas.drawPath(path, paint);
    }

    final playhead = playheadBin;
    if (playhead != null) {
      final x = ((playhead - visibleStartBin) / visibleBinCount) * size.width;
      if (x >= 0 && x <= size.width) {
        canvas.drawRect(
          Rect.fromLTWH(x, 0, 1, size.height),
          Paint()..color = const Color(0xFFFFFFFF),
        );
      }
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.peaks != peaks ||
      old.visibleStartBin != visibleStartBin ||
      old.visibleBinCount != visibleBinCount ||
      old.color != color ||
      old.playheadBin != playheadBin ||
      // A state change must repaint: going from loading to missing is the whole
      // point of having distinct states (R-EDT-02).
      old.emptyState != emptyState ||
      old.emptyLabel != emptyLabel;
}

/// Fade-in / fade-out envelopes drawn over a clip body.
class FadeOverlayPainter extends CustomPainter {
  FadeOverlayPainter({
    required this.fadeInFraction,
    required this.fadeOutFraction,
    required this.color,
  });

  final double fadeInFraction;
  final double fadeOutFraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.45);
    if (fadeInFraction > 0) {
      final w = size.width * fadeInFraction.clamp(0.0, 1.0);
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(w, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, paint);
    }
    if (fadeOutFraction > 0) {
      final w = size.width * fadeOutFraction.clamp(0.0, 1.0);
      final path = Path()
        ..moveTo(size.width, 0)
        ..lineTo(size.width - w, size.height)
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(FadeOverlayPainter old) =>
      old.fadeInFraction != fadeInFraction ||
      old.fadeOutFraction != fadeOutFraction ||
      old.color != color;
}

/// Simple min/max downsampler for the mixer/editor overview strip.
Float32List downsamplePeaks(AssetPeaks peaks, int bins) {
  final out = Float32List(bins * 2);
  final count = peaks.binCount;
  if (count == 0 || bins == 0) return out;
  final step = count / bins;
  for (var i = 0; i < bins; ++i) {
    final start = (i * step).floor();
    final end = math.min(((i + 1) * step).ceil(), count);
    var min = 0.0;
    var max = 0.0;
    for (var b = start; b < end; ++b) {
      final lo = peaks.minMax[b * peaks.channels * 2];
      final hi = peaks.minMax[b * peaks.channels * 2 + 1];
      if (lo < min) min = lo;
      if (hi > max) max = hi;
    }
    out[i * 2] = min;
    out[i * 2 + 1] = max;
  }
  return out;
}
