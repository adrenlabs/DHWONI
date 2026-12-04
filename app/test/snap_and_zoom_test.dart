// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-05 (zoom / scroll) and R-EDT-06 (snap + division + tempo).
//
// Snap is asserted through the engine document — a controller that only sets a
// flag its own UI reads would pass every check here while snapping nothing.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;
  late String clipId;
  late String trackId;

  Future<void> boot() async {
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
    controller.engine.applyEdit({
      'op': 'add_asset',
      'id': 'a1',
      'name': 'A',
      'path': '/tmp/a1.wav',
      'frames': 960000,
      'channels': 2,
      'sample_rate': 48000,
    });
    controller.engine.applyEdit({
      'op': 'add_clip',
      'track_id': 'trk_dx',
      'asset_id': 'a1',
      'start': 0,
      'duration': 96000,
    });
    controller.syncProject();
    clipId = controller.engine.project().tracks.first.clips.first.id;
    trackId = controller.engine.project().tracks.first.id;
  }

  setUp(() async {
    if (available) await boot();
  });

  tearDown(() => controller.dispose());

  /// The clip as the engine currently reports it — never the controller's cache.
  ({int start, int duration}) engineClip() {
    final clip = controller.engine.project().tracks.first.clips.first;
    return (start: clip.start, duration: clip.duration);
  }

  group('R-EDT-06 snap', () {
    test('a moved clip lands on the grid, not where it was dropped', () async {
      if (!available) return;
      // Default 120 bpm / 4/4 / division 4 at 48 kHz -> one step is 24000.
      await controller.setSnapDivision(4);
      await controller.setTempo(120);

      await controller.moveClip(clipId, trackId, 2000);
      expect(engineClip().start, 0, reason: '2000 rounds down to 0');

      await controller.moveClip(clipId, trackId, 13000);
      expect(engineClip().start, 24000,
          reason: 'snap rounds to nearest, it does not push forward');
    });

    test('the division changes the grid', () async {
      if (!available) return;
      await controller.setSnapDivision(16); // 6000-frame steps
      await controller.moveClip(clipId, trackId, 3100);
      expect(engineClip().start, 6000);
    });

    test('tempo changes the grid', () async {
      if (!available) return;
      await controller.setSnapDivision(4);
      await controller.setTempo(60); // a bar is now 192000, a step 48000
      await controller.moveClip(clipId, trackId, 3100);
      expect(engineClip().start, 0,
          reason: 'at 60 bpm a 3100-frame offset is well inside the first step');
      await controller.moveClip(clipId, trackId, 26000);
      expect(engineClip().start, 48000);
    });

    test('with snap off the exact position is kept', () async {
      if (!available) return;
      controller.setSnap(false);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await controller.moveClip(clipId, trackId, 1337);
      expect(engineClip().start, 1337);
    });

    test('snap never pushes a clip before zero', () async {
      if (!available) return;
      controller.setSnap(true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await controller.moveClip(clipId, trackId, -5000);
      expect(engineClip().start, 0);
    });

    test('a trimmed edge lands on the grid too', () async {
      if (!available) return;
      await controller.setSnapDivision(4);
      await controller.trimClip(clipId, duration: 20000);
      expect(engineClip().duration, 24000,
          reason: 'the right edge snaps, so a move-then-trim stays on the grid');
    });

    test('tempo and division survive a save and reload', () async {
      if (!available) return;
      await controller.setTempo(97.5, beatsPerBar: 7);
      await controller.setSnapDivision(8);

      final saved = controller.engine.saveProject();
      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      restored.loadProject(saved);

      final project = restored.project();
      expect(project.settings.bpm, closeTo(97.5, 0.001));
      expect(project.settings.beatsPerBar, 7);
      expect(project.settings.snapDivision, 8);
    });

    test('an out-of-range tempo is refused, not clamped silently into place',
        () async {
      if (!available) return;
      await controller.setTempo(120);
      await controller.setTempo(0); // refused by the controller
      await controller.setTempo(1000);
      expect(controller.bpm, 120,
          reason: 'an impossible tempo must not change the document');
      await controller.setTempo(double.nan);
      expect(controller.bpm, 120);
    });

    test('an out-of-range division is refused', () async {
      if (!available) return;
      await controller.setSnapDivision(4);
      await controller.setSnapDivision(0);
      await controller.setSnapDivision(-1);
      await controller.setSnapDivision(100000);
      expect(controller.snapDivision, 4);
    });

    test('the document, not the controller, is the source of the grid',
        () async {
      if (!available) return;
      expect(controller.snapDivision,
          controller.engine.project().settings.snapDivision);
      expect(controller.bpm, controller.engine.project().settings.bpm);
      expect(controller.beatsPerBar,
          controller.engine.project().settings.beatsPerBar);
    });
  });

  group('R-EDT-05 zoom', () {
    test('zoom is clamped to 8-400 and never becomes NaN or zero', () {
      expect(() => controller.setZoom(0), returnsNormally);
      expect(controller.pixelsPerSecond, 8);
      controller.setZoom(10000);
      expect(controller.pixelsPerSecond, 400);
      controller.setZoom(double.nan);
      expect(controller.pixelsPerSecond, isNot(isNaN),
          reason: 'a NaN zoom would make every offset NaN');
      controller.setZoom(SessionController.zoomDefault);
      expect(controller.pixelsPerSecond, 48);
    });

    test('a zoom factor larger than one zooms in and smaller zooms out', () {
      controller.setZoom(SessionController.zoomDefault);
      controller.zoomAroundPlayhead(2);
      expect(controller.pixelsPerSecond, 96);
      controller.zoomAroundPlayhead(0.25);
      expect(controller.pixelsPerSecond, 24);
    });

    test('zoom at the limit does not drift past it', () {
      controller.setZoom(400);
      controller.zoomAroundPlayhead(10);
      expect(controller.pixelsPerSecond, 400);
      controller.setZoom(8);
      controller.zoomAroundPlayhead(0.1);
      expect(controller.pixelsPerSecond, 8);
    });

    test('a nonsensical zoom factor is ignored', () {
      controller.setZoom(SessionController.zoomDefault);
      controller.zoomAroundPlayhead(0);
      controller.zoomAroundPlayhead(-2);
      controller.zoomAroundPlayhead(double.nan);
      expect(controller.pixelsPerSecond, SessionController.zoomDefault);
    });

    test('scroll offset puts the playhead a third in', () async {
      if (!available) return;
      controller.setZoom(100); // 100 px per second
      await controller.seekToSeconds(10);
      // 10 s at 100 px/s is 1000 px; a 600 px viewport puts the playhead at
      // 1000 - 200 = 800, i.e. one third in from the left of the viewport.
      final offset = controller.scrollOffsetForPlayhead(600);
      expect(offset, closeTo(800, 1));
      final screenX = 10 * 100 - offset;
      expect(screenX, closeTo(600 / 3, 1),
          reason: 'the playhead must sit a third of the way across');
    });

    test('the scroll offset never goes negative', () async {
      if (!available) return;
      controller.setZoom(100);
      await controller.seekToSeconds(0);
      expect(controller.scrollOffsetForPlayhead(600), 0);
    });

    test('a non-positive viewport width yields no offset', () async {
      if (!available) return;
      controller.setZoom(100);
      await controller.seekToSeconds(10);
      expect(controller.scrollOffsetForPlayhead(0), 0);
      expect(controller.scrollOffsetForPlayhead(-50), 0);
    });

    test('zooming keeps the playhead in view', () async {
      if (!available) return;
      controller.setZoom(48);
      await controller.seekToSeconds(30);
      const viewport = 800.0;
      final before = controller.scrollOffsetForPlayhead(viewport);

      controller.zoomAroundPlayhead(2);
      final after = controller.scrollOffsetForPlayhead(viewport);
      expect(after, greaterThan(before),
          reason: 'zooming in must scroll further to keep the playhead in view');
    });
  });
}
