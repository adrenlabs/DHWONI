// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-06: the motion language — mechanical, and in step with the data model.
//
// DS §8 asks for specific behaviour, and two of its rules are easy to break
// silently, so they are tested rather than trusted:
//   * reduced animation must be respected (the control arrives, it does not
//     travel), and
//   * a value must never animate independently of its data model.
import 'package:dhwoni/theme/motion.dart';
import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/hardware_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child, {bool reduceMotion = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('the language itself', () {
    test('durations are short enough to read as a mechanism', () {
      // A console control that takes a quarter of a second to settle feels
      // broken next to the audio it controls.
      expect(DwhMotion.stateChange.inMilliseconds, lessThanOrEqualTo(100));
      expect(DwhMotion.travel.inMilliseconds, lessThanOrEqualTo(150));
      expect(DwhMotion.panelSlide.inMilliseconds, lessThanOrEqualTo(200));
    });

    test('the settle curve never overshoots its target', () {
      // An overshooting control appears to move past the value it is showing,
      // which is exactly the "animate independently of the model" failure.
      for (var i = 0; i <= 100; i++) {
        final t = i / 100;
        expect(DwhMotion.settle.transform(t), lessThanOrEqualTo(1.0001));
        expect(DwhMotion.settle.transform(t), greaterThanOrEqualTo(-0.0001));
      }
    });

    test('tracking is linear, so a fader stays under the finger', () {
      expect(DwhMotion.tracking.transform(0.25), 0.25);
      expect(DwhMotion.tracking.transform(0.75), 0.75);
    });

    test('there is one state-change curve, not several', () {
      // Two curves for the same kind of movement is how a system starts to feel
      // inconsistent; stateCurve is the settle, by identity.
      expect(identical(DwhMotion.stateCurve, DwhMotion.settle), isTrue);
    });

    testWidgets('reduced animation collapses a duration to zero',
        (tester) async {
      late Duration resolved;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              resolved = DwhMotion.of(context, DwhMotion.travel);
              return const SizedBox();
            },
          ),
          reduceMotion: true,
        ),
      );
      expect(resolved, Duration.zero);
    });

    testWidgets('with animations on, the duration is the preferred one',
        (tester) async {
      late Duration resolved;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              resolved = DwhMotion.of(context, DwhMotion.travel);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved, DwhMotion.travel);
    });

    testWidgets('reduced animation flattens the curve as well as the duration',
        (tester) async {
      late Curve resolved;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              resolved = DwhMotion.curveOf(context, DwhMotion.settle);
              return const SizedBox();
            },
          ),
          reduceMotion: true,
        ),
      );
      // A zero-duration animation stepped through a curve can still produce an
      // intermediate frame on some platforms; linear cannot.
      expect(identical(resolved, Curves.linear), isTrue);
    });
  });

  group('a mechanical part follows its data model', () {
    testWidgets('it starts at the model value, not at zero', (tester) async {
      // A part that animates up from zero on first build would show a value the
      // document never held.
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 0.75,
            builder: (context, value) => Text('$value'),
          ),
        ),
      );
      expect(find.text('0.75'), findsOneWidget);
    });

    testWidgets('a change travels and then equals the model exactly',
        (tester) async {
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 0.0,
            builder: (context, value) => Text(value.toStringAsFixed(3)),
          ),
        ),
      );
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 1.0,
            builder: (context, value) => Text(value.toStringAsFixed(3)),
          ),
        ),
      );
      // Part-way through, the displayed value is between the two.
      await tester.pump(const Duration(milliseconds: 40));
      final mid = tester.widget<Text>(find.byType(Text)).data!;
      final midValue = double.parse(mid);
      expect(midValue, greaterThan(0));
      expect(midValue, lessThan(1));

      // At the end it is exactly the model value — never an approximation that
      // happens to look close.
      await tester.pumpAndSettle();
      expect(find.text('1.000'), findsOneWidget);
    });

    testWidgets('with reduced animation it never shows an intermediate value',
        (tester) async {
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 0.0,
            builder: (context, value) => Text(value.toStringAsFixed(3)),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 1.0,
            builder: (context, value) => Text(value.toStringAsFixed(3)),
          ),
          reduceMotion: true,
        ),
      );
      // One frame after the change, the display already equals the document:
      // the state change is never delayed, only the travel.
      await tester.pump();
      expect(find.text('1.000'), findsOneWidget);
    });

    testWidgets('the part settles and stops — no idle repaint',
        (tester) async {
      // DS §2.9: an animation that never ends would repaint during playback.
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 0.0,
            builder: (context, value) => const SizedBox(width: 10, height: 10),
          ),
        ),
      );
      await tester.pumpWidget(
        host(
          DwhMechanical(
            target: 1.0,
            builder: (context, value) => const SizedBox(width: 10, height: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('press travel distinguishes a latch from a moment', () {
    testWidgets('a momentary press springs back', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          DwhPressTravel(
            latched: false,
            onPressed: () => taps++,
            child: const SizedBox(
              key: Key('press-face'),
              width: 40,
              height: 40,
            ),
          ),
        ),
      );
      final before = tester.getSize(find.byType(DwhPressTravel));
      // Tap the child surface: the padding above it is part of the press
      // travel, so the widget's own centre is not the drawn face.
      await tester.tap(find.byKey(const Key('press-face')));
      await tester.pumpAndSettle();
      expect(taps, 1);
      // Back where it started.
      expect(tester.getSize(find.byType(DwhPressTravel)), before);
    });

    testWidgets('a latched control stays displaced', (tester) async {
      await tester.pumpWidget(
        host(
          DwhPressTravel(
            latched: true,
            child: const SizedBox(width: 40, height: 40),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // A latched part is permanently in its actuated position, so the state is
      // visible without watching a transient press.
      final padding = tester.widget<AnimatedPadding>(
        find.byType(AnimatedPadding),
      );
      expect(padding.padding, isNot(EdgeInsets.zero));
    });
  });

  group('the power switch moves between hard end positions', () {
    testWidgets('the actuator reaches each end and stops there',
        (tester) async {
      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: false, onToggle: (_) {})),
      );
      await tester.pumpAndSettle();
      final off = tester.getCenter(
        find.descendant(
          of: find.byKey(const Key('power-switch')),
          matching: find.byType(Container),
        ).last,
      );

      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: true, onToggle: (_) {})),
      );
      await tester.pumpAndSettle();
      final on = tester.getCenter(
        find.descendant(
          of: find.byKey(const Key('power-switch')),
          matching: find.byType(Container),
        ).last,
      );

      // The actuator actually moved, to a different fixed stop.
      expect(on.dx, greaterThan(off.dx));
      // And it is at rest: no frame is scheduled once it settles.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('the slide honours reduced animation', (tester) async {
      await tester.pumpWidget(
        host(
          ConsolePowerSwitch(isOn: false, onToggle: (_) {}),
          reduceMotion: true,
        ),
      );
      await tester.pumpWidget(
        host(
          ConsolePowerSwitch(isOn: true, onToggle: (_) {}),
          reduceMotion: true,
        ),
      );
      // With animations off it arrives in a single frame, and the text agrees
      // with the position immediately.
      await tester.pump();
      expect(find.text('ON'), findsOneWidget);
    });
  });
}
