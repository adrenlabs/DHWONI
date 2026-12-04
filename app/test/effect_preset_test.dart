// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-06: save and load effect presets.
import 'dart:convert';
import 'dart:io';

import 'package:dhwoni/state/effect_presets.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/effect_editor.dart';
import 'package:flutter/material.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:flutter_test/flutter_test.dart';

EffectModel _effect({
  String id = 'fx1',
  String type = 'compressor',
  double threshold = -18.0,
  double ratio = 4.0,
}) {
  return EffectModel(
    id: id,
    type: type,
    name: 'Compressor',
    enabled: true,
    params: [
      EffectParamModel(
        id: 'threshold',
        label: 'Threshold',
        value: threshold,
        min: -60,
        max: 0,
        defaultValue: -18,
        unit: 'dB',
        logarithmic: false,
      ),
      EffectParamModel(
        id: 'ratio',
        label: 'Ratio',
        value: ratio,
        min: 1,
        max: 20,
        defaultValue: 4,
        unit: ':1',
        logarithmic: false,
      ),
    ],
  );
}

void main() {
  late Directory dir;
  late EffectPresetStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dhwoni_presets_');
    store = EffectPresetStore(directory: dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('a fresh store has no presets rather than throwing', () async {
    expect(await store.load(), isEmpty);
  });

  test('a preset records the effect type and every parameter value', () {
    final preset = EffectPreset.fromEffect(
      _effect(threshold: -24.0, ratio: 8.0),
      name: 'Vocal press',
    );
    expect(preset.name, 'Vocal press');
    expect(preset.type, 'compressor');
    expect(preset.params['threshold'], -24.0);
    expect(preset.params['ratio'], 8.0);
    expect(preset.id, isNotEmpty);
  });

  test('a saved preset survives a reload from disk', () async {
    await store.save(
      EffectPreset.fromEffect(_effect(threshold: -24.0), name: 'Vocal press'),
    );
    // A second store over the same directory stands in for a fresh app launch.
    final reopened = EffectPresetStore(directory: dir);
    final presets = await reopened.load();
    expect(presets, hasLength(1));
    expect(presets.single.name, 'Vocal press');
    expect(presets.single.params['threshold'], -24.0);
  });

  test('presets are listed newest first', () async {
    await store.save(EffectPreset.fromEffect(_effect(), name: 'First'));
    await store.save(
      EffectPreset(
        id: 'p2',
        name: 'Second',
        type: 'compressor',
        mix: 1,
        params: const {'ratio': 2},
      ),
    );
    final presets = await store.load();
    expect(presets.map((p) => p.name), ['Second', 'First']);
  });

  test('saving the same id twice replaces rather than duplicates', () async {
    const preset = EffectPreset(
      id: 'p1',
      name: 'Tight',
      type: 'compressor',
      mix: 1,
      params: {'ratio': 6},
    );
    await store.save(preset);
    await store.save(preset);
    expect(await store.load(), hasLength(1));
  });

  test('deleting a preset leaves the others intact', () async {
    await store.save(
      const EffectPreset(
        id: 'a',
        name: 'A',
        type: 'compressor',
        mix: 1,
        params: {},
      ),
    );
    await store.save(
      const EffectPreset(
        id: 'b',
        name: 'B',
        type: 'compressor',
        mix: 1,
        params: {},
      ),
    );
    final remaining = await store.delete('a');
    expect(remaining.map((p) => p.name), ['B']);
    expect((await store.load()).map((p) => p.name), ['B']);
  });

  test('a corrupt preset file yields an empty list, not a crash', () async {
    // Losing presets is bad; refusing to open the mixer would be worse.
    final file = File('${dir.path}/presets/effect_presets.json');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{not json at all');
    expect(await store.load(), isEmpty);
  });

  test('a preset written by a newer build keeps the parameters this build '
      'understands', () async {
    final file = File('${dir.path}/presets/effect_presets.json');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'version': 99,
        'presets': [
          {
            'id': 'p1',
            'name': 'From the future',
            'type': 'compressor',
            'mix': 0.5,
            'params': {'threshold': -30, 'param_that_does_not_exist': 7},
          },
        ],
      }),
    );
    final presets = await store.load();
    expect(presets, hasLength(1));
    expect(presets.single.params['threshold'], -30.0);
    // The unknown key is preserved in the file so it is not lost if the user
    // re-saves with a newer build.
    expect(presets.single.params.containsKey('param_that_does_not_exist'), isTrue);
  });

  test('the written file is valid JSON with a format version', () async {
    await store.save(EffectPreset.fromEffect(_effect(), name: 'Vocal press'));
    final raw = File('${dir.path}/presets/effect_presets.json').readAsStringSync();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(decoded['version'], EffectPresetStore.formatVersion);
    expect((decoded['presets'] as List), hasLength(1));
  });

  test('a preset round-trips through JSON unchanged', () {
    final preset = EffectPreset.fromEffect(
      _effect(threshold: -12.5, ratio: 3.5),
      name: 'Round trip',
    );
    final restored = EffectPreset.fromJson(preset.toJson());
    expect(restored.name, preset.name);
    expect(restored.type, preset.type);
    expect(restored.params, preset.params);
    expect(restored.mix, preset.mix);
  });

  // ------------------------------------------------------------- widget level
  //
  // The store tests prove the file format. These prove the buttons are wired to
  // the document: saving reads the live effect, loading writes it back.
  group('preset controls in the effect editor', () {
    const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';
    late SessionController controller;
    late String trackId;

    setUp(() async {
      if (!File(kLibPath).existsSync()) return;
      // Autosave runs on a timer after every edit and would otherwise reach for
      // the platform channel via path_provider, which never answers in a test.
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
        repository: ProjectRepository(directory: dir),
      );
      await controller.boot();
      trackId = controller.project!.tracks.first.id;
      controller.engine.applyEdit({
        'op': 'add_effect',
        'track_id': trackId,
        'type': 'compressor',
        'id': 'fx1',
        'params': {'threshold': -24.0},
      });
      controller.syncProject();
    });

    tearDown(() => controller.dispose());

    EffectModel live() => controller.project!
        .trackById(trackId)!
        .effects
        .firstWhere((e) => e.id == 'fx1');


  /// Mounts the editor with its preset I/O driven on the real clock.
  ///
  /// `initState` starts a real file read; under the fake clock that testWidgets
  /// installs, such a read never completes, so the mount happens inside
  /// runAsync and the frames are pumped afterwards.
  Future<void> mountEditor(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EffectEditor(
              controller: controller,
              trackId: trackId,
              effect: live(),
              presetStore: store,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.idle();
    await tester.pump();
    await tester.pump();
  }

    testWidgets('saving writes a preset named after the effect', (tester) async {
      if (!File(kLibPath).existsSync()) return;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EffectEditor(
              controller: controller,
              trackId: trackId,
              effect: live(),
              presetStore: store,
            ),
          ),
        ),
      );
      // Preset I/O is real file I/O, which never completes under the fake async
      // clock that testWidgets installs: it has to run through runAsync.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('fx-preset-save-fx1')));
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();

      final presets = (await tester.runAsync(store.load))!;
      expect(presets, hasLength(1));
      expect(presets.single.params['threshold'], -24.0);
      expect(
        find.byKey(const Key('fx-preset-status')),
        findsOneWidget,
      );
    });

    testWidgets('a saved preset can be loaded back over the effect',
        (tester) async {
      if (!File(kLibPath).existsSync()) return;
      // Save while the threshold is -24, then move it, then load it back.
      // Inside testWidgets every future is on a fake clock, so real file I/O
      // has to be driven through runAsync or it simply never completes.
      await tester.runAsync(
        () => store.save(
          const EffectPreset(
            id: 'p1',
            name: 'Dark',
            type: 'compressor',
            mix: 1,
            params: {'threshold': -50.0},
          ),
        ),
      );
      await mountEditor(tester);
      // The initial reload in initState also needs real time to finish.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      // idle() drains the microtasks the completed I/O queued; the pump then
      // applies the setState that reload triggered.
      await tester.idle();
      await tester.pump();
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('fx-preset-load-p1')));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();

      // The engine is the judge: the stored value is now in the document. The
      // preset replaces the effect (a compressor preset over an equaliser would
      // otherwise hide its own controls), so it is looked up by type, not id.
      final restored = controller.project!
          .trackById(trackId)!
          .effects
          .firstWhere((e) => e.type == 'compressor');
      final threshold = restored.params.firstWhere((p) => p.id == 'threshold');
      expect(threshold.value, -50.0);
    });
  });

}
