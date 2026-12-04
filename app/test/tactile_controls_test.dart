// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Phase 5 tactile UI: the rotary encoder and the console-taper fader must
// behave like hardware, not like decorative widgets.
//
// The taper tests matter because a linear-in-dB fader gives the whole
// -12…0 dB range (where every mix decision lives) only 17 % of the throw.
import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:dhwoni/widgets/rotary_knob.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drags [finder] by [dy] in [steps] small moves.
///
/// A single `moveBy` is not delivered as a drag update by the test binding —
/// the gesture arena needs a pump between moves — so a multi-step drag is the
/// only way to exercise a real drag recogniser here.
Future<void> dragBy(
  WidgetTester tester,
  Finder finder,
  double dy, {
  int steps = 6,
}) async {
  final centre = tester.getRect(finder).center;
  final gesture = await tester.startGesture(centre);
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pump();
}

void main() {
  group('fader taper', () {
    test('unity sits at 78 % of the throw, not 83 %', () {
      expect(ConsoleFader.normaliseFor(0, -60, 12), closeTo(0.78, 0.001));
      // A linear mapping would put 0 dB at 60/72 = 0.833.
      expect(ConsoleFader.normaliseFor(0, -60, 12), lessThan(0.81));
    });

    test('the bottom of the throw is the minimum', () {
      expect(ConsoleFader.normaliseFor(-60, -60, 12), closeTo(0, 0.001));
    });

    test('the top of the throw is the maximum', () {
      expect(ConsoleFader.normaliseFor(12, -60, 12), closeTo(1, 0.001));
    });

    test('the useful -12…0 dB range gets at least a quarter of the travel', () {
      final low = ConsoleFader.normaliseFor(-12, -60, 12);
      final unity = ConsoleFader.normaliseFor(0, -60, 12);
      // Linear-in-dB gives this range 16.7 %; the console taper gives 28 %.
      expect(unity - low, greaterThan(0.25));
    });

    test('normalise and denormalise are inverses', () {
      for (final db in [
        -60.0,
        -48.0,
        -30.0,
        -12.0,
        -6.0,
        -0.1,
        0.0,
        3.0,
        12.0,
      ]) {
        final p = ConsoleFader.normaliseFor(db, -60, 12);
        expect(ConsoleFader.denormaliseFor(p, -60, 12), closeTo(db, 0.01),
            reason: 'round trip failed for $db dB');
      }
    });

    test('the taper is monotonic', () {
      var previous = -1.0;
      for (var db = -60.0; db <= 12.0; db += 0.5) {
        final p = ConsoleFader.normaliseFor(db, -60, 12);
        expect(p, greaterThanOrEqualTo(previous));
        previous = p;
      }
    });

    test('values outside the range clamp instead of wrapping', () {
      expect(ConsoleFader.normaliseFor(-120, -60, 12), closeTo(0, 0.001));
      expect(ConsoleFader.normaliseFor(36, -60, 12), closeTo(1, 0.001));
    });

    test('the taper survives a different dB range', () {
      final p = ConsoleFader.normaliseFor(0, -40, 6);
      expect(ConsoleFader.denormaliseFor(p, -40, 6), closeTo(0, 0.01));
    });
  });

  group('fader gesture', () {
    testWidgets('tapping near the top drives the fader high', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConsoleFader(
                valueDb: -60,
                height: 200,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(ConsoleFader));
      await tester.tapAt(Offset(box.center.dx, box.top + 4));
      await tester.pump();
      expect(reported, isNotNull);
      expect(reported!, greaterThan(6));
    });

    testWidgets('tapping near the bottom drives the fader low', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConsoleFader(
                valueDb: 0,
                height: 200,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(ConsoleFader));
      await tester.tapAt(Offset(box.center.dx, box.bottom - 4));
      await tester.pump();
      expect(reported!, lessThan(-50));
    });

    testWidgets('a drag ending near unity snaps to exactly 0 dB',
        (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConsoleFader(
                valueDb: -60,
                height: 200,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(ConsoleFader));
      // Unity is at 78 % of the throw, i.e. 0.22 * height from the top.
      final start = Offset(box.center.dx, box.bottom - 10);
      final targetY = box.top + 200 * 0.22;
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(Offset(0, (targetY - start.dy) / 8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
      expect(reported, 0.0,
          reason: 'the unity detent must land on exactly 0 dB');
    });

    testWidgets('a drag well away from unity is left alone', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConsoleFader(
                valueDb: -60,
                height: 200,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(ConsoleFader));
      final start = Offset(box.center.dx, box.bottom - 10);
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
      expect(reported, isNotNull);
      expect(reported, isNot(0.0),
          reason: 'the detent must not swallow a deliberate offset');
    });
  });

  group('rotary knob', () {
    testWidgets('dragging up raises the value', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                detent: 0,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      await dragBy(tester, find.byType(RotaryKnob), -80);
      expect(reported, isNotNull);
      expect(reported!, greaterThan(0.3),
          reason: 'up is clockwise on a hardware pot');
    });

    testWidgets('dragging down lowers the value', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                detent: 0,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      await dragBy(tester, find.byType(RotaryKnob), 80);
      expect(reported!, lessThan(-0.3));
    });

    testWidgets('a small drag is not swallowed by touch slop', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                // No detent, so the small value is not snapped away.
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      // 30 px on a 220 px sensitivity is 0.27 of the range. A delta-summed
      // knob reports almost nothing because the first ~18 px are touch slop.
      await dragBy(tester, find.byType(RotaryKnob), -30);
      expect(reported, isNotNull);
      expect(reported!.abs(), greaterThan(0.2),
          reason: 'a small nudge must still move a pan pot');
    });

    testWidgets('releasing near the detent springs back to centre',
        (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                detent: 0,
                sensitivity: 400,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      // 20 px on a 400 px sensitivity is 0.1 of the range — inside the 8 %
      // detent window, so the pot must spring back to centre on release.
      await dragBy(tester, find.byType(RotaryKnob), -20);
      expect(reported, 0.0, reason: 'a pan pot must not stay off-centre');
    });

    testWidgets('the value clamps at the ends', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      await dragBy(tester, find.byType(RotaryKnob), -900);
      expect(reported, 1.0);
    });

    testWidgets('a disabled knob does not report changes', (tester) async {
      double? reported;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                enabled: false,
                onChanged: (v) => reported = v,
              ),
            ),
          ),
        ),
      );
      await dragBy(tester, find.byType(RotaryKnob), -80);
      expect(reported, isNull);
    });

    testWidgets('the knob reports its value to accessibility', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: -0.42,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('L42'), findsOneWidget);
    });

    testWidgets('an edit start is reported so the gesture groups undo',
        (tester) async {
      var started = 0;
      var ended = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotaryKnob(
                value: 0,
                onChangeStart: () => started++,
                onChangeEnd: () => ended++,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await dragBy(tester, find.byType(RotaryKnob), -60);
      expect(started, 1);
      expect(ended, 1);
    });
  });

  group('design tokens are honoured', () {
    test('the accent is the owner-decided blue', () {
      expect(DwhColors.primaryBlue, const Color(0xFF3B82F6));
    });
  });
}
