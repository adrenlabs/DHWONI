// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-WS-06, R-WS-07, R-WS-09: user layouts that can be named, saved, reset and
// kept per orientation.
//
// The store already wrote layouts and the editor already saved on drag; what was
// missing was the part the user can see, and one correctness issue:
//
//   * **R-WS-06** — there was no way to name a layout, keep more than one, or
//     put one back to its preset once it had been customised.
//   * **R-WS-07** — the EDIT workspace saved its layout but never *loaded* it at
//     boot, so a customised layout lasted exactly until the next launch.
//   * **R-WS-09** — layouts were keyed by workspace only, so one layout had to
//     serve portrait and landscape, which is why a split arranged for a tall
//     phone looked wrong the moment it was turned.
//
// The key is therefore `<workspace>@<orientation>`. Orientation is a property of
// the *viewport*, not of the document, so it is derived from the size the layout
// is being applied at (width >= height means landscape) rather than from the
// platform's rotation notification — the two disagree during a rotation
// animation, and the layout should follow what is on screen.
import 'dart:ui' show Size;

import 'workspace_layout.dart';
import 'workspace_presets.dart';

/// Which way round the viewport is.
enum WorkspaceOrientation {
  portrait,
  landscape;

  static WorkspaceOrientation of(Size size) =>
      size.width >= size.height ? landscape : portrait;

  String get key => this == landscape ? 'landscape' : 'portrait';
  String get label => this == landscape ? 'LANDSCAPE' : 'PORTRAIT';
}

/// A layout the user saved, with the name they gave it.
class NamedLayout {
  const NamedLayout({
    required this.key,
    required this.name,
    required this.layout,
  });

  /// Storage key, `<workspace>@<orientation>`, or `<workspace>@<orientation>`
  /// plus a suffix for a saved variant.
  final String key;
  final String name;
  final WorkspaceLayout layout;
}

/// Reads, writes and names layouts for a workspace and orientation.
class LayoutManager {
  LayoutManager({
    required this.workspaceId,
    WorkspaceLayoutStore? store,
  }) : _store = store ?? WorkspaceLayoutStore();

  final String workspaceId;
  final WorkspaceLayoutStore _store;

  /// The key a layout is stored under for this workspace at this orientation.
  static String keyFor(String workspaceId, WorkspaceOrientation orientation) =>
      '$workspaceId@${orientation.key}';

  /// The layout to use at this orientation: the user's, or the preset.
  ///
  /// This is the load side of R-WS-07. It is deliberately a single call so a
  /// screen cannot forget half of it — returning the preset when the store is
  /// empty, corrupt or written by a newer build (the store already filters
  /// those).
  Future<WorkspaceLayout> layoutFor(WorkspaceOrientation orientation) async {
    final saved = await _store.load();
    final found = saved[keyFor(workspaceId, orientation)];
    // A saved layout must still describe this workspace; anything else would
    // render regions the screen does not have.
    if (found != null && found.regions.isNotEmpty) return found;
    return WorkspacePresets.fallback(workspaceId);
  }

  /// Saves the current arrangement under its orientation.
  Future<bool> saveArrangement(
    WorkspaceLayout layout,
    WorkspaceOrientation orientation, {
    String? name,
  }) {
    final keyed = WorkspaceLayout(
      id: keyFor(workspaceId, orientation),
      name: name ?? layout.name,
      root: layout.root,
    );
    return _store.save(keyed);
  }

  /// Saves a *named* layout the user can return to (R-WS-06).
  Future<bool> saveNamed(
    WorkspaceLayout layout,
    WorkspaceOrientation orientation,
    String name,
  ) {
    final clean = name.trim();
    if (clean.isEmpty) return Future.value(false);
    final keyed = WorkspaceLayout(
      // A named layout gets its own key so it is not overwritten the next time
      // the arrangement is dragged: that is the difference between "what I have
      // now" and "what I want to come back to".
      id: '${keyFor(workspaceId, orientation)}#${_slug(clean)}',
      name: clean,
      root: layout.root,
    );
    return _store.save(keyed);
  }

  /// Every named layout for this workspace and orientation, newest name first
  /// being meaningless without timestamps, so alphabetical.
  Future<List<NamedLayout>> namedLayouts(
    WorkspaceOrientation orientation,
  ) async {
    final saved = await _store.load();
    final prefix = '${keyFor(workspaceId, orientation)}#';
    final out = <NamedLayout>[];
    saved.forEach((key, layout) {
      if (key.startsWith(prefix)) {
        out.add(NamedLayout(key: key, name: layout.name, layout: layout));
      }
    });
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  /// Deletes a named layout, leaving the arrangement itself alone.
  Future<bool> deleteNamed(NamedLayout named) => _store.reset(named.key);

  /// Puts this orientation back to its preset (R-WS-06).
  ///
  /// Only this orientation's arrangement is removed: turning the phone must not
  /// throw away what the user arranged the other way round.
  Future<bool> reset(WorkspaceOrientation orientation) =>
      _store.reset(keyFor(workspaceId, orientation));

  /// Applies a named layout as the current arrangement for this orientation.
  Future<bool> applyNamed(NamedLayout named, WorkspaceOrientation orientation) {
    return _store.save(
      WorkspaceLayout(
        id: keyFor(workspaceId, orientation),
        name: named.layout.name,
        root: named.layout.root,
      ),
    );
  }

  static String _slug(String name) {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'layout' : slug;
  }
}
