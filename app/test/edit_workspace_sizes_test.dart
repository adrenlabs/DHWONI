// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The owner's requirement is that customisation must not break the mobile
// layout. This sweeps real phone widths in both orientations and asserts the
// EDIT workspace lays out without overflow at every one (R-WS-10).
import 'package:dhwoni/screens/edit_workspace.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sizes = <String, Size>{
    'narrow 320x568': Size(320, 568),
    'compact 360x640': Size(360, 640),
    'typical 390x844': Size(390, 844),
    'large 412x915': Size(412, 915),
    'tablet 600x960': Size(600, 960),
    'landscape 844x390': Size(844, 390),
  };

  for (final entry in sizes.entries) {
    testWidgets('EDIT lays out without error at ${entry.key}', (tester) async {
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = SessionController();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: EditWorkspace(controller: controller))),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(tester.takeException(), isNull,
          reason: 'layout error at ${entry.value}');
    });
  }
}
