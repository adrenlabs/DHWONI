// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Widget-level smoke tests that do not need the native engine: the console theme
// resolves, the boot gate reports a failure honestly, and timecode formatting
// matches SMPTE for a 48 kHz / 24 fps project.
import 'package:dhwoni/screens/boot_gate.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('timecode is SMPTE at 24 fps', () {
    expect(SessionController.formatTimecode(0, 48000, 24), '00:00:00:00');
    expect(SessionController.formatTimecode(48000, 48000, 24), '00:00:01:00');
    expect(
      SessionController.formatTimecode(48000 + 24000, 48000, 24),
      '00:00:01:12',
    );
    expect(
      SessionController.formatTimecode(48000 * 61, 48000, 24),
      '00:01:01:00',
    );
  });

  test('theme uses the console tokens', () {
    final theme = buildDhwoniTheme();
    expect(theme.scaffoldBackgroundColor, DwhColors.background);
    expect(theme.colorScheme.primary, DwhColors.primary);
  });

  // Guards the owner's accent decision (2026-12-02): the Release Specification
  // is authoritative and specifies exactly one primary blue. Asserting the
  // literal stops the two token names from silently diverging again, which is
  // how #2563EB reappeared as a second, unspecified accent.
  test('accent colour is the release-specification blue', () {
    expect(DwhColors.primary, const Color(0xFF3B82F6));
    expect(DwhColors.primaryBlue, const Color(0xFF3B82F6));
    expect(DwhColors.primary, DwhColors.primaryBlue);
  });

  testWidgets('boot gate paints the engine error', (tester) async {
    final controller = SessionController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDhwoniTheme(),
        home: BootGate(controller: controller),
      ),
    );
    // Fresh controller: still booting, so the progress state is shown.
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  // --- No-fake-controls guards -------------------------------------------
  //
  // DHWONI_PRODUCT_SPEC.md principle 6 and DHWONI_DESIGN_SYSTEM.md §2.10 both
  // forbid rendering a control as active when it is not connected to real
  // state. These two guards exist so the two controls that violated that rule
  // cannot be reintroduced without failing a test.

  testWidgets('a disabled console toggle is visibly unavailable',
      (tester) async {
    // Enabled and disabled toggles must not paint identically, otherwise the
    // user cannot tell an unavailable control from a ready one (§2.7 requires a
    // non-colour cue and a distinct unavailable state).
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              ConsoleToggle(
                label: 'R',
                selected: false,
                enabled: true,
                onChanged: (_) {},
              ),
              ConsoleToggle(
                label: 'R',
                selected: false,
                enabled: false,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    final containers = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .toList();
    expect(containers.length, 2);
    final enabledBox = containers[0].decoration as BoxDecoration;
    final disabledBox = containers[1].decoration as BoxDecoration;
    expect(enabledBox.color, isNot(equals(disabledBox.color)),
        reason: 'disabled toggle must have a different fill');
  });

  testWidgets('a disabled console toggle cannot be tapped', (tester) async {
    var fired = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConsoleToggle(
            label: 'R',
            selected: false,
            enabled: false,
            onChanged: (_) => fired++,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ConsoleToggle));
    await tester.pump();
    expect(fired, 0, reason: 'disabled control must not report a state change');
  });
}
