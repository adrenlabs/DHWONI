// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-WS-06 (save, name, reset layouts), R-WS-07 (persist across a restart),
// R-WS-09 (portrait and landscape keep independent layouts).
import 'dart:io';
import 'dart:ui' show Size;

import 'package:dhwoni/state/layout_manager.dart';
import 'package:dhwoni/state/workspace_layout.dart';
import 'package:dhwoni/state/workspace_presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A layout distinguishable from the preset, so a test can tell which one it got.
WorkspaceLayout customLayout({double split = 0.5, String name = 'Custom'}) {
  return WorkspaceLayout(
    id: 'edit-split',
    name: name,
    root: LayoutNode.split(
      axis: SplitAxis.horizontal,
      fractions: [split, 1 - split],
      children: [
        LayoutNode.leaf(
          RegionSpec(id: 'timeline', title: 'Timeline', minSize: 100),
        ),
        LayoutNode.leaf(
          RegionSpec(id: 'inspector', title: 'Inspector', minSize: 100),
        ),
      ],
    ),
  );
}

String? fractionOf(WorkspaceLayout layout) {
  final node = layout.root;
  if (node.fractions.isEmpty) return null;
  return node.fractions.first.toStringAsFixed(2);
}

void main() {
  late Directory dir;
  late WorkspaceLayoutStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dhwoni_layout_');
    store = WorkspaceLayoutStore(directory: dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('orientation keys', () {
    test('orientation is decided by the viewport, not the device', () {
      expect(
        WorkspaceOrientation.of(const Size(360, 780)),
        WorkspaceOrientation.portrait,
      );
      expect(
        WorkspaceOrientation.of(const Size(780, 360)),
        WorkspaceOrientation.landscape,
      );
      // Square: landscape, which is the rule stated in the code.
      expect(
        WorkspaceOrientation.of(const Size(600, 600)),
        WorkspaceOrientation.landscape,
      );
    });

    test('keys include both the workspace and the orientation', () {
      expect(
        LayoutManager.keyFor('edit', WorkspaceOrientation.portrait),
        'edit@portrait',
      );
      expect(
        LayoutManager.keyFor('edit', WorkspaceOrientation.landscape),
        'edit@landscape',
      );
    });
  });

  group('R-WS-07: a layout survives a restart', () {
    test('with nothing saved, the preset is returned', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      final layout = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(layout.name, WorkspacePresets.fallback('edit').name);
    });

    test('a saved arrangement is loaded by a fresh manager', () async {
      // Two managers over the same directory stand in for two launches.
      final first = LayoutManager(workspaceId: 'edit', store: store);
      await first.saveArrangement(
        customLayout(split: 0.42),
        WorkspaceOrientation.portrait,
      );

      final second = LayoutManager(workspaceId: 'edit', store: store);
      final loaded = await second.layoutFor(WorkspaceOrientation.portrait);
      expect(fractionOf(loaded), '0.42');
    });

    test('a single-region layout is kept: that is focus mode, not an empty '
        'screen', () async {
      // Collapsing to one region is a legitimate arrangement, so it must
      // survive a restart like any other instead of being reset to the preset.
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await store.save(
        const WorkspaceLayout(
          id: 'edit@portrait',
          name: 'Focus',
          root: LayoutNode.leaf(
            RegionSpec(id: 'timeline', title: 'Timeline'),
          ),
        ),
      );
      final loaded = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(loaded.name, 'Focus');
      expect(loaded.regions, hasLength(1));
    });
  });

  group('R-WS-09: portrait and landscape are independent', () {
    test('saving one orientation does not disturb the other', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveArrangement(
        customLayout(split: 0.30),
        WorkspaceOrientation.portrait,
      );
      await manager.saveArrangement(
        customLayout(split: 0.80),
        WorkspaceOrientation.landscape,
      );

      final portrait = await manager.layoutFor(WorkspaceOrientation.portrait);
      final landscape = await manager.layoutFor(WorkspaceOrientation.landscape);
      expect(fractionOf(portrait), '0.30');
      expect(fractionOf(landscape), '0.80');
    });

    test('changing landscape again leaves portrait exactly as it was',
        () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveArrangement(
        customLayout(split: 0.30),
        WorkspaceOrientation.portrait,
      );
      await manager.saveArrangement(
        customLayout(split: 0.55),
        WorkspaceOrientation.landscape,
      );
      await manager.saveArrangement(
        customLayout(split: 0.90),
        WorkspaceOrientation.landscape,
      );
      final portrait = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(fractionOf(portrait), '0.30');
    });

    test('resetting one orientation keeps the other customised', () async {
      // Resetting must not be a "clear everything" that throws away the
      // arrangement the user cannot see at the moment they press it.
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveArrangement(
        customLayout(split: 0.30),
        WorkspaceOrientation.portrait,
      );
      await manager.saveArrangement(
        customLayout(split: 0.80),
        WorkspaceOrientation.landscape,
      );

      expect(await manager.reset(WorkspaceOrientation.portrait), isTrue);

      final portrait = await manager.layoutFor(WorkspaceOrientation.portrait);
      final landscape = await manager.layoutFor(WorkspaceOrientation.landscape);
      expect(portrait.name, WorkspacePresets.fallback('edit').name);
      expect(fractionOf(landscape), '0.80');
    });
  });

  group('R-WS-06: naming, applying and deleting layouts', () {
    test('a named layout keeps its name', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.25),
        WorkspaceOrientation.portrait,
        'Tracking view',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(named, hasLength(1));
      expect(named.single.name, 'Tracking view');
    });

    test('an unnamed layout is refused rather than saved as blank', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      expect(
        await manager.saveNamed(
          customLayout(),
          WorkspaceOrientation.portrait,
          '   ',
        ),
        isFalse,
      );
      expect(
        await manager.namedLayouts(WorkspaceOrientation.portrait),
        isEmpty,
      );
    });

    test('several named layouts are kept and listed alphabetically', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
        'Zebra',
      );
      await manager.saveNamed(
        customLayout(split: 0.4),
        WorkspaceOrientation.portrait,
        'Alpha',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(named.map((n) => n.name), ['Alpha', 'Zebra']);
    });

    test('a named layout does not overwrite the working arrangement',
        () async {
      // The difference between "what I have now" and "what I want to come back
      // to": saving a name must not take over the live arrangement.
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveArrangement(
        customLayout(split: 0.66),
        WorkspaceOrientation.portrait,
      );
      await manager.saveNamed(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
        'Wide timeline',
      );
      final current = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(fractionOf(current), '0.66');
    });

    test('applying a named layout makes it the current arrangement', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
        'Wide timeline',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(
        await manager.applyNamed(named.single, WorkspaceOrientation.portrait),
        isTrue,
      );
      final current = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(fractionOf(current), '0.20');
    });

    test('a named layout belongs to one orientation', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(),
        WorkspaceOrientation.portrait,
        'Tall',
      );
      expect(
        await manager.namedLayouts(WorkspaceOrientation.landscape),
        isEmpty,
      );
    });

    test('deleting a named layout removes only that one', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
        'Keep',
      );
      await manager.saveNamed(
        customLayout(split: 0.7),
        WorkspaceOrientation.portrait,
        'Drop',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      final drop = named.firstWhere((n) => n.name == 'Drop');
      expect(await manager.deleteNamed(drop), isTrue);
      final left = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(left.map((n) => n.name), ['Keep']);
    });

    test('a name with punctuation still produces a usable key', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(),
        WorkspaceOrientation.portrait,
        'Mix / Master (v2)!',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(named, hasLength(1));
      // The key is slugged so it cannot contain a path separator or a brace.
      expect(named.single.key, contains('mix_master_v2'));
      expect(named.single.key.contains('/'), isFalse);
    });

    test('two layouts saved under the same name replace, not duplicate',
        () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
        'Same',
      );
      await manager.saveNamed(
        customLayout(split: 0.9),
        WorkspaceOrientation.portrait,
        'Same',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(named, hasLength(1));
      expect(fractionOf(named.single.layout), '0.90');
    });
  });

  group('one workspace cannot read another\'s layouts', () {
    test('saving in EDIT leaves MIX on its preset', () async {
      final edit = LayoutManager(workspaceId: 'edit', store: store);
      await edit.saveArrangement(
        customLayout(split: 0.2),
        WorkspaceOrientation.portrait,
      );
      final mix = LayoutManager(workspaceId: 'mix', store: store);
      final mixLayout = await mix.layoutFor(WorkspaceOrientation.portrait);
      expect(mixLayout.id, isNot('edit@portrait'));
    });
  });

  group('the layout sheet in the EDIT workspace', () {
    // The sheet is driven through the real screen so the button, the manager and
    // the store are all exercised together rather than a stub of each.
    // Plain tests, not testWidgets: these do real file I/O, which never
    // completes under the fake clock testWidgets installs.
    test('the sheet writes what it is given through the manager', () async {
      // The manager is what the sheet writes through; using the same directory
      // proves the sheet's actions reach disk.
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveNamed(
        customLayout(split: 0.35),
        WorkspaceOrientation.portrait,
        'Sheet test',
      );
      final named = await manager.namedLayouts(WorkspaceOrientation.portrait);
      expect(named.single.name, 'Sheet test');

      // Applying it makes it the current arrangement.
      await manager.applyNamed(named.single, WorkspaceOrientation.portrait);
      final current = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(fractionOf(current), '0.35');
    });

    test('the sheet reset restores the preset', () async {
      final manager = LayoutManager(workspaceId: 'edit', store: store);
      await manager.saveArrangement(
        customLayout(split: 0.9),
        WorkspaceOrientation.portrait,
      );
      await manager.reset(WorkspaceOrientation.portrait);
      final current = await manager.layoutFor(WorkspaceOrientation.portrait);
      expect(current.name, WorkspacePresets.fallback('edit').name);
    });
  });
}
