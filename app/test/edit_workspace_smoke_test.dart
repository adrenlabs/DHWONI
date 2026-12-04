import 'package:dhwoni/screens/edit_workspace.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('EDIT workspace renders its resizable split without overflowing',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = SessionController();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: EditWorkspace(controller: controller))),
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Must not throw on layout (a RenderFlex overflow would fail the test).
    expect(tester.takeException(), isNull);
    expect(find.byType(EditWorkspace), findsOneWidget);
  });
}
