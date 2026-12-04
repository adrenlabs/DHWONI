// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-AUT-01 (show/hide lanes, select target), R-AUT-02 (add/move/delete/edit
// points), R-AUT-03 (interpolation shape selection).
//
// The engine is the judge wherever possible: a point is "added" when the engine
// reports it, not when a widget appears.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/automation_lane.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;
  late String trackId;
  late Directory dir;

  setUp(() async {
    if (!available) return;
    dir = Directory.systemTemp.createTempSync('dhwoni_auto_');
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

  AutomationLaneModel? lane(int target) {
    for (final l in controller.project!.trackById(trackId)!.automation) {
      if (l.target == target) return l;
    }
    return null;
  }

  group('R-AUT-01 showing lanes and selecting the target', () {
    test('every target can be selected and is remembered per track', () {
      if (!available) return;
      final visibility = AutomationLaneVisibility();
      expect(
        visibility.selectedTarget(trackId),
        AutomationLaneModel.targetTrackGain,
      );
      visibility.selectTarget(trackId, AutomationLaneModel.targetTrackPan);
      expect(
        visibility.selectedTarget(trackId),
        AutomationLaneModel.targetTrackPan,
      );
      // Another track keeps its own selection.
      expect(
        visibility.selectedTarget('other'),
        AutomationLaneModel.targetTrackGain,
      );
      visibility.dispose();
    });

    test('lanes are visible by default and hiding is per target', () {
      if (!available) return;
      final visibility = AutomationLaneVisibility();
      expect(visibility.isVisible(trackId, 0), isTrue);
      visibility.toggle(trackId, 0);
      expect(visibility.isVisible(trackId, 0), isFalse);
      // Hiding volume does not hide pan.
      expect(visibility.isVisible(trackId, 1), isTrue);
      // Selecting a hidden target makes it visible again, because otherwise the
      // user selects a target and nothing appears.
      visibility.toggle(trackId, 1);
      expect(visibility.isVisible(trackId, 1), isFalse);
      visibility.selectTarget(trackId, 1);
      expect(visibility.isVisible(trackId, 1), isTrue);
      visibility.dispose();
    });

    test('toggling visibility notifies, so the arrangement rebuilds', () {
      if (!available) return;
      final visibility = AutomationLaneVisibility();
      var notified = 0;
      visibility.addListener(() => notified++);
      visibility.toggle(trackId, 0);
      visibility.selectTarget(trackId, 2);
      expect(notified, 2);
      visibility.dispose();
    });

    test('a lane can be disabled without losing its points', () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 1000,
        value: -6,
      );
      await controller.setAutomationLaneEnabled(
        trackId: trackId,
        target: 'track_gain',
        enabled: false,
      );
      final disabled = lane(0)!;
      expect(disabled.enabled, isFalse);
      // The points are still there: disabling is not deleting.
      expect(disabled.points, hasLength(1));
    });
  });

  group('R-AUT-02 adding, moving, deleting and editing points', () {
    test('a point appears in the document at the time and value asked for',
        () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 48000,
        value: -9.5,
      );
      final l = lane(0)!;
      expect(l.points, hasLength(1));
      expect(l.points.single.time, 48000);
      expect(l.points.single.value, closeTo(-9.5, 0.01));
    });

    test('several points are kept in time order', () async {
      if (!available) return;
      for (final t in [48000, 0, 24000]) {
        await controller.setAutomationPoint(
          trackId: trackId,
          target: 'track_gain',
          timeSamples: t,
          value: -6,
        );
      }
      expect(lane(0)!.points.map((p) => p.time), [0, 24000, 48000]);
    });

    test('moving a point to a new time leaves one point, at the new time',
        () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 1000,
        value: -6,
      );
      await controller.removeAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 1000,
      );
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 5000,
        value: -3,
      );
      final l = lane(0)!;
      expect(l.points, hasLength(1));
      expect(l.points.single.time, 5000);
      expect(l.points.single.value, closeTo(-3, 0.01));
    });

    test('deleting a point removes only that point', () async {
      if (!available) return;
      for (final t in [0, 1000, 2000]) {
        await controller.setAutomationPoint(
          trackId: trackId,
          target: 'track_gain',
          timeSamples: t,
          value: -6,
        );
      }
      await controller.removeAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 1000,
      );
      expect(lane(0)!.points.map((p) => p.time), [0, 2000]);
    });

    test('a whole lane can be replaced in one edit and one undo', () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 0,
        value: -60,
      );
      await controller.replaceAutomationPoints(
        trackId: trackId,
        target: 'track_gain',
        points: [
          {'t': 0, 'v': -12, 'curve': 0},
          {'t': 24000, 'v': 0, 'curve': 0},
          {'t': 48000, 'v': -6, 'curve': 0},
        ],
      );
      expect(lane(0)!.points, hasLength(3));

      await controller.undo();
      // One undo restores the single original point, not a partial replacement.
      expect(lane(0)!.points, hasLength(1));
      expect(lane(0)!.points.single.value, closeTo(-60, 0.01));
    });
  });

  group('R-AUT-03 interpolation shape', () {
    test('all four shapes are offered and map to the engine enum', () {
      expect(AutomationCurve.values, hasLength(4));
      expect(AutomationCurve.linear.wireValue, 0);
      expect(AutomationCurve.exponential.wireValue, 1);
      expect(AutomationCurve.hold.wireValue, 2);
      expect(AutomationCurve.sCurve.wireValue, 3);
      // And each is labelled in words, not by an icon alone.
      expect(AutomationCurve.hold.label, 'HOLD');
      expect(AutomationCurve.fromWire(2), AutomationCurve.hold);
      // An unrecognised value degrades to linear rather than throwing.
      expect(AutomationCurve.fromWire(99), AutomationCurve.linear);
    });

    test('a chosen shape is stored on the point', () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 0,
        value: -12,
        curve: AutomationCurve.hold.wireValue,
      );
      expect(lane(0)!.points.single.curve, 2);
    });

    test('changing a shape does not lose the value or the time', () async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 24000,
        value: -8.5,
      );
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 24000,
        value: -8.5,
        curve: AutomationCurve.sCurve.wireValue,
      );
      final point = lane(0)!.points.single;
      expect(point.curve, 3);
      expect(point.value, closeTo(-8.5, 0.01));
      expect(point.time, 24000);
    });

    test('the drawn curve differs between shapes, as the engine plays them',
        () {
      // HOLD keeps the start value across the segment; LINEAR does not. The
      // painter restates the engine's rule, so this is a direct comparison of
      // what is drawn against what interpolation means.
      final a = AutomationPointModel(time: 0, value: 0, curve: 0);
      final b = AutomationPointModel(time: 48000, value: 10, curve: 0);
      final midLinear = AutomationLanePainter.valueAtForTest([a, b], 24000);
      final held = AutomationLanePainter.valueAtForTest(
        [AutomationPointModel(time: 0, value: 0, curve: 2), b],
        24000,
      );
      expect(midLinear, closeTo(5, 0.01));
      expect(held, closeTo(0, 0.01));
    });

    test('an S-curve is halfway at the midpoint but slower at the start', () {
      final a = AutomationPointModel(time: 0, value: 0, curve: 3);
      final b = AutomationPointModel(time: 48000, value: 10, curve: 3);
      expect(
        AutomationLanePainter.valueAtForTest([a, b], 24000),
        closeTo(5, 0.01),
      );
      // A quarter of the way in, a linear ramp would read 2.5; an S-curve lags.
      expect(
        AutomationLanePainter.valueAtForTest([a, b], 12000),
        lessThan(2.5),
      );
    });

    test('an exponential segment bows, and holds up if either value is zero',
        () {
      final a = AutomationPointModel(time: 0, value: 1, curve: 1);
      final b = AutomationPointModel(time: 48000, value: 4, curve: 1);
      // Geometric interpolation: halfway is the square root of the ratio.
      expect(
        AutomationLanePainter.valueAtForTest([a, b], 24000),
        closeTo(2, 0.01),
      );
      // With a zero endpoint a geometric mean is undefined; linear is used so
      // the curve is still continuous.
      final zero = AutomationPointModel(time: 0, value: 0, curve: 1);
      expect(
        AutomationLanePainter.valueAtForTest([zero, b], 24000),
        closeTo(2, 0.01),
      );
    });

    test('before the first and after the last point the value is held', () {
      final points = [
        AutomationPointModel(time: 1000, value: 3, curve: 0),
        AutomationPointModel(time: 2000, value: 7, curve: 0),
      ];
      expect(AutomationLanePainter.valueAtForTest(points, 0), 3);
      expect(AutomationLanePainter.valueAtForTest(points, 99999), 7);
    });

    test("ranges match what each target's axis means", () {
      // Volume and send level are dB; pan is bipolar; mute is a switch.
      expect(AutomationRange.forTarget(0).unit, 'dB');
      expect(AutomationRange.forTarget(0).min, -60);
      expect(AutomationRange.forTarget(1).min, -1);
      expect(AutomationRange.forTarget(1).max, 1);
      expect(AutomationRange.forTarget(2).max, 1);
      // Values outside the axis are clamped, not drawn off-panel.
      expect(AutomationRange.forTarget(0).clamp(-999), -60);
      expect(AutomationRange.forTarget(0).clamp(999), 12);
      expect(AutomationRange.forTarget(1).normalise(-1), 0);
      expect(AutomationRange.forTarget(1).normalise(1), 1);
    });
  });

  group('the lane widget', () {
    testWidgets('renders its header, selector and points', (tester) async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 0,
        value: -6,
      );
      final visibility = AutomationLaneVisibility();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              child: AutomationLaneRow(
                controller: controller,
                track: controller.project!.trackById(trackId)!,
                target: 0,
                viewStartSamples: 0,
                pixelsPerSecond: 100,
                sampleRate: 48000,
                visibility: visibility,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(Key('automation-lane-$trackId-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('automation-surface-$trackId-0')),
        findsOneWidget,
      );
      // The point handle is present and named after its time.
      expect(
        find.byKey(Key('automation-point-$trackId-0-0')),
        findsOneWidget,
      );
      visibility.dispose();
    });

    testWidgets('lane keys name the target, so lanes are distinguishable',
        (tester) async {
      if (!available) return;
      final visibility = AutomationLaneVisibility();
      // A key of "automation-lane-<track>-AutomationLaneRow.target" is what a
      // string interpolation of `$widget.target` produces — every lane would
      // share it and none could be found. This pins the real form.
      for (final target in [0, 1]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                child: AutomationLaneRow(
                  controller: controller,
                  track: controller.project!.trackById(trackId)!,
                  target: target,
                  viewStartSamples: 0,
                  pixelsPerSecond: 100,
                  sampleRate: 48000,
                  visibility: visibility,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(Key('automation-lane-$trackId-$target')),
          findsOneWidget,
          reason: 'lane $target must be addressable by its own key',
        );
      }
      visibility.dispose();
    });

    testWidgets('long-pressing a point deletes it from the document',
        (tester) async {
      if (!available) return;
      await controller.setAutomationPoint(
        trackId: trackId,
        target: 'track_gain',
        timeSamples: 1000,
        value: -6,
      );
      final visibility = AutomationLaneVisibility();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              child: AutomationLaneRow(
                controller: controller,
                track: controller.project!.trackById(trackId)!,
                target: 0,
                viewStartSamples: 0,
                pixelsPerSecond: 100,
                sampleRate: 48000,
                visibility: visibility,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.longPress(
        find.byKey(Key('automation-point-$trackId-0-1000')),
      );
      await tester.pump();
      expect(lane(0)?.points ?? const [], isEmpty);
      visibility.dispose();
    });
  });
}
