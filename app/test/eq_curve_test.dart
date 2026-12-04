// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-08: the visual EQ curve is backed by the real filter settings.
//
// The point of these tests is that the drawing cannot drift from the filter. The
// curve is computed from the effect's parameters with the same biquad maths the
// audio uses, so a gain change must change the response, and a flat setting must
// produce a flat line.
import 'dart:math' as math;

import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/widgets/eq_curve.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds the EQ-5 exactly as the engine defines it: parameter ids come from
/// `make_effect` in engine/src/timeline/project.cpp.
EffectModel eqEffect({
  String id = 'eq1',
  double hpFreq = 20,
  List<double> gains = const [0, 0, 0, 0, 0],
  List<double> freqs = const [120, 480, 1800, 6000, 12000],
  List<double> qs = const [1, 1, 1, 1, 1],
}) {
  final params = <EffectParamModel>[
    EffectParamModel(
      id: 'hp_freq',
      label: 'HPF',
      value: hpFreq,
      min: 20,
      max: 1000,
      defaultValue: 80,
      unit: 'Hz',
      logarithmic: true,
    ),
  ];
  for (var i = 0; i < 5; i++) {
    final n = i + 1;
    params.add(
      EffectParamModel(
        id: 'freq_$n',
        label: 'FREQ $n',
        value: freqs[i],
        min: 20,
        max: 20000,
        defaultValue: freqs[i],
        unit: 'Hz',
        logarithmic: true,
      ),
    );
    params.add(
      EffectParamModel(
        id: 'gain_$n',
        label: 'GAIN $n',
        value: gains[i],
        min: -18,
        max: 18,
        defaultValue: 0,
        unit: 'dB',
        logarithmic: false,
      ),
    );
    params.add(
      EffectParamModel(
        id: 'q_$n',
        label: 'Q $n',
        value: qs[i],
        min: 0.2,
        max: 12,
        defaultValue: 1,
        unit: '',
        logarithmic: false,
      ),
    );
  }
  return EffectModel(
    id: id,
    type: 'parametric_eq',
    name: 'Dhwoni EQ-5',
    enabled: true,
    params: params,
  );
}

