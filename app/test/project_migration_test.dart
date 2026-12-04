// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Versioned migration (matrix R-PROJ-08/09, PROJECT_FORMAT.md defect D4).
import 'dart:convert';

import 'package:dhwoni/state/project_migration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> v1({List<dynamic>? tracks, bool withBuses = false}) => {
        'format_version': 1,
        'id': 'prj_old',
        'name': 'Legacy Session',
        'settings': {'sample_rate': 44100},
        if (withBuses) 'buses': <dynamic>[],
        'tracks': tracks ??
            [
              {
                'id': 'trk_1',
                'name': 'DX',
                'gain_linear': 0.5,
                'clips': [
                  {'id': 'c1', 'offset': 4800, 'duration': 9600},
                ],
              },
            ],
      };

  group('migrate', () {
    test('a v2 document passes through untouched and is not marked migrated',
        () {
      final doc = {
        'format_version': 2,
        'name': 'Modern',
        'tracks': [],
        'assets': [],
        'buses': [
          {'id': 'bus_master', 'is_master': true},
        ],
      };
      final result = ProjectMigration.migrate(doc);
      expect(result.ok, isTrue);
      expect(result.migrated, isFalse);
      expect(result.json!['name'], 'Modern');
    });

    test('v1 is upgraded to the current version', () {
      final result = ProjectMigration.migrate(v1());
      expect(result.ok, isTrue);
      expect(result.migrated, isTrue);
      expect(result.fromVersion, 1);
      expect(result.json!['format_version'], kCurrentFormatVersion);
    });

    test('v1 clip offsets become starts', () {
      final result = ProjectMigration.migrate(v1());
      final clip = ((result.json!['tracks'] as List).first
          as Map)['clips'][0] as Map;
      expect(clip['start'], 4800);
      expect(clip.containsKey('offset'), isFalse);
    });

    test('v1 linear gain becomes dB', () {
      final result = ProjectMigration.migrate(v1());
      final track = (result.json!['tracks'] as List).first as Map;
      // 0.5 linear is -6.02 dB.
      expect(track['gain'], closeTo(-6.02, 0.01));
      expect(track.containsKey('gain_linear'), isFalse);
    });

    test('v1 gains the explicit master bus it never had', () {
      final result = ProjectMigration.migrate(v1());
      final buses = result.json!['buses'] as List;
      expect(buses, hasLength(1));
      expect((buses.first as Map)['is_master'], isTrue);
      expect((buses.first as Map)['gain'], 0.0,
          reason: 'v1 had an implicit unity master; inventing a different level would change the mix');
    });

    test('an existing bus list is not replaced', () {
      final result = ProjectMigration.migrate(v1(withBuses: true));
      // An empty list is not a real bus list, so the master is still created.
      expect((result.json!['buses'] as List), hasLength(1));

      final withReal = v1();
      withReal['buses'] = [
        {'id': 'bus_1', 'name': 'Drum Bus', 'is_master': false},
      ];
      final kept = ProjectMigration.migrate(withReal);
      expect((kept.json!['buses'] as List), hasLength(1));
      expect(((kept.json!['buses'] as List).first as Map)['name'], 'Drum Bus');
    });

    test('a document with no version at all is treated as v1, not as current',
        () {
      final doc = v1()..remove('format_version');
      final result = ProjectMigration.migrate(doc);
      expect(result.fromVersion, 1);
      expect(result.migrated, isTrue);
    });

    test('a clip with no usable position is dropped with a warning, not moved to zero',
        () {
      final doc = v1(tracks: [
        {
          'id': 'trk_1',
          'name': 'Broken',
          'clips': [
            {'id': 'c1', 'duration': 100},
            {'id': 'c2', 'offset': 200, 'duration': 100},
          ],
        },
      ]);
      final result = ProjectMigration.migrate(doc);
      final clips = ((result.json!['tracks'] as List).first as Map)['clips']
          as List;
      expect(clips, hasLength(1), reason: 'the positioned clip survives');
      expect(result.warnings, isNotEmpty);
      expect(result.warnings.join(' '), contains('Broken'));
    });

    test('a newer format is refused rather than guessed at', () {
      final result = ProjectMigration.migrate({
        'format_version': kCurrentFormatVersion + 1,
        'name': 'From The Future',
        'tracks': [],
      });
      expect(result.ok, isFalse);
      expect(result.failure, MigrationFailure.fromTheFuture);
      expect(result.json, isNull);
    });

    test('a non-integer version is refused', () {
      final result = ProjectMigration.migrate({'format_version': 'two'});
      expect(result.failure, MigrationFailure.badVersion);
    });

    test('non-JSON bytes are refused', () {
      expect(ProjectMigration.migrateString('<<<').failure,
          MigrationFailure.notAnObject);
      expect(ProjectMigration.migrateString('[1,2,3]').failure,
          MigrationFailure.notAnObject);
    });

    test('migrated output is valid JSON and deterministic', () {
      final a = ProjectMigration.migrateString(jsonEncode(v1()));
      final b = ProjectMigration.migrateString(jsonEncode(v1()));
      expect(jsonEncode(a.json), jsonEncode(b.json));
      expect(() => jsonDecode(jsonEncode(a.json)), returnsNormally);
    });

    test('unknown fields survive migration', () {
      final doc = v1();
      doc['experimental_flag'] = {'keep': true};
      final result = ProjectMigration.migrate(doc);
      expect(result.json!['experimental_flag'], {'keep': true},
          reason: 'dropping fields a newer build wrote is data loss');
    });

    test('the source map is not mutated', () {
      final doc = v1();
      final before = jsonEncode(doc);
      ProjectMigration.migrate(doc);
      expect(jsonEncode(doc), before);
    });
  });
}
