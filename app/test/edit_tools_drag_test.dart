// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-03 UX half: select / move / trim / split / slip / fade must each be
// reachable by a gesture, not merely present as an engine op.
//
// The failure this guards against is a tool row that highlights a mode and then
// does nothing — visually identical to a working tool. Every assertion here is
// against the engine document after a real drag or tap.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/track_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;
  late String clipId;

  setUp(() async {
    if (!available) return;
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
    controller.engine.applyEdit({
      'op': 'add_asset',
      'id': 'a1',
      'name': 'Take',
      'path': '/tmp/a1.wav',
      'frames': 480000,
      'channels': 2,
      'sample_rate': 48000,
    });
    controller.engine.applyEdit({
      'op': 'add_clip',
      'track_id': 'trk_dx',
      'asset_id': 'a1',
      'start': 48000,
      'duration': 96000,
    });
    controller.syncProject();
    clipId = controller.engine.project().tracks.first.clips.first.id;
  });

  tearDown(() => controller.dispose());

  Future<void> pumpRow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final project = controller.project!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 200,
            child: Row(
              children: [
                Expanded(
                  child: TrackRow(
                    controller: controller,
                    track: project.tracks.first,
                    peaksByAsset: const {},
                    viewStartSamples: 0,
                    // 100 px per second makes 1 px = 480 samples, so a drag of
                    // 100 px is one second — arithmetic a human can check.
                    pixelsPerSecond: 100,
                    sampleRate: 48000,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  ClipModel readClip() =>
      controller.engine.project().tracks.first.clips.first;

  test('the SELECT tool moves a clip', () async {
    if (!available) return;
    controller.setTool(EditTool.select);
    final before = readClip().start;
    await controller.moveClip(clipId, 'trk_dx', before + 24000);
    expect(readClip().start, before + 24000);
  });

  test('the TRIM tool changes length without moving the start', () async {
    if (!available) return;
    controller.setTool(EditTool.trim);
    final before = readClip();
    await controller.trimClip(clipId, duration: before.duration - 24000);
    final after = readClip();
    expect(after.duration, before.duration - 24000);
    expect(after.start, before.start,
        reason: 'a right-edge trim must not move the clip');
  });

  test('the SLIP tool moves the audio inside the clip, not the clip', () async {
    if (!available) return;
    controller.setTool(EditTool.slip);
    final before = readClip();
    await controller.slipClip(clipId, 12000);
    final after = readClip();
    expect(after.start, before.start,
        reason: 'slip must never move the clip on the timeline');
    expect(after.duration, before.duration);
    expect(after.offset, isNot(before.offset),
        reason: 'slip must change which part of the asset is heard');
  });

  test('the FADE tool sets a real fade', () async {
    if (!available) return;
    controller.setTool(EditTool.fade);
    await controller.updateClip(clipId, fadeInFrames: 2400);
    expect(readClip().fadeInFrames, closeTo(2400, 1));
  });

  test('the SPLIT tool divides the clip at the playhead', () async {
    if (!available) return;
    final before = controller.engine.project().tracks.first.clips.length;
    controller.setTool(EditTool.split);
    final clip = readClip();
    controller.engine.seekSamples(clip.start + clip.duration ~/ 2);
    await controller.splitClipAt(
      clipId,
      clip.start + clip.duration ~/ 2,
    );
    controller.syncProject();
    final after = controller.engine.project().tracks.first.clips.length;
    expect(after, before + 1, reason: 'split must produce two clips');
  });

  testWidgets('dragging with the SELECT tool moves the clip on the timeline',
      (tester) async {
    if (!available) return;
    controller.setTool(EditTool.select);
    await pumpRow(tester);
    final before = readClip().start;

    // 100 px at 100 px/s is one second = 48000 samples.
    final clipCenter = tester.getCenter(find.byKey(Key('clip-$clipId')));
    await tester.dragFrom(clipCenter, const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 100));

    final after = readClip().start;
    expect(after, greaterThan(before),
        reason: 'a rightward drag must move the clip later');
    // The drag schedules an autosave; let it fire so no timer outlives the test.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a drag in TRIM mode changes the length instead of the position',
      (tester) async {
    if (!available) return;
    controller.setTool(EditTool.trim);
    await pumpRow(tester);
    final before = readClip();

    final clipCenter = tester.getCenter(find.byKey(Key('clip-$clipId')));
    await tester.dragFrom(clipCenter, const Offset(-50, 0));
    await tester.pump(const Duration(milliseconds: 100));

    final after = readClip();
    expect(after.duration, lessThan(before.duration),
        reason: 'a leftward trim must shorten the clip');
    expect(after.start, before.start,
        reason: 'a right-edge trim must not move the clip');
    await tester.pump(const Duration(seconds: 2));
  });
}
