// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Presets and the persisted layout store (R-WS-05/06/07/08/09).
import 'dart:io';

import 'package:dhwoni/state/workspace_layout.dart';
import 'package:dhwoni/state/workspace_presets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('R-WS-05 presets', () {
    test('every workspace has a preset', () {
      expect(WorkspacePresets.all.map((p) => p.id).toSet(),
          {'edit', 'mix', 'fx', 'media', 'set'});
    });

    test('every preset region meets the touch floor', () {
      for (final preset in WorkspacePresets.all) {
        for (final region in preset.regions) {
          expect(region.minSize, greaterThanOrEqualTo(44),
              reason: '${preset.id}/${region.id} minSize ${region.minSize}');
        }
      }
    });

    test('every preset survives an encode/decode round trip', () {
      for (final preset in WorkspacePresets.all) {
        final decoded = WorkspaceLayout.tryDecode(preset.encode());
        expect(decoded, isNotNull, reason: 'preset ${preset.id} not decodable');
        expect(decoded!.regions.length, preset.regions.length);
      }
    });

    test('every preset splits on a 360x640 phone without reflowing', () {
      // The point of a preset is that it is usable before customisation.
      for (final preset in WorkspacePresets.all) {
        // 640 minus status/transport chrome; use the vertical axis.
        final r = preset.resolve(560);
        expect(r.mode, LayoutMode.split,
            reason: 'preset ${preset.id} must not require focus mode on a '
                'small phone');
      }
    });

    test('fallback always returns a usable preset', () {
      expect(WorkspacePresets.fallback('nonexistent').id, 'edit');
      expect(WorkspacePresets.byId('mix')!.id, 'mix');
    });
  });

  group('layout store', () {
    late Directory dir;
    late WorkspaceLayoutStore store;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dhwoni_ws_store');
      store = WorkspaceLayoutStore(directory: dir);
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('saves and reloads a customised layout', () async {
      final custom = WorkspaceLayout(
        id: 'edit',
        name: 'EDIT',
        root: LayoutNode.split(
          axis: SplitAxis.vertical,
          fractions: const [0.5, 0.5],
          children: [
            LayoutNode.leaf(
                const RegionSpec(id: 'timeline', title: 'Timeline', minSize: 160)),
            LayoutNode.leaf(
                const RegionSpec(id: 'inspector', title: 'Inspector', minSize: 140)),
          ],
        ),
      );

      expect(await store.save(custom), isTrue);
      final loaded = await store.load();
      expect(loaded.containsKey('edit'), isTrue);
      expect(loaded['edit']!.root.fractions, [0.5, 0.5]);
    });

    test('saving one workspace does not drop another', () async {
      final a = WorkspaceLayout(
        id: 'edit',
        name: 'EDIT',
        root: LayoutNode.leaf(const RegionSpec(id: 'a', title: 'A', minSize: 100)),
      );
      final b = WorkspaceLayout(
        id: 'mix',
        name: 'MIX',
        root: LayoutNode.leaf(const RegionSpec(id: 'b', title: 'B', minSize: 100)),
      );
      await store.save(a);
      await store.save(b);
      final loaded = await store.load();
      expect(loaded.keys.toSet(), {'edit', 'mix'});
    });

    test('reset removes the override so the preset applies again', () async {
      final custom = WorkspaceLayout(
        id: 'edit',
        name: 'EDIT',
        root: LayoutNode.leaf(
            const RegionSpec(id: 'timeline', title: 'T', minSize: 160)),
      );
      await store.save(custom);
      expect((await store.load()).containsKey('edit'), isTrue);

      expect(await store.reset('edit'), isTrue);
      expect((await store.load()).containsKey('edit'), isFalse);
    });

    test('a missing store file yields an empty map, not an error', () async {
      expect(await store.load(), isEmpty);
    });

    test('a corrupt store file yields an empty map so boot proceeds',
        () async {
      final file = File('${dir.path}/workspace_layouts.json');
      await file.writeAsString('{{{ not json');
      expect(await store.load(), isEmpty);
    });

    test('one corrupt entry does not discard the others', () async {
      final good = WorkspaceLayout(
        id: 'mix',
        name: 'MIX',
        root: LayoutNode.leaf(const RegionSpec(id: 'b', title: 'B', minSize: 100)),
      );
      await store.save(good);

      // Append a broken entry alongside the good one.
      final file = File('${dir.path}/workspace_layouts.json');
      final text = await file.readAsString();
      await file.writeAsString(
        text.replaceFirst('{', '{\n  "broken": {"layout_version": 1,'),
      );

      final loaded = await store.load();
      expect(loaded.containsKey('mix'), isTrue,
          reason: 'a bad sibling entry must not lose the good layout');
    });
  });
}
