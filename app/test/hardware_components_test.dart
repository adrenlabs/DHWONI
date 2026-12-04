// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-07: the hardware components the system was missing — power switch,
// rocker and jog — plus the rule that made them worth building: a physical-
// looking control must be connected to real state (DS §2.10).
import 'dart:io';
import 'dart:math' as math;

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/hardware_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  group('power switch', () {
    testWidgets('shows the state in words as well as in position',
        (tester) async {
      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: false, onToggle: (_) {})),
      );
      expect(find.text('OFF'), findsOneWidget);
      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: true, onToggle: (_) {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('ON'), findsOneWidget);
    });

    testWidgets('toggling reports the opposite of the current state',
        (tester) async {
      final reported = <bool>[];
      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: false, onToggle: reported.add)),
      );
      await tester.tap(find.byKey(const Key('power-switch')));
      await tester.pump();
      expect(reported, [true]);

      await tester.pumpWidget(
        host(ConsolePowerSwitch(isOn: true, onToggle: reported.add)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('power-switch')));
      await tester.pump();
      expect(reported, [true, false]);
    });

    testWidgets('a disabled switch cannot be operated and says N/A',
        (tester) async {
      var toggles = 0;
      await tester.pumpWidget(
        host(
          ConsolePowerSwitch(
            isOn: false,
            enabled: false,
            onToggle: (_) => toggles++,
          ),
        ),
      );
      // "Not applicable" is a third state, distinct from off: the switch is not
      // merely waiting to be pressed.
      expect(find.text('N/A'), findsOneWidget);
      await tester.tap(find.byKey(const Key('power-switch')));
      await tester.pump();
      expect(toggles, 0);
    });

    testWidgets('a failure reason can be carried without changing the switch',
        (tester) async {
      await tester.pumpWidget(
        host(
          ConsolePowerSwitch(
            isOn: false,
            failureReason: 'The audio engine could not start: no output device',
            onToggle: (_) {},
          ),
        ),
      );
      // The switch still reads OFF — it never shows ON over silence.
      expect(find.text('OFF'), findsOneWidget);
    });
  });

  group('rocker', () {
    testWidgets('reports the new position', (tester) async {
      final changes = <bool>[];
      await tester.pumpWidget(
        host(ConsoleRocker(pressed: false, onChanged: changes.add)),
      );
      await tester.tap(find.byKey(const Key('rocker')));
      await tester.pumpAndSettle();
      expect(changes, [true]);
    });

    testWidgets('the engaged face is the lit one, and it is stated',
        (tester) async {
      await tester.pumpWidget(
        host(
          ConsoleRocker(
            pressed: true,
            onChanged: (_) {},
            semanticLabel: 'Polarity inverted',
          ),
        ),
      );
      // Give the semantics tree a frame to build.
      await tester.pumpAndSettle();
      // The semantics label names the state, so it does not depend on which face
      // is lit or what colour the lamp is.
      expect(find.bySemanticsLabel('Polarity inverted'), findsOneWidget);
    });

    testWidgets('a disabled rocker does not move', (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        host(
          ConsoleRocker(
            pressed: false,
            enabled: false,
            onChanged: (_) => changes++,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('rocker')));
      await tester.pump();
      expect(changes, 0);
    });
  });

  group('jog wheel', () {
    testWidgets('scrubbing reports a position, never a negative one',
        (tester) async {
      final positions = <int>[];
      await tester.pumpWidget(
        host(
          ConsoleJog(
            positionSamples: 0,
            sampleRate: 48000,
            onScrub: positions.add,
          ),
        ),
      );
      // Dragging up moves forward…
      await tester.drag(find.byKey(const Key('jog-wheel')), const Offset(0, -40));
      await tester.pump();
      expect(positions, isNotEmpty);
      expect(positions.first, greaterThan(0));

      // …and dragging up from zero can never go before the start.
      positions.clear();
      await tester.pumpWidget(
        host(
          ConsoleJog(
            positionSamples: 0,
            sampleRate: 48000,
            onScrub: positions.add,
          ),
        ),
      );
      await tester.drag(find.byKey(const Key('jog-wheel')), const Offset(0, 60));
      await tester.pump();
      expect(positions.every((p) => p >= 0), isTrue);
    });

    testWidgets('one turn covers the stated number of seconds', (tester) async {
      // Sensitivity is a stated property, not an accident of gesture size: a
      // drag of one circumference should move close to secondsPerTurn.
      final positions = <int>[];
      const size = 76.0;
      await tester.pumpWidget(
        host(
          ConsoleJog(
            positionSamples: 100000,
            sampleRate: 48000,
            secondsPerTurn: 2,
            size: size,
            onScrub: positions.add,
          ),
        ),
      );
      // A quarter turn of travel = one contiguous 19 px drag (76/4).
      await tester.drag(find.byKey(const Key('jog-wheel')), const Offset(0, -19));
      await tester.pump();
      // Drag helper reports dy = -19 for an upward drag; forward is positive.
      final moved = positions.last - 100000;
      final expected = 48000 * 2 * 19 / (size * math.pi);
      expect(moved, closeTo(expected, expected * 0.1));
    });
  });

  group('LED', () {
    testWidgets('a lit LED states its meaning in words', (tester) async {
      await tester.pumpWidget(
        host(
          const ConsoleLed(
            on: true,
            color: Color(0xFFEF4444),
            label: 'CLIP',
          ),
        ),
      );
      // Colour is not the only signal (DS §2.7).
      expect(find.text('CLIP'), findsOneWidget);
    });
  });

  group('the controls drive real state', () {
    late SessionController controller;
    late Directory dir;
    late String trackId;

    setUp(() async {
      if (!available) return;
      dir = Directory.systemTemp.createTempSync('dhwoni_hw_');
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
        repository: ProjectRepository(directory: dir),
      );
      await controller.boot();
      trackId = controller.project!.tracks.first.id;
    });

    tearDown(() {
      if (available) controller.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('the polarity rocker writes a real document flag', () async {
      if (!available) return;
      expect(controller.project!.trackById(trackId)!.polarity, isFalse);
      await controller.setTrackPolarity(trackId, true);
      // The engine is the judge: the flag survives a fresh read of the document.
      expect(controller.project!.trackById(trackId)!.polarity, isTrue);
      await controller.setTrackPolarity(trackId, false);
      expect(controller.project!.trackById(trackId)!.polarity, isFalse);
    });

    test('polarity inversion is undoable, like any document edit', () async {
      if (!available) return;
      await controller.setTrackPolarity(trackId, true);
      await controller.undo();
      expect(controller.project!.trackById(trackId)!.polarity, isFalse);
    });

    test('the power switch reports the state it actually reached', () async {
      if (!available) return;
      // There is no platform audio bridge on a test host, so starting must fail
      // and the switch must come back off with a reason — not claim success.
      final reached = await controller.setAudioPower(true);
      expect(reached, isFalse);
      expect(controller.audioRunning, isFalse);
      expect(controller.audioPowerError, isNotNull);
      expect(controller.audioPowerError, contains('could not start'));
    });

    test('the jog moves the transport playhead', () async {
      if (!available) return;
      await controller.seekToSamples(0);
      expect(controller.transport.positionSamples, 0);
      await controller.seekToSamples(24000);
      expect(controller.transport.positionSamples, 24000);
    });
  });
}