void main() {
  group('reading the settings', () {
    test('all five bands are read from their parameter ids', () {
      final settings = EqSettings.fromEffect(eqEffect());
      expect(settings.bands, hasLength(5));
      expect(settings.bands.first.frequency, 120);
      expect(settings.bands.last.frequency, 12000);
      expect(settings.highPassHz, 20);
    });

    test('a band missing any of its three values is skipped, not invented', () {
      final effect = eqEffect();
      // Drop band 3's Q; the other four must still draw.
      final trimmed = EffectModel(
        id: effect.id,
        type: effect.type,
        name: effect.name,
        enabled: effect.enabled,
        params: effect.params.where((p) => p.id != 'q_3').toList(),
      );
      final settings = EqSettings.fromEffect(trimmed);
      expect(settings.bands, hasLength(4));
      expect(settings.bands.map((b) => b.index), isNot(contains(3)));
    });
  });

  group('the response follows the settings', () {
    test('all gains at zero is a flat response', () {
      final settings = EqSettings.fromEffect(eqEffect());
      // Skipping the 1 kHz grid line where the bands sit, the curve is flat to
      // within a hundredth of a dB across the spectrum.
      for (final hz in [100.0, 500.0, 2000.0, 8000.0]) {
        expect(
          settings.magnitudeDbAt(hz),
          closeTo(0, 0.01),
          reason: 'flat at $hz Hz',
        );
      }
    });

    test('a boosted band reads as a boost at its own frequency', () {
      final settings = EqSettings.fromEffect(
        eqEffect(gains: const [6, 0, 0, 0, 0]),
      );
      // Band 1 sits at 120 Hz with +6 dB.
      expect(settings.magnitudeDbAt(120), closeTo(6, 0.2));
      // A long way away it has returned to flat.
      expect(settings.magnitudeDbAt(12000), closeTo(0, 0.5));
    });

    test('a cut band reads as a cut, not as a boost', () {
      final settings = EqSettings.fromEffect(
        eqEffect(gains: const [0, -12, 0, 0, 0]),
      );
      expect(settings.magnitudeDbAt(480), closeTo(-12, 0.2));
    });

    test('a narrower Q affects a narrower range', () {
      final wide = EqSettings.fromEffect(
        eqEffect(gains: const [12, 0, 0, 0, 0], qs: const [0.5, 1, 1, 1, 1]),
      );
      final narrow = EqSettings.fromEffect(
        eqEffect(gains: const [12, 0, 0, 0, 0], qs: const [10, 1, 1, 1, 1]),
      );
      // A semitone-ish away from the centre, the narrow band has fallen off far
      // more than the wide one.
      expect(
        narrow.magnitudeDbAt(480),
        lessThan(wide.magnitudeDbAt(480)),
      );
    });

    test('the high-pass cuts the low end', () {
      final settings = EqSettings.fromEffect(eqEffect(hpFreq: 800));
      // Well below the corner the response is down substantially.
      expect(settings.magnitudeDbAt(40), lessThan(-20));
      // Well above it, it is untouched.
      expect(settings.magnitudeDbAt(8000), closeTo(0, 0.5));
    });

    test('two bands boosting the same frequency add up', () {
      // Both band 1 and band 2 are moved onto 1 kHz with +3 dB.
      final settings = EqSettings.fromEffect(
        eqEffect(
          gains: const [3, 3, 0, 0, 0],
          freqs: const [1000, 1000, 1800, 6000, 12000],
        ),
      );
      // Filters in series multiply their magnitudes, so the dB add.
      expect(settings.magnitudeDbAt(1000), closeTo(6, 0.4));
    });

    test('the response depends on the sample rate, as a biquad does', () {
      // A band boosted at 14 kHz, near Nyquist for both rates, so the
      // coefficient warping differs measurably between them.
      const freqs = [14000.0, 480.0, 1800.0, 6000.0, 15000.0];
      const gains = [12.0, 0.0, 0.0, 0.0, 0.0];
      final at48 = EqSettings.fromEffect(
        eqEffect(freqs: freqs, gains: gains),
        sampleRate: 48000,
      );
      final at44 = EqSettings.fromEffect(
        eqEffect(freqs: freqs, gains: gains),
        sampleRate: 44100,
      );
      // At a band's own centre frequency the response is exactly its gain at
      // any sample rate, so the difference is measured on the skirt, where the
      // bilinear warping actually shows.
      expect(at48.magnitudeDbAt(14000), closeTo(12, 0.01));
      expect(
        at48.magnitudeDbAt(9000),
        isNot(closeTo(at44.magnitudeDbAt(9000), 0.01)),
      );
    });
  });

  group('the drawing', () {
    test('frequency is mapped logarithmically', () {
      final painter = EqCurvePainter(
        settings: EqSettings.fromEffect(eqEffect()),
      );
      // Octaves are evenly spaced: 100->1000 occupies the same width as
      // 1000->10000.
      final w = painter.xForFrequency(1000, 300) -
          painter.xForFrequency(100, 300);
      final w2 = painter.xForFrequency(10000, 300) -
          painter.xForFrequency(1000, 300);
      expect(w, closeTo(w2, 0.001));
    });

    test('0 dB sits in the vertical middle and the rails are the limits', () {
      final painter = EqCurvePainter(
        settings: EqSettings.fromEffect(eqEffect()),
      );
      expect(painter.yForDb(0, 100), closeTo(50, 0.001));
      expect(painter.yForDb(18, 100), closeTo(0, 0.001));
      expect(painter.yForDb(-18, 100), closeTo(100, 0.001));
    });

    test('the painter repaints when a gain changes and not otherwise', () {
      final a = EqCurvePainter(
        settings: EqSettings.fromEffect(eqEffect()),
      );
      final unchanged = EqCurvePainter(
        settings: EqSettings.fromEffect(eqEffect()),
      );
      final boosted = EqCurvePainter(
        settings: EqSettings.fromEffect(eqEffect(gains: const [6, 0, 0, 0, 0])),
      );
      expect(a.shouldRepaint(unchanged), isFalse);
      expect(a.shouldRepaint(boosted), isTrue);
    });

    testWidgets('the curve renders for an EQ effect', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EqCurve(effect: eqEffect()),
          ),
        ),
      );
      expect(find.byKey(const Key('eq-curve-eq1')), findsOneWidget);
      // Painting must not throw on a zero-width or very narrow box.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 1, child: EqCurve(effect: eqEffect())),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  test('the curve of a large boost stays inside the drawn range', () {
    // Every band at +18 dB is a 90 dB sum, far outside the +/-18 dB window; the
    // drawing must clamp rather than run off the panel.
    final settings = EqSettings.fromEffect(
      eqEffect(
        gains: const [18, 18, 18, 18, 18],
        freqs: const [120, 120, 120, 120, 120],
      ),
    );
    final painter = EqCurvePainter(settings: settings);
    final y = painter.yForDb(settings.magnitudeDbAt(120), 100);
    expect(y, greaterThanOrEqualTo(0));
    expect(y, lessThanOrEqualTo(100));
    // And the sum really is large, i.e. the clamp was exercised.
    expect(settings.magnitudeDbAt(120), greaterThan(18));
    expect(math.max(0, y), isNotNull);
  });
}
