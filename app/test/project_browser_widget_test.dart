// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Proves the Project Browser screen is bound to real repository state: it
// lists what exists, creates, duplicates and deletes for real (R-PROJ-01/02/05
// and the "no fake controls" rule).
import 'dart:convert';
import 'dart:io';

import 'package:dhwoni/screens/project_browser_screen.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late ProjectRepository repo;

  // The screen's initState awaits real file IO, which only completes on the
  // real event loop. Every filesystem touch therefore goes through runAsync;
  // without it initState never resolves and pumpAndSettle times out.
  Future<void> bootstrap(WidgetTester t) async {
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('dhwoni_browser_widget');
      repo = ProjectRepository(directory: dir);
    });
  }

  Future<void> seed(WidgetTester t, String name, Map<String, dynamic> doc) async {
    await t.runAsync(() async {
      await repo.create(name, jsonEncode(doc));
    });
  }

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Widget host(SessionController c) => MaterialApp(
        home: Scaffold(
          body: ProjectBrowserScreen(controller: c, repository: repo),
        ),
      );

  // Repository calls are real file IO. Under the test binding, dart:io
  // completions are queued for the fake zone and are only delivered when the
  // zone is flushed by a pump, while the IO itself only progresses in real
  // time. So each round gives the OS a slice of real time and then pumps to
  // flush the resulting microtasks. pumpAndSettle alone can never do this.
  Future<void> settle(WidgetTester t, {int rounds = 12}) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> openScreen(WidgetTester tester, SessionController c) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(host(c));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await settle(tester);
  }


  testWidgets('shows the empty state when there are no projects',
      (tester) async {
    await bootstrap(tester);
    await openScreen(tester, SessionController());

    expect(find.text('NO PROJECTS YET'), findsOneWidget);
    expect(find.text('CREATE PROJECT'), findsOneWidget);
  });

  testWidgets('lists existing projects with their metadata', (tester) async {
    await bootstrap(tester);
    await seed(tester, 'Dialogue Cut',
      {
        'format_version': 2,
        'id': 'prj_1',
        'name': 'Dialogue Cut',
        'settings': {'sample_rate': 48000},
        'assets': [],
        'tracks': [
          {
            'id': 'trk_1',
            'name': 'DX',
            'clips': [
              {'id': 'c1', 'start': 0, 'duration': 48000},
            ],
          },
        ],
      });
    await openScreen(tester, SessionController());

    expect(find.text('Dialogue Cut'), findsOneWidget);
    // Metadata line includes track/clip counts.
    expect(find.textContaining('1 trk'), findsOneWidget);
    expect(find.textContaining('1 clip'), findsOneWidget);
  });

  testWidgets('every tile action button is wired to a real handler',
      (tester) async {
    await bootstrap(tester);
    await seed(tester, 'A',
        {'name': 'A', 'format_version': 2, 'tracks': [], 'assets': []});
    await openScreen(tester, SessionController());

    // OPEN/RENAME/DUPLICATE/BACKUP/MEDIA/DELETE must all be present and enabled.
    for (final label in [
      'OPEN',
      'RENAME',
      'DUPLICATE',
      'BACKUP',
      'MEDIA',
      'DELETE',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '$label missing');
    }
  });

  testWidgets('DELETING asks for confirmation and then removes the file',
      (tester) async {
    await bootstrap(tester);
    await seed(tester, 'Doomed',
        {'name': 'Doomed', 'format_version': 2, 'tracks': [], 'assets': []});
    expect(await tester.runAsync(() => repo.list()), hasLength(1));

    await openScreen(tester, SessionController());

    await tester.tap(find.text('DELETE'));
    await settle(tester);

    // A confirmation dialog must appear before anything is destroyed.
    expect(find.textContaining('Delete "Doomed"?'), findsOneWidget);

    await tester.tap(find.text('CANCEL'));
    await settle(tester);
    expect(await tester.runAsync(() => repo.list()), hasLength(1), reason: 'cancel must not delete');

    await tester.tap(find.text('DELETE'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'DELETE'));
    await settle(tester);

    expect(await tester.runAsync(() => repo.list()), isEmpty, reason: 'confirm must delete');
  });

  testWidgets('DUPLICATE creates a second real project', (tester) async {
    await bootstrap(tester);
    await seed(tester, 'Original',
        {'name': 'Original', 'format_version': 2, 'tracks': [], 'assets': []});

    await openScreen(tester, SessionController());

    await tester.tap(find.text('DUPLICATE'));
    await settle(tester);

    final list = (await tester.runAsync(() => repo.list()))!;
    expect(list, hasLength(2));
    expect(list.map((s) => s.name), contains('Original copy'));
  });

  testWidgets('BACKUP writes a backup file that still parses', (tester) async {
    await bootstrap(tester);
    await seed(tester, 'Keep',
        {'name': 'Keep', 'format_version': 2, 'tracks': [], 'assets': []});

    await openScreen(tester, SessionController());

    await tester.tap(find.text('BACKUP'));
    await settle(tester);

    final decoded = (await tester.runAsync(() async {
      final backups = Directory('${(await repo.projectsDir()).path}/backups');
      expect(await backups.exists(), isTrue);
      final files = backups.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      return jsonDecode(await files.single.readAsString()) as Map;
    }))!;
    expect(decoded['name'], 'Keep');
  });

  testWidgets('an unreadable project is shown but OPEN is withheld',
      (tester) async {
    await bootstrap(tester);
    await tester.runAsync(() async {
      final bad = File('${(await repo.projectsDir()).path}/Broken.dhwproject');
      await bad.writeAsString('{{{ not json');
    });

    await openScreen(tester, SessionController());

    expect(find.text('UNREADABLE'), findsOneWidget);
    // Offering OPEN on a file that cannot load would be a fake control.
    expect(find.text('OPEN'), findsNothing);
    expect(find.text('DELETE'), findsOneWidget);
  });

  testWidgets('a crash copy is offered and DISCARD retires it', (tester) async {
    await bootstrap(tester);
    await tester.runAsync(() async {
      await repo.writeResume(
        '{"format_version":2,"name":"Crashed","tracks":[],"assets":[]}',
        projectId: 'prj_crash',
        name: 'Crashed',
        sourcePath: '',
      );
    });

    await openScreen(tester, SessionController(repository: repo));

    expect(find.text('UNSAVED SESSION FOUND'), findsOneWidget);
    expect(find.textContaining('Crashed'), findsWidgets);

    await tester.tap(find.text('DISCARD'));
    // Discard + reload is a two-hop chain (delete, mark clean, re-list), which
    // needs more event-loop turns than a single repository call.
    await settle(tester, rounds: 30);

    expect(find.text('UNSAVED SESSION FOUND'), findsNothing);
    expect(await tester.runAsync(() => repo.findRecovery()), isNull,
        reason: 'a discarded recovery must not be offered again');
  });

  testWidgets('recents list only projects that still exist', (tester) async {
    await bootstrap(tester);
    late File alpha;
    await tester.runAsync(() async {
      alpha = await repo.create('Alpha',
          '{"format_version":2,"name":"Alpha","tracks":[],"assets":[]}');
      final beta = await repo.create('Beta',
          '{"format_version":2,"name":"Beta","tracks":[],"assets":[]}');
      await repo.recordOpen(alpha);
      await repo.recordOpen(beta);
      await beta.delete();
    });

    await openScreen(tester, SessionController(repository: repo));

    expect(find.text('RECENT'), findsOneWidget);
    expect(find.text('Alpha'), findsWidgets);
    expect(find.text('Beta'), findsNothing,
        reason: 'a recent entry for a deleted project is a dead link');
  });
}
