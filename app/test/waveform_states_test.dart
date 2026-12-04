// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-02: waveforms from real peak data with distinct silence/missing states.
//
// The assertion goes through `emptyPresentation`/`peaksAreSilent` rather than
// the canvas, because `TextPainter.paint` bypasses `Canvas` — a recorder-based
// test would pass while drawing nothing.
import 'dart:typed_data';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/widgets/waveform_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AssetPeaks peaksOf(List<double> values, {int channels = 1}) {
  return AssetPeaks(
    assetId: 'a',
    level: 0,
    firstBin: 0,
    framesPerBin: 512,
    channels: channels,
    minMax: Float32List.fromList(values),
  );
}

void main() {
  group('the four states are distinguishable', () {
    test('each state has its own label', () {
      final labels = {
        for (final state in WaveformEmptyState.values)
          emptyPresentation(state).label,
      };
      // `none` draws no label; the other three must all be different from each
      // other and from null.
      expect(labels.contains(null), isTrue);
      final drawn = labels.whereType<String>().toList();
      expect(drawn.length, drawn.toSet().length,
          reason: 'two states sharing a label would be ambiguous');
      expect(drawn.length, 3);
    });

    test('loading is not called missing', () {
      // This is the defect the requirement names: conflating them sends a user
      // to relink media that is perfectly fine.
      expect(emptyPresentation(WaveformEmptyState.loading).label,
          isNot(emptyPresentation(WaveformEmptyState.missing).label));
      expect(emptyPresentation(WaveformEmptyState.loading).label, 'LOADING');
      expect(emptyPresentation(WaveformEmptyState.missing).label,
          'MEDIA MISSING');
    });

    test('silence is its own state', () {
      expect(emptyPresentation(WaveformEmptyState.silence).label, 'SILENT');
    });

    test('missing uses the error tint and the others do not', () {
      const errorRed = Color(0xFFEF4444);
      expect(emptyPresentation(WaveformEmptyState.missing).tint, errorRed);
      for (final state in [
        WaveformEmptyState.loading,
        WaveformEmptyState.silence,
        WaveformEmptyState.none,
      ]) {
        expect(emptyPresentation(state).tint, isNot(errorRed),
            reason: '$state must not use the error colour');
      }
    });
  });

  group('silence detection', () {
    test('all-zero bins are silent', () {
      expect(peaksAreSilent(peaksOf([0, 0, 0, 0])), isTrue);
    });

    test('a tiny float residue still counts as silence', () {
      expect(peaksAreSilent(peaksOf([1e-6, -1e-6])), isTrue,
          reason: 'peak data never lands on exactly zero');
    });

    test('real signal is not silent', () {
      expect(peaksAreSilent(peaksOf([0, 0, 0.5, 0.5])), isFalse);
    });

    test('one loud bin is enough to be non-silent', () {
      expect(peaksAreSilent(peaksOf([0, 0, 0, 0, 0, 0, 0.9, 0.9])), isFalse);
    });

    test('a negative excursion counts as signal', () {
      expect(peaksAreSilent(peaksOf([-0.7, 0])), isFalse,
          reason: 'min is negative for any real audio');
    });

    test('an empty peak set is not reported as silent', () {
      // Nothing loaded is not the same as a quiet file.
      expect(peaksAreSilent(peaksOf([])), isFalse);
    });
  });

  group('the painter carries the state', () {
    test('the effective label follows the state', () {
      final painter = WaveformPainter(
        peaks: null,
        visibleStartBin: 0,
        visibleBinCount: 10,
        color: const Color(0xFF00FF00),
        emptyState: WaveformEmptyState.missing,
      );
      expect(painter.effectiveLabel, 'MEDIA MISSING');
    });

    test('an explicit label overrides the state label', () {
      final painter = WaveformPainter(
        peaks: null,
        visibleStartBin: 0,
        visibleBinCount: 10,
        color: const Color(0xFF00FF00),
        emptyLabel: 'CUSTOM',
        emptyState: WaveformEmptyState.missing,
      );
      expect(painter.effectiveLabel, 'CUSTOM');
    });

    test('a state change forces a repaint', () {
      WaveformPainter make(WaveformEmptyState state) => WaveformPainter(
        peaks: null,
        visibleStartBin: 0,
        visibleBinCount: 10,
        color: const Color(0xFF00FF00),
        emptyState: state,
      );
      expect(
        make(WaveformEmptyState.missing)
            .shouldRepaint(make(WaveformEmptyState.loading)),
        isTrue,
        reason: 'loading -> missing must repaint',
      );
      expect(
        make(WaveformEmptyState.loading)
            .shouldRepaint(make(WaveformEmptyState.loading)),
        isFalse,
        reason: 'an identical painter must not repaint',
      );
    });

    test('peaks are drawn, not a placeholder, when data exists', () {
      // A painter with usable peaks must not fall into the empty branch.
      final peaks = peaksOf([-0.5, 0.5, -0.4, 0.6]);
      final painter = WaveformPainter(
        peaks: peaks,
        visibleStartBin: 0,
        visibleBinCount: 2,
        color: const Color(0xFF00FF00),
      );
      expect(painter.peaks, isNotNull);
      expect(painter.peaks!.binCount, 2);
      expect(painter.emptyState, WaveformEmptyState.none);
    });
  });
}
