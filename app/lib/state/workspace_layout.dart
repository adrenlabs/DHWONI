// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Resizable workspace layout model (matrix R-WS-01/02).
//
// The owner asked for Premiere-style resizable, rearrangeable panels that do not
// break the mobile layout. Free-floating windows cannot satisfy that on a phone:
// there is no room for arbitrary panels, and a dragged panel would immediately
// violate the design system's 44 logical-pixel touch minimum.
//
// So the model here is *constrained regions* rather than floating windows:
//
//   * A workspace is an ordered tree of splits. Each leaf is a named region.
//   * Every region declares a minimum size. The layout engine clamps drags to it,
//     so a resize gesture can never produce an unusable control.
//   * When the available extent cannot satisfy every minimum, the layout
//     *reflows* into a focus mode instead of shrinking controls below the
//     floor. That is the "without breaking the mobile layout" guarantee.
//
// The model is pure data with no Flutter dependency beyond `Size`, so it is
// directly unit-testable without pumping widgets.
import 'dart:convert';

/// Minimum interactive extent, in logical pixels.
///
/// Design System §5 asks for "at least 44–48 logical pixels in each dimension
/// where the layout permits". 44 is used as the hard floor because it is the
/// smallest value the spec permits, so clamping to it is always compliant.
const double kMinTouchExtent = 44.0;

enum SplitAxis { horizontal, vertical }

/// A resizable region of a workspace.
class RegionSpec {
  const RegionSpec({
    required this.id,
    required this.title,
    this.minSize = 96,
    this.maxSize = double.infinity,
    this.collapsed = false,
  });

  final String id;
  final String title;
  final double minSize;
  final double maxSize;
  final bool collapsed;

  RegionSpec copyWith({
    double? minSize,
    double? maxSize,
    bool? collapsed,
  }) =>
      RegionSpec(
        id: id,
        title: title,
        minSize: minSize ?? this.minSize,
        maxSize: maxSize ?? this.maxSize,
        collapsed: collapsed ?? this.collapsed,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'min_size': minSize,
        'max_size': maxSize.isFinite ? maxSize : null,
        'collapsed': collapsed,
      };

  static RegionSpec fromJson(Map<String, dynamic> j) => RegionSpec(
        id: j['id'] as String,
        title: (j['title'] as String?) ?? j['id'] as String,
        minSize: (j['min_size'] as num?)?.toDouble() ?? 96,
        maxSize: (j['max_size'] as num?)?.toDouble() ?? double.infinity,
        collapsed: (j['collapsed'] as bool?) ?? false,
      );
}

/// A node in the layout tree: either a split with children, or a leaf region.
class LayoutNode {
  const LayoutNode.split({
    required this.axis,
    required this.children,
    required this.fractions,
  })  : region = null;

  const LayoutNode.leaf(RegionSpec this.region)
      : axis = SplitAxis.vertical,
        children = const [],
        fractions = const [];

  final SplitAxis axis;
  final List<LayoutNode> children;

  /// Each child's share of the available extent along [axis]. Sums to 1.0.
  final List<double> fractions;
  final RegionSpec? region;

  bool get isLeaf => region != null;

  /// Every region in this subtree, depth-first.
  Iterable<RegionSpec> regions() sync* {
    if (isLeaf) {
      yield region!;
    } else {
      for (final child in children) {
        yield* child.regions();
      }
    }
  }

  Map<String, dynamic> toJson() {
    if (isLeaf) return {'kind': 'leaf', 'region': region!.toJson()};
    return {
      'kind': 'split',
      'axis': axis.name,
      'fractions': fractions,
      'children': children.map((c) => c.toJson()).toList(),
    };
  }

