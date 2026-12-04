// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-09: the clip inspector must accept typed numeric values.
//
// A field that only updates its own text would look correct and change nothing,
// so every commit here is checked against the engine document.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/numeric_field.dart';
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
  });

  tearDown(() => controller.dispose());

  dynamic engineClip() =>
      controller.engine.project().tracks.first.clips.first;

  group('the field itself', () {
    Future<void> pumpField(
      WidgetTester tester, {
      required ValueChanged<double> onCommit,
      double value = 0,
      double min = -60,
      double max = 24,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DwhNumericField(
              label: 'Gain',
              unit: ' dB',
              value: value,
              min: min,
              max: max,
              onCommit: onCommit,
            ),
          ),
        ),
      );
    }

    testWidgets('a typed value is committed', (tester) async {
      double? committed;
      await pumpField(tester, onCommit: (v) => committed = v);
      await tester.enterText(find.byKey(const Key('numeric-Gain')), '-6.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(committed, closeTo(-6.5, 0.001));
    });

    testWidgets('text that is not a number is refused with a reason',
        (tester) async {
      var commits = 0;
      await pumpField(tester, onCommit: (_) => commits++);
      await tester.enterText(find.byKey(const Key('numeric-Gain')), '-');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(commits, 0);
      expect(find.text('Not a number'), findsOneWidget);
    });

    testWidgets('a value beyond the range is clamped and shown as applied',
        (tester) async {
      double? committed;
      await pumpField(tester, onCommit: (v) => committed = v);
      await tester.enterText(find.byKey(const Key('numeric-Gain')), '99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(committed, 24);
      final field =
          tester.widget<TextField>(find.byKey(const Key('numeric-Gain')));
      expect(field.controller!.text, contains('24'),
          reason: 'the field shows what was applied, not what was typed');
    });

    testWidgets('a no-op edit does not create an undo step', (tester) async {
      var commits = 0;
      await pumpField(tester, value: 5, onCommit: (_) => commits++);
      await tester.enterText(find.byKey(const Key('numeric-Gain')), '5.0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(commits, 0);
    });

    testWidgets('the field meets the touch floor', (tester) async {
      await pumpField(tester, onCommit: (_) {});
      final size = tester.getSize(find.byKey(const Key('numeric-Gain')));
      expect(size.height, greaterThanOrEqualTo(40));
    });
  });

  group('the inspector reaches the document', () {
    test('a typed gain is stored', () async {
      if (!available) return;
      await controller.updateClip(clipId, gainDb: -6.5);
      expect(engineClip().gainDb, closeTo(-6.5, 0.001));
    });

    test('typed fades are stored in frames at the project rate', () async {
      if (!available) return;
      await controller.updateClip(clipId, fadeInFrames: 2400);
      expect(engineClip().fadeInFrames, closeTo(2400, 1));
      await controller.updateClip(clipId, fadeOutFrames: 4800);
      expect(engineClip().fadeOutFrames, closeTo(4800, 1));
    });

    test('the engine clamps clip gain to its own range', () async {
      if (!available) return;
      // `update_clip` clamps clip gain to -72..+24 rather than refusing. That is
      // deliberate and different from track gain, which refuses; pinning it
      // makes a future change a visible decision rather than silent drift.
      controller.engine.applyEdit({
        'op': 'update_clip',
        'clip_id': clipId,
        'gain_db': 100.0,
      });
      expect(engineClip().gainDb, 24.0);
      controller.engine.applyEdit({
        'op': 'update_clip',
        'clip_id': clipId,
        'gain_db': -200.0,
      });
      expect(engineClip().gainDb, -72.0);
    });

    test('gain edits are grouped so one entry is one undo step', () async {
      if (!available) return;
      await controller.updateClip(clipId, gainDb: -3);
      await controller.updateClip(clipId, gainDb: -6);
      controller.engine.undo();
      controller.syncProject();
      expect(engineClip().gainDb, closeTo(-3, 0.001),
          reason: 'undo must step back one edit, not to the beginning');
    });

    test('the inspector values survive a save and reload', () async {
      if (!available) return;
      await controller.updateClip(
        clipId,
        gainDb: -4.5,
        fadeInFrames: 1200,
        fadeOutFrames: 2400,
      );
      final saved = controller.engine.saveProject();
      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      restored.loadProject(saved);
      final clip = restored.project().tracks.first.clips.first;
      expect(clip.gainDb, closeTo(-4.5, 0.001));
      expect(clip.fadeInFrames, closeTo(1200, 1));
      expect(clip.fadeOutFrames, closeTo(2400, 1));
    });
  });
}
