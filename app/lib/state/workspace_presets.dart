// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Built-in workspace presets and the persisted layout store
// (matrix R-WS-05/06/07/09).
//
// Every preset is authored against the design system's touch floors, so the
// shipped defaults are usable on a 360 dp phone without any customisation.
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'atomic_file.dart';
import 'workspace_layout.dart';

abstract final class WorkspacePresets {
  /// Minimum size for a timeline lane area: enough for ~3 track rows.
  static const double _timelineMin = 168;
  static const double _inspectorMin = 132;
  static const double _mediaListMin = 150;
  static const double _mediaDetailMin = 140;
  static const double _stripMin = 132;
  static const double _masterMin = 104;
  static const double _fxChainMin = 140;
  static const double _fxEditorMin = 168;

  static const WorkspaceLayout edit = WorkspaceLayout(
    id: 'edit',
    name: 'EDIT',
    root: LayoutNode.split(
      axis: SplitAxis.vertical,
      fractions: const [0.66, 0.34],
      children: [
        LayoutNode.leaf(const RegionSpec(
            id: 'timeline', title: 'Timeline', minSize: _timelineMin)),
        LayoutNode.leaf(const RegionSpec(
            id: 'inspector', title: 'Inspector', minSize: _inspectorMin)),
      ],
    ),
  );

  static const WorkspaceLayout mix = WorkspaceLayout(
    id: 'mix',
    name: 'MIX',
    root: LayoutNode.split(
      axis: SplitAxis.vertical,
      fractions: const [0.58, 0.42],
      children: [
        LayoutNode.leaf(const RegionSpec(
            id: 'strips', title: 'Channel', minSize: _stripMin)),
        LayoutNode.leaf(const RegionSpec(
            id: 'master', title: 'Master', minSize: _masterMin)),
      ],
    ),
  );

  static const WorkspaceLayout fx = WorkspaceLayout(
    id: 'fx',
    name: 'FX',
    root: LayoutNode.split(
      axis: SplitAxis.vertical,
      fractions: const [0.4, 0.6],
      children: [
        LayoutNode.leaf(const RegionSpec(
            id: 'chain', title: 'Insert chain', minSize: _fxChainMin)),
        LayoutNode.leaf(const RegionSpec(
            id: 'editor', title: 'Editor', minSize: _fxEditorMin)),
      ],
    ),
  );

  static const WorkspaceLayout media = WorkspaceLayout(
    id: 'media',
    name: 'MEDIA',
    root: LayoutNode.split(
      axis: SplitAxis.vertical,
      fractions: const [0.55, 0.45],
      children: [
        LayoutNode.leaf(const RegionSpec(
            id: 'assets', title: 'Assets', minSize: _mediaListMin)),
        LayoutNode.leaf(const RegionSpec(
            id: 'detail', title: 'Clip detail', minSize: _mediaDetailMin)),
      ],
    ),
  );

  static const WorkspaceLayout set = WorkspaceLayout(
    id: 'set',
    name: 'SET',
    root: LayoutNode.split(
      axis: SplitAxis.vertical,
      fractions: const [0.5, 0.5],
      children: [
        LayoutNode.leaf(const RegionSpec(
            id: 'project', title: 'Project', minSize: 150)),
        LayoutNode.leaf(const RegionSpec(
            id: 'audio', title: 'Audio', minSize: 150)),
      ],
    ),
  );

  static const List<WorkspaceLayout> all = [edit, mix, fx, media, set];

  static WorkspaceLayout? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The preset to fall back to, always available and never null.
  static WorkspaceLayout fallback(String id) => byId(id) ?? edit;
}

/// Stores user layouts on disk, separate from the project so customisation
/// survives switching projects (R-WS-07).
class WorkspaceLayoutStore {
  WorkspaceLayoutStore({Directory? directory}) : _dirOverride = directory;

  final Directory? _dirOverride;

  Future<File> _file() async {
    final dir = _dirOverride ?? await getApplicationDocumentsDirectory();
    return File('${dir.path}/workspace_layouts.json');
  }

  /// Loads all saved layouts. A corrupt store yields an empty map so the app
  /// boots with presets rather than failing (R-WS-08).
  Future<Map<String, WorkspaceLayout>> load() async {
    try {
      final file = await _file();
      final read = await AtomicFile.readWithRecovery(file);
      if (read == null) return {};

      final decoded = _decodeAll(read.contents);
      return decoded;
    } catch (_) {
      return {};
    }
  }

  Map<String, WorkspaceLayout> _decodeAll(String text) {
    // The store is a map of workspace id -> encoded layout. Decoding each entry
    // independently means one bad entry cannot discard the others.
    final out = <String, WorkspaceLayout>{};
    try {
      final outer = WorkspaceLayout.tryDecode;
      // Simple container parse: split on the top-level object keys.
      //
      // The key character class must cover everything a key can contain —
      // `@` and `#` are both used (workspace@orientation, and
      // workspace@orientation#name) — because an unmatched key is silently
      // dropped on load, which looks exactly like the layout never being saved.
      final matches =
          RegExp(r'"([A-Za-z0-9_@#\-]+)"\s*:\s*\{').allMatches(text);
      for (final m in matches) {
        final id = m.group(1)!;
        final start = text.indexOf('{', m.end - 1);
        final end = _matchingBrace(text, start);
        if (start < 0 || end < 0) continue;
        final slice = text.substring(start, end + 1);
        final layout = outer(slice);
        if (layout != null) out[id] = layout;
      }
    } catch (_) {
      // Fall through with whatever parsed.
    }
    return out;
  }

  static int _matchingBrace(String text, int openIndex) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = openIndex; i < text.length; i++) {
      final c = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
          escaped = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  /// Saves one workspace layout, merging with existing entries.
  Future<bool> save(WorkspaceLayout layout) async {
    final current = await load();
    final merged = <String, WorkspaceLayout>{...current, layout.id: layout};
    final buffer = StringBuffer('{\n');
    var first = true;
    for (final entry in merged.entries) {
      if (!first) buffer.write(',\n');
      first = false;
      buffer.write('  "${entry.key}": ');
      buffer.write(entry.value.encode());
    }
    buffer.write('\n}\n');

    final file = await _file();
    final result = await AtomicFile.writeString(file, buffer.toString());
    return result.ok;
  }

  /// Removes a saved layout so the preset applies again (R-WS-06 "reset").
  Future<bool> reset(String id) async {
    final current = await load();
    if (!current.containsKey(id)) return true;
    current.remove(id);
    final buffer = StringBuffer('{\n');
    var first = true;
    for (final entry in current.entries) {
      if (!first) buffer.write(',\n');
      first = false;
      buffer.write('  "${entry.key}": ');
      buffer.write(entry.value.encode());
    }
    buffer.write('\n}\n');
    final result = await AtomicFile.writeString(await _file(), buffer.toString());
    return result.ok;
  }
}
