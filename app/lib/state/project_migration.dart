// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Versioned project migration (matrix R-PROJ-08/09).
//
// Closes PROJECT_FORMAT.md defect **D4**: `format_version` used to be written
// but never branched on, so a v1 document silently took the v2 code path and
// its behaviour was undefined. This module makes the version a gate:
//
//   * a document older than the current version is migrated forward, step by
//     step, one version at a time;
//   * a document written by a *newer* build is refused rather than guessed at,
//     because silently dropping fields the user cannot see is data loss;
//   * every migration is pure — it takes a decoded map and returns a new one,
//     so it can be tested without an engine or a filesystem.
import 'dart:convert';
import 'dart:math' as math;

/// The `format_version` this build writes.
const int kCurrentFormatVersion = 2;

/// Why a document could not be brought up to the current format.
enum MigrationFailure {
  /// The bytes are not a JSON object.
  notAnObject,

  /// `format_version` is present but not an integer.
  badVersion,

  /// Written by a newer build than this one.
  fromTheFuture,

  /// No migration path exists from this version.
  noPath,
}

class MigrationResult {
  const MigrationResult._({
    required this.json,
    required this.migrated,
    required this.fromVersion,
    this.failure,
    this.warnings = const [],
  });

  factory MigrationResult.success(
    Map<String, dynamic> json, {
    required int fromVersion,
    List<String> warnings = const [],
  }) =>
      MigrationResult._(
        json: json,
        migrated: fromVersion != kCurrentFormatVersion,
        fromVersion: fromVersion,
        warnings: warnings,
      );

  factory MigrationResult.failure(MigrationFailure failure, {int fromVersion = 0}) =>
      MigrationResult._(
        json: null,
        migrated: false,
        fromVersion: fromVersion,
        failure: failure,
      );

  /// The upgraded document, or null when [failure] is set.
  final Map<String, dynamic>? json;
  final bool migrated;
  final int fromVersion;
  final MigrationFailure? failure;

  /// Human-readable notes about anything that could not be carried across.
  final List<String> warnings;

  bool get ok => failure == null;
}

/// Upgrades a project document to [kCurrentFormatVersion].
///
/// Migration steps are registered one version at a time so a file that is two
/// versions behind travels through every intermediate step rather than a
/// bespoke oldest→newest jump (which is what breaks when a format has more
/// than two revisions).
class ProjectMigration {
  const ProjectMigration._();

  /// `steps[n]` upgrades a v`n` document to v`n+1`.
  static final Map<int, Map<String, dynamic> Function(Map<String, dynamic>, List<String>)>
      _steps = {
    1: _v1ToV2,
  };

  static MigrationResult migrateString(String source) {
    Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      return MigrationResult.failure(MigrationFailure.notAnObject);
    }
    if (decoded is! Map) {
      return MigrationResult.failure(MigrationFailure.notAnObject);
    }
    return migrate(decoded.cast<String, dynamic>());
  }

  static MigrationResult migrate(Map<String, dynamic> source) {
    final rawVersion = source['format_version'];
    final version = rawVersion is num ? rawVersion.toInt() : null;
    if (rawVersion != null && version == null) {
      return MigrationResult.failure(MigrationFailure.badVersion);
    }

    // A v1-era document that predates the field entirely is treated as v1,
    // not as "current": assuming the newest shape for an unknown file is
    // exactly how fields get silently dropped.
    final from = version ?? 1;
    if (from > kCurrentFormatVersion) {
      return MigrationResult.failure(
        MigrationFailure.fromTheFuture,
        fromVersion: from,
      );
    }

    final warnings = <String>[];
    // Deep copy: migration steps rewrite nested track/clip maps, and a caller
    // must be able to keep the original document (the Project Browser holds
    // the pre-migration bytes for its backup).
    var working = _deepCopy(source);
    var current = from;
    while (current < kCurrentFormatVersion) {
      final step = _steps[current];
      if (step == null) {
        return MigrationResult.failure(
          MigrationFailure.noPath,
          fromVersion: from,
        );
      }
      working = step(working, warnings);
      current++;
    }
    working['format_version'] = kCurrentFormatVersion;
    return MigrationResult.success(
      working,
      fromVersion: from,
      warnings: warnings,
    );
  }

  static Map<String, dynamic> _deepCopy(Map<String, dynamic> source) =>
      _copyValue(source) as Map<String, dynamic>;

  static Object? _copyValue(Object? value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry('$k', _copyValue(v)));
    }
    if (value is List) return value.map(_copyValue).toList();
    return value;
  }

  // ------------------------------------------------------------- steps

  /// v1 → v2.
  ///
  /// v1 differences that matter:
  ///  * `tracks` was optional and unnamed;
  ///  * clips carried `offset` instead of `start`;
  ///  * gain was stored linear as `gain_linear` instead of dB in `gain`;
  ///  * there was no `buses` array at all (the master bus was implicit).
  ///
  /// Nothing is invented: a clip with no usable position is dropped with a
  /// warning rather than being silently snapped to zero, and the implicit
  /// master bus is created only because v2 requires the array to exist.
  static Map<String, dynamic> _v1ToV2(
    Map<String, dynamic> source,
    List<String> warnings,
  ) {
    final out = Map<String, dynamic>.from(source);

    final rawTracks = out['tracks'];
    final tracks = <Map<String, dynamic>>[];
    if (rawTracks is List) {
      for (var i = 0; i < rawTracks.length; i++) {
        final raw = rawTracks[i];
        if (raw is! Map) {
          warnings.add('Track ${i + 1} was unreadable and was skipped.');
          continue;
        }
        final track = raw.cast<String, dynamic>();
        track.putIfAbsent('id', () => 'trk_${i + 1}');
        track.putIfAbsent('name', () => 'Track ${i + 1}');
        track['gain'] = _linearToDb(track);
        track.remove('gain_linear');

        final rawClips = track['clips'];
        final clips = <Map<String, dynamic>>[];
        if (rawClips is List) {
          for (final c in rawClips) {
            if (c is! Map) continue;
            final clip = c.cast<String, dynamic>();
            if (!clip.containsKey('start') && clip.containsKey('offset')) {
              clip['start'] = clip.remove('offset');
            }
            final start = clip['start'];
            if (start is! num || start < 0) {
              warnings.add(
                'A clip on "${track['name']}" had no usable position and was '
                'removed.',
              );
              continue;
            }
            clip['start'] = start.toInt();
            clips.add(clip);
          }
        }
        track['clips'] = clips;
        tracks.add(track);
      }
    }
    out['tracks'] = tracks;

    // v2 requires an explicit master bus; v1's master was implicit and had
    // unity gain, which is what this creates.
    final buses = out['buses'];
    if (buses is! List || buses.isEmpty) {
      out['buses'] = [
        {
          'id': 'bus_master',
          'name': 'Master',
          'is_master': true,
          'gain': 0.0,
          'pan': 0.0,
        },
      ];
    }

    final assets = out['assets'];
    out['assets'] = assets is List ? assets : <dynamic>[];
    return out;
  }

  static double _linearToDb(Map<String, dynamic> track) {
    final linear = track['gain_linear'];
    if (linear is! num) return 0.0;
    if (linear <= 0) return -96.0;
    final db = 20 * (math.log(linear.toDouble()) / math.ln10);
    return db.isFinite ? double.parse(db.toStringAsFixed(2)) : -96.0;
  }
}