  static LayoutNode fromJson(Map<String, dynamic> j) {
    if (j['kind'] == 'leaf') {
      return LayoutNode.leaf(
        RegionSpec.fromJson(j['region'] as Map<String, dynamic>),
      );
    }
    final axis = SplitAxis.values.firstWhere(
      (a) => a.name == j['axis'],
      orElse: () => SplitAxis.vertical,
    );
    return LayoutNode.split(
      axis: axis,
      fractions: (j['fractions'] as List).map((e) => (e as num).toDouble()).toList(),
      children: (j['children'] as List)
          .map((e) => LayoutNode.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Outcome of laying out a workspace at a given extent.
class LayoutResult {
  const LayoutResult({
    required this.mode,
    required this.panels,
    this.focused,
  });

  final LayoutMode mode;

  /// Region id -> resolved extent (height for vertical splits, width for
  /// horizontal). Empty in [LayoutMode.focus] because only one region shows.
  final Map<String, double> panels;

  /// In focus mode, the region currently shown.
  final String? focused;

  LayoutMode get _m => mode;

  @override
  String toString() => 'LayoutResult(mode: ${_m.name}, panels: $panels, focused: $focused)';

  // Named constructor helper for focus results.
  factory LayoutResult.focus(String id) =>
      LayoutResult(mode: LayoutMode.focus, panels: const {}, focused: id);
}

enum LayoutMode {
  /// Every region visible, all at or above its minimum.
  split,

  /// Available space cannot satisfy all minimums; show one region at a time.
  focus,
}

/// A complete workspace: a tree plus identity for persistence.
class WorkspaceLayout {
  const WorkspaceLayout({
    required this.id,
    required this.name,
    required this.root,
  });

  final String id;
  final String name;
  final LayoutNode root;

  static const int schemaVersion = 1;

  Iterable<RegionSpec> get regions => root.regions();

  Map<String, dynamic> toJson() => {
        'layout_version': schemaVersion,
        'id': id,
        'name': name,
        'root': root.toJson(),
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Parses a layout, returning null rather than throwing when the payload is
  /// unusable. Callers fall back to a preset: a corrupt layout file must never
  /// prevent the app from booting (R-WS-08).
  static WorkspaceLayout? tryDecode(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map<String, dynamic>) return null;
      final version = (j['layout_version'] as num?)?.toInt();
      if (version == null || version > schemaVersion) return null;
      final rootJson = j['root'];
      if (rootJson is! Map<String, dynamic>) return null;

      final layout = WorkspaceLayout(
        id: (j['id'] as String?) ?? 'workspace',
        name: (j['name'] as String?) ?? 'Workspace',
        root: LayoutNode.fromJson(rootJson),
      );

      // A layout with no regions, or with a region whose minimum is below the
      // touch floor, is not usable — reject it rather than render it.
      if (layout.regions.isEmpty) return null;
      for (final r in layout.regions) {
        if (r.minSize < kMinTouchExtent) return null;
      }
      return layout;
    } catch (_) {
      return null;
    }
  }

  /// Resolves the layout for [available] logical pixels along the root axis.
  ///
  /// Returns [LayoutMode.split] with a per-region extent when every region can
  /// meet its minimum; otherwise [LayoutMode.focus] naming the first region,
  /// because showing one usable panel beats showing several unusable ones.
  LayoutResult resolve(double available, {String? focused}) {
    if (root.isLeaf) {
      return LayoutResult(
        mode: LayoutMode.split,
        panels: {root.region!.id: available},
      );
    }

    final extents = <String, double>{};
    if (!_fits(root, available, extents)) {
      final first = regions.first.id;
      return LayoutResult.focus(focused ?? first);
    }
    return LayoutResult(mode: LayoutMode.split, panels: extents);
  }

  bool _fits(LayoutNode node, double extent, Map<String, double> out) {
    if (node.isLeaf) {
      final spec = node.region!;
      if (extent + 0.01 < spec.minSize) return false;
      out[spec.id] = extent;
      return true;
    }

    final minimums = [
      for (final c in node.children)
        c.isLeaf ? c.region!.minSize : _subtreeMin(c),
    ];
    final sizes = distribute(extent, node.fractions, minimums);

    // When the minimums cannot all fit, `distribute` returns them at their
    // floors and the total exceeds `extent`. That is the reflow trigger: there
    // is no honest split that keeps every child usable, so report it and let
    // the caller switch to focus mode instead of clipping controls.
    final needed = minimums.fold<double>(0, (a, b) => a + b);
    if (needed > extent + 0.01) return false;

    for (var i = 0; i < node.children.length; i++) {
      if (!_fits(node.children[i], sizes[i], out)) return false;
    }
    return true;
  }

  /// Sum of the minimum sizes of the leaves under [node].
  double _subtreeMin(LayoutNode node) {
    if (node.isLeaf) return node.region!.minSize;
    var total = 0.0;
    for (final c in node.children) {
      total += _subtreeMin(c);
    }
    return total;
  }

  /// Allocates [total] across [fractions] honouring [minimums].
  ///
  /// Fractions normally decide the split. If honouring them would push a child
  /// below its minimum, that child is pinned to its minimum and the surplus is
  /// redistributed among the rest. Whatever cannot be satisfied is left short —
  /// the caller detects that via `_fits` and switches to focus mode rather than
  /// rendering clipped controls.
  static List<double> distribute(
    double total,
    List<double> fractions,
    List<double> minimums,
  ) {
    final n = fractions.length;
    assert(n == minimums.length);
    final result = List<double>.filled(n, 0);
    final pinned = List<bool>.filled(n, false);

    var remaining = total;
    var activeWeight = 0.0;
    for (var i = 0; i < n; i++) {
      activeWeight += fractions[i];
    }

    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < n; i++) {
        if (pinned[i]) continue;
        final share =
            activeWeight <= 0 ? remaining / n : remaining * (fractions[i] / activeWeight);
        if (share < minimums[i]) {
          result[i] = minimums[i];
          pinned[i] = true;
          remaining -= minimums[i];
          activeWeight -= fractions[i];
          changed = true;
        }
      }
    }

    for (var i = 0; i < n; i++) {
      if (pinned[i]) continue;
      result[i] = activeWeight <= 0 ? 0 : remaining * (fractions[i] / activeWeight);
    }
    return result;
  }

  /// Applies a drag on the divider after child [index] within in-place fractions.
  ///
  /// Returns a new fraction list, clamped so neither neighbour drops below its
  /// minimum. This is what stops a resize gesture from breaking the layout.
  List<double> dragDivider({
    required double available,
    required int index,
    required double deltaPixels,
  }) {
    assert(!root.isLeaf);
    final fractions = List<double>.from(root.fractions);
    if (index < 0 || index >= fractions.length - 1) return fractions;

    final minimums = [
      for (final c in root.children) c.isLeaf ? c.region!.minSize : _subtreeMin(c),
    ];
    final sizes = distribute(available, fractions, minimums);

    final a = sizes[index] + deltaPixels;
    final b = sizes[index + 1] - deltaPixels;

    // Clamp the pair: a divider may not push either side under its floor.
    final minA = minimums[index];
    final minB = minimums[index + 1];
    var da = deltaPixels;
    if (a < minA) da = minA - sizes[index];
    if (b < minB) da = sizes[index + 1] - minB;

    sizes[index] += da;
    sizes[index + 1] -= da;

    final total = sizes.fold<double>(0, (p, e) => p + e);
    if (total <= 0) return fractions;
    return [for (final s in sizes) s / total];
  }
}
