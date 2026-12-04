// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Design tokens from docs (dhwoni_design_system): neutral slate console,
// functional accents only, 4 px grid, hardware corner radii, no shadows.
import 'package:flutter/material.dart';

// `DwhMotion` lives in theme/motion.dart, where the reduced-animation and
// state-synchronisation rules it enforces can be written once. Re-exported here
// so every existing `tokens.dart` import still sees it.
export 'motion.dart' show DwhMotion, DwhMechanical, DwhPressTravel;

abstract final class DwhColors {
  static const Color background = Color(0xFF121417);
  static const Color surface = Color(0xFF1E2229);
  static const Color steel = Color(0xFF282D37);
  static const Color graphite = Color(0xFF363D49);
  /// Accent colour. **Owner decision, 2026-12-02:** the Release
  /// Specification (`DHWONI_DESIGN_SYSTEM.md` §3) is authoritative, which
  /// specifies a single `Primary blue` of `#3B82F6`.
  ///
  /// The alternate owner-supplied design document proposed `#2563EB`; that
  /// value is recorded as a documented conflict in
  /// `docs/REQUIREMENT-TRACEABILITY-MATRIX.md` (conflict C1) and is not used.
  /// Both token names resolve to the same value so no call site renders a
  /// second, unspecified blue.
  static const Color primaryBlue = Color(0xFF3B82F6);

  /// Alias for [primaryBlue], kept because the Material [ColorScheme] slot and
  /// existing call sites refer to it by this name.
  static const Color primary = primaryBlue;
  static const Color cyan = Color(0xFF06B6D4);
  static const Color emerald = Color(0xFF10B981);
  static const Color amber = Color(0xFFF59E0B);
  static const Color crimson = Color(0xFFEF4444);
  static const Color textPrimary = Color(0xFFE2E8F0);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color onPrimary = Color(0xFFFFFFFF);

  /// Clip body tint for a track colour: same hue, console-dark value.
  static Color clipFill(int argb) {
    final color = Color(argb);
    return Color.alphaBlend(color.withValues(alpha: 0.22), steel);
  }

  static Color clipWave(int argb) {
    final color = Color(argb);
    return Color.alphaBlend(color.withValues(alpha: 0.85), textPrimary);
  }

  /// Meter colour ramp: emerald below -18, amber to -6, crimson above -3.
  static Color meterFor(double peakDb) {
    if (peakDb >= -3.0) return crimson;
    if (peakDb >= -6.0) return amber;
    if (peakDb >= -18.0) return emerald;
    return graphite;
  }
}

abstract final class DwhSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pageMargin = 12;

  /// Fixed timeline geometry (matches the reference edit screen).
  static const double trackHeaderWidth = 112;
  static const double rulerHeight = 28;
  static const double toggleSize = 16;

  /// Narrowest a mixer strip may be drawn (R-MIX-01).
  ///
  /// The product spec rejects a 76 lp strip. The real floor comes from content:
  /// the mute/solo pair needs 48 + 4 + 48 = 100 lp of inner width plus padding.
  static const double stripMinWidth = 116;
  static const double titleBarHeight = 14;
}

/// The one corner-radius scale (R-DS-05).
///
/// Four steps, and nothing outside it: a chassis panel, a control face, an inset
/// well and a keycap edge are the only shapes the system has. Values that are
/// not on this scale are how a console starts looking like a web form, so
/// call sites use these and `radius_scale_test.dart` fails the build if a
/// literal creeps back in.
abstract final class DwhRadius {
  /// No rounding: full-bleed chassis edges and painted surfaces.
  static const Radius none = Radius.zero;

  /// 2 lp — keycap and rocker edges, where a hint of softness keeps the edge
  /// from aliasing without reading as a rounded rectangle.
  static const double xs = 2;

  /// 4 lp — the default for panels, wells and control faces.
  static const double sm = 4;

  /// 6 lp — grouped surfaces that contain other rounded surfaces, so the inner
  /// radius stays visible inside the outer one.
  static const double md = 6;

  /// 8 lp — dialogs and bottom sheets, the largest radius the system uses.
  static const double lg = 8;

