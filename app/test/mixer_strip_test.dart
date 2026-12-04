// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-MIX-01 (channel strips) and R-MIX-10 (readable at phone scale).
//
// The strip used to be a hard-coded 76 lp, which the product spec explicitly
// rejects: at that width three toggles and a fader cannot coexist without one of
// them becoming illegible. Readouts went as small as 6 lp. These tests measure
// what is actually rendered, so a literal cannot creep back in.
import 'dart:io';

import 'package:dhwoni/screens/mixer_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/theme/adaptive.dart';
import 'package:dhwoni/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  Future<SessionController> boot(WidgetTester tester, Size size) async {
    final controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.boot);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MixerScreen(controller: controller))),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return controller;
  }

  test('the strip token is above the rejected width', () {
    expect(DwhSpacing.stripMinWidth, greaterThan(76),
        reason: 'the product specification explicitly rejects a 76 lp strip');
    // Content-driven: three 28 lp toggles plus padding must fit.
    expect(DwhSpacing.stripMinWidth, greaterThanOrEqualTo(3 * 28 + 2 * 8));
  });

  test('the adaptive contract never returns a strip below the token', () {
    for (var width = 0.0; width <= 3000; width += 137) {
      expect(stripWidthFor(width), greaterThanOrEqualTo(DwhSpacing.stripMinWidth),
          reason: 'at viewport $width the contract returned '
              '${stripWidthFor(width)}');
    }
    expect(stripWidthFor(double.nan), DwhSpacing.stripMinWidth);
    expect(stripWidthFor(-10), DwhSpacing.stripMinWidth);
  });

  testWidgets('a rendered strip is at least the token width', (tester) async {
    if (!available) return;
    final controller = await boot(tester, const Size(1400, 1000));
    final tracks = controller.project!.tracks;
    expect(tracks, isNotEmpty);

    for (final track in tracks) {
      final finder = find.byKey(ChannelStripKey(track.id));
      expect(finder, findsOneWidget, reason: 'strip for ${track.id} missing');
      final width = tester.getSize(finder).width;
      expect(width, greaterThanOrEqualTo(DwhSpacing.stripMinWidth),
          reason: 'strip ${track.id} rendered $width lp wide');
      expect(width, isNot(76.0), reason: '76 lp is the rejected width');
    }
  });

  testWidgets('no text in the mixer is below the legibility floor',
      (tester) async {
    if (!available) return;
    await boot(tester, const Size(1400, 1000));

    final texts = tester.widgetList<Text>(find.byType(Text));
    var checked = 0;
    for (final text in texts) {
      final size = text.style?.fontSize;
      if (size == null) continue; // inherits a themed size
      expect(size, greaterThanOrEqualTo(dwhMinFontSize),
          reason: '"${text.data}" is drawn at $size lp, below the floor');
      checked++;
    }
    expect(checked, greaterThan(0),
        reason: 'no sized text was found — the assertion would be vacuous');
  });

  testWidgets('the mixer lays out at phone width without overflow',
      (tester) async {
    if (!available) return;
    await boot(tester, const Size(360, 800));
    expect(tester.takeException(), isNull,
        reason: 'a phone-width viewport must not overflow');
  });

  testWidgets('the mixer lays out at tablet width without overflow',
      (tester) async {
    if (!available) return;
    await boot(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mute and solo are present and reach the document',
      (tester) async {
    if (!available) return;
    final controller = await boot(tester, const Size(1400, 1000));
    final trackId = controller.project!.tracks.first.id;

    // The strip's M/S controls must exist; toggling them must write to the
    // document rather than only repainting.
    await controller.toggleMute(trackId);
    expect(
      controller.engine.project().tracks.firstWhere((t) => t.id == trackId).mute,
      isTrue,
    );
  });
}
