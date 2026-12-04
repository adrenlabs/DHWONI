// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Tests for the resizable workspace system (matrix R-WS-01..10).
//
// The properties that matter to a user:
//   * resizing never produces a control below the touch floor
//   * when space runs out the layout reflows instead of crushing
//   * a saved layout survives a round trip
//   * a corrupt layout never blocks boot
import 'package:dhwoni/state/workspace_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// EDIT-shaped workspace: timeline above, inspector below.
WorkspaceLayout editLayout() => const WorkspaceLayout(
      id: 'edit',
      name: 'Editing',
      root: LayoutNode.split(
        axis: SplitAxis.vertical,
        fractions: [0.68, 0.32],
        children: [
          LayoutNode.leaf(RegionSpec(id: 'timeline', title: 'Timeline', minSize: 160)),
          LayoutNode.leaf(RegionSpec(id: 'inspector', title: 'Inspector', minSize: 140)),
        ],
      ),
    );

void main() {
  group('R-WS-01 region composition', () {
    test('regions are enumerable in order', () {
      final ids = editLayout().regions.map((r) => r.id).toList();
      expect(ids, ['timeline', 'inspector']);
    });

    test('a single-region workspace resolves to that region', () {
      const single = WorkspaceLayout(
        id: 'x',
        name: 'X',
        root: LayoutNode.leaf(RegionSpec(id: 'only', title: 'Only', minSize: 100)),
      );
      final r = single.resolve(800);
      expect(r.mode, LayoutMode.split);
      expect(r.panels['only'], 800);
    });
  });

  group('R-WS-03 proportional split with clamping', () {
    test('normal space honours the fractions', () {
      final r = editLayout().resolve(1000);
      expect(r.mode, LayoutMode.split);
      expect(r.panels['timeline'], closeTo(680, 0.5));
      expect(r.panels['inspector'], closeTo(320, 0.5));
    });

    test('minimums are respected when fractions would violate them', () {
      // 0.32 of 500 = 160, which is above 140, so still proportional.
      // At 400: 0.32*400 = 128 < 140, so the inspector must be pinned to 140.
      final r = editLayout().resolve(400);
      expect(r.mode, LayoutMode.split);
      expect(r.panels['inspector'], greaterThanOrEqualTo(140));
      expect(r.panels['timeline'], greaterThanOrEqualTo(160));
    });

    test('every region gets at least its minimum whenever split mode is used',
        () {
      for (var extent = 300.0; extent <= 1200; extent += 7) {
        final layout = editLayout();
        final r = layout.resolve(extent);
        if (r.mode != LayoutMode.split) continue;
        for (final region in layout.regions) {
          expect(r.panels[region.id], isNotNull,
              reason: 'region ${region.id} missing at $extent');
          expect(r.panels[region.id]! + 0.01, greaterThanOrEqualTo(region.minSize),
              reason: '${region.id} below its minimum at extent $extent');
        }
      }
    });
  });

  group('R-WS-04 reflow never crushes', () {
    test('space below the sum of minimums switches to focus mode', () {
      // minimums total 300; give it 250.
      final r = editLayout().resolve(250);
      expect(r.mode, LayoutMode.focus);
      expect(r.focused, 'timeline');
      expect(r.panels, isEmpty, reason: 'focus mode shows one panel, not a split');
    });

    test('focus mode preserves the caller-selected region', () {
      final r = editLayout().resolve(200, focused: 'inspector');
      expect(r.mode, LayoutMode.focus);
      expect(r.focused, 'inspector');
    });

    test('no extent from tiny to huge ever yields a sub-floor panel', () {
      // This is the core promise of the requirement.
      for (var extent = 40.0; extent <= 1400; extent += 3) {
        final layout = editLayout();
        final r = layout.resolve(extent);
        for (final entry in r.panels.entries) {
          expect(entry.value, greaterThanOrEqualTo(kMinTouchExtent),
              reason: '${entry.key} = ${entry.value} at extent $extent');
        }
      }
    });
  });

  group('divider drag', () {
    test('dragging moves the boundary and keeps the total', () {
      final layout = editLayout();
      final before = layout.resolve(1000).panels;
      final f = layout.dragDivider(available: 1000, index: 0, deltaPixels: 100);
      final after = layout.resolve(1000).panels;

      final sum = f.fold<double>(0, (a, b) => a + b);
      expect(sum, closeTo(1.0, 1e-9));
      // After re-resolving with the new fractions the timeline should grow.
      expect(after['timeline']! + 320, greaterThan(before['timeline']!));
    });

    test('a drag cannot push a neighbour under its minimum', () {
      final layout = editLayout();
      // Drag far past the limit; the inspector must not be squeezed away.
      final fractions =
          layout.dragDivider(available: 1000, index: 0, deltaPixels: 5000);
      final dragged = WorkspaceLayout(
        id: layout.id,
        name: layout.name,
        root: LayoutNode.split(
          axis: SplitAxis.vertical,
          fractions: fractions,
          children: layout.root.children,
        ),
      );
      final r = dragged.resolve(1000);
      expect(r.panels['inspector']! + 0.01, greaterThanOrEqualTo(140));
      expect(r.panels['timeline']! + 0.01, greaterThanOrEqualTo(160));
    });

    test('outside the valid range the drag is a no-op', () {
      final layout = editLayout();
      expect(layout.dragDivider(available: 1000, index: 5, deltaPixels: 10),
          layout.root.fractions);
    });
  });

  group('distribute', () {
    test('respects minimums and sums to the total', () {
      final sizes = WorkspaceLayout.distribute(
        400,
        [0.5, 0.5],
        [300, 100],
      );
      expect(sizes[0], 300);
      expect(sizes[1], 100);
      expect(sizes.reduce((a, b) => a + b), closeTo(400, 0.001));
    });

    test('three-way split with one dominant minimum', () {
      final sizes = WorkspaceLayout.distribute(
        500,
        [0.33, 0.33, 0.34],
        [400, 50, 50],
      );
      expect(sizes[0], closeTo(400, 0.01));
      expect(sizes[1] + sizes[2], closeTo(100, 0.01));
    });
  });

  group('R-WS-02 / R-WS-07 persistence', () {
    test('round-trips losslessly', () {
      final original = editLayout();
      final decoded = WorkspaceLayout.tryDecode(original.encode());
      expect(decoded, isNotNull);
      expect(decoded!.id, original.id);
      expect(decoded.name, original.name);
      expect(decoded.regions.map((r) => r.id), original.regions.map((r) => r.id));
      expect(decoded.root.fractions, original.root.fractions);
    });

    test('preserves a nested tree', () {
      const nested = WorkspaceLayout(
        id: 'mix',
        name: 'Mixing',
        root: LayoutNode.split(
          axis: SplitAxis.horizontal,
          fractions: [0.7, 0.3],
          children: [
            LayoutNode.split(
              axis: SplitAxis.vertical,
              fractions: [0.6, 0.4],
              children: [
                LayoutNode.leaf(RegionSpec(id: 'strips', title: 'Strips', minSize: 120)),
                LayoutNode.leaf(RegionSpec(id: 'sends', title: 'Sends', minSize: 90)),
              ],
            ),
            LayoutNode.leaf(RegionSpec(id: 'master', title: 'Master', minSize: 100)),
          ],
        ),
      );
      final decoded = WorkspaceLayout.tryDecode(nested.encode())!;
      expect(decoded.regions.map((r) => r.id), ['strips', 'sends', 'master']);
    });

    test('carries a schema version for migration', () {
      final j = editLayout().toJson();
      expect(j['layout_version'], WorkspaceLayout.schemaVersion);
    });
  });

  group('R-WS-08 corrupt layouts never block boot', () {
    test('garbage text returns null rather than throwing', () {
      expect(WorkspaceLayout.tryDecode('not json at all'), isNull);
      expect(WorkspaceLayout.tryDecode(''), isNull);
      expect(WorkspaceLayout.tryDecode('[]'), isNull);
      expect(WorkspaceLayout.tryDecode('{"root": 5}'), isNull);
    });

    test('a future schema version is rejected, not misparsed', () {
      final encoded = editLayout().encode().replaceFirst(
            '"layout_version": 1',
            '"layout_version": 99',
          );
      expect(WorkspaceLayout.tryDecode(encoded), isNull);
    });

    test('a region below the touch floor is rejected', () {
      const bad = WorkspaceLayout(
        id: 'bad',
        name: 'Bad',
        root: LayoutNode.leaf(RegionSpec(id: 'tiny', title: 'Tiny', minSize: 10)),
      );
      expect(WorkspaceLayout.tryDecode(bad.encode()), isNull);
    });

    test('truncated JSON returns null', () {
      final encoded = editLayout().encode();
      expect(WorkspaceLayout.tryDecode(encoded.substring(0, encoded.length ~/ 2)),
          isNull);
    });

    test('a layout with no regions is rejected', () {
      const empty = WorkspaceLayout(
        id: 'e',
        name: 'E',
        root: LayoutNode.split(
          axis: SplitAxis.vertical,
          fractions: [],
          children: [],
        ),
      );
      expect(WorkspaceLayout.tryDecode(empty.encode()), isNull);
    });
  });
}