  static const BorderRadius borderXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius borderSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius borderMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius borderLg = BorderRadius.all(Radius.circular(lg));
}

/// Depth tokens (R-DS-06, DS §4).
///
/// The design system calls for controlled depth rather than the flat borders
/// the original widgets used: every surface has a lit top edge and a contact
/// shadow, from one light direction (above, slightly front), and recessed wells
/// invert that. These are the only shadows in the system — no diffuse glow, and
/// no blur so large that repainting a fader costs frames.
abstract final class DwhDepth {
  /// How far the light comes from. Every highlight and shadow agrees with it.
  static const Offset lightDirection = Offset(0, -1);

  /// Raised control face: a hairline highlight on the top edge.
  static const List<BoxShadow> raised = [
    BoxShadow(color: Color(0x14000000), offset: Offset(0, 1), blurRadius: 2),
    BoxShadow(color: Color(0x0AFFFFFF), offset: Offset(0, -1), blurRadius: 0),
  ];

  /// Pressed or inset face: the contact shadow moves inside and the top
  /// highlight disappears, which is what makes a press read as a press.
  static const List<BoxShadow> pressed = [
    BoxShadow(color: Color(0x33000000), offset: Offset(0, 1), blurRadius: 1),
  ];

  /// A well cut into the chassis: the shadow is at the top inside, the light at
  /// the bottom inside — the inverse of [raised].
  static const List<BoxShadow> recessed = [
    BoxShadow(color: Color(0x40000000), offset: Offset(0, 1), blurRadius: 2),
    BoxShadow(color: Color(0x0DFFFFFF), offset: Offset(0, -1), blurRadius: 0),
  ];
}

// Note: `DwhMotion` is defined in theme/motion.dart and re-exported at the top
// of this file, so existing `tokens.dart` imports still see it.

abstract final class DwhTypography {
  static const String display = 'SpaceGrotesk';
  static const String body = 'InterTight';
  static const String mono = 'IBMPlexMono';

  static const TextStyle headlineLg = TextStyle(
    fontFamily: display,
    fontSize: 22,
    fontWeight: FontWeight.w600,
    height: 28 / 22,
    letterSpacing: -0.3,
    color: DwhColors.textPrimary,
  );

  static const TextStyle titleMd = TextStyle(
    fontFamily: display,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 22 / 16,
    letterSpacing: -0.1,
    color: DwhColors.textPrimary,
  );

  static const TextStyle titleSm = TextStyle(
    fontFamily: body,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 18 / 14,
    color: DwhColors.textPrimary,
  );

  static const TextStyle trackName = TextStyle(
    fontFamily: body,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 17 / 13,
    color: DwhColors.textPrimary,
  );

  static const TextStyle bodyMd = TextStyle(
    fontFamily: body,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 20 / 14,
    color: DwhColors.textPrimary,
  );

  static const TextStyle bodySm = TextStyle(
    fontFamily: body,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 16 / 12,
    color: DwhColors.textSecondary,
  );

  static const TextStyle labelMd = TextStyle(
    fontFamily: body,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 16 / 12,
    letterSpacing: 0.2,
    color: DwhColors.textSecondary,
  );

  static const TextStyle monoTimecode = TextStyle(
    fontFamily: mono,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 20 / 17,
    letterSpacing: 0.4,
    color: DwhColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle monoSm = TextStyle(
    fontFamily: mono,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 16 / 12,
    letterSpacing: 0.2,
    color: DwhColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

ThemeData buildDhwoniTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: DwhColors.background,
    canvasColor: DwhColors.background,
    colorScheme: const ColorScheme.dark(
      surface: DwhColors.surface,
      primary: DwhColors.primary,
      secondary: DwhColors.cyan,
      error: DwhColors.crimson,
      onSurface: DwhColors.textPrimary,
      onPrimary: DwhColors.onPrimary,
    ),
    dividerTheme: const DividerThemeData(
      color: DwhColors.graphite,
      thickness: 1,
      space: 1,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: DwhTypography.body,
      bodyColor: DwhColors.textPrimary,
      displayColor: DwhColors.textPrimary,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    visualDensity: VisualDensity.compact,
  );
}
