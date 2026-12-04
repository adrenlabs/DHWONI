// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-SEC-08: the parser fuzz targets exist, keep their corpus, and still run.
//
// The fuzzing itself is C++ (libFuzzer with clang; a mutation driver otherwise),
// because the parsers are C++. What this test guards is that the harness has not
// quietly rotted: the corpus is still there, still carries the malicious shapes
// it is supposed to, and the built target survives all of it. A corpus that had
// shrunk to one friendly file would otherwise pass silently.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory get repoRoot => Directory.current.parent;

Directory get corpusDir => Directory('${repoRoot.path}/engine/fuzz/corpus');

File get fuzzSource => File('${repoRoot.path}/engine/fuzz/fuzz_targets.cpp');

/// The built fuzz binary, if this machine has built one.
File? get fuzzBinary {
  for (final candidate in [
    '/home/user/nbuild/dhwoni_fuzz',
    '/home/user/asanbuild/dhwoni_fuzz',
    '${repoRoot.path}/engine/build/dhwoni_fuzz',
  ]) {
    final file = File(candidate);
    if (file.existsSync()) return file;
  }
  return null;
}

void main() {
  group('the fuzz harness', () {
    test('declares an entry point that reaches both parsers', () {
      expect(fuzzSource.existsSync(), isTrue,
          reason: 'engine/fuzz/fuzz_targets.cpp is the R-SEC-08 harness');
      final source = fuzzSource.readAsStringSync();
      expect(source, contains('LLVMFuzzerTestOneInput'));
      // Project JSON and the media probes are the two things we wrote that take
      // untrusted bytes.
      expect(source, contains('document_from_json'));
      expect(source, contains('probe_media'));
    });

    test('reaches every media format the requirement names', () {
      final source = fuzzSource.readAsStringSync();
      // WAV and AIFF are dispatched explicitly; FLAC and MP3 go through the same
      // probe, which is the code we own.
      expect(source, contains('.wav'));
      expect(source, contains('.aiff'));
      expect(source, contains('.flac'));
      // MP3 shares the compressed-decode probe path with FLAC.
      expect(source.toLowerCase(), contains('mp3'));
    });

    test('is built by the ordinary build, not only on request', () {
      final cmake =
          File('${repoRoot.path}/engine/CMakeLists.txt').readAsStringSync();
      expect(cmake, contains('dhwoni_fuzz'));
      expect(cmake, contains('DHWONI_BUILD_FUZZERS'));
      // The sanitised libFuzzer build is opt-in; running the corpus is not.
      expect(cmake, contains('DHWONI_FUZZ'));
    });
  });

  group('the corpus', () {
    test('exists and is not a token gesture', () {
      expect(corpusDir.existsSync(), isTrue);
      final seeds = corpusDir.listSync().whereType<File>().toList();
      expect(seeds.length, greaterThanOrEqualTo(15),
          reason: 'a corpus this small would not exercise the parsers');
    });

    test('carries the shapes that actually break parsers', () {
      final names = corpusDir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toList();
      // Each of these is a distinct class of bug, not a variation on one.
      const required = {
        'project_deep_nest.json': 'unbounded recursion',
        'project_absurd_counts.json': 'allocation from a claimed count',
        'project_truncated.json': 'a read past the end',
        'project_wrong_types.json': 'a type confusion',
        'project_version_future.json': 'a version gate',
        'wav_lying_size.wav': 'a size field larger than the file',
        'wav_absurd_header.wav': 'an implausible header accepted as real',
        'aiff_absurd.aiff': 'the same, in the other container',
      };
      required.forEach((name, why) {
        expect(names, contains(name), reason: '$name guards against $why');
      });
    });

    test('every project seed is readable text', () {
      // A seed that is neither text nor a deliberate binary blob is a mistake in
      // the corpus rather than a test case.
      for (final file in corpusDir.listSync().whereType<File>()) {
        if (!file.path.endsWith('.json')) continue;
        expect(
          () => utf8.decode(file.readAsBytesSync()),
          returnsNormally,
          reason: '${file.path} should be text',
        );
      }
    });

    test('the deep-nest seed really is deep', () {
      final text =
          File('${corpusDir.path}/project_deep_nest.json').readAsStringSync();
      expect(text.length, greaterThan(10000));
      expect('['.allMatches(text).length, greaterThan(1000));
    });
  });

  group('the built target', () {
    test('survives the whole corpus', () {
      final binary = fuzzBinary;
      if (binary == null) {
        // Not built on this machine: the source and corpus checks above still
        // hold, and the native build runs it. Say so rather than pass silently.
        markTestSkipped('fuzz binary not built here; build it with '
            'cmake --build <build> --target dhwoni_fuzz');
        return;
      }
      final seeds = corpusDir
          .listSync()
          .whereType<File>()
          .map((f) => f.path)
          .toList()
        ..sort();
      final result = Process.runSync(binary.path, seeds);
      expect(result.exitCode, 0,
          reason: 'a non-zero exit means a parser crashed: ${result.stdout}'
              '${result.stderr}');
      expect(result.stdout.toString(), contains('survived'));
    });
  });
}
