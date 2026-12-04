// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Tests for crash-safe project writes (matrix R-SEC-04 / A-14).
//
// The properties under test are the ones that actually matter for user data:
//   1. A completed write is fully visible.
//   2. A failed write leaves the previous good file byte-identical.
//   3. A truncated/zero-length file is detected and the backup is used.
//   4. Debris from a process killed mid-write is cleaned up.
//
// These run against a real temporary directory, not a mock filesystem, so the
// rename semantics being relied on are the real ones.
import 'dart:io';

import 'package:dhwoni/state/atomic_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late File target;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dhwoni_atomic_test');
    target = File('${dir.path}/session.dhwproject');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('atomic write', () {
    test('writes the full payload and leaves no temp file', () async {
      final result = await AtomicFile.writeString(target, '{"v":2}');
      expect(result.ok, isTrue);
      expect(await target.readAsString(), '{"v":2}');
      expect(await File('${target.path}${AtomicFile.tempSuffix}').exists(),
          isFalse);
    });

    test('creates missing parent directories', () async {
      final nested = File('${dir.path}/a/b/c/session.dhwproject');
      final result = await AtomicFile.writeString(nested, 'x');
      expect(result.ok, isTrue);
      expect(await nested.readAsString(), 'x');
    });

    test('replaces an existing file completely, not partially', () async {
      await AtomicFile.writeString(target, 'short');
      await AtomicFile.writeString(target, 'a much longer payload than before');
      expect(await target.readAsString(), 'a much longer payload than before');
    });

    test('keeps a backup of the previous good file when asked', () async {
      await AtomicFile.writeString(target, 'generation-1');
      final second =
          await AtomicFile.writeString(target, 'generation-2', keepBackup: true);

      expect(second.ok, isTrue);
      expect(await target.readAsString(), 'generation-2');
      final backup = File('${target.path}${AtomicFile.backupSuffix}');
      expect(await backup.exists(), isTrue);
      expect(await backup.readAsString(), 'generation-1');
    });

    test('a failed write leaves the previous file untouched', () async {
      await AtomicFile.writeString(target, 'good-content');

      // Force a failure by making the target's directory read-only, so the
      // temp file cannot be created. The original must survive verbatim.
      await Process.run('chmod', ['500', dir.path]);
      try {
        final result = await AtomicFile.writeString(target, 'new-content');
        expect(result.ok, isFalse);
        expect(result.error, isNotNull);
      } finally {
        await Process.run('chmod', ['700', dir.path]);
      }

      expect(await target.readAsString(), 'good-content');
      expect(await File('${target.path}${AtomicFile.tempSuffix}').exists(),
          isFalse);
    });
  });

  group('recovery', () {
    test('reads the primary file when it is healthy', () async {
      await AtomicFile.writeString(target, '{"ok":true}');
      final read = await AtomicFile.readWithRecovery(target);
      expect(read, isNotNull);
      expect(read!.contents, '{"ok":true}');
      expect(read.recovered, isFalse);
    });

    // This is the interruption case: the process died after truncating the
    // target but before the payload landed.
    test('falls back to the backup when the primary is zero-length', () async {
      await AtomicFile.writeString(target, '{"gen":1}');
      await AtomicFile.writeString(target, '{"gen":2}', keepBackup: true);

      await target.writeAsString(''); // simulate an interrupted write

      final read = await AtomicFile.readWithRecovery(target);
      expect(read, isNotNull);
      expect(read!.recovered, isTrue);
      expect(read.contents, '{"gen":1}');
      expect(read.source!.path, endsWith(AtomicFile.backupSuffix));
    });

    test('falls back to the backup when the primary is missing', () async {
      await AtomicFile.writeString(target, '{"gen":1}');
      await AtomicFile.writeString(target, '{"gen":2}', keepBackup: true);
      await target.delete();

      final read = await AtomicFile.readWithRecovery(target);
      expect(read, isNotNull);
      expect(read!.recovered, isTrue);
      expect(read.contents, '{"gen":1}');
    });

    test('returns null when both primary and backup are unusable', () async {
      final read = await AtomicFile.readWithRecovery(target);
      expect(read, isNull);
    });

    test('a zero-length primary with no backup reports nothing usable',
        () async {
      await target.writeAsString('');
      final read = await AtomicFile.readWithRecovery(target);
      expect(read, isNull);
    });
  });

  group('debris cleanup', () {
    test('removes stale temp files but never real project files', () async {
      final real = File('${dir.path}/keep.dhwproject');
      await AtomicFile.writeString(real, '{"keep":1}');
      final stale = File('${dir.path}/session.dhwproject${AtomicFile.tempSuffix}');
      await stale.writeAsString('half-written');
      final stale2 = File('${dir.path}/other.dhwproject${AtomicFile.tempSuffix}');
      await stale2.writeAsString('half-written');

      final removed = await AtomicFile.cleanStaleTemps(dir);

      expect(removed, 2);
      expect(await stale.exists(), isFalse);
      expect(await stale2.exists(), isFalse);
      expect(await real.exists(), isTrue,
          reason: 'cleanup must not delete real projects');
      expect(await real.readAsString(), '{"keep":1}');
    });

    test('cleanup on a missing directory is a no-op', () async {
      final gone = Directory('${dir.path}/nope');
      expect(await AtomicFile.cleanStaleTemps(gone), 0);
    });
  });
}
