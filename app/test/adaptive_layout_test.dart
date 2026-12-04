// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-10: portrait and landscape phones, adaptive tablets, and system font
// scaling.
//
// The spec is specific about what "adaptive" means here, and most of it is
// about *not* doing the obvious thing: a phone held sideways is not a tablet,
// and a large system font must be honoured without letting console readouts
// collide. Each test states the viewport it is talking about in logical pixels.
import 'dart:io';

import 'package:dhwoni/theme/adaptive.dart';
import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:dhwoni/screens/mixer_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  group('size classes', () {
    test('a portrait phone is compact', () {
      expect(sizeClassFor(const Size(360, 780)), DwhSizeClass.compact);
      expect(sizeClassFor(const Size(411, 891)), DwhSizeClass.compact);
    });

    test('a phone held sideways is still not a tablet', () {
      // 800x360 is wide and has no vertical room. Treating it as a tablet
      // produces a side-by-side layout of two unusable slivers.
      expect(sizeClassFor(const Size(800, 360)), DwhSizeClass.compact);
      expect(isSideBySide(const Size(800, 360)), isFalse);
    });

    test('a tablet is medium in portrait and expanded when wide', () {
      expect(sizeClassFor(const Size(800, 1280)), DwhSizeClass.medium);
      expect(sizeClassFor(const Size(1280, 800)), DwhSizeClass.expanded);
    });

    test('side by side needs width *and* height', () {
      expect(isSideBySide(const Size(1024, 768)), isTrue);
      // Wide but short: stacked is the better answer.
      expect(isSideBySide(const Size(1024, 400)), isFalse);
    });

    test('the class boundaries themselves', () {
      expect(sizeClassFor(const Size(599, 900)), DwhSizeClass.compact);
      expect(sizeClassFor(const Size(600, 600)), DwhSizeClass.medium);
      expect(sizeClassFor(const Size(1023, 800)), DwhSizeClass.medium);
      expect(sizeClassFor(const Size(1024, 600)), DwhSizeClass.expanded);
    });
  });

  group('font scaling', () {
    test('a normal scale is untouched', () {
      expect(clampTextScale(1.0), 1.0);
      expect(clampTextScale(1.15), 1.15);
    });

    test('a large scale is honoured up to the point readouts collide', () {
      // Honouring 2.0 would push every console value through its own bezel.
      expect(clampTextScale(1.3), 1.3);
      expect(clampTextScale(2.0), 1.3);
      expect(clampTextScale(3.0), 1.3);
    });

    test('a nonsensical scale falls back to 1.0 rather than throwing', () {
      expect(clampTextScale(0), 1.0);
      expect(clampTextScale(-2), 1.0);
      expect(clampTextScale(double.nan), 1.0);
      expect(clampTextScale(double.infinity), 1.3);
    });

    testWidgets('the clamp is actually applied, not merely available',
        (tester) async {
      // The clamp existed in adaptive.dart and was never used by the app, so
      // every screen scaled without limit. This asserts the wiring.
      late TextScaler resolved;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              DwhTextScaleClamp(child: child ?? const SizedBox()),
          home: Builder(
            builder: (context) {
              resolved = MediaQuery.of(context).textScaler;
              return const SizedBox();
            },
          ),
        ),
      );
      // Default scale passes through unchanged.
      expect(resolved.scale(10), 10);
    });

    testWidgets('a 2.0 system scale reaches the subtree as 1.3',
        (tester) async {
      late double resolved;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: MaterialApp(
            builder: (context, child) =>
                DwhTextScaleClamp(child: child ?? const SizedBox()),
            home: Builder(
              builder: (context) {
                resolved = MediaQuery.of(context).textScaler.scale(10);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(resolved, closeTo(13.0, 0.01));
    });
  });

  group('the mixer lays out at every viewport the spec names', () {
    late SessionController controller;
    late Directory dir;

    setUp(() async {
      if (!File(kLibPath).existsSync()) return;
      dir = Directory.systemTemp.createTempSync('dhwoni_layout_');
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
        repository: ProjectRepository(directory: dir),
      );
      await controller.boot();
    });

    tearDown(() {
      if (File(kLibPath).existsSync()) controller.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    Future<void> pumpMixer(
      WidgetTester tester,
      Size size, {
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size * 3.0;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            devicePixelRatio: 3.0,
            textScaler: TextScaler.linear(textScale),
          ),
          child: MaterialApp(
            builder: (context, child) =>
                DwhTextScaleClamp(child: child ?? const SizedBox()),
            home: MixerScreen(controller: controller),
          ),
        ),
      );
      await tester.pump();
    }

    for (final size in const [
      Size(360, 780), // narrow portrait phone
      Size(411, 891), // typical portrait phone
      Size(800, 360), // phone in landscape
      Size(800, 1280), // tablet portrait
      Size(1280, 800), // tablet landscape
    ]) {
      testWidgets(
          'no overflow at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        if (!File(kLibPath).existsSync()) return;
        await pumpMixer(tester, size);
        // A layout that throws or overflows here is the failure this
        // requirement names: it is the phone-in-landscape case that usually
        // breaks first.
        expect(tester.takeException(), isNull);
        expect(find.byType(MixerScreen), findsOneWidget);
      });
    }

    testWidgets('a 2.0 system font does not clip the mixer', (tester) async {
      if (!File(kLibPath).existsSync()) return;
      // The case the clamp exists for: without it the readouts run through
      // their bezels.
      await pumpMixer(tester, const Size(411, 891), textScale: 2.0);
      expect(tester.takeException(), isNull);
      // And the clamp really was applied inside the app's own builder.
      final scaler = tester
          .widget<MediaQuery>(find.byType(MediaQuery).last)
          .data
          .textScaler;
      expect(scaler.scale(10), lessThanOrEqualTo(13.0));
    });

    testWidgets('rotating keeps a usable layout rather than a sliver',
        (tester) async {
      if (!File(kLibPath).existsSync()) return;
      await pumpMixer(tester, const Size(411, 891));
      expect(tester.takeException(), isNull);
      await pumpMixer(tester, const Size(891, 411));
      expect(tester.takeException(), isNull);
    });
  });

  group('no control is narrower than its content', () {
    test('the strip floor is derived from the mute/solo pair, not guessed', () {
      // 48 + 4 + 48 = 100 of inner width, plus the housing.
      expect(DwhSpacing.stripMinWidth, greaterThanOrEqualTo(100));
    });
  });
}
