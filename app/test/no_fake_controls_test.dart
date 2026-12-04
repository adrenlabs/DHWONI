// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Guards against visual-only or inert controls returning to the UI.
//
// DHWONI_PRODUCT_SPEC.md principle 6: "Do not present a visible control as
// functional unless it is connected to real state and tested."
// DHWONI_DESIGN_SYSTEM.md §2.10: "If a physical-looking switch is not connected
// to a real application/engine state, it must not appear as an active control."
//
// These are deliberately source-level checks. A widget-level test can only see
// the widgets that happen to be mounted; this walks every screen file, so a new
// inert control cannot be added to a screen the tests do not pump.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Callbacks that do nothing. If one of these is attached to an *enabled*
/// control the user is being shown a lie about capability.
final _emptyCallback = RegExp(
  r'on(?:Changed|Tap|Pressed|Submitted|LongPress|DragEnd|SelectionChanged):'
  r'\s*(?:\([^)]*\)|\w+)\s*(?:=>\s*\{\s*\}|=>\s*null\b|\{\s*\})',
);

void main() {
  group('no inert controls', () {
    late List<File> sources;

    setUpAll(() {
      final lib = Directory('lib');
      expect(lib.existsSync(), isTrue, reason: 'test must run from app/');
      sources = lib
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(sources, isNotEmpty);
    });

    test('every empty callback is on a control that is explicitly disabled', () {
      final offenders = <String>[];

      for (final file in sources) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!_emptyCallback.hasMatch(lines[i])) continue;

          // Look back far enough to find the widget constructor this callback
          // belongs to, then confirm `enabled: false` is set inside it. A
          // control may only ignore touches when it also renders as
          // unavailable.
          final start = (i - 14).clamp(0, i);
          final window = lines.sublist(start, i + 1).join('\n');
          final widgetStart = window.lastIndexOf(RegExp(
            r'\b(?:ConsoleToggle|ConsoleButton|ConsoleKnob|ConsoleFader|'
            r'ConsoleEncoder|_SwitchRow)\(',
          ));
          final widget = widgetStart >= 0 ? window.substring(widgetStart) : '';

          final explicitlyDisabled = widget.contains('enabled: false') ||
              widget.contains('onPressed: null');

          if (!explicitlyDisabled) {
            offenders.add(
              '${file.path}:${i + 1}  ${lines[i].trim()}',
            );
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: 'These controls accept input and then do nothing. Either wire '
            'them to real state, remove them, or render them disabled:\n'
            '${offenders.join('\n')}',
      );
    });

    test('the inert Automation-on-render switch stays removed', () {
      final hits = <String>[];
      for (final file in sources) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].contains('Automation on render')) {
            hits.add('${file.path}:${i + 1}');
          }
        }
      }
      // The engine always renders automation; a switch implying otherwise had
      // no backing setting and has been removed (matrix R-SET-06).
      expect(hits, isEmpty,
          reason: 'Automation-on-render had no backing setting: $hits');
    });

    test('record-arm is backed by a real capture path, not an inert control',
        () {
      // Recording is no longer deferred: input capture is implemented
      // (RecordingService -> dwhoni/audio -> AudioRecord in NativeAudio.kt).
      // The rule this test protected still holds, so it is re-pointed rather
      // than deleted: a record-arm control is only allowed to exist if the
      // capture path behind it is real. An arm toggle wired to nothing would
      // advertise a capability the app does not have.
      final controller = File(
        'lib/state/session_controller.dart',
      ).readAsStringSync();
      expect(controller.contains('toggleArm('), isTrue,
          reason: 'the arm control is only legitimate with a real arm path');

      // The Android side must actually start a capture stream.
      final nativeCore = File(
        '../app/android/app/src/main/kotlin/com/adrenlabs/dhwoni/NativeAudio.kt',
      );
      final candidates = [
        nativeCore,
        File('android/app/src/main/kotlin/com/adrenlabs/dhwoni/NativeAudio.kt'),
      ];
      final source = candidates.firstWhere(
        (f) => f.existsSync(),
        orElse: () => throw StateError('NativeAudio.kt not found'),
      );
      final native = source.readAsStringSync();
      for (final required in const [
        'AudioRecord',
        'getMinBufferSize',
        'startRecording()',
      ]) {
        expect(native.contains(required), isTrue,
            reason: 'the arm control claims a capture path, but NativeAudio.kt '
                'does not contain $required');
      }

      // And the Dart side must bind that channel rather than stub it.
      final audio = File('lib/audio/native_audio.dart').readAsStringSync();
      expect(audio.contains("MethodChannel('dhwoni/audio')"), isTrue,
          reason: 'the Dart capture client must talk to the real channel');
      expect(audio.contains('start('), isTrue);
    });
  });
}
