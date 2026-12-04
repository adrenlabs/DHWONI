// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-07 (track height + scrolling) and R-EDT-08 (mute / solo / record-arm).
//
// Every assertion is against the engine document. A toggle that only changes a
// widget's colour, or a resize handle that only moves a box, would pass a
// screenshot and fail here.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/theme/adaptive.dart';
import 'package:dhwoni/widgets/track_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;
  late String trackId;

  setUp(() async {
    if (!available) return;
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
    // A second track, so solo and arm can be shown to be exclusive or not.
    controller.engine.applyEdit({
      'op': 'add_track',
      'name': 'Second',
      'kind': 'audio',
    });
    controller.syncProject();
    trackId = controller.project!.tracks.first.id;
  });

  tearDown(() => controller.dispose());

  Object? engineTrack(String id) =>
      controller.engine.project().tracks.firstWhere((t) => t.id == id);

  group('R-EDT-08 mute / solo / arm', () {
    test('mute reaches the document and toggles back', () async {
      if (!available) return;
      expect(controller.project!.trackById(trackId)!.mute, isFalse);
      await controller.toggleMute(trackId);
      expect((engineTrack(trackId) as dynamic).mute, isTrue);
      await controller.toggleMute(trackId);
      expect((engineTrack(trackId) as dynamic).mute, isFalse);
    });

    test('solo reaches the document', () async {
      if (!available) return;
      await controller.toggleSolo(trackId);
      expect((engineTrack(trackId) as dynamic).solo, isTrue);
    });

    test('solo is non-exclusive: two tracks can be soloed', () async {
      if (!available) return;
      final second = controller.project!.tracks[1].id;
      await controller.toggleSolo(trackId);
      await controller.toggleSolo(second);
      final soloed = controller.engine
          .project()
          .tracks
          .where((t) => t.solo)
          .map((t) => t.id)
          .toSet();
      expect(soloed, containsAll([trackId, second]),
          reason: 'soloing a second track must not release the first');
    });

    test('arming one track disarms the others', () async {
      if (!available) return;
      final second = controller.project!.tracks[1].id;
      await controller.toggleArm(trackId);
      expect((engineTrack(trackId) as dynamic).armed, isTrue);

      await controller.toggleArm(second);
      final armed = controller.engine
          .project()
          .tracks
          .where((t) => t.armed)
          .map((t) => t.id)
          .toList();
      expect(armed, [second],
          reason: 'only one track can be the destination for the next take');
      expect((engineTrack(trackId) as dynamic).armed, isFalse);
    });

    test('disarming the armed track leaves nothing armed', () async {
      if (!available) return;
      await controller.toggleArm(trackId);
      await controller.toggleArm(trackId);
      expect(controller.engine.project().tracks.where((t) => t.armed), isEmpty);
    });

    test('mute, solo and arm are independent flags', () async {
      if (!available) return;
      await controller.toggleMute(trackId);
      await controller.toggleSolo(trackId);
      await controller.toggleArm(trackId);
      final track = controller.engine
          .project()
          .tracks
          .firstWhere((t) => t.id == trackId);
      expect(track.mute, isTrue);
      expect(track.solo, isTrue);
      expect(track.armed, isTrue);
    });

    test('all three survive a save and reload', () async {
      if (!available) return;
      await controller.toggleMute(trackId);
      await controller.toggleSolo(trackId);
      await controller.toggleArm(trackId);

      final saved = controller.engine.saveProject();
      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      restored.loadProject(saved);

      final track = restored.project().tracks.firstWhere((t) => t.id == trackId);
      expect(track.mute, isTrue);
      expect(track.solo, isTrue);
      expect(track.armed, isTrue);
    });
  });

  group('R-EDT-07 track height', () {
    test('the default is 56 px and it is clampable', () async {
      if (!available) return;
      expect(controller.project!.trackById(trackId)!.heightPx, 56);

      await controller.setTrackHeight(trackId, 120);
      expect((engineTrack(trackId) as dynamic).heightPx, 120);

      await controller.setTrackHeight(trackId, 9999);
      expect((engineTrack(trackId) as dynamic).heightPx, dwhMaxTrackRowHeight);

      await controller.setTrackHeight(trackId, -50);
      expect((engineTrack(trackId) as dynamic).heightPx, dwhMinTrackRowHeight);
    });

    test('the clamp bounds are the ones the theme states', () {
      expect(dwhMinTrackRowHeight, 28);
      expect(dwhMaxTrackRowHeight, 240);
      expect(dwhMaxTrackRowHeight, greaterThan(dwhMinTrackRowHeight));
    });

    test('height survives a save and reload', () async {
      if (!available) return;
      await controller.setTrackHeight(trackId, 144);
      final saved = controller.engine.saveProject();
      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      restored.loadProject(saved);
      expect(
        restored.project().tracks.firstWhere((t) => t.id == trackId).heightPx,
        144,
      );
    });

    testWidgets('the resize handle is present and draggable', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final project = controller.project!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: TrackRow(
                controller: controller,
                track: project.tracks.first,
                peaksByAsset: const {},
                viewStartSamples: 0,
                pixelsPerSecond: 48,
                sampleRate: 48000,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      final handle = find.byKey(Key('track-resize-$trackId'));
      expect(handle, findsOneWidget,
          reason: 'height must be adjustable from the interface, not only from '
              'the document');

      final before = controller.project!.trackById(trackId)!.heightPx;
      await tester.drag(handle, const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 100));

      final after = (engineTrack(trackId) as dynamic).heightPx as int;
      expect(after, greaterThan(before),
          reason: 'a downward drag must make the row taller');
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
