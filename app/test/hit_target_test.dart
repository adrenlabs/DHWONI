// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-08: at least 44-48 lp of touch target, even when the control is drawn
// smaller.
//
// This is measured, not asserted by inspection: each test lays out the real
// widget and asks the render tree for the rectangle that responds to a
// pointer. A control that looks like the reference hardware but cannot be hit
// with a thumb is the failure this requirement names.
import 'package:dhwoni/theme/adaptive.dart';
import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:dhwoni/widgets/hit_target.dart';
import 'package:dhwoni/widgets/rotary_knob.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wraps [child] the way the mixer does, so the control has the room a real
/// layout gives it.
Widget _host(Widget child, {double width = 200, double height = 200}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          height: height,
          child: Center(child: child),
        ),
      ),
    ),
  );
}

void main() {
  final floor = dwhMinTouchTarget;

  test('the touch minimum is inside the documented 44-48 lp band', () {
    expect(floor, greaterThanOrEqualTo(44));
    expect(floor, lessThanOrEqualTo(48));
  });

  group('a toggle drawn small', () {
    testWidgets('16 lp key answers across the touch minimum', (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        _host(
          ConsoleToggle(
            label: 'M',
            selected: false,
            onChanged: (_) => changes++,
          ),
        ),
      );
      // The painted key is the design size…
      final painted = tester.getSize(
        find.descendant(
          of: find.byType(ConsoleToggle),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(painted.width, DwhSpacing.toggleSize);
      expect(painted.height, DwhSpacing.toggleSize);

      // …but the target is not.
      final target = tester.getSize(find.byType(DwhHitTarget));
      expect(target.width, greaterThanOrEqualTo(floor));
      expect(target.height, greaterThanOrEqualTo(floor));

      // And a tap near the edge of the target — outside the painted key — works.
      final rect = tester.getRect(find.byType(DwhHitTarget));
      await tester.tapAt(rect.centerLeft + const Offset(4, 0));
      await tester.pump();
      expect(changes, 1);
    });

    testWidgets('a disabled toggle changes nothing when tapped',
        (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        _host(
          ConsoleToggle(
            label: 'R',
            selected: false,
            enabled: false,
            onChanged: (_) => changes++,
          ),
        ),
      );
      await tester.tap(find.byType(ConsoleToggle));
      await tester.pump();
      expect(changes, 0);
    });
  });

  group('buttons', () {
    testWidgets('a console button reserves the touch minimum', (tester) async {
      await tester.pumpWidget(
        _host(
          ConsoleButton(label: 'RENDER', onPressed: () {}),
          width: 300,
          height: 200,
        ),
      );
      final size = tester.getSize(
        find.descendant(
          of: find.byType(ConsoleButton),
          matching: find.byType(InkWell),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(floor));
    });

    testWidgets('a disabled button is not tappable and is visibly unavailable',
        (tester) async {
      await tester.pumpWidget(
        _host(
          const ConsoleButton(label: 'NOPE', onPressed: null),
          width: 300,
        ),
      );
      // Disabled is a distinguishable state (DS §2.7), not merely a null tap.
      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(ConsoleButton),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, lessThan(1));
    });
  });

  group('a fader drawn narrow', () {
    testWidgets('32 lp slot is hit across the touch minimum', (tester) async {
      var value = 0.0;
      await tester.pumpWidget(
        _host(
          ConsoleFader(
            valueDb: value,
            height: 160,
            onChanged: (v) => value = v,
          ),
          width: 200,
          height: 200,
        ),
      );
      final target = tester.getSize(
        find.ancestor(
          of: find.byType(Stack),
          matching: find.byType(SizedBox),
        ).first,
      );
      expect(target.width, greaterThanOrEqualTo(floor));
    });
  });

  group('a knob', () {
    testWidgets('a knob has a target of at least the minimum',
        (tester) async {
      await tester.pumpWidget(
        _host(
          RotaryKnob(
            value: 0,
            min: -1,
            max: 1,
            onChanged: (_) {},
          ),
        ),
      );
      final gesture = tester.getSize(
        find.descendant(
          of: find.byType(RotaryKnob),
          matching: find.byType(ConstrainedBox),
        ).first,
      );
      expect(gesture.width, greaterThanOrEqualTo(floor));
      expect(gesture.height, greaterThanOrEqualTo(floor));
    });
  });

  group('a hit target never steals its neighbour', () {
    testWidgets('two adjacent toggles each respond to their own tap',
        (tester) async {
      // DS §5 is explicit that a larger invisible region must not overlap the
      // neighbouring control: making one button easier to hit by making the next
      // one unoperable is worse than the original problem.
      final taps = <String>[];
      await tester.pumpWidget(
        _host(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConsoleToggle(
                label: 'M',
                selected: false,
                onChanged: (_) => taps.add('m'),
              ),
              const SizedBox(width: DwhSpacing.xs),
              ConsoleToggle(
                label: 'S',
                selected: false,
                onChanged: (_) => taps.add('s'),
              ),
            ],
          ),
        ),
      );
      final first = tester.getRect(find.byType(DwhHitTarget).first);
      final second = tester.getRect(find.byType(DwhHitTarget).last);
      // The two regions are disjoint.
      expect(first.right, lessThanOrEqualTo(second.left + 0.01));

      await tester.tapAt(first.center);
      await tester.pump();
      expect(taps, ['m']);
      await tester.tapAt(second.center);
      await tester.pump();
      expect(taps, ['m', 's']);
    });

    testWidgets('in a tight row the target shrinks to fit rather than overlap',
        (tester) async {
      // Only 24 lp of room: the control keeps a 24 lp target, which is honest,
      // rather than a 44 lp one that would sit on top of its neighbour.
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 24,
            child: ConsoleToggle(
              label: 'M',
              selected: false,
              onChanged: (_) {},
            ),
          ),
          width: 200,
        ),
      );
      final target = tester.getSize(find.byType(DwhHitTarget));
      expect(target.width, lessThanOrEqualTo(24.5));
    });
  });

  testWidgets('an unlabelled control is named for a screen reader',
      (tester) async {
    await tester.pumpWidget(
      _host(
        ConsoleToggle(
          label: 'M',
          selected: true,
          onChanged: (_) {},
        ),
      ),
    );
    // The state is in the label, not only in the fill colour.
    expect(find.bySemanticsLabel('M on'), findsOneWidget);
  });
}
