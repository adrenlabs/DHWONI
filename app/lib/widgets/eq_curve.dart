// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-08: a visual EQ curve backed by the real filter settings.
//
// The curve is not decoration. It is computed from the same five bands, gains
// and Q values the engine holds for the effect, using the standard RBJ biquad
// formulas, so what is drawn is the response of the filter that will actually
// run. If a gain changes, the curve changes because the numbers changed, not
// because a separate drawing was updated to match.
//
// Two consequences worth stating:
//   * The curve is evaluated at the project sample rate, because a biquad's
//     response depends on it; drawing at an assumed 48 kHz would drift from the
//     audio on a 44.1 kHz project near Nyquist.
//   * Frequency is mapped logarithmically. A linear axis would spend most of its
//     width above 10 kHz, where music has little energy and the ear resolves
//     least.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/project_model.dart';
import '../theme/tokens.dart';

/// One peaking band, as the document holds it.
class EqBand {
  const EqBand({
    required this.index,
    required this.frequency,
    required this.gainDb,
    required this.q,
  });

  final int index;
  final double frequency;
  final double gainDb;
  final double q;
}

/// The EQ-5's settings, read from an [EffectModel].
class EqSettings {
  const EqSettings({
    required this.highPassHz,
    required this.bands,
    this.sampleRate = 48000,
  });

  final double highPassHz;
  final List<EqBand> bands;
  final double sampleRate;

  static const double minFrequency = 20;
  static const double maxFrequency = 20000;
  static const double maxGain = 18;

  /// Reads an effect's parameters by id.
  ///
  /// Parameter ids come from `make_effect` in `engine/src/timeline/project.cpp`;
  /// a band whose frequency, gain or Q is missing is skipped rather than
  /// defaulted, so a partially described effect draws fewer bands instead of
  /// inventing one that is not there.
  factory EqSettings.fromEffect(
    EffectModel effect, {
    double sampleRate = 48000,
  }) {
    final values = <String, double>{
      for (final p in effect.params) p.id: p.value,
    };
    final bands = <EqBand>[];
    for (var i = 1; i <= 5; i++) {
      final freq = values['freq_$i'];
      final gain = values['gain_$i'];
      final q = values['q_$i'];
      if (freq == null || gain == null || q == null) continue;
      bands.add(EqBand(index: i, frequency: freq, gainDb: gain, q: q));
    }
    return EqSettings(
      highPassHz: values['hp_freq'] ?? 20,
      bands: bands,
      sampleRate: sampleRate,
    );
  }

  /// Combined response in dB at [frequency], summed in the linear domain.
  ///
  /// Filters in series multiply their magnitudes, which is addition in dB — so
  /// two bands boosting the same frequency add up, as they do in the audio path.
  double magnitudeDbAt(double frequency) {
    var linear = _highPassMagnitude(frequency);
    for (final band in bands) {
      linear *= _peakingMagnitude(band, frequency);
    }
    // A magnitude of exactly zero is silence, which is -infinity dB; the floor
    // keeps the curve drawable and matches what a meter would show.
    const floor = 1e-6;
    return 20 * (math.log(math.max(linear, floor)) / math.ln10);
  }

  double _peakingMagnitude(EqBand band, double frequency) {
    final a = math.pow(10, band.gainDb / 40).toDouble();
    final w0 = 2 * math.pi * band.frequency / sampleRate;
    final alpha = math.sin(w0) / (2 * math.max(band.q, 0.05));
    final cosW0 = math.cos(w0);

    final b0 = 1 + alpha * a;
    final b1 = -2 * cosW0;
    final b2 = 1 - alpha * a;
    final a0 = 1 + alpha / a;
    final a1 = -2 * cosW0;
    final a2 = 1 - alpha / a;

    return _biquadMagnitude(frequency, b0, b1, b2, a0, a1, a2);
  }

  double _highPassMagnitude(double frequency) {
    // A second-order Butterworth high-pass, the shape an EQ's HPF switch applies.
    final w0 = 2 * math.pi * highPassHz / sampleRate;
    final cosW0 = math.cos(w0);
    final alpha = math.sin(w0) / (2 * 0.7071067811865476);

    final b0 = (1 + cosW0) / 2;
    final b1 = -(1 + cosW0);
    final b2 = (1 + cosW0) / 2;
    final a0 = 1 + alpha;
    final a1 = -2 * cosW0;
    final a2 = 1 - alpha;

    return _biquadMagnitude(frequency, b0, b1, b2, a0, a1, a2);
  }

