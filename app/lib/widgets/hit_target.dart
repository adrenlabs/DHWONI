// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-08: at least 44-48 lp of touch target, whatever the drawn size.
//
// The console's whole appeal is dense hardware: a 16 lp toggle, a 10 lp
// indicator, a 32 lp key. On a phone those are the right *visual* sizes and the
// wrong *touch* sizes — the DS says so explicitly, and permits a small control
// to have a larger invisible hit region.
//
// So the rule is: draw small, hit big. This widget does the second half. It
// keeps the child's painted size untouched and expands only the area that
// responds, by a negative-slack layout, so a row of 16 lp toggles can each still
// be 44 lp wide without changing a single pixel of what is drawn — as long as
// there is room between them. When there is not, the target shrinks to the
// space available rather than overlapping its neighbour, because an overlapping
// target makes the *adjacent* control unoperable, which the DS forbids more
// strongly than it requires the larger one.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/adaptive.dart';

/// Wraps [child] so it responds to touches across at least [minSize] lp.
class DwhHitTarget extends StatelessWidget {
  const DwhHitTarget({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.minSize = dwhMinTouchTarget,
    this.behaviour = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Read out by a screen reader. A knob with no label is a blank control to
  /// anyone who cannot see where its indicator points.
  final String? semanticLabel;
  final double minSize;
  final HitTestBehavior behaviour;

  @override
  Widget build(BuildContext context) {
    if (onTap == null && onLongPress == null) {
      return child;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // The room this control actually has. An unbounded axis gives the full
        // minimum; a tight axis gives what is there, capped at the minimum.
        final availableWidth = constraints.hasBoundedWidth
            ? math.max(constraints.maxWidth, 0.0)
            : minSize;
        final availableHeight = constraints.hasBoundedHeight
            ? math.max(constraints.maxHeight, 0.0)
            : minSize;
        final targetWidth = math.min(minSize, math.max(availableWidth, 0.0));
        final targetHeight = math.min(minSize, math.max(availableHeight, 0.0));

        // Overflow the drawn child by however much the target exceeds it; the
        // negative slack lets a 16 lp toggle be hit across 44 lp without the
        // layout reserving 44 lp for it.
        //
        // The overflow only makes sense on a bounded axis. In an unbounded one
        // (a strip inside a scroll view, say) the child is laid out at its own
        // size and the target is *not* grown, because an infinite OverflowBox
        // would ask the parent for infinite height — the overflow this widget
        // caused before this check existed.
        final canExpandWidth = constraints.hasBoundedWidth;
        final canExpandHeight = constraints.hasBoundedHeight;
        final sized = ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: canExpandWidth ? targetWidth : 0,
            minHeight: canExpandHeight ? targetHeight : 0,
          ),
          child: Center(widthFactor: 1, heightFactor: 1, child: child),
        );
        final widget = GestureDetector(
          behavior: behaviour,
          onTap: onTap,
          onLongPress: onLongPress,
          child: (canExpandWidth && canExpandHeight)
              ? OverflowBox(
                  minWidth: 0,
                  maxWidth: double.infinity,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: sized,
                )
              : sized,
        );

        return semanticLabel == null
            ? widget
            : Semantics(
                // `container` makes this a node in the tree in its own right, so
                // a screen reader announces the control rather than merging its
                // label into whatever sits beside it.
                container: true,
                label: semanticLabel,
                button: true,
                enabled: onTap != null,
                onTap: onTap,
                child: widget,
              );
      },
    );
  }
}
