// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Renders a resizable workspace and its drag handles (matrix R-WS-01/03/04).
//
// The handle is deliberately *thin visually but large in hit area*: the design
// system asks for 44+ logical pixels of touch target while a 44 px visual gutter
// between panels on a phone would waste most of the screen. So the drawn divider
// is 1–2 px and the gesture region around it is 44 px, centred on the line.
import 'package:flutter/material.dart';

import '../state/workspace_layout.dart';
import '../theme/tokens.dart';

class WorkspaceSplit extends StatefulWidget {
  const WorkspaceSplit({
    super.key,
    required this.layout,
    required this.builder,
    this.onLayoutChanged,
    this.focusRegion,
  });

  final WorkspaceLayout layout;

  /// Builds the content for a region given its resolved extent.
  final Widget Function(BuildContext context, RegionSpec region, double extent)
      builder;

  /// Fired after a divider drag settles, so the caller can persist it.
  final ValueChanged<WorkspaceLayout>? onLayoutChanged;

  /// Which region to show when the available space forces focus mode.
  final String? focusRegion;

  @override
  State<WorkspaceSplit> createState() => _WorkspaceSplitState();
}

class _WorkspaceSplitState extends State<WorkspaceSplit> {
  late WorkspaceLayout _layout = widget.layout;
  String? _activeFocus;

  @override
  void didUpdateWidget(covariant WorkspaceSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layout != widget.layout) _layout = widget.layout;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final vertical = _layout.root.axis == SplitAxis.vertical;
        final available = vertical ? constraints.maxHeight : constraints.maxWidth;

        // Dividers consume real space. Resolving against the full extent would
        // overflow by (children - 1) * handle size, so subtract them first —
        // this is exactly the kind of arithmetic that produces a one-pixel
        // overflow the user sees as a clipped panel.
        final dividers = (_layout.root.children.length - 1).clamp(0, 999);
        final extent = available - dividers * kMinTouchExtent;
        final result = _layout.resolve(extent, focused: _activeFocus ?? widget.focusRegion);

        if (result.mode == LayoutMode.focus) {
          return _buildFocus(context, result, vertical);
        }
        return _buildSplit(context, result, vertical, extent);
      },
    );
  }

  /// Focus mode: one region fills the space, with a small switcher so the user
  /// is never trapped in a panel they cannot leave.
  Widget _buildFocus(
      BuildContext context, LayoutResult result, bool vertical) {
    final regions = _layout.regions.toList();
    final focusedId = result.focused ?? regions.first.id;
    final region = regions.firstWhere(
      (r) => r.id == focusedId,
      orElse: () => regions.first,
    );

    return Column(
      children: [
        if (regions.length > 1)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.sm,
              vertical: 2,
            ),
            color: DwhColors.background,
            child: Row(
              children: [
                for (final r in regions)
                  Padding(
                    padding: const EdgeInsets.only(right: DwhSpacing.xs),
                    child: _RegionChip(
                      label: r.title,
                      selected: r.id == focusedId,
                      onTap: () => setState(() => _activeFocus = r.id),
                    ),
                  ),
                const Spacer(),
                Text(
                  'FOCUS',
                  style: DwhTypography.labelMd.copyWith(
                    fontSize: 9,
                    color: DwhColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        Expanded(child: widget.builder(context, region, 0)),
      ],
    );
  }

  Widget _buildSplit(
    BuildContext context,
    LayoutResult result,
    bool vertical,
    double extent,
  ) {
    final children = _layout.root.children;
    final parts = <Widget>[];

    for (var i = 0; i < children.length; i++) {
      final node = children[i];
      final leaf = node.region;
      final size = leaf != null
          ? (result.panels[leaf.id] ?? leaf.minSize)
          : (result.panels.values.isEmpty
              ? extent / children.length
              : extent / children.length);

      parts.add(
        SizedBox(
          height: vertical ? size : null,
          width: vertical ? null : size,
          child: leaf != null
              ? widget.builder(context, leaf, size)
              // Nested splits render themselves.
              : WorkspaceSplit(
                  layout: WorkspaceLayout(
                    id: _layout.id,
                    name: _layout.name,
                    root: node,
                  ),
                  builder: widget.builder,
                  onLayoutChanged: widget.onLayoutChanged,
                  focusRegion: widget.focusRegion,
                ),
        ),
      );

      if (i < children.length - 1) {
        parts.add(
          _SplitHandle(
            vertical: vertical,
            onDrag: (delta) => _onDrag(i, delta, extent, vertical),
          ),
        );
      }
    }

    return vertical
        ? Column(children: parts)
        : Row(children: parts);
  }

  void _onDrag(int index, double delta, double extent, bool vertical) {
    final next = _layout.dragDivider(
      available: extent,
      index: index,
      deltaPixels: delta,
    );
    if (identical(next, _layout.root.fractions)) return;
    setState(() {
      _layout = WorkspaceLayout(
        id: _layout.id,
        name: _layout.name,
        root: LayoutNode.split(
          axis: _layout.root.axis,
          fractions: next,
          children: _layout.root.children,
        ),
      );
    });
    widget.onLayoutChanged?.call(_layout);
  }
}

/// A divider whose hit region is much larger than its painted line.
class _SplitHandle extends StatefulWidget {
  const _SplitHandle({required this.vertical, required this.onDrag});

  final bool vertical;
  final ValueChanged<double> onDrag;

  @override
  State<_SplitHandle> createState() => _SplitHandleState();
}

class _SplitHandleState extends State<_SplitHandle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    // A gesture-area of kMinTouchExtent centred on a hairline.
    final line = Container(
      height: widget.vertical ? 2 : double.infinity,
      width: widget.vertical ? double.infinity : 2,
      color: _hover ? DwhColors.primaryBlue : DwhColors.graphite,
    );

    return MouseRegion(
      cursor: widget.vertical
          ? SystemMouseCursors.resizeRow
          : SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate:
            widget.vertical ? (d) => widget.onDrag(d.delta.dy) : null,
        onHorizontalDragUpdate:
            widget.vertical ? null : (d) => widget.onDrag(d.delta.dx),
        child: SizedBox(
          height: widget.vertical ? kMinTouchExtent : double.infinity,
          width: widget.vertical ? double.infinity : kMinTouchExtent,
          child: Center(child: line),
        ),
      ),
    );
  }
}

class _RegionChip extends StatelessWidget {
  const _RegionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinTouchExtent),
        padding: const EdgeInsets.symmetric(
          horizontal: DwhSpacing.sm,
          vertical: DwhSpacing.xs,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? DwhColors.primaryBlue : DwhColors.steel,
          borderRadius: BorderRadius.circular(DwhRadius.sm),
        ),
        child: Text(
          label.toUpperCase(),
          style: DwhTypography.labelMd.copyWith(
            fontSize: 9,
            color: selected ? DwhColors.onPrimary : DwhColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