  /// |H(e^jw)| for a direct-form biquad, normalised by a0.
  double _biquadMagnitude(
    double frequency,
    double b0,
    double b1,
    double b2,
    double a0,
    double a1,
    double a2,
  ) {
    final w = 2 * math.pi * frequency / sampleRate;
    // H(e^jw) = (b0 + b1 e^-jw + b2 e^-2jw) / (a0 + a1 e^-jw + a2 e^-2jw)
    final cos1 = math.cos(w);
    final sin1 = math.sin(w);
    final cos2 = math.cos(2 * w);
    final sin2 = math.sin(2 * w);

    final numReal = b0 + b1 * cos1 + b2 * cos2;
    final numImag = -(b1 * sin1 + b2 * sin2);
    final denReal = a0 + a1 * cos1 + a2 * cos2;
    final denImag = -(a1 * sin1 + a2 * sin2);

    final numMag = math.sqrt(numReal * numReal + numImag * numImag);
    final denMag = math.sqrt(denReal * denReal + denImag * denImag);
    if (denMag <= 0) return 1;
    return numMag / denMag;
  }
}

/// The EQ curve and its dB grid.
class EqCurve extends StatelessWidget {
  const EqCurve({
    super.key,
    required this.effect,
    this.sampleRate = 48000,
    this.height = 120,
  });

  final EffectModel effect;
  final double sampleRate;
  final double height;

  @override
  Widget build(BuildContext context) {
    final settings = EqSettings.fromEffect(effect, sampleRate: sampleRate);
    return SizedBox(
      key: Key('eq-curve-${effect.id}'),
      height: height,
      child: CustomPaint(
        painter: EqCurvePainter(settings: settings),
        size: Size.infinite,
      ),
    );
  }
}

class EqCurvePainter extends CustomPainter {
  EqCurvePainter({required this.settings});

  final EqSettings settings;

  /// Screen x for a frequency, log-spaced between 20 Hz and 20 kHz.
  @override
  void paint(Canvas canvas, Size size) {
    _paintGrid(canvas, size);
    _paintCurve(canvas, size);
  }

  double xForFrequency(double hz, double width) {
    final clamped = hz.clamp(EqSettings.minFrequency, EqSettings.maxFrequency);
    final t =
        math.log(clamped / EqSettings.minFrequency) /
        math.log(EqSettings.maxFrequency / EqSettings.minFrequency);
    return t * width;
  }

  double yForDb(double db, double height) {
    // +18 dB at the top, -18 dB at the bottom.
    final t = (EqSettings.maxGain - db) / (2 * EqSettings.maxGain);
    return t.clamp(0.0, 1.0) * height;
  }

  void _paintGrid(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = DwhColors.graphite.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    // 0 dB is brighter, because it is the line the user compares against.
    final zero = Paint()
      ..color = DwhColors.textSecondary.withValues(alpha: 0.5)
      ..strokeWidth = 1;

    for (final db in const [-18.0, -12.0, -6.0, 6.0, 12.0, 18.0]) {
      final y = yForDb(db, size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawLine(
      Offset(0, yForDb(0, size.height)),
      Offset(size.width, yForDb(0, size.height)),
      zero,
    );

    for (final hz in const [100.0, 1000.0, 10000.0]) {
      final x = xForFrequency(hz, size.width);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
  }

  void _paintCurve(Canvas canvas, Size size) {
    final path = Path();
    // One point per horizontal pixel: fine enough that a high-Q bell is smooth,
    // and bounded so a wide screen cannot make this expensive.
    final steps = math.max(2, size.width.round());
    for (var i = 0; i <= steps; i++) {
      final x = i / steps * size.width;
      // Invert the log mapping to find the frequency at this pixel.
      final t = x / size.width;
      final hz =
          EqSettings.minFrequency *
          math.pow(EqSettings.maxFrequency / EqSettings.minFrequency, t);
      final y = yForDb(settings.magnitudeDbAt(hz), size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    // A translucent fill under the curve makes a boost read as shape, not just
    // as a line, which is how hardware EQ displays read at a glance.
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()..color = DwhColors.emerald.withValues(alpha: 0.12),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = DwhColors.emerald
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant EqCurvePainter old) {
    // Gains, frequencies, Q and the HPF all change the drawing.
    if (old.settings.sampleRate != settings.sampleRate) return true;
    if (old.settings.highPassHz != settings.highPassHz) return true;
    if (old.settings.bands.length != settings.bands.length) return true;
    for (var i = 0; i < settings.bands.length; i++) {
      final a = old.settings.bands[i];
      final b = settings.bands[i];
      if (a.frequency != b.frequency || a.gainDb != b.gainDb || a.q != b.q) {
        return true;
      }
    }
    return false;
  }
}
