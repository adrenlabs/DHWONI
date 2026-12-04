// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Project repository: the storage layer behind the Project Browser
// (matrix R-PROJ-01/02/05/10, R-PROJ-06, R-PROJ-07).
//
// Every operation is atomic (via AtomicFile) and every listing tolerates a
// damaged project rather than failing the whole directory read — one corrupt
// file must not hide the user's other work.
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'atomic_file.dart';

/// Metadata shown in the Project Browser without opening the project.
class ProjectSummary {
  const ProjectSummary({
    required this.file,
    required this.name,
    required this.modified,
    required this.sizeBytes,
    this.formatVersion,
    this.sampleRate,
    this.trackCount,
    this.clipCount,
    this.assetCount,
    this.durationFrames,
    this.readable = true,
    this.error,
  });

  final File file;
  final String name;
  final DateTime modified;
  final int sizeBytes;
  final int? formatVersion;
  final int? sampleRate;
  final int? trackCount;
  final int? clipCount;
  final int? assetCount;
  final int? durationFrames;

  /// False when the file exists but could not be parsed.
  final bool readable;
  final String? error;

  String get fileName => file.uri.pathSegments.last;

  Duration? get duration {
    final sr = sampleRate;
    final f = durationFrames;
    if (sr == null || sr <= 0 || f == null) return null;
    return Duration(milliseconds: (f * 1000 / sr).round());
  }

  /// Parses the cheap fields out of a project document without booting the
  /// engine. A malformed document yields readable: false with a reason.
  static ProjectSummary inspect(File file, {required int sizeBytes}) {
    final modified = file.lastModifiedSync();
    Map<String, dynamic>? json;
    String? error;

    try {
      final text = file.readAsStringSync();
      if (text.trim().isEmpty) {
        error = 'empty file';
      } else {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          json = decoded;
        } else {
          error = 'not a JSON object';
        }
      }
    } catch (e) {
      error = e.toString();
    }

    if (json == null) {
      return ProjectSummary(
        file: file,
        name: file.uri.pathSegments.last.replaceAll('.dhwproject', ''),
        modified: modified,
        sizeBytes: sizeBytes,
        readable: false,
        error: error,
      );
    }

    var trackCount = 0;
    var clipCount = 0;
    var maxEnd = 0;
    final tracks = json['tracks'];
    if (tracks is List) {
      trackCount = tracks.length;
      for (final t in tracks) {
        if (t is! Map) continue;
        final clips = t['clips'];
        if (clips is! List) continue;
        clipCount += clips.length;
        for (final c in clips) {
          if (c is! Map) continue;
          final start = (c['start'] as num?)?.toInt() ?? 0;
          final dur = (c['duration'] as num?)?.toInt() ?? 0;
          if (start + dur > maxEnd) maxEnd = start + dur;
        }
      }
    }

    final settings = json['settings'];
    final assets = json['assets'];

    return ProjectSummary(
      file: file,
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? json['name'] as String
          : file.uri.pathSegments.last.replaceAll('.dhwproject', ''),
      modified: modified,
      sizeBytes: sizeBytes,
      formatVersion: (json['format_version'] as num?)?.toInt(),
      sampleRate: settings is Map
          ? (settings['sample_rate'] as num?)?.toInt()
          : null,
      trackCount: trackCount,
      clipCount: clipCount,
      assetCount: assets is List ? assets.length : 0,
      durationFrames: maxEnd,
    );
  }
}

/// A project plus when the user last opened it, for the recents list.
class RecentProject {
  const RecentProject({required this.summary, required this.lastOpened});

  final ProjectSummary summary;
  final DateTime lastOpened;
}

class ProjectRepository {
  ProjectRepository({Directory? directory}) : _dirOverride = directory;

  final Directory? _dirOverride;
  static const String extension = '.dhwproject';

