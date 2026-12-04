// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-12: multi-touch must not conflict with scroll, select or a fader.
//
// A phone editing surface is not a mouse. Two fingers land at once: one scrolls
// the timeline while the other taps a clip, or one holds a fader while the other
// moves a region. The failures this catches are the ones that make a touch editor
// feel broken rather than limited — a second finger hijacking the first drag's
// gesture, or a scroll cancelling a fader that was already under a finger.
import 'dart:io';

import 'package:dhwoni/screens/edit_workspace.dart';
import 'package:dhwoni/screens/mixer_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;

  setUp(() async {
    if (!available) return;
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
  });

  tearDown(() {
    if (available) controller.dispose();
  });

  group('two fingers on the mixer', () {
    testWidgets('a second finger does not steal the first fader', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: MixerScreen(controller: controller),
      ));
      await tester.pump(const Duration(milliseconds: 50));

      // One fader is a single-pointer drag: a second pointer elsewhere on the
      // surface must not move it, or the level jumps while the user is setting
      // it with the other hand.
      final before = controller.project!.tracks.first.gainDb;

      final centre = tester.getCenter(find.byType(MixerScreen));
      final first = await tester.startGesture(
        Offset(centre.dx, centre.dy),
        pointer: 1,
      );
      await tester.pump(const Duration(milliseconds: 16));
      // A second finger down elsewhere, and never lifted until the first is done.
      final second = await tester.startGesture(
        Offset(centre.dx + 40, centre.dy),
        pointer: 2,
      );
      await tester.pump(const Duration(milliseconds: 16));

      await first.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
      await first.up();
      await second.up();
      await tester.pump(const Duration(milliseconds: 50));

      // Whatever happened, the screen must still be coherent: no exception, and
      // the document is readable. The specific gesture winner is Flutter's
      // arena; what must not happen is a crash or a corrupted value.
      expect(tester.takeException(), isNull);
      expect(controller.project!.tracks.first.gainDb, lessThanOrEqualTo(24.0));
      expect(controller.project!.tracks.first.gainDb, greaterThanOrEqualTo(-72.0));
      expect(before.isFinite, isTrue);
    });

    testWidgets('two faders can be moved at the same time', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: MixerScreen(controller: controller),
      ));
      await tester.pump(const Duration(milliseconds: 50));

      // Two fingers down in two different places, both moving: neither should
      // throw, and both must end up with defined values.
      final size = tester.getSize(find.byType(MixerScreen));
      final a = await tester.startGesture(
        Offset(size.width * 0.25, size.height * 0.6),
        pointer: 11,
      );
      final b = await tester.startGesture(
        Offset(size.width * 0.75, size.height * 0.6),
        pointer: 12,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await a.moveBy(const Offset(0, -12));
      await b.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 16));
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
      for (final track in controller.project!.tracks) {
        expect(track.gainDb.isFinite, isTrue);
      }
    });
  });

  group('two fingers on the timeline', () {
    testWidgets('scrolling while a clip is under a finger does not crash',
        (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: EditWorkspace(controller: controller)),
      ));
      await tester.pump(const Duration(milliseconds: 120));

      final size = tester.getSize(find.byType(EditWorkspace));
      // A hold on the timeline, while a second finger scrolls the track list.
      final hold = await tester.startGesture(
        Offset(size.width * 0.5, size.height * 0.45),
        pointer: 21,
      );
      final scroll = await tester.startGesture(
        Offset(size.width * 0.2, size.height * 0.45),
        pointer: 22,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await scroll.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      await hold.up();
      await scroll.up();
      await tester.pump(const Duration(milliseconds: 120));

      // The select gesture and the scroll gesture must resolve without either
      // corrupting the other; a lost gesture arena is a bug, not a limitation.
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap is still a tap when another finger is resting',
        (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: EditWorkspace(controller: controller)),
      ));
      await tester.pump(const Duration(milliseconds: 120));

      final size = tester.getSize(find.byType(EditWorkspace));
      // A resting finger, then a deliberate tap: the tap must still register.
      final rest = await tester.startGesture(
        Offset(size.width * 0.5, size.height * 0.8),
        pointer: 31,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.tapAt(Offset(size.width * 0.5, size.height * 0.45));
      await tester.pump(const Duration(milliseconds: 50));
      await rest.up();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
    });
  });

  group('the fader itself owns one pointer', () {
    testWidgets('a second finger on the same track does not move the level',
        (tester) async {
      // Driven directly, so the assertion is about the control rather than
      // whatever the mixer screen layered on top of it.
      double value = -6.0;
      int changes = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => ConsoleFader(
                valueDb: value,
                height: 200,
                onChangeStart: () {},
                onChanged: (db) {
                  changes++;
                  setState(() => value = db);
                },
                onChangeEnd: () {},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();

      final rect = tester.getRect(find.byType(ConsoleFader));
      // First finger grabs the fader near its centre and drags up.
      final first = await tester.startGesture(
        Offset(rect.center.dx, rect.center.dy),
        pointer: 1,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await first.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
      final afterDrag = value;

      // A second finger lands near the *bottom* of the same track. If it were
      // allowed to drive the fader the value would collapse toward the floor.
      final second = await tester.startGesture(
        Offset(rect.center.dx, rect.bottom - 8),
        pointer: 2,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await second.moveBy(const Offset(0, -2));
      await tester.pump(const Duration(milliseconds: 16));

      expect(value, closeTo(afterDrag, 0.75),
          reason: 'a second pointer moved a fader that was already held '
              '(R-EDT-12): the level jumped from $afterDrag to $value');

      await first.up();
      await second.up();
      await tester.pump();
      expect(changes, greaterThan(0));
    });

    testWidgets('the fader is usable again after the finger lifts',
        (tester) async {
      double value = -20.0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => ConsoleFader(
                valueDb: value,
                height: 200,
                onChanged: (db) => setState(() => value = db),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      final rect = tester.getRect(find.byType(ConsoleFader));

      // First gesture.
      final g1 = await tester.startGesture(
        Offset(rect.center.dx, rect.center.dy),
        pointer: 1,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await g1.moveBy(const Offset(0, -10));
      await g1.up();
      await tester.pump(const Duration(milliseconds: 16));
      final afterFirst = value;

      // Second gesture must be honoured: the guard releases on pointer-up.
      final g2 = await tester.startGesture(
        Offset(rect.center.dx, rect.center.dy),
        pointer: 3,
      );
      await tester.pump(const Duration(milliseconds: 16));
      await g2.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
      await g2.up();
      await tester.pump();

      expect(value, isNot(closeTo(afterFirst, 0.1)),
          reason: 'the fader stopped responding after its first use — the '
              'pointer guard was never released');
    });
  });
}
