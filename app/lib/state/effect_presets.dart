// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-06: save and load effect presets.
//
// A preset is a named snapshot of one effect's type, mix and parameter values.
// It is stored as JSON in the app's document directory next to projects, so a
// preset survives a force-close and a reinstall of the app *state* without
// needing a network or an account.
//
// The store deliberately does not interpret parameters: it records what the
// document holds and writes it back through `add_effect`, which clamps against
// the effect's own definition. A preset saved by a newer build therefore still
// applies the parameters this build understands (R-FX-04's editor is the place
// they can then be adjusted).
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'project_model.dart';

/// One saved effect setting.
class EffectPreset {
  const EffectPreset({
    required this.id,
    required this.name,
    required this.type,
    required this.mix,
    required this.params,
  });

  final String id;
  final String name;

  /// Engine effect type name (`parametric_eq`, `compressor`, ...).
  final String type;
  final double mix;

  /// Parameter id -> value, exactly as the document held them.
  final Map<String, double> params;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'mix': mix,
    'params': params,
  };

  factory EffectPreset.fromJson(Map<String, Object?> json) {
    final rawParams = json['params'];
    final params = <String, double>{};
    if (rawParams is Map) {
      rawParams.forEach((key, value) {
        if (value is num) params['$key'] = value.toDouble();
      });
    }
    return EffectPreset(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Unnamed',
      type: (json['type'] as String?) ?? 'gain',
      mix: (json['mix'] as num?)?.toDouble() ?? 1.0,
      params: params,
    );
  }

  /// Builds a preset from a live effect in the document.
  factory EffectPreset.fromEffect(EffectModel effect, {required String name}) {
    return EffectPreset(
      id: 'preset_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      type: effect.type,
      mix: 1.0,
      params: {
        for (final p in effect.params) p.id: p.value,
      },
    );
  }
}

/// Reads and writes presets, newest first.
///
/// The file is written atomically (temp + rename) so a crash mid-write cannot
/// leave a half-parsed preset list that would silently lose every preset the
/// user had saved.
class EffectPresetStore {
  // Named `directory` rather than `_directory` so callers never have to think
  // about the field name, at the cost of this one lint suppression.
  // ignore: prefer_initializing_formals
  EffectPresetStore({Directory? directory}) : _directory = directory;

  static const int formatVersion = 1;
  final Directory? _directory;

  Future<File> _file() async {
    // A directory may be injected by tests, which must not touch the platform
    // channel that path_provider uses.
    final base = _directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/presets');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/effect_presets.json');
  }

  /// All presets, or an empty list when none have been saved.
  ///
  /// A corrupt file yields an empty list rather than throwing: losing presets is
  /// bad, but being unable to open the mixer because a preset file is malformed
  /// would be worse.
  Future<List<EffectPreset>> load() async {
    final file = await _file();
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return const [];
      final list = decoded['presets'];
      if (list is! List) return const [];
      return [
        for (final entry in list)
          if (entry is Map<String, Object?>) EffectPreset.fromJson(entry),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Adds or replaces a preset by id, then returns the full list.
  Future<List<EffectPreset>> save(EffectPreset preset) async {
    final existing = await load();
    final next = [
      preset,
      ...existing.where((p) => p.id != preset.id),
    ];
    await _write(next);
    return next;
  }

  /// Deletes a preset by id, then returns the remaining list.
  Future<List<EffectPreset>> delete(String id) async {
    final next = (await load()).where((p) => p.id != id).toList();
    await _write(next);
    return next;
  }

  Future<void> _write(List<EffectPreset> presets) async {
    final file = await _file();
    final payload = jsonEncode({
      'version': formatVersion,
      'presets': [for (final p in presets) p.toJson()],
    });
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(payload, flush: true);
    await temp.rename(file.path);
  }
}