  Future<Directory> projectsDir() async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/projects');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Resume file for a crash. Deliberately separate from `projects/` so a
  /// half-finished crash copy can never masquerade as a saved project.
  Future<File> resumeFile() async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/recovery');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/last-session.dhwproject');
  }

  /// Written after a *clean* exit. Its presence at boot means the previous run
  /// ended in a crash or was killed, so the resume file is worth offering.
  Future<File> _cleanExitMarker() async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/recovery');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/clean-exit.marker');
  }

  // ------------------------------------------------------------- recovery

  /// Persists the live document for crash recovery. Never keeps a `.dhwbak`
  /// (a second generation copy of a crash file is noise) and never throws:
  /// a failed autosave must not interrupt editing.
  Future<bool> writeResume(
    String contents, {
    required String projectId,
    required String name,
    required String sourcePath,
  }) async {
    try {
      final file = await resumeFile();
      // The identity of the source file is stored alongside the document so
      // recovery can put the user back on the same project, not a copy.
      final payload = _withRecoveryMetadata(
        contents,
        projectId: projectId,
        name: name,
        sourcePath: sourcePath,
      );
      // Keep the previous generation: if the process dies mid-rename the
      // recovery offer can still fall back to a document that really parses.
      final result = await AtomicFile.writeString(file, payload, keepBackup: true);
      return result.ok;
    } catch (_) {
      return false;
    }
  }

  /// The crash-recovery candidate, or null when the last run exited cleanly
  /// or there is nothing to recover.
  Future<RecoveryCandidate?> findRecovery() async {
    try {
      final marker = await _cleanExitMarker();
      final resume = await resumeFile();
      if (!await resume.exists()) return null;
      if (await marker.exists()) {
        // Clean exit: the resume file is stale. Drop it so it cannot be
        // offered twice, and let the caller start fresh.
        await resume.delete();
        return null;
      }
      // AtomicFile only guarantees "non-empty", not "parses". A crash copy
      // that is half a JSON document must never reach the engine, so the
      // candidate is validated here and the backup generation is tried next.
      final read = await _readValidJson(resume);
      if (read == null) return null;
      return RecoveryCandidate(
        file: resume,
        contents: read.contents,
        recoveredFromBackup: read.recovered,
        sourcePath: _recoveryMeta(read.contents, 'source_path'),
        name: _recoveryMeta(read.contents, 'name'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads [target] only if the bytes are a JSON object; otherwise tries the
  /// `.dhwbak` generation. Returns null when neither generation is usable.
  static Future<AtomicFileRead?> _readValidJson(File target) async {
    for (final candidate in [
      target,
      File('${target.path}${AtomicFile.backupSuffix}'),
    ]) {
      try {
        if (!await candidate.exists()) continue;
        final text = await candidate.readAsString();
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          return AtomicFileRead(
            contents: text,
            recovered: candidate.path != target.path,
            source: candidate,
          );
        }
      } catch (_) {
        // Try the next generation.
      }
    }
    return null;
  }

  /// Folds the crash copy into a real project file and retires the crash copy.
  Future<File> acceptRecovery(RecoveryCandidate candidate, {String? asName}) async {
    final name = asName ?? candidate.name ?? 'Recovered Session';
    final file = await uniqueFileFor(name);
    final named = _withRenamedProject(
      _stripRecoveryMetadata(candidate.contents),
      sanitiseName(name),
    );
    final result = await AtomicFile.writeString(file, named);
    if (!result.ok) {
      throw FileSystemException(
        'Could not save recovered project: ${result.error}',
        file.path,
      );
    }
    if (await candidate.file.exists()) await candidate.file.delete();
    return file;
  }

  /// Discards a crash copy. Called when the user chooses to start fresh, so a
  /// declined recovery is not offered again on the next launch.
  Future<void> discardRecovery(RecoveryCandidate candidate) async {
    try {
      if (await candidate.file.exists()) await candidate.file.delete();
    } catch (_) {}
    await markCleanExit();
  }

  /// Marks the session as cleanly finished; the next boot will not offer
  /// crash recovery.
  Future<void> markCleanExit() async {
    try {
      final marker = await _cleanExitMarker();
      await AtomicFile.writeString(marker, 'ok');
      final resume = await resumeFile();
      if (await resume.exists()) await resume.delete();
    } catch (_) {
      // Nothing to do: a failed marker write only costs one extra prompt.
    }
  }

  static const String _metaKey = '_dhwoni_recovery';

  static String _withRecoveryMetadata(
    String contents, {
    required String projectId,
    required String name,
    required String sourcePath,
  }) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) return contents;
      decoded[_metaKey] = {
        'source_path': sourcePath,
        'name': name,
        'project_id': projectId,
      };
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return contents;
    }
  }

  static String? _recoveryMeta(String contents, String key) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return null;
      final meta = decoded[_metaKey];
      if (meta is! Map) return null;
      final value = meta[key];
      return value is String && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    }
  }

  static String _stripRecoveryMetadata(String contents) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) return contents;
      decoded.remove(_metaKey);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return contents;
    }
  }

  // -------------------------------------------------------------- recents

  Future<File> _recentsFile() async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/recovery');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/recents.json');
  }

  /// Records that a project was opened. Newest first, de-duplicated by path,
  /// capped so the list stays a shortcut rather than a second browser.
  Future<void> recordOpen(File project) async {
    try {
      final entries = await _readRecents();
      final key = project.path;
      entries.removeWhere((e) => e['path'] == key);
      entries.insert(0, {
        'path': key,
        'name': project.uri.pathSegments.last.replaceAll(extension, ''),
        'opened_at': DateTime.now().toIso8601String(),
      });
      final kept = entries.take(12).toList();
      final file = await _recentsFile();
      await AtomicFile.writeString(
        file,
        const JsonEncoder.withIndent('  ').convert({'recents': kept}),
      );
    } catch (_) {
      // Recents are a convenience; never let them break an open.
    }
  }

  /// Recent projects that still exist on disk. Entries pointing at deleted
  /// files are pruned rather than shown as dead links.
  Future<List<RecentProject>> recents() async {
    final out = <RecentProject>[];
    for (final entry in await _readRecents()) {
      final path = entry['path'];
      if (path is! String) continue;
      final file = File(path);
      if (!await file.exists()) continue;
      try {
        final stat = await file.stat();
        out.add(RecentProject(
          summary: ProjectSummary.inspect(file, sizeBytes: stat.size),
          lastOpened: DateTime.tryParse('${entry['opened_at']}') ??
              stat.modified,
        ));
      } catch (_) {
        // Skip entries we cannot inspect.
      }
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _readRecents() async {
    try {
      final file = await _recentsFile();
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return [];
      final list = decoded['recents'];
      if (list is! List) return [];
      return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    } catch (_) {
      // A corrupt recents file must not stop the app from starting.
      return [];
    }
  }

  /// Lists every project, newest first. Damaged files are included but flagged
  /// so the user can see and delete them rather than wondering where a project
  /// went.
  Future<List<ProjectSummary>> list() async {
    final dir = await projectsDir();
    final out = <ProjectSummary>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith(extension)) continue;
      try {
        final stat = await entity.stat();
        out.add(ProjectSummary.inspect(entity, sizeBytes: stat.size));
      } catch (_) {
        // Unreadable entry: skip rather than abort the listing.
      }
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  /// Resolves a unique, filesystem-safe path for a project name.
  ///
  /// Collisions get a numeric suffix rather than overwriting — silently
  /// clobbering an existing project is the worst possible behaviour here.
  Future<File> uniqueFileFor(String name) async {
    final dir = await projectsDir();
    final safe = sanitiseName(name);
    var candidate = File('${dir.path}/$safe$extension');
    var n = 2;
    while (await candidate.exists()) {
      candidate = File('${dir.path}/$safe ($n)$extension');
      n++;
    }
    return candidate;
  }

  static String sanitiseName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[^A-Za-z0-9 _\-()]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'Untitled Session';
    // Guard against path traversal and reserved-looking names.
    if (cleaned == '.' || cleaned == '..') return 'Untitled Session';
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  Future<File> create(String name, String contents) async {
    final file = await uniqueFileFor(name);
    // The document's own `name` must match the file the user chose, otherwise
    // the Project Browser and the app title bar would disagree about what the
    // project is called.
    final named = _withRenamedProject(contents, sanitiseName(name));
    final result = await AtomicFile.writeString(file, named);
    if (!result.ok) {
      throw FileSystemException(
        'Could not create project: ${result.error}',
        file.path,
      );
    }
    return file;
  }

  /// Saves over an existing project, keeping a backup of the previous version.
  Future<bool> save(File file, String contents) async {
    final result = await AtomicFile.writeString(file, contents, keepBackup: true);
    return result.ok;
  }

  Future<File> duplicate(ProjectSummary source, {String? newName}) async {
    final contents = await source.file.readAsString();
    final name = newName ?? '${source.name} copy';
    // Duplicating must not carry the old project's identity, or two files would
    // claim the same project id.
    final copy = _withNewIdentity(contents, newName: name);
    return create(name, copy);
  }

  /// Backs a project up beside the originals with a timestamped name.
  Future<File?> backup(ProjectSummary source) async {
    final dir = await projectsDir();
    final backups = Directory('${dir.path}/backups');
    if (!await backups.exists()) await backups.create(recursive: true);

    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    final target =
        File('${backups.path}/${sanitiseName(source.name)} $stamp$extension');

    final contents = await source.file.readAsString();
    final result = await AtomicFile.writeString(target, contents);
    return result.ok ? target : null;
  }

  Future<void> delete(ProjectSummary summary) async {
    // Move the previous version aside first: an accidental delete should be
    // recoverable, so we do not unlink the only copy immediately.
    final backupTarget =
        File('${summary.file.path}${AtomicFile.backupSuffix}');
    if (await summary.file.exists()) {
      if (!await backupTarget.exists()) {
        try {
          await summary.file.copy(backupTarget.path);
        } catch (_) {
          // Backup is best effort; deletion still proceeds.
        }
      }
      await summary.file.delete();
    }
  }

  Future<void> rename(ProjectSummary summary, String newName) async {
    final dir = await projectsDir();
    final safe = sanitiseName(newName);
    final target = File('${dir.path}/$safe$extension');
    if (target.path != summary.file.path && await target.exists()) {
      throw FileSystemException('A project with that name already exists', target.path);
    }

    // Rewrite the document's own name so the file and its contents agree.
    final contents = await summary.file.readAsString();
    final updated = _withRenamedProject(contents, safe);
    final result =
        await AtomicFile.writeString(summary.file, updated, keepBackup: true);
    if (!result.ok) {
      throw FileSystemException('Could not rename project', summary.file.path);
    }

    if (target.path != summary.file.path) {
      await summary.file.rename(target.path);
    }
  }

  /// Best-effort rewrite of the `name` field without a full engine round trip.
  /// Falls back to the original text when the document is not an object.
  static String _withRenamedProject(String contents, String name) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) return contents;
      decoded['name'] = name;
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return contents;
    }
  }

  static String _withNewIdentity(String contents, {required String newName}) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) return contents;
      decoded['name'] = newName;
      // A duplicate is a distinct project; give it a fresh id so anything that
      // keys on project id cannot conflate the two.
      decoded['id'] = 'prj_${DateTime.now().microsecondsSinceEpoch}';
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return contents;
    }
  }

  /// Detects assets whose backing file no longer exists (R-PROJ-06).
  ///
  /// Returns asset ids and the stored paths that are missing. Media lives under
  /// `<documents>/media/inbox`, so a relative `path` is resolved against that.
  /// Copies a replacement file into the media inbox and rewrites the project so
  /// the asset points at it (matrix R-PROJ-06 / R-MEDIA relink).
  ///
  /// The replacement is *copied*, never referenced in place: a transient
  /// content-URI or a path on a removable volume would break again the moment
  /// the session is reopened (R-PROJ-08).
  ///
  /// Returns the new stored path. Throws if the file cannot be read.
  Future<String> relink(
    File projectFile,
    MissingAsset asset,
    File replacement,
  ) async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final inbox = Directory('${base.path}/media/inbox');
    if (!await inbox.exists()) await inbox.create(recursive: true);

    final extension = _extensionOf(replacement.path);
    // @-separated so the asset name and the copy number cannot be confused,
    // and so a name that already ends in a number stays unambiguous.
    final stem = sanitiseName(asset.name)
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final baseStem = stem.isEmpty ? asset.assetId : stem;

    var target = File('${inbox.path}/$baseStem.$extension');
    var n = 2;
    while (await target.exists()) {
      // Never overwrite existing media: another asset may already use it.
      target = File('${inbox.path}/${baseStem}_$n.$extension');
      n++;
    }
    final storedName = target.uri.pathSegments.last;
    await replacement.copy(target.path);

    final contents = await projectFile.readAsString();
    final decoded = jsonDecode(contents);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('project is not a JSON object');
    }
    final assets = decoded['assets'];
    if (assets is! List) {
      throw const FormatException('project has no assets array');
    }
    var replaced = false;
    for (final a in assets) {
      if (a is! Map) continue;
      if (a['id'] != asset.assetId) continue;
      a['path'] = storedName;
      a['missing'] = false;
      a['file_size'] = await target.length();
      // A stale checksum would make the relinked asset look corrupt.
      a.remove('checksum');
      replaced = true;
    }
    if (!replaced) {
      throw StateError('asset ${asset.assetId} is not in this project');
    }

    final written = await AtomicFile.writeString(
      projectFile,
      const JsonEncoder.withIndent('  ').convert(decoded),
      keepBackup: true,
    );
    if (!written.ok) {
      // Roll the copy back so a failed rewrite does not leak orphan media.
      try {
        await target.delete();
      } catch (_) {}
      throw FileSystemException(
        'Could not update the project: ${written.error}',
        projectFile.path,
      );
    }
    return storedName;
  }

  static String _extensionOf(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return 'wav';
    final ext = path.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'wav';
  }

  /// Copies a replacement file into the media inbox and returns the stored
  /// name, without touching a project file (R-PROJ-06).
  ///
  /// This is the live-project half of `relink`: the open document already holds
  /// the truth, so rewriting the on-disk project here would race the autosave.
  /// The caller applies `relink_asset` to the engine and lets the normal save
  /// path persist it.
  ///
  /// Never overwrites existing media — another asset may already use the name.
  Future<String> relinkStored(
    File replacement, {
    required String name,
    required String assetId,
  }) async {
    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final inbox = Directory('${base.path}/media/inbox');
    if (!await inbox.exists()) await inbox.create(recursive: true);

    final extension = _extensionOf(replacement.path);
    final stem = sanitiseName(name)
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final baseStem = stem.isEmpty ? assetId : stem;

    var target = File('${inbox.path}/$baseStem.$extension');
    var n = 2;
    while (await target.exists()) {
      target = File('${inbox.path}/${baseStem}_$n.$extension');
      n++;
    }
    await replacement.copy(target.path);
    return target.uri.pathSegments.last;
  }

  Future<List<MissingAsset>> findMissingMedia(File projectFile) async {
    final contents = await projectFile.readAsString();
    final decoded = jsonDecode(contents);
    if (decoded is! Map<String, dynamic>) return const [];

    final base = _dirOverride ?? await getApplicationDocumentsDirectory();
    final assets = decoded['assets'];
    if (assets is! List) return const [];

    final missing = <MissingAsset>[];
    for (final a in assets) {
      if (a is! Map) continue;
      final id = a['id'] as String?;
      final path = a['path'] as String?;
      if (id == null || path == null) continue;

      final file = File('${base.path}/media/inbox/$path');
      if (!await file.exists()) {
        missing.add(MissingAsset(
          assetId: id,
          name: (a['name'] as String?) ?? path,
          storedPath: path,
          channels: (a['channels'] as num?)?.toInt() ?? 2,
          fileSize: (a['file_size'] as num?)?.toInt() ?? 0,
          durationSec: (a['duration_sec'] as num?)?.toDouble() ??
              ((a['frames'] as num?)?.toDouble() ?? 0) /
                  ((a['sample_rate'] as num?)?.toDouble() ?? 48000),
        ));
      }
    }
    return missing;
  }
}

