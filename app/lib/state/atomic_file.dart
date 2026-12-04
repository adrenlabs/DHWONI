// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Crash-safe file writes.
//
// DHWONI_RELEASE_REQUIREMENTS.md §5.2: "Keep source media unmodified; use
// atomic writes for projects and exports."
//
// A plain `File.writeAsString` truncates the target before the new bytes are on
// disk. If the process dies, the battery dies, or storage fills mid-write, the
// user is left with a truncated project — the one file that must never be lost.
//
// Strategy (the standard POSIX-safe sequence):
//
//   1. Write the full payload to a sibling temp file.
//   2. Flush it to durable storage (`flush`).
//   3. Atomically rename it over the target.
//
// Rename within one directory is atomic on both Android (ext4/f2fs) and Linux,
// so a reader either sees the entire old file or the entire new one — never a
// half-written mix. The temp file is a sibling, not /tmp, because rename is only
// atomic within a filesystem.
import 'dart:io';

/// Result of a save attempt, so callers can report honestly rather than assume.
class AtomicWriteResult {
  const AtomicWriteResult({
    required this.ok,
    required this.target,
    this.backup,
    this.error,
  });

  final bool ok;
  final File target;

  /// Previous good copy, retained when [keepBackup] was requested.
  final File? backup;
  final String? error;
}

class AtomicFile {
  AtomicFile._();

  /// Suffix of the in-flight temp file. Begins with '.' so it is hidden and is
  /// never mistaken for a real project by directory listings.
  static const String tempSuffix = '.dhwpart';

  /// Suffix of the retained previous version.
  static const String backupSuffix = '.dhwbak';

  /// Writes [contents] to [target] atomically.
  ///
  /// When [keepBackup] is true and [target] already exists, the previous good
  /// file is copied to `<target>.dhwbak` first, so a later corruption can be
  /// recovered from even after a successful overwrite.
  static Future<AtomicWriteResult> writeString(
    File target,
    String contents, {
    bool keepBackup = false,
  }) async {
    final parent = target.parent;
    final temp = File('${target.path}$tempSuffix');
    File? backup;

    try {
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }

      if (keepBackup && await target.exists()) {
        backup = File('${target.path}$backupSuffix');
        // Write the backup through the same atomic path: a crash while
        // snapshotting must not destroy the file we are trying to protect.
        await target.copy('${backup.path}$tempSuffix');
        await File('${backup.path}$tempSuffix').rename(backup.path);
      }

      // 1 + 2: write and force to durable storage before the rename.
      final sink = await temp.open(mode: FileMode.writeOnly);
      try {
        await sink.writeString(contents);
        await sink.flush();
      } finally {
        await sink.close();
      }

      // 3: atomic replace.
      await temp.rename(target.path);

      return AtomicWriteResult(ok: true, target: target, backup: backup);
    } catch (error) {
      // Leave the original untouched. Clean up the temp file so a failed save
      // does not accumulate debris, but never touch `target`.
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // Cleanup failure must not mask the original error.
      }
      return AtomicWriteResult(
        ok: false,
        target: target,
        backup: backup,
        error: error.toString(),
      );
    }
  }

  /// Reads [target], falling back to its backup when the primary is missing or
  /// empty. Returns null when neither yields usable content.
  ///
  /// An empty file is treated as corrupt rather than valid: the only way a
  /// project file becomes zero-length is a failed write, which is precisely the
  /// case the backup exists for.
  static Future<AtomicFileRead?> readWithRecovery(File target) async {
    final primary = await _tryRead(target);
    if (primary != null) {
      return AtomicFileRead(contents: primary, recovered: false);
    }
    final backupFile = File('${target.path}$backupSuffix');
    final backup = await _tryRead(backupFile);
    if (backup != null) {
      return AtomicFileRead(
        contents: backup,
        recovered: true,
        source: backupFile,
      );
    }
    return null;
  }

  static Future<String?> _tryRead(File file) async {
    try {
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      return text.trim().isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// Removes stale temp files left behind by a process that died mid-write.
  /// Safe to call at boot; never touches real project files.
  static Future<int> cleanStaleTemps(Directory dir) async {
    if (!await dir.exists()) return 0;
    var removed = 0;
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith(tempSuffix)) {
        try {
          await entity.delete();
          removed++;
        } catch (_) {
          // Best effort.
        }
      }
    }
    return removed;
  }
}

class AtomicFileRead {
  const AtomicFileRead({
    required this.contents,
    required this.recovered,
    this.source,
  });

  final String contents;

  /// True when the primary file was unusable and the backup was used.
  final bool recovered;

  /// The file the content actually came from, when it differs from the primary.
  final File? source;
}
