// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// FX chain requirements R-FX-01/02/03/05.
//
// The matrix previously recorded these as FAIL with the note "controller
// methods exist but no UI calls them". A widget test cannot mount the FX screen
// without a live engine, so the guard here is source-level: it proves the UI
// reaches the real controller operations, and that the catalogue the UI offers
// matches the effect types the engine can actually build.
import 'dart:io';

import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Strips comments so a guard cannot be satisfied by a comment that merely
/// mentions the call.
String stripComments(String source) {
  final withoutBlock = source.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  return withoutBlock
      .split('\n')
      .map((line) => line.replaceFirst(RegExp(r'//.*$'), ''))
      .join('\n');
}

void main() {
  late String pluginsSource;
  late String controllerSource;
  late String engineSource;

  setUpAll(() {
    pluginsSource = stripComments(
      File('lib/screens/plugins_screen.dart').readAsStringSync(),
    );
    controllerSource =
        stripComments(File('lib/state/session_controller.dart').readAsStringSync());
    // The op table and the 12-insert cap live in edits.cpp; the type names
    // live in project.cpp. Both are read so neither guard can drift.
    engineSource = File('../engine/src/timeline/project.cpp').readAsStringSync() +
        File('../engine/src/timeline/edits.cpp').readAsStringSync();
  });

  group('insert chain UI reaches real engine operations', () {
    test('add, move, remove and bypass are all wired from the FX screen', () {
      expect(pluginsSource, contains('controller.addEffect'));
      expect(pluginsSource, contains('controller.moveEffect'));
      expect(pluginsSource, contains('controller.removeEffect'));
      expect(pluginsSource, contains('controller.toggleEffect'));
    });

    test('the controller emits the engine ops the engine implements', () {
      for (final op in [
        'add_effect',
        'remove_effect',
        'move_effect',
        'update_effect',
      ]) {
        expect(controllerSource, contains("'op': '$op'"),
            reason: 'controller never emits $op');
        expect(engineSource, contains('{"$op", op_'),
            reason: 'engine does not implement $op');
      }
    });

    test('reorder uses the engine index, not a local list shuffle', () {
      expect(controllerSource, contains("'index': toIndex"));
    });
  });

  group('effect catalogue matches the engine', () {
    test('every offered type is one the engine can build', () {
      // `kEffectNames` is the engine's authoritative list.
      final projectCpp =
          File('../engine/src/timeline/project.cpp').readAsStringSync();
      final nameList = RegExp(r'kEffectNames\[\]\s*=\s*\{(.*?)\};',
              dotAll: true)
          .firstMatch(projectCpp);
      expect(nameList, isNotNull, reason: 'could not find kEffectNames');
      final engineTypes = RegExp('"([a-z_]+)"')
          .allMatches(nameList!.group(1)!)
          .map((m) => m.group(1)!)
          .toSet();
      expect(engineTypes, hasLength(10));

      final offered =
          SessionController.effectCatalogue.map((e) => e.type).toList();
      expect(offered.toSet(), engineTypes,
          reason: 'the UI must offer exactly the effects the engine builds');
      expect(offered.length, offered.toSet().length,
          reason: 'no duplicate entries in the catalogue');
    });

    test('the chain limit matches the engine cap', () {
      // The engine refuses the 13th insert.
      expect(engineSource, contains('effect chain is full (12 inserts)'));
      expect(pluginsSource, contains('track.effects.length >= 12'),
          reason: 'the UI must disable ADD at the same limit the engine enforces');
    });

    test('every catalogue entry has a non-empty label', () {
      for (final entry in SessionController.effectCatalogue) {
        expect(entry.label.trim(), isNotEmpty);
        expect(entry.type.trim(), isNotEmpty);
      }
    });
  });

  group('parameter reset (R-FX-05)', () {
    test('reset uses the engine default, not zero', () {
      expect(controllerSource, contains('param.defaultValue'));
      expect(controllerSource, contains('Future<void> resetEffectParam'));
    });
  });
}