/// A crash copy offered to the user at boot.
class RecoveryCandidate {
  const RecoveryCandidate({
    required this.file,
    required this.contents,
    required this.recoveredFromBackup,
    this.sourcePath,
    this.name,
  });

  final File file;
  final String contents;
  final bool recoveredFromBackup;
  final String? sourcePath;
  final String? name;
}

class MissingAsset {
  const MissingAsset({
    required this.assetId,
    required this.name,
    required this.storedPath,
    this.channels = 2,
    this.fileSize = 0,
    this.durationSec = 0.0,
  });

  final String assetId;
  final String name;
  final String storedPath;
  final int channels;
  final int fileSize;
  final double durationSec;

  /// Whether a candidate replacement is a believable stand-in for this asset.
  ///
  /// Only evidence the project itself recorded is used. Duration is the load
  /// bearing signal: a replacement of a wildly different length would desync
  /// every clip that references it, which is worse than leaving it missing.
  bool acceptsCandidate({required int bytes, required double seconds}) {
    if (bytes == 0) return false;
    if (durationSec > 0 && seconds > 0) {
      final delta = (seconds - durationSec).abs();
      return delta <= (durationSec * 0.05) + 0.05;
    }
    // Nothing recorded to compare against: accept, but the caller reports
    // that the match is unverified.
    return true;
  }
}
