// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Widget-level proof of R-WS-03 (drag) and R-WS-04 (reflow) at real phone sizes.
// The model tests prove the maths; these prove the widget honours it.
import 'package:dhwoni/state/workspace_layout.dart';
import 'package:dhwoni/widgets/workspace_split.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkspaceLayout editLayout() => const WorkspaceLayout(
      id: 'edit',
      name: 'Editing',
      root: LayoutNode.split(
        axis: SplitAxis.vertical,
        fractions: [0.68, 0.32],
        children: [
          LayoutNode.leaf(
              RegionSpec(id: 'timeline', title: 'Timeline', minSize: 160)),
          LayoutNode.leaf(
              RegionSpec(id: 'inspector', title: 'Inspector', minSize: 140)),
        ],
      ),
    );

Widget host(WorkspaceLayout layout, {Size size = const Size(390, 844)}) =>
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: size.width,
          height: size.height,
          child: WorkspaceSplit(
            layout: layout,
            builder: (context, region, extent) => SizedBox.expand(
              child: Container(
                key: Key('region-${region.id}'),
                color: Colors.black12,
                child: Text('${region.id}:${extent.toStringAsFixed(0)}'),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  group('split rendering', () {
    testWidgets('both regions render on a typical phone', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(editLayout()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('region-timeline')), findsOneWidget);
      expect(find.byKey(const Key('region-inspector')), findsOneWidget);
    });

    testWidgets('the divider has a touch target at least 44 lp tall',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(editLayout()));
      await tester.pumpAndSettle();

      // The handle is the only GestureDetector-sized 44 box between panels.
      final handles = tester
          .widgetList<SizedBox>(find.byType(SizedBox))
          .where((b) =>
              b.height == kMinTouchExtent || b.width == kMinTouchExtent)
          .toList();
      expect(handles, isNotEmpty,
          reason: 'split divider must expose a >=44 lp hit region');
    });

    testWidgets('dragging the divider moves real pixels between regions',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              height: 844,
              child: WorkspaceSplit(
                layout: editLayout(),
                builder: (c, r, e) => SizedBox.expand(
                  child: Container(
                    key: Key('region-${r.id}'),
                    color: Colors.black12,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final beforeTimeline = tester.getSize(
        find.byKey(const Key('region-timeline')),
      ).height;
      final beforeInspector = tester.getSize(
        find.byKey(const Key('region-inspector')),
      ).height;

      // Drag the divider down by 100 lp. The handle is the widget directly
      // between the two region bodies, so locate it by geometry rather than by
      // type: MouseRegion is too generic to target reliably.
      final dividerY = tester.getBottomLeft(find.byKey(const Key('region-timeline'))).dy;
      await tester.dragFrom(
        Offset(195, dividerY + kMinTouchExtent / 2),
        const Offset(0, 100),
      );
      await tester.pumpAndSettle();

      final afterTimeline = tester.getSize(
        find.byKey(const Key('region-timeline')),
      ).height;
      final afterInspector = tester.getSize(
        find.byKey(const Key('region-inspector')),
      ).height;

      // The timeline must grow and the inspector must shrink by the same amount.
      expect(afterTimeline, greaterThan(beforeTimeline),
          reason: 'dragging down must enlarge the upper region');
      expect(afterInspector, lessThan(beforeInspector),
          reason: 'dragging down must shrink the lower region');
      expect(afterTimeline - beforeTimeline,
          closeTo(beforeInspector - afterInspector, 1.0));
    });
  });

  group('focus mode on a short viewport', () {
    testWidgets('tall-but-short screen shows the focus switcher, not a split',
        (tester) async {
      // 250 lp cannot satisfy 160 + 140 minimums.
      tester.view.physicalSize = const Size(390, 250);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(editLayout(), size: const Size(390, 250)));
      await tester.pumpAndSettle();

      expect(find.text('FOCUS'), findsOneWidget,
          reason: 'must reflow rather than crush both panels');
      // Only one region body is mounted at a time.
      final bodies = [
        find.byKey(const Key('region-timeline')),
        find.byKey(const Key('region-inspector')),
      ].where((f) => tester.any(f)).toList();
      expect(bodies.length, 1);
    });

    testWidgets('the switcher lets the user reach the other region',
        (tester) async {
      tester.view.physicalSize = const Size(390, 250);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(editLayout(), size: const Size(390, 250)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('region-timeline')), findsOneWidget);
      await tester.tap(find.text('INSPECTOR'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('region-inspector')), findsOneWidget);
    });
  });
}
