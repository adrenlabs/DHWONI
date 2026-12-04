// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-TST-04: golden / screenshot tests.
//
// Goldens answer a question the other suites cannot: *does the thing look like
// DHWONI*. A widget test proves a fader moves; only a golden proves it still
// looks like a fader after a theme token changes, and only a golden catches the
// console readout that grew by two pixels and now collides with its neighbour.
//
// Two properties make these trustworthy:
//
//  * **The app's own fonts.** Goldens rendered in the test framework's fallback
//    "Ahem" font are deterministic but meaningless — every glyph is a box, so
//    every text-collision bug is invisible. These load the real Inter Tight,
//    Space Grotesk and IBM Plex Mono from `assets/fonts`, so a golden can fail
//    because a label got a pixel too wide.
//  * **A fixed surface and text scale.** The same 390x844 phone every time, with
//    the system text scale pinned, so a difference is a difference in the app.
//
// Regenerate deliberately with:
//   flutter test test/golden_test.dart --update-goldens
// and *look* at the images in test/goldens/ before committing them: a golden
// updated without being looked at records a bug as the expected result.
import 'dart:io';

import 'package:dhwoni/theme/tokens.dart';
import 'package:dhwoni/widgets/console.dart';
import 'package:dhwoni/widgets/hardware_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> loadAppFonts() async {
  // Without this the goldens would be rendered in boxes and would pass while
  // every text-overflow bug shipped.
  final fonts = <String, List<String>>{
    'InterTight': ['assets/fonts/InterTight.ttf'],
    'SpaceGrotesk': ['assets/fonts/SpaceGrotesk.ttf'],
    'IBMPlexMono': [
      'assets/fonts/IBMPlexMono.ttf',
      'assets/fonts/IBMPlexMonoMedium.ttf',
      'assets/fonts/IBMPlexMonoSemiBold.ttf',
    ],
  };
  for (final entry in fonts.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final file = File(path);
      if (!file.existsSync()) {
        fail('font asset missing: $path — goldens would be meaningless');
      }
      loader.addFont(
        Future.value(file.readAsBytesSync().buffer.asByteData()),
      );
    }
    await loader.load();
  }
}

/// A fixed frame the goldens are rendered into: one phone, one text scale, one
/// theme. Changing any of these changes every golden, so they live here once.
Widget goldenFrame(Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      scaffoldBackgroundColor: DwhColors.background,
      // The app does not use Material's type scale; pin it so a Material update
      // cannot quietly move text and fail every golden at once.
      fontFamily: 'InterTight',
    ),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        devicePixelRatio: 1.0,
        textScaler: TextScaler.noScaling,
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(loadAppFonts);

  setUp(() {
    // One surface for every golden in the file.
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.window.physicalSizeTestValue = const Size(390, 844);
    binding.window.devicePixelRatioTestValue = 1.0;
  });

  tearDown(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.window.clearPhysicalSizeTestValue();
    binding.window.clearDevicePixelRatioTestValue();
  });

  group('controls', () {
    testWidgets('a console button in each of its states', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleButton(label: 'DEFAULT', onPressed: () {}),
              const SizedBox(height: DwhSpacing.sm),
              ConsoleButton(
                label: 'PRIMARY',
                style: ConsoleButtonStyle.primary,
                onPressed: () {},
              ),
              const SizedBox(height: DwhSpacing.sm),
              ConsoleButton(
                label: 'DANGER',
                style: ConsoleButtonStyle.danger,
                onPressed: () {},
              ),
              const SizedBox(height: DwhSpacing.sm),
              const ConsoleButton(label: 'DISABLED', onPressed: null),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/console_buttons.png'),
      );
    });

    testWidgets('toggles, on and off', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ConsoleToggle(label: 'M', selected: false, onChanged: _noop),
              const SizedBox(width: DwhSpacing.sm),
              const ConsoleToggle(
                label: 'M',
                selected: true,
                activeColor: DwhColors.amber,
                onChanged: _noop,
              ),
              const SizedBox(width: DwhSpacing.sm),
              const ConsoleToggle(
                label: 'S',
                selected: true,
                activeColor: DwhColors.primaryBlue,
                onChanged: _noop,
              ),
              const SizedBox(width: DwhSpacing.sm),
              const ConsoleToggle(
                label: 'R',
                selected: true,
                activeColor: DwhColors.crimson,
                onChanged: _noop,
              ),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/console_toggles.png'),
      );
    });

    testWidgets('the polarity rocker, both ways', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ConsoleRocker(pressed: false, onChanged: _noop),
              const SizedBox(width: DwhSpacing.md),
              const ConsoleRocker(pressed: true, onChanged: _noop),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/console_rocker.png'),
      );
    });

    testWidgets('the hardware power switch, off and on', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConsolePowerSwitch(isOn: false, onToggle: _noopBool),
              const SizedBox(width: DwhSpacing.lg),
              ConsolePowerSwitch(isOn: true, onToggle: _noopBool),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/hardware_power.png'),
      );
    });
  });

  group('readouts', () {
    testWidgets('the value rows a panel is built from', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.surface,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConsoleValueRow(label: 'GAIN', value: '-6.0 dB'),
              ConsoleValueRow(label: 'PAN', value: 'C'),
              ConsoleValueRow(
                label: 'PEAK',
                value: '-12.04 dBFS',
                valueColor: DwhColors.emerald,
              ),
              ConsoleValueRow(label: 'RATE', value: '48000 Hz'),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/console_value_rows.png'),
      );
    });

    testWidgets('a label in every tone', (tester) async {
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          padding: const EdgeInsets.all(DwhSpacing.md),
          child: Container(
            color: DwhColors.steel,
            padding: const EdgeInsets.all(DwhSpacing.sm),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConsoleLabel('CONSOLE LABEL'),
                SizedBox(height: DwhSpacing.xs),
                ConsoleLabel('SECONDARY', color: DwhColors.textPrimary),
                SizedBox(height: DwhSpacing.xs),
                ConsoleLabel('ALERT', color: DwhColors.crimson),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/console_labels.png'),
      );
    });
  });

  group('the palette itself', () {
    testWidgets('every token colour, as a swatch strip', (tester) async {
      // A single image that fails if any colour token moves: the design system's
      // §3 palette is a contract, and this is the cheapest way to see it.
      const swatches = <String, Color>{
        'background': DwhColors.background,
        'surface': DwhColors.surface,
        'graphite': DwhColors.graphite,
        'cyan': DwhColors.cyan,
        'steel': DwhColors.steel,
        'primary': DwhColors.primary,
        'primaryBlue': DwhColors.primaryBlue,
        'emerald': DwhColors.emerald,
        'amber': DwhColors.amber,
        'crimson': DwhColors.crimson,
        'textPrimary': DwhColors.textPrimary,
        'textSecondary': DwhColors.textSecondary,
      };
      await tester.pumpWidget(goldenFrame(
        Container(
          color: DwhColors.background,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in swatches.entries)
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Container(width: 120, color: entry.value),
                      const SizedBox(width: DwhSpacing.sm),
                      Text(
                        entry.key,
                        style: const TextStyle(
                          fontFamily: 'IBMPlexMono',
                          fontSize: 12,
                          color: DwhColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/palette.png'),
      );
    });
  });
}

void _noop(bool _) {}
void _noopBool(bool _) {}
