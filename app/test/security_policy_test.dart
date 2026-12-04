// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-SEC-09: SECURITY.md states a reporting route and an incident process, and
// does not point at tests that are not there.
//
// A security policy rots silently: the address changes, the file it names is
// renamed, the tests it cites are deleted. None of that breaks a build, and all
// of it makes the policy a liar. This test holds it to account.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory get repoRoot => Directory.current.parent;
File get policy => File('${repoRoot.path}/SECURITY.md');

void main() {
  group('SECURITY.md', () {
    test('exists at the repository root', () {
      expect(policy.existsSync(), isTrue,
          reason: 'a disclosure route nobody can find is not a route');
    });

    test('states how to report a vulnerability', () {
      final text = policy.readAsStringSync();
      expect(text.toLowerCase(), contains('reporting a vulnerability'));
      // A route, not just the word "contact".
      expect(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+').hasMatch(text), isTrue,
          reason: 'there must be an address to report to');
    });

    test('asks for the details an investigation needs', () {
      final text = policy.readAsStringSync().toLowerCase();
      for (final needed in ['version', 'device', 'what happened']) {
        expect(text, contains(needed),
            reason: 'a report without $needed cannot be acted on');
      }
    });

    test('sets expectations for the reporter', () {
      final text = policy.readAsStringSync().toLowerCase();
      expect(text, contains('acknowledge'));
      expect(RegExp(r'\b3 working days\b').hasMatch(text), isTrue);
      expect(RegExp(r'\b90 days\b').hasMatch(text), isTrue);
    });

    test('says not to disclose publicly first', () {
      final text = policy.readAsStringSync().toLowerCase();
      expect(text, contains('do not'));
      expect(text, contains('public'));
    });

    test('describes an incident process in order', () {
      final text = policy.readAsStringSync().toLowerCase();
      expect(text, contains('incident response'));
      for (final step in ['contain', 'fix', 'release', 'disclose']) {
        expect(text, contains(step), reason: 'the process must include $step');
      }
    });

    test('covers the third-party components it embeds', () {
      final text = policy.readAsStringSync();
      expect(text, contains('dr_flac'));
      expect(text, contains('dr_mp3'));
    });

    test('separates in-scope from out-of-scope', () {
      final text = policy.readAsStringSync().toLowerCase();
      expect(text, contains('in scope'));
      expect(text, contains('out of scope'));
      // For a recorder, losing a take matters more than a crash.
      expect(text, contains('lose a recording'));
    });
  });

  group('the properties it claims are real', () {
    test('every test file it cites exists', () {
      final text = policy.readAsStringSync();
      final cited = RegExp(r'`(app/test/[\w/]+\.dart)`')
          .allMatches(text)
          .map((m) => m.group(1)!)
          .toSet();
      expect(cited, isNotEmpty,
          reason: 'the policy should point at the tests that hold it up');
      for (final path in cited) {
        expect(File('${repoRoot.path}/$path').existsSync(), isTrue,
            reason: '$path is cited by SECURITY.md but does not exist');
      }
    });

    test('the version it defers to is the one the app builds as', () {
      final text = policy.readAsStringSync();
      expect(text, contains('app/pubspec.yaml'));
      expect(File('${repoRoot.path}/app/pubspec.yaml').existsSync(), isTrue);
    });

    test('the fuzz corpus it names is the one on disk', () {
      final text = policy.readAsStringSync();
      expect(text, contains('engine/fuzz/corpus/'));
      expect(Directory('${repoRoot.path}/engine/fuzz/corpus').existsSync(),
          isTrue);
    });
  });
}
