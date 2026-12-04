// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Project repository tests (R-PROJ-01/02/05/06/10).
// Runs against a real temp directory so rename/backup semantics are real.
import 'dart:convert';
import 'dart:io';

import 'package:dhwoni/state/project_repository.dart';
import 'package:flutter_test/flutter_test.dart';

String projectJson({
  String name = 'Session',
  String id = 'prj_1',
  int sampleRate = 48000,
  List<Map<String, dynamic>>? tracks,
  List<Map<String, dynamic>>? assets,
}) =>
    const JsonEncoder.withIndent('  ').convert({
      'format_version': 2,
      'id': id,
      'name': name,
      'settings': {'sample_rate': sampleRate, 'bit_depth': 24},
      'assets': assets ?? const [],
      'tracks': tracks ??
          [
            {
              'id': 'trk_1',
              'name': 'DX',
              'clips': [
                {'id': 'clip_1', 'start': 0, 'duration': 48000},
                {'id': 'clip_2', 'start': 48000, 'duration': 24000},
              ],
            },
          ],
    });

void main() {
  late Directory dir;
  late ProjectRepository repo;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dhwoni_repo');
    repo = ProjectRepository(directory: dir);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('create', () {
    test('creates a project file and lists it', () async {
      final file = await repo.create('My Session', projectJson());
      expect(await file.exists(), isTrue);

      final list = await repo.list();
      expect(list, hasLength(1));
      expect(list.first.name, 'My Session');
      expect(list.first.readable, isTrue);
    });

    test('sanitises hostile names instead of creating odd paths', () async {
      final file = await repo.create('../../etc/passwd', projectJson());
      expect(file.path, isNot(contains('..')));
      expect(file.path, contains('projects'));
    });

    test('never overwrites an existing project on create', () async {
      final a = await repo.create('Same', projectJson(id: 'prj_a'));
      final b = await repo.create('Same', projectJson(id: 'prj_b'));
      expect(a.path, isNot(b.path));
      expect(await a.exists(), isTrue);
      expect(await b.exists(), isTrue);
    });

    test('a blank name still produces a usable file', () async {
      final file = await repo.create('   ', projectJson());
      expect(await file.exists(), isTrue);
      expect(file.path, contains('Untitled Session'));
    });
  });

  group('listing and metadata', () {
    test('extracts counts without booting the engine', () async {
      await repo.create('Meta', projectJson());
      final s = (await repo.list()).single;
      expect(s.trackCount, 1);
      expect(s.clipCount, 2);
      expect(s.sampleRate, 48000);
      expect(s.formatVersion, 2);
      expect(s.durationFrames, 72000);
      expect(s.duration!.inMilliseconds, closeTo(1500, 10));
    });

    test('sorts newest first', () async {
      final first = await repo.create('Older', projectJson(name: 'Older'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await repo.create('Newer', projectJson(name: 'Newer'));

      // Ensure distinct mtimes even on coarse filesystems.
      await first.setLastModified(DateTime.now().subtract(const Duration(hours: 1)));

      final names = (await repo.list()).map((s) => s.name).toList();
      expect(names.first, 'Newer');
    });

    test('a corrupt project is listed but flagged, not hidden', () async {
      await repo.create('Good', projectJson());
      final bad = File('${(await repo.projectsDir()).path}/Broken.dhwproject');
      await bad.writeAsString('{not json');

      final list = await repo.list();
      expect(list, hasLength(2));
      final broken = list.firstWhere((s) => s.fileName.startsWith('Broken'));
      expect(broken.readable, isFalse);
      expect(broken.error, isNotNull);
    });

    test('an empty project file is flagged unreadable', () async {
      final empty = File('${(await repo.projectsDir()).path}/Empty.dhwproject');
      await empty.writeAsString('');
      final s = (await repo.list()).single;
      expect(s.readable, isFalse);
      expect(s.error, contains('empty'));
    });

    test('non-project files in the directory are ignored', () async {
      await repo.create('Real', projectJson());
      await File('${(await repo.projectsDir()).path}/notes.txt')
          .writeAsString('ignore me');
      expect(await repo.list(), hasLength(1));
    });
  });

  group('save', () {
    test('saves and keeps a backup of the previous version', () async {
      final file = await repo.create('S', projectJson(name: 'S'));
      final ok = await repo.save(file, projectJson(name: 'S updated'));
      expect(ok, isTrue);

      final text = await file.readAsString();
      expect(text, contains('S updated'));
      final backup = File('${file.path}.dhwbak');
      expect(await backup.exists(), isTrue);
      expect(await backup.readAsString(), contains('"S"'));
    });
  });

  group('duplicate', () {
    test('duplicating produces a separate file with a fresh identity', () async {
      final original = await repo.create('Base', projectJson(id: 'prj_orig'));
      final summary = (await repo.list()).single;
      final copy = await repo.duplicate(summary);

      expect(copy.path, isNot(original.path));
      final decoded = jsonDecode(await copy.readAsString()) as Map;
      expect(decoded['name'], 'Base copy');
      expect(decoded['id'], isNot('prj_orig'),
          reason: 'a duplicate must not share the original project id');
    });

    test('duplicating twice does not overwrite the first copy', () async {
      await repo.create('Twice', projectJson());
      final s = (await repo.list()).single;
      final c1 = await repo.duplicate(s);
      final c2 = await repo.duplicate(s);
      expect(c1.path, isNot(c2.path));
      expect((await repo.list()), hasLength(3));
    });
  });

  group('backup', () {
    test('creates a timestamped copy that still opens', () async {
      final file = await repo.create('B', projectJson());
      final s = (await repo.list()).single;
      final backup = await repo.backup(s);

      expect(backup, isNotNull);
      expect(await backup!.exists(), isTrue);
      final decoded = jsonDecode(await backup.readAsString()) as Map;
      expect(decoded['name'], 'B');
      expect(await file.exists(), isTrue, reason: 'original must remain');
    });
  });

  group('rename', () {
    test('renames the file and the document together', () async {
      await repo.create('Old', projectJson(name: 'Old'));
      final s = (await repo.list()).single;
      await repo.rename(s, 'New Name');

      final list = await repo.list();
      expect(list.single.name, 'New Name');
      expect(list.single.fileName, 'New Name.dhwproject');
    });

    test('refuses to rename onto an existing project', () async {
      await repo.create('A', projectJson(name: 'A'));
      await repo.create('B', projectJson(name: 'B'));
      final list = await repo.list();
      final a = list.firstWhere((s) => s.name == 'A');

      expect(() => repo.rename(a, 'B'), throwsA(isA<FileSystemException>()));
      // Both survive untouched.
      expect(await repo.list(), hasLength(2));
    });
  });

  group('delete', () {
    test('removes the project but leaves a recoverable backup', () async {
      await repo.create('Doomed', projectJson());
      final s = (await repo.list()).single;
      final path = s.file.path;

      await repo.delete(s);

      expect(await repo.list(), isEmpty);
      expect(await File(path).exists(), isFalse);
      expect(await File('$path.dhwbak').exists(), isTrue,
          reason: 'an accidental delete must be recoverable');
    });

    test('deleting one project leaves others intact', () async {
      await repo.create('Keep', projectJson(name: 'Keep'));
      await repo.create('Drop', projectJson(name: 'Drop'));
      final drop = (await repo.list()).firstWhere((s) => s.name == 'Drop');
      await repo.delete(drop);

      final remaining = await repo.list();
      expect(remaining, hasLength(1));
      expect(remaining.single.name, 'Keep');
    });
  });

  group('missing media (R-PROJ-06)', () {
    test('reports assets whose file is gone', () async {
      final mediaDir = Directory('${dir.path}/media/inbox');
      await mediaDir.create(recursive: true);
      await File('${mediaDir.path}/present.wav').writeAsBytes([1, 2, 3]);

      final file = await repo.create(
        'Media',
        projectJson(assets: [
          {'id': 'asset_1', 'name': 'present.wav', 'path': 'present.wav'},
          {'id': 'asset_2', 'name': 'gone.wav', 'path': 'gone.wav'},
        ]),
      );

      final missing = await repo.findMissingMedia(file);
      expect(missing, hasLength(1));
      expect(missing.single.assetId, 'asset_2');
      expect(missing.single.name, 'gone.wav');
    });

    test('no assets means no missing media', () async {
      final file = await repo.create('Clean', projectJson(assets: []));
      expect(await repo.findMissingMedia(file), isEmpty);
    });
  });

  group('relink (R-PROJ-06)', () {
    test('copies the replacement into the inbox and repoints the asset',
        () async {
      final project = await repo.create('Relink', jsonEncode({
        'format_version': 2,
        'id': 'prj_relink',
        'name': 'Relink',
        'tracks': [],
        'assets': [
          {
            'id': 'asset_1',
            'name': 'Room Tone',
            'path': 'room_tone.wav',
            'channels': 2,
            'file_size': 100,
            'duration_sec': 2.0,
            'checksum': 'stale',
          },
        ],
      }));

      // The media the project expects is gone.
      final missing = await repo.findMissingMedia(project);
      expect(missing, hasLength(1));

      final replacement =
          File('${dir.path}/elsewhere/Room Tone.wav');
      await replacement.parent.create(recursive: true);
      await replacement.writeAsBytes(List.filled(1000, 7));

      final stored = await repo.relink(project, missing.first, replacement);
      expect(stored, endsWith('.wav'));

      // The copy lives in the app-managed inbox, not at the source path.
      final inbox = File('${dir.path}/media/inbox/$stored');
      expect(await inbox.exists(), isTrue);
      expect(await inbox.length(), 1000);

      // The project now resolves cleanly, with no stale checksum left behind.
      expect(await repo.findMissingMedia(project), isEmpty);
      final decoded =
          jsonDecode(await project.readAsString()) as Map<String, dynamic>;
      final asset = (decoded['assets'] as List).first as Map;
      expect(asset['path'], stored);
      expect(asset['missing'], false);
      expect(asset.containsKey('checksum'), isFalse,
          reason: 'a stale checksum would make the relinked asset look corrupt');
    });

    test('relinking twice does not overwrite the first copy', () async {
      final project = await repo.create('Twice', jsonEncode({
        'format_version': 2,
        'id': 'prj_twice',
        'name': 'Twice',
        'tracks': [],
        'assets': [
          {'id': 'a1', 'name': 'Take', 'path': 'take.wav', 'duration_sec': 1.0},
          {'id': 'a2', 'name': 'Take', 'path': 'take2.wav', 'duration_sec': 1.0},
        ],
      }));
      final replacement = File('${dir.path}/src/Take.wav');
      await replacement.parent.create(recursive: true);
      await replacement.writeAsBytes([1, 2, 3]);

      final missing = await repo.findMissingMedia(project);
      expect(missing, hasLength(2));
      final first = await repo.relink(project, missing[0], replacement);
      final second = await repo.relink(project, missing[1], replacement);
      expect(first, isNot(second));
      expect(await File('${dir.path}/media/inbox/$first').exists(), isTrue);
      expect(await File('${dir.path}/media/inbox/$second').exists(), isTrue);
    });

    test('a candidate of the wrong length is rejected before it desyncs clips',
        () {
      const asset = MissingAsset(
        assetId: 'a1',
        name: 'VO',
        storedPath: 'vo.wav',
        durationSec: 30.0,
      );
      expect(asset.acceptsCandidate(bytes: 1000, seconds: 30.2), isTrue,
          reason: 'a 0.2 s difference is within tolerance');
      expect(asset.acceptsCandidate(bytes: 1000, seconds: 12.0), isFalse,
          reason: 'a much shorter file would desync every clip using it');
      expect(asset.acceptsCandidate(bytes: 0, seconds: 30.0), isFalse,
          reason: 'an empty file is not a relink candidate');
    });

    test('relinking an asset id that is not in the project throws', () async {
      final project = await repo.create('NoMatch', jsonEncode({
        'format_version': 2,
        'id': 'prj_x',
        'name': 'NoMatch',
        'tracks': [],
        'assets': [],
      }));
      final replacement = File('${dir.path}/s/x.wav');
      await replacement.parent.create(recursive: true);
      await replacement.writeAsBytes([9]);

      expect(
        () => repo.relink(
          project,
          const MissingAsset(assetId: 'ghost', name: 'g', storedPath: 'g.wav'),
          replacement,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
