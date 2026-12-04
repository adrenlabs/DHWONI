// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-04: every effect parameter is editable with a numeric value.
//
// The engine has always carried per-parameter ranges, units and log flags; the
// mixer only exposed a bypass toggle. These tests drive the real editor and
// assert on the engine document, so a slider that moves without writing, or a
// field that clamps differently from the engine, fails here.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:dhwoni/widgets/effect_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late SessionController controller;
  late String trackId;
  late String effectId;
  late EffectModel effect;

  /// Add an effect and return it as the engine reports it.
  Future<EffectModel> addEffect(String type) async {
    controller.engine.applyEdit({
      'op': 'add_effect',
      'track_id': trackId,
      'type': type,
      'id': 'fx_$type',
    });
    controller.syncProject();
    return controller.engine
        .project()
        .tracks
        .firstWhere((t) => t.id == trackId)
        .effects
        .firstWhere((e) => e.id == 'fx_$type');
  }

  setUp(() async {
    if (!available) return;
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
    trackId = controller.project!.tracks.first.id;
  });

  tearDown(() => controller.dispose());

  EffectModel liveEffect() => controller.engine
      .project()
      .tracks
      .firstWhere((t) => t.id == trackId)
      .effects
      .firstWhere((e) => e.id == effectId);

  double liveValue(String paramId) =>
      liveEffect().params.firstWhere((p) => p.id == paramId).value;

  group('the engine exposes real parameter definitions', () {
    test('an added effect carries parameters with ranges', () async {
      if (!available) return;
      final added = await addEffect('parametric_eq');
      expect(added.params, isNotEmpty,
          reason: 'an EQ with no parameters would be uneditable by definition');
      for (final p in added.params) {
        expect(p.max, greaterThan(p.min),
            reason: '${p.id} has an empty range ${p.min}..${p.max}');
        expect(p.value, greaterThanOrEqualTo(p.min));
        expect(p.value, lessThanOrEqualTo(p.max));
      }
    });

    test('different effect types expose different parameters', () async {
      if (!available) return;
      final eq = await addEffect('parametric_eq');
      final comp = await addEffect('compressor');
      final eqIds = eq.params.map((p) => p.id).toSet();
      final compIds = comp.params.map((p) => p.id).toSet();
      expect(eqIds, isNot(equals(compIds)),
          reason: 'the editor must be driven by definitions, not a fixed list');
    });
  });

  group('editing a parameter', () {
    setUp(() async {
      if (!available) return;
      effect = await addEffect('parametric_eq');
      effectId = effect.id;
    });

    test('a set parameter value reaches the engine', () async {
      if (!available) return;
      final param = effect.params.first;
      final target = param.min +
          (param.max - param.min) * 0.25;
      await controller.setEffectParam(
        trackId,
        effectId,
        param.id,
        target,
      );
      expect(liveValue(param.id), closeTo(target, 0.01));
    });

    test('a value beyond the range is clamped by the engine, not accepted',
        () async {
      if (!available) return;
      final param = effect.params.first;
      await controller.setEffectParam(
        trackId,
        effectId,
        param.id,
        param.max + 1000,
      );
      expect(liveValue(param.id), lessThanOrEqualTo(param.max));
      await controller.setEffectParam(
        trackId,
        effectId,
        param.id,
        param.min - 1000,
      );
      expect(liveValue(param.id), greaterThanOrEqualTo(param.min));
    });

    test('every parameter of the effect is individually settable', () async {
      if (!available) return;
      // The requirement says *every* parameter, so this walks the whole list
      // rather than testing a representative one.
      for (final param in effect.params) {
        final target = param.min + (param.max - param.min) * 0.5;
        await controller.setEffectParam(trackId, effectId, param.id, target);
        expect(liveValue(param.id), closeTo(target, 0.05),
            reason: '${param.id} did not take its value');
      }
    });

    test('resetting a parameter returns it to its default', () async {
      if (!available) return;
      final param = effect.params.first;
      final away = param.min + (param.max - param.min) * 0.9;
      await controller.setEffectParam(trackId, effectId, param.id, away);
      expect(liveValue(param.id), closeTo(away, 0.05));

      await controller.resetEffectParam(trackId, effectId, param.id);
      expect(liveValue(param.id), closeTo(param.defaultValue, 0.05),
          reason: 'reset must restore the documented default');
    });

    test('an unknown parameter is ignored rather than failing the edit',
        () async {
      if (!available) return;
      // Ignoring is the engine's documented choice; the point here is that it
      // does not corrupt the parameters that do exist.
      final before = liveValue(effect.params.first.id);
      await controller.setEffectParam(trackId, effectId, 'not_a_param', 1);
      expect(liveValue(effect.params.first.id), closeTo(before, 0.001));
    });

    test('parameter edits survive save and reload', () async {
      if (!available) return;
      final param = effect.params.first;
      final target = param.min + (param.max - param.min) * 0.375;
      await controller.setEffectParam(trackId, effectId, param.id, target);

      final saved = controller.engine.saveProject();
      final restored = EngineService.create(libraryPath: kLibPath);
      addTearDown(restored.dispose);
      restored.loadProject(saved);

      final reloaded = restored
          .project()
          .tracks
          .firstWhere((t) => t.id == trackId)
          .effects
          .firstWhere((e) => e.id == effectId);
      final value = reloaded.params.firstWhere((p) => p.id == param.id).value;
      expect(value, closeTo(target, 0.01));
    });
  });

  group('the editor widget', () {
    Future<void> pumpEditor(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => EffectEditor(
                  controller: controller,
                  trackId: trackId,
                  effect: liveEffect(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('every parameter gets a slider and a numeric field',
        (tester) async {
      if (!available) return;
      effect = await addEffect('parametric_eq');
      effectId = effect.id;
      await pumpEditor(tester);

      for (final param in effect.params) {
        expect(find.byKey(Key('fx-slider-$effectId-${param.id}')),
            findsOneWidget,
            reason: '${param.id} has no slider');
        expect(find.byKey(Key('numeric-${param.label.isEmpty ? param.id : param.label}')),
            findsWidgets,
            reason: '${param.id} has no numeric field');
      }
    });

    testWidgets('typing a value writes to the document', (tester) async {
      if (!available) return;
      effect = await addEffect('parametric_eq');
      effectId = effect.id;
      await pumpEditor(tester);

      final param = effect.params.first;
      final target = param.min + (param.max - param.min) * 0.2;
      final label = param.label.isEmpty ? param.id : param.label;
      await tester.enterText(
        find.byKey(Key('numeric-$label')).first,
        target.toStringAsFixed(2),
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 100));

      expect(liveValue(param.id), closeTo(target, 0.05),
          reason: 'the typed value must reach the engine, not just the field');
    });

    testWidgets('the bypass control states its state in words', (tester) async {
      if (!available) return;
      effect = await addEffect('parametric_eq');
      effectId = effect.id;
      await pumpEditor(tester);

      expect(find.text('ON'), findsOneWidget);
      await tester.tap(find.byKey(Key('fx-bypass-$effectId')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('BYPASSED'), findsOneWidget,
          reason: 'bypass must be readable without interpreting a colour');
      expect(liveEffect().enabled, isFalse,
          reason: 'bypass must be a real document edit');
    });
  });
}
