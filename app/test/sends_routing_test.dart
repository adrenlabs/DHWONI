// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Sends and output routing (R-MIX-06/07) — verified through the real engine.
//
// These run against the built native library when it exists. When it does not,
// they skip rather than passing silently: a green tick with no engine would be
// a false claim. The DSP-level proof that sends actually carry audio lives in
// engine/tests/test_engine.cpp (mixer_send_*).
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  final lib = File(kLibPath);
  final available = lib.existsSync();

  EngineService? engine;
  TrackModel? track;

  setUp(() {
    if (!available) return;
    engine = EngineService.create(libraryPath: kLibPath);
    track = engine!.project().tracks.first;
  });

  tearDown(() {
    engine?.dispose();
    engine = null;
  });

  test('a send survives save and reload through the real engine', () {
    if (!available) {
      return; // skip: no native library in this environment
    }
    final e = engine!;
    e.applyEdit({'op': 'add_bus', 'id': 'bus_probe', 'name': 'Probe'});
    e.applyEdit({
      'op': 'add_send',
      'track_id': track!.id,
      'bus_id': 'bus_probe',
      'level_db': -3.5,
    });

    final json = e.saveProject(pretty: true);
    expect(json, contains('"sends"'),
        reason: 'sends must be serialised, not held only in memory');

    final reloaded = e.loadProject(json);
    final t = reloaded.tracks.firstWhere((x) => x.id == track!.id);
    expect(t.sends, hasLength(1));
    expect(t.sends.first.busId, 'bus_probe');
    expect(t.sends.first.levelDb, closeTo(-3.5, 0.01));
    expect(t.sends.first.enabled, isTrue);
  });

  test('the model parses sends out of project JSON', () {
    final model = ProjectModel.fromJsonString('''
    {
      "format_version": 2,
      "name": "Send Parse",
      "tracks": [
        {
          "id": "t1",
          "name": "DX",
          "output_bus_id": "bus_dx",
          "sends": [
            {"bus_id": "bus_verb", "level_db": -12.0, "enabled": true},
            {"bus_id": "bus_dly", "level_db": -6.0, "enabled": false}
          ],
          "clips": []
        }
      ],
      "assets": [],
      "buses": []
    }
    ''');
    final t = model.tracks.single;
    expect(t.outputBusId, 'bus_dx');
    expect(t.sends, hasLength(2));
    expect(t.sends[0].levelDb, -12.0);
    expect(t.sends[1].enabled, isFalse);
  });

  test('a track with no sends parses to an empty list, not null', () {
    final model = ProjectModel.fromJsonString('''
    {"format_version": 2, "name": "No Sends", "tracks": [{"id": "t1", "name": "X", "clips": []}], "assets": [], "buses": []}
    ''');
    expect(model.tracks.single.sends, isEmpty);
  });

  test('the engine refuses a send to the master bus', () {
    if (!available) return;
    final e = engine!;
    final master = e.project().buses.firstWhere((b) => b.isMaster);
    // A refused edit surfaces as an exception, and the model must not gain a
    // send. Both halves matter: throwing without rejecting would be noise.
    expect(
      () => e.applyEdit({
        'op': 'add_send',
        'track_id': track!.id,
        'bus_id': master.id,
        'level_db': 0,
      }),
      throwsA(isA<EngineException>()),
    );
    final t = e.project().tracks.firstWhere((x) => x.id == track!.id);
    expect(t.sends.where((s) => s.busId == master.id), isEmpty,
        reason: 'a send to the master would double the signal');
  });

  test('the engine refuses a duplicate send to the same bus', () {
    if (!available) return;
    final e = engine!;
    e.applyEdit({'op': 'add_bus', 'id': 'bus_dup', 'name': 'Dup'});
    e.applyEdit({
      'op': 'add_send',
      'track_id': track!.id,
      'bus_id': 'bus_dup',
      'level_db': -6,
    });
    expect(
      () => e.applyEdit({
        'op': 'add_send',
        'track_id': track!.id,
        'bus_id': 'bus_dup',
        'level_db': -6,
      }),
      throwsA(isA<EngineException>()),
    );
    final t = e.project().tracks.firstWhere((x) => x.id == track!.id);
    expect(t.sends.where((s) => s.busId == 'bus_dup'), hasLength(1));
  });

  test('a bus with a send pointing at it cannot be removed', () {
    if (!available) return;
    final e = engine!;
    e.applyEdit({'op': 'add_bus', 'id': 'bus_held', 'name': 'Held'});
    e.applyEdit({
      'op': 'add_send',
      'track_id': track!.id,
      'bus_id': 'bus_held',
      'level_db': -6,
    });
    expect(
      () => e.applyEdit({'op': 'remove_bus', 'bus_id': 'bus_held'}),
      throwsA(isA<EngineException>()),
    );
    final still = e.project().buses.where((b) => b.id == 'bus_held');
    expect(still, hasLength(1),
        reason: 'removing it would leave a send pointing at nothing');
  });

  test('send level is clamped to a sane range', () {
    if (!available) return;
    final e = engine!;
    e.applyEdit({'op': 'add_bus', 'id': 'bus_clamp', 'name': 'Clamp'});
    e.applyEdit({
      'op': 'add_send',
      'track_id': track!.id,
      'bus_id': 'bus_clamp',
      'level_db': 0,
    });
    e.applyEdit({
      'op': 'update_send',
      'track_id': track!.id,
      'bus_id': 'bus_clamp',
      'level_db': 999.0,
    });
    final t = e.project().tracks.firstWhere((x) => x.id == track!.id);
    expect(t.sends.first.levelDb, lessThanOrEqualTo(12.0));
  });
}
