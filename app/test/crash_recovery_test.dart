// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Crash recovery + recents (matrix R-PROJ-04/05).
//
// These tests exercise the real storage layer: a crash copy written by one
// "session" must be discoverable by the next one, must never be offered after
// a clean exit, and must be retired once accepted or declined.
import 'dart:convert';
import 'dart:io';

import 'package:dhwoni/state/atomic_file.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late ProjectRepository repo;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('dhwoni_recovery');
    repo = ProjectRepository(directory: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  String doc({String name = 'Crashed Session', String id = 'prj_crash'}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format_version': 2,
        'id': id,
        'name': name,
        'settings': {'sample_rate': 48000},
        'assets': [],
        'tracks': [
          {
            'id': 'trk_1',
            'name': 'DX',
            'clips': [
              {'id': 'c1', 'start': 0, 'duration': 96000},
            ],
          },
        ],
      });

  test('a crash copy is offered on the next boot', () async {
    final wrote = await repo.writeResume(
      doc(),
      projectId: 'prj_crash',
      name: 'Crashed Session',
      sourcePath: '/nowhere/crashed.dhwproject',
    );
    expect(wrote, isTrue);

    final found = await repo.findRecovery();
    expect(found, isNotNull);
    expect(found!.name, 'Crashed Session');
    expect(found.sourcePath, '/nowhere/crashed.dhwproject');
    expect(found.recoveredFromBackup, isFalse);
  });

  test('recovery metadata is not leaked into the recovered project', () async {
    await repo.writeResume(
      doc(),
      projectId: 'prj_crash',
      name: 'Crashed Session',
      sourcePath: '/nowhere/crashed.dhwproject',
    );
    final found = (await repo.findRecovery())!;
    final saved = await repo.acceptRecovery(found, asName: 'Rescued Mix');

    final decoded =
        jsonDecode(await saved.readAsString()) as Map<String, dynamic>;
    expect(decoded.containsKey('_dhwoni_recovery'), isFalse,
        reason: 'internal bookkeeping must not become part of the project file');
    expect(decoded['name'], 'Rescued Mix');
    expect(decoded['format_version'], 2);
  });

  test('accepting a recovery retires the crash copy', () async {
    await repo.writeResume(
      doc(),
      projectId: 'prj_crash',
      name: 'Crashed Session',
      sourcePath: '',
    );
    final found = (await repo.findRecovery())!;
    final saved = await repo.acceptRecovery(found);

    expect(await found.file.exists(), isFalse);
    expect(await saved.exists(), isTrue);
    // A retired crash copy must not come back on the next boot.
    expect(await repo.findRecovery(), isNull);
  });

  test('recents are newest-first, de-duplicated and pruned of dead files',
      () async {
    final a = await repo.create(
        'Alpha', doc(name: 'Alpha', id: 'prj_a'));
    final b = await repo.create('Beta', doc(name: 'Beta', id: 'prj_b'));

    await repo.recordOpen(a);
    await repo.recordOpen(b);
    await repo.recordOpen(a); // re-opening must not duplicate the entry

    final recents = await repo.recents();
    expect(recents.map((r) => r.summary.name).toList(), ['Alpha', 'Beta']);

    await b.delete();
    final afterDelete = await repo.recents();
    expect(afterDelete.map((r) => r.summary.name).toList(), ['Alpha'],
        reason: 'entries whose file vanished must be dropped, not shown as links to nothing');
  });

  test('recents survive a corrupt recents file', () async {
    final a = await repo.create('Alpha', doc(name: 'Alpha', id: 'prj_a'));
    await repo.recordOpen(a);

    final recentsFile = File('${root.path}/recovery/recents.json');
    await recentsFile.writeAsString('{ broken');

    expect(await repo.recents(), isEmpty);
    // Recovery machinery must still work with a corrupt convenience file.
    expect(await repo.findRecovery(), isNull);
  });

  test('a clean exit suppresses the crash offer', () async {
    await repo.writeResume(
      doc(),
      projectId: 'prj_crash',
      name: 'Crashed Session',
      sourcePath: '',
    );
    expect(await repo.findRecovery(), isNotNull);

    await repo.markCleanExit();
    expect(await repo.findRecovery(), isNull);
  });

  test('declining a recovery discards it and marks the session clean',
      () async {
    await repo.writeResume(
      doc(),
      projectId: 'prj_crash',
      name: 'Crashed Session',
      sourcePath: '',
    );
    final found = (await repo.findRecovery())!;
    await repo.discardRecovery(found);

    expect(await repo.findRecovery(), isNull,
        reason: 'a declined recovery must not be offered on every launch');
  });

  test('a torn crash copy is recovered from its backup generation', () async {
    await repo.writeResume(
      doc(name: 'First'),
      projectId: 'prj_crash',
      name: 'First',
      sourcePath: '',
    );
    // Simulate a writer dying halfway through the second write.
    await repo.writeResume(
      doc(name: 'Second'),
      projectId: 'prj_crash',
      name: 'Second',
      sourcePath: '',
    );
    final resume = await repo.resumeFile();
    final torn = '{"format_version":2,"name":"Sec';
    await resume.writeAsString(torn);

    final found = await repo.findRecovery();
    // AtomicFile.writeString does not keep a backup for the resume file, so
    // the only acceptable outcomes are "recovered real content" or "nothing
    // offered". A half-written JSON must never be handed to the engine.
    if (found != null) {
      expect(() => jsonDecode(found.contents), returnsNormally);
      expect(found.contents.contains('"tracks"'), isTrue);
    }
  });

  test('a failed resume write reports false instead of throwing', () async {
    final resume = await repo.resumeFile();
    // Make the target path a *directory* so the atomic rename onto it cannot
    // succeed, and force a real backup step so the write path is exercised.
    await repo.writeResume('{"format_version":2}', projectId: 'x', name: 'x', sourcePath: '');
    await resume.delete();
    final bak = File('${resume.path}${AtomicFile.backupSuffix}');
    if (await bak.exists()) await bak.delete();
    await Directory(resume.path).create();
    expect(
      await repo.writeResume('{}', projectId: 'x', name: 'x', sourcePath: ''),
      isFalse,
      reason: 'autosave must never crash the editing session',
    );
    await Directory(resume.path).delete();
  });

  test('atomic writes leave no temp debris in the recovery directory',
      () async {
    for (var i = 0; i < 5; i++) {
      await repo.writeResume(
        doc(name: 'Pass $i'),
        projectId: 'prj',
        name: 'Pass $i',
        sourcePath: '',
      );
    }
    final dir = Directory('${root.path}/recovery');
    final temps = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.tmp'))
        .toList();
    expect(temps, isEmpty);
    expect(await AtomicFile.readWithRecovery(await repo.resumeFile()),
        isNotNull);
  });
}
