// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// BrandLogo — the official Dhwoni mark.
//
// The artwork is rasterised from `brand-source/logo.svg` (the owner's supplied
// brand source) and bundled as `assets/branding/logo.png`. This widget only
// scales it, always preserving the source aspect ratio: the asset canvas is
// square (the SVG viewBox is 0 0 1930 1930) and the mark is centred inside it,
// so `fit: BoxFit.contain` inside a square box reproduces the original exactly.
//
// The widget never recolours, crops, rotates or applies effects to the artwork.
// Callers supply only the display size.
import 'package:flutter/material.dart';

class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.height,
    this.width,
    this.semanticLabel = 'Dhwoni',
  });

  /// Display height. When [width] is null the square asset keeps its ratio.
  final double? height;

  /// Display width. Ignored for sizing when [height] is provided, so the mark
  /// cannot be stretched.
  final double? width;

  final String semanticLabel;

  /// The SVG viewBox is square, so the asset is square; this is the intrinsic
  /// ratio of the source artwork and must not be changed.
  static const double aspectRatio = 1.0;

  @override
  Widget build(BuildContext context) {
    final size = height ?? width ?? 96;
    return Semantics(
      label: semanticLabel,
      image: true,
      child: SizedBox(
        width: size * aspectRatio,
        height: size,
        child: Image.asset(
          'assets/branding/logo.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          // If the asset is ever missing, show nothing rather than a placeholder
          // logo: a wrong mark is worse than a blank one.
          errorBuilder: (context, error, stack) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
