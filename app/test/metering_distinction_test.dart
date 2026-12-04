// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// A-08: peak, RMS and LUFS are three different measurements and the interface
// must never present one as another. The bug this guards against was real: the
// meter fell back to the peak value when RMS was missing, so a sparse, punchy
// signal displayed a healthy average level it did not have.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dhwoni/widgets/console.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: SizedBox(height: 40, child: child)),
    );

void main() {
  group('A-08 metering distinctions', () {
    testWidgets('a meter given only a peak draws no RMS bar', (tester) async {
      await tester.pumpWidget(_host(const ConsoleMeter(peakDb: -6)));
      // With no RMS the widget must not invent one. Counting the coloured bands
      // is how we tell "RMS omitted" apart from "RMS equal to peak".
      final bands = find.descendant(
        of: find.byType(ConsoleMeter),
        matching: find.byType(Container),
      );
      final withColour = tester
          .widgetList<Container>(bands)
          .where((c) => c.color != null)
          .toList();
      expect(withColour.length, lessThanOrEqualTo(2),
          reason: 'background + peak only; no fabricated RMS band');
    });

    testWidgets('a meter given both shows a distinct RMS band', (tester) async {
      await tester.pumpWidget(
        _host(const ConsoleMeter(peakDb: -3, rmsDb: -18)),
      );
      final bands = tester
          .widgetList<Container>(find.descendant(
            of: find.byType(ConsoleMeter),
            matching: find.byType(Container),
          ))
          .where((c) => c.color != null)
          .toList();
      expect(bands.length, greaterThanOrEqualTo(3),
          reason: 'background, peak and RMS are three separate bands');
    });

    testWidgets('peak and RMS are drawn at different widths', (tester) async {
      await tester.pumpWidget(
        _host(const ConsoleMeter(peakDb: -3, rmsDb: -18)),
      );
      final sized = tester
          .widgetList<FractionallySizedBox>(find.descendant(
            of: find.byType(ConsoleMeter),
            matching: find.byType(FractionallySizedBox),
          ))
          .map((f) => f.widthFactor)
          .toList();
      expect(sized.length, 2);
      expect(sized[0], isNot(closeTo(sized[1]!, 0.001)),
          reason: 'a -3 dB peak and -18 dB RMS must not land on the same width');
      expect(sized[0]!, greaterThan(sized[1]!));
    });
  });
}
