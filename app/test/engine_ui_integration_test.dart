// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-TST-03: integration tests across the engine<->UI boundary.
//
// The other suites stop at one side of the bridge: a widget test proves a control
// redraws, an engine test proves an edit applies. Neither catches the failures
// that actually ship — a UI that writes an edit the engine rejects, a UI that
// reads a field the engine never sends, or an engine edit the UI never hears
// about. These drive a real `SessionController` over the real
// `libdhwoni_engine.so`, through the real screens, and read the *engine's*
// document back to confirm that what the user saw is what the engine holds.
//
// This file is also how the TrackRow overflow bug was found: the EDIT workspace
// laid out fine with a null controller (the existing smoke test) and broke the
// moment a real document was loaded, because the row put an `Expanded` inside a
// `Column` that the timeline's ListView sizes to unbounded height.
import 'dart:io';

import 'package:dhwoni/screens/edit_workspace.dart';
import 'package:dhwoni/screens/mixer_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/state/session_controller.dart';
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

  /// One track as the *engine* holds it.
  ///
  /// Re-read through `engine.project()` rather than the controller's cached
  /// model on purpose: the whole point is to catch the case where the UI shows
  /// one thing and the engine holds another.
  TrackModel engineTrack(String id) =>
      controller.engine.project().tracks.firstWhere((t) => t.id == id);

  group('a UI action reaches the engine', () {
    test('renaming a track renames it in the engine', () async {
      if (!available) return markTestSkipped('engine library not built');
      final id = controller.project!.tracks.first.id;
      final before = engineTrack(id).name;

      await controller.renameTrack(id, 'INTEGRATION RENAME');

      expect(engineTrack(id).name, 'INTEGRATION RENAME');
      expect(engineTrack(id).name, isNot(before));
    });

    test('a fader move reaches the engine and clamps at the engine range',
        () async {
      if (!available) return markTestSkipped('engine library not built');
      final id = controller.project!.tracks.first.id;

      await controller.setTrackGain(id, -6.0);
      expect(engineTrack(id).gainDb, closeTo(-6.0, 0.01));

      // The engine, not the widget, is the authority on the range: asking for
      // +99 must read back as the ceiling, not as what was asked for.
      await controller.setTrackGain(id, 99.0);
      final clamped = engineTrack(id).gainDb;
      expect(clamped, lessThanOrEqualTo(24.0));
      expect(clamped, greaterThan(0));
    });

    test('arming a second track disarms the first in the engine', () async {
      if (!available) return markTestSkipped('engine library not built');
      final tracks = controller.project!.tracks;
      final first = tracks[0].id;
      final second = tracks[1].id;

      await controller.toggleArm(first);
      expect(engineTrack(first).armed, isTrue);

      await controller.toggleArm(second);
      expect(engineTrack(second).armed, isTrue);
      // One take cannot span two tracks.
      expect(engineTrack(first).armed, isFalse);
    });

    test('an edit the engine rejects does not change the engine document',
        () async {
      if (!available) return markTestSkipped('engine library not built');
      final trackId = controller.project!.tracks.first.id;
      final before = engineTrack(trackId).clips.length;

      // A clip referring to an asset that does not exist must be refused, and
      // the refusal must surface rather than be silently absorbed.
      expect(
        () => controller.engine.applyEdit({
          'op': 'add_clip',
          'track_id': trackId,
          'asset_id': 'no-such-asset',
          'start': 0,
          'duration': 4800,
        }),
        throwsA(anything),
        reason: 'the engine rejects a clip with no asset',
      );
      expect(engineTrack(trackId).clips.length, before);
    });
  });

  group('an engine change reaches the UI', () {
    testWidgets('the mixer strip shows a gain the engine holds', (tester) async {
      if (!available) return;
      final id = controller.project!.tracks.first.id;
      await controller.setTrackGain(id, -12.5);

      await tester.pumpWidget(MaterialApp(
        home: MixerScreen(controller: controller),
      ));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('-12.5'), findsWidgets,
          reason: 'the strip must read the engine value, not a default');
    });

    testWidgets('the EDIT workspace builds against a real engine document',
        (tester) async {
      if (!available) return;
      // A phone viewport: the default 800x600 test surface is not a shape this
      // app supports and would fail for layout reasons unrelated to the engine.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: EditWorkspace(controller: controller)),
      ));
      await tester.pump(const Duration(milliseconds: 120));

      // A field the engine renames, or a flex child under an unbounded ListView,
      // shows up here as a layout exception rather than passing silently.
      expect(tester.takeException(), isNull);
      expect(find.byType(EditWorkspace), findsOneWidget);
    });

    testWidgets('the EDIT workspace survives every supported phone size with a '
        'real document loaded', (tester) async {
      if (!available) return;
      // The bug this guards: layout was verified against a null controller, so
      // the track rows — the part that only exists once a project loads — were
      // never laid out under test.
      const sizes = <String, Size>{
        'narrow 320x568': Size(320, 568),
        'compact 360x640': Size(360, 640),
        'typical 390x844': Size(390, 844),
        'large 412x915': Size(412, 915),
        'tablet 600x960': Size(600, 960),
        'landscape 844x390': Size(844, 390),
      };
      for (final entry in sizes.entries) {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: EditWorkspace(controller: controller)),
        ));
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull,
            reason: 'EDIT with a loaded document broke at ${entry.key}');
      }
      addTearDown(tester.view.reset);
    });
  });

  group('round trip through the engine', () {
    test('a project saved from the UI reloads identically in a new engine',
        () async {
      if (!available) return markTestSkipped('engine library not built');
      final id = controller.project!.tracks.first.id;
      await controller.renameTrack(id, 'ROUND TRIP');
      await controller.setTrackGain(id, -9.5);

      final saved = controller.engine.saveProject(pretty: true);
      expect(saved, isNotEmpty);

      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      final reloaded = restored.loadProject(saved);
      final track = reloaded.tracks.firstWhere((t) => t.id == id);
      expect(track.name, 'ROUND TRIP');
      expect(track.gainDb, closeTo(-9.5, 0.01));
    });

    test('an edit through the engine returns a document that agrees with a '
        'fresh read', () async {
      if (!available) return markTestSkipped('engine library not built');
      final id = controller.project!.tracks.first.id;

      final refreshed = controller.engine.applyEdit({
        'op': 'update_track',
        'track_id': id,
        'gain_db': -3.0,
      });
      final fromEdit = refreshed.tracks.firstWhere((t) => t.id == id).gainDb;
      // The document returned by the edit and a subsequent read must agree; if
      // they do not, one of the two paths is showing stale state.
      expect(fromEdit, closeTo(-3.0, 0.01));
      expect(engineTrack(id).gainDb, closeTo(-3.0, 0.01));
    });
  });
}
