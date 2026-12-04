// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-MED-11: search, sort, filter, rename and remove.
//
// The list logic is a pure function so it can be exercised exhaustively, and the
// destructive operations are asserted against the engine document — a remove
// button that only hides a row is worse than no button at all.
import 'dart:io';

import 'package:dhwoni/screens/browser_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

MediaAssetModel asset(
  String id,
  String name, {
  int frames = 48000,
  bool missing = false,
}) {
  return MediaAssetModel(
    id: id,
    name: name,
    path: '$id.wav',
    frames: frames,
    sampleRate: 48000,
    channels: 2,
    bitDepth: 24,
    durationSec: frames / 48000,
    codec: 'wav',
    peakDb: -6,
    rmsDb: -18,
    missing: missing,
    fileSize: frames * 4,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  group('search, filter and sort', () {
    final assets = [
      asset('a1', 'Kick In'),
      asset('a2', 'Snare Top', frames: 24000),
      asset('a3', 'kick out', frames: 96000),
      asset('a4', 'Room', missing: true),
    ];

    test('an empty query shows everything', () {
      expect(visibleAssets(assets).length, 4);
    });

    test('search is case-insensitive and matches the name', () {
      final hits = visibleAssets(assets, query: 'KICK');
      expect(hits.map((a) => a.id), containsAll(['a1', 'a3']));
      expect(hits.length, 2, reason: 'Room and Snare do not contain "kick"');
    });

    test('search does not match the path', () {
      // Every path ends in .wav; matching paths would make this return all four.
      expect(visibleAssets(assets, query: 'wav').length, 0);
    });

    test('a query with no matches returns an empty list, not everything', () {
      expect(visibleAssets(assets, query: 'zzz'), isEmpty);
    });

    test('surrounding whitespace is ignored', () {
      expect(visibleAssets(assets, query: '  snare  ').length, 1);
    });

    test('the missing filter shows only missing assets', () {
      final hits = visibleAssets(assets, filter: AssetFilter.missing);
      expect(hits.map((a) => a.id), ['a4']);
    });

    test('the in-use filter shows only assets a clip references', () {
      final hits = visibleAssets(
        assets,
        filter: AssetFilter.inUse,
        assetsInUse: {'a2', 'a4'},
      );
      expect(hits.map((a) => a.id).toSet(), {'a2', 'a4'});
    });

    test('search and filter combine', () {
      final hits = visibleAssets(
        assets,
        query: 'k',
        filter: AssetFilter.inUse,
        assetsInUse: {'a1'},
      );
      expect(hits.map((a) => a.id), ['a1']);
    });

    test('sorting by name is case-insensitive', () {
      final sorted = visibleAssets(assets, sort: AssetSort.name);
      final names = sorted.map((a) => a.name.toLowerCase()).toList();
      final expected = [...names]..sort();
      expect(names, expected, reason: 'case must not split the ordering');
    });

    test('sorting by length puts the longest first', () {
      final sorted = visibleAssets(assets, sort: AssetSort.duration);
      expect(sorted.first.id, 'a3', reason: '96000 frames is the longest');
      expect(sorted.last.id, 'a2');
    });

    test('sorting by added time is newest first', () {
      final sorted = visibleAssets(assets, sort: AssetSort.recentlyAdded);
      // Document order is insertion order, so newest is last in the document.
      expect(sorted.first.id, 'a4');
      expect(sorted.last.id, 'a1');
    });

    test('sorting never drops or invents assets', () {
      for (final sort in AssetSort.values) {
        final sorted = visibleAssets(assets, sort: sort);
        expect(sorted.length, assets.length);
        expect(sorted.map((a) => a.id).toSet(),
            assets.map((a) => a.id).toSet());
      }
    });
  });

  group('rename and remove reach the document', () {
    late SessionController controller;

    setUp(() async {
      if (!available) return;
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
      );
      await controller.boot();
      controller.engine.applyEdit({
        'op': 'add_asset',
        'id': 'a1',
        'name': 'First',
        'path': '/tmp/a1.wav',
        'frames': 48000,
        'channels': 2,
        'sample_rate': 48000,
      });
      controller.engine.applyEdit({
        'op': 'add_asset',
        'id': 'a2',
        'name': 'Second',
        'path': '/tmp/a2.wav',
        'frames': 48000,
        'channels': 2,
        'sample_rate': 48000,
      });
      controller.syncProject();
    });

    tearDown(() => controller.dispose());

    test('renaming an asset changes the document', () async {
      if (!available) return;
      await controller.renameAsset('a1', 'Renamed');
      final asset = controller.engine
          .project()
          .assets
          .firstWhere((a) => a.id == 'a1');
      expect(asset.name, 'Renamed');
    });

    test('an empty name is refused and the old name survives', () async {
      if (!available) return;
      await controller.renameAsset('a1', '   ');
      final asset = controller.engine
          .project()
          .assets
          .firstWhere((a) => a.id == 'a1');
      expect(asset.name, 'First', reason: 'a blank name must not blank the asset');
      expect(controller.timelineBanner, contains('name is required'));
    });

    test('renaming trims surrounding whitespace', () async {
      if (!available) return;
      await controller.renameAsset('a1', '  Padded  ');
      expect(
        controller.engine.project().assets.firstWhere((a) => a.id == 'a1').name,
        'Padded',
      );
    });

    test('removing an unused asset removes it from the document', () async {
      if (!available) return;
      expect(await controller.removeAsset('a2'), isTrue);
      final ids = controller.engine.project().assets.map((a) => a.id);
      expect(ids, ['a1']);
    });

    test('an asset used by a clip is refused, and the reason names the track',
        () async {
      if (!available) return;
      controller.engine.applyEdit({
        'op': 'add_clip',
        'track_id': 'trk_dx',
        'asset_id': 'a1',
        'start': 0,
        'duration': 48000,
      });
      controller.syncProject();

      expect(await controller.removeAsset('a1'), isFalse);
      expect(controller.engine.project().assets.map((a) => a.id), contains('a1'),
          reason: 'a refused remove must not touch the document');
      expect(controller.timelineBanner, contains('Used by'));
      // Naming the track makes the message actionable.
      final trackName = controller.project!.tracks.first.name;
      expect(controller.timelineBanner, contains(trackName));
    });

    test('remove is undoable', () async {
      if (!available) return;
      expect(await controller.removeAsset('a2'), isTrue);
      controller.engine.undo();
      controller.syncProject();
      expect(controller.engine.project().assets.map((a) => a.id), contains('a2'));
    });
  });

  group('the browser exposes the controls', () {
    late SessionController controller;

    setUp(() async {
      if (!available) return;
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
      );
      await controller.boot();
      for (final spec in [
        ['a1', 'Kick'],
        ['a2', 'Snare'],
      ]) {
        controller.engine.applyEdit({
          'op': 'add_asset',
          'id': spec[0],
          'name': spec[1],
          'path': '/tmp/${spec[0]}.wav',
          'frames': 48000,
          'channels': 2,
          'sample_rate': 48000,
        });
      }
      controller.syncProject();
    });

    tearDown(() => controller.dispose());

    testWidgets('typing narrows the list', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller))),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Kick'), findsOneWidget);
      expect(find.text('Snare'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('asset-search')), 'kick');
      await tester.pump();

      expect(find.text('Kick'), findsOneWidget);
      expect(find.text('Snare'), findsNothing,
          reason: 'the search must actually filter the rendered list');
    });

    testWidgets('a search with no matches says so', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller))),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.enterText(find.byKey(const Key('asset-search')), 'zzz');
      await tester.pump();

      expect(find.byKey(const Key('asset-no-matches')), findsOneWidget);
    });

    testWidgets('the filter control cycles through the filters',
        (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller))),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('ALL'), findsOneWidget);
      await tester.tap(find.byKey(const Key('asset-filter')));
      await tester.pump();
      expect(find.text('MISSING'), findsOneWidget);
      // Nothing is missing, so the list empties rather than showing everything.
      expect(find.text('Kick'), findsNothing);

      await tester.tap(find.byKey(const Key('asset-filter')));
      await tester.pump();
      expect(find.text('IN USE'), findsOneWidget);
    });

    testWidgets('rename and remove are offered per asset', (tester) async {
      if (!available) return;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller))),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('asset-rename-a1')), findsOneWidget);
      expect(find.byKey(const Key('asset-remove-a1')), findsOneWidget);
    });
  });
}
