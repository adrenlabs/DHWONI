// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Responsive and legibility contract (R-DS-10, R-MIX-10).
//
// One place decides how the UI adapts to the viewport, so screens do not invent
// their own thresholds. The rules encoded here are the ones the product spec
// states: a phone held sideways is not a tablet, and text never shrinks to a
// size a user cannot read at arm's length.
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Nothing in the interface is drawn smaller than this.
///
/// The console aesthetic tempts small readouts, but a 7-9 lp label is
/// decorative, not informative: on a phone in daylight it cannot be read. This
/// is the floor, and it matches the smallest composed style in `DwhTypography`.
const double dwhMinFontSize = 12.0;

/// The smallest a control's touch area may be, in lp.
///
/// This is the Android accessibility minimum. A visible handle can be drawn
/// smaller than this, but the area that responds to a finger cannot: a 10 lp
/// square is unmissable with a mouse and unhittable with a thumb.
const double dwhMinTouchTarget = 44.0;

/// Track row height bounds (R-EDT-07).
///
/// The floor is the smallest row that still fits the name, the M/S/R trio and a
/// readable value; the ceiling is where a row stops being a row and becomes a
/// waveform view. Both are enforced in the controller as well, so a document
/// written by another tool cannot produce an unusable row.
const int dwhMinTrackRowHeight = 28;
const int dwhMaxTrackRowHeight = 240;

enum DwhSizeClass {
  /// Phones in portrait.
  compact,

  /// Phones in landscape and small tablets.
  medium,

  /// Tablets and desktop windows.
  expanded,
}

/// Which size class a viewport falls into.
///
/// Landscape is judged by *height* as well as width: an 800x360 phone is wide
/// but has no vertical room, so treating it as a tablet produces a side-by-side
/// layout with two unusable slivers.
DwhSizeClass sizeClassFor(Size size) {
  if (size.width >= 1024) return DwhSizeClass.expanded;
  if (size.width >= 600 && size.height >= 600) return DwhSizeClass.medium;
  return DwhSizeClass.compact;
}

/// Whether the layout may place two regions side by side.
///
/// Side by side needs both a wide enough surface and enough height for a
/// stacked-header layout not to be the better answer.
bool isSideBySide(Size size) =>
    size.width >= 600 && size.height >= 480;

/// Width of a mixer channel strip for a given viewport.
///
/// R-MIX-01: the spec explicitly rejects a 76 lp strip. The binding constraint
/// is the mute/solo pair, which needs 48 + 4 + 48 = 100 lp plus padding, so no
/// viewport may produce a strip below [DwhSpacing.stripMinWidth].
double stripWidthFor(double viewportWidth) {
  // No viewport produces a strip below the content floor. Very wide screens show
  // *more* strips at the comfortable width rather than squeezing each one, and
  // an unbounded/zero constraint falls back to the floor rather than a sliver.
  if (viewportWidth.isNaN || viewportWidth <= 0) {
    return DwhSpacing.stripMinWidth;
  }
  return DwhSpacing.stripMinWidth;
}

/// Clamps the platform text-scale factor.
///
/// A user who sets 2.0 is telling us something real, so the layout honours as
/// much of it as it can rather than ignoring the setting; but past 1.3 the
/// console readouts collide with their own borders, so it is capped there.
double clampTextScale(double scale) {
  if (scale.isNaN || scale <= 0) return 1.0;
  return scale.clamp(1.0, 1.3).toDouble();
}

/// Applies [clampTextScale] to the subtree.
class DwhTextScaleClamp extends StatelessWidget {
  const DwhTextScaleClamp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    if (media == null) return child;
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(clampTextScale(media.textScaler.scale(1)))),
      child: child,
    );
  }
}
