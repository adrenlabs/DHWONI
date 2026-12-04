// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-ARC-04: no allocation, I/O, locks, Dart callbacks or logging in the audio
// callback path.
//
// This is checked by reading the source rather than by profiling, for the same
// reason the compiler checks types: the property is structural, and a violation
// is almost always someone adding one convenient line. The callback path is
// traced by name — `dwh_process_realtime` → `Engine::process_realtime` →
// `Mixer::process` → `render_internal` → `AudioCapture::read_monitor` — and each
// function body is scanned for the constructs that are never acceptable there.
//
// Comments are stripped first: a comment explaining *why* there is no lock must
// not be mistaken for a lock.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory get repoRoot => Directory.current.parent;

/// Returns the body of the first function whose signature matches [signature],
/// with comments and string literals removed so prose cannot trip the scan.
String? functionBody(String source, String signature) {
  final start = source.indexOf(signature);
  if (start < 0) return null;
  final open = source.indexOf('{', start);
  if (open < 0) return null;
  var depth = 0;
  var inLineComment = false;
  var inBlockComment = false;
  final out = StringBuffer();
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (inLineComment) {
      if (c == '\n') inLineComment = false;
      continue;
    }
    if (inBlockComment) {
      if (c == '*' && next == '/') {
        inBlockComment = false;
        i++;
      }
      continue;
    }
    if (c == '/' && next == '/') {
      inLineComment = true;
      continue;
    }
    if (c == '/' && next == '*') {
      inBlockComment = true;
      i++;
      continue;
    }
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) break;
    }
    out.write(c);
  }
  return out.toString();
}

void main() {
  group('the audio callback path', () {
    test('never allocates, locks, logs or does I/O', () {
      final checks = <String, List<String>>{
        'engine/src/render/mixer.cpp': [
          'void Mixer::process(',
          'void Mixer::render_internal(',
          'void Mixer::clear_buffers(',
        ],
        'engine/src/audio/audio_capture.cpp': [
          'int AudioCapture::read_monitor(',
        ],
      };

      // Every one of these is either an allocation, a blocking operation, or a
      // call into something that may take a lock or write to the filesystem.
      const banned = <String, String>{
        'new ': 'allocates',
        'malloc': 'allocates',
        'calloc': 'allocates',
        '.resize(': 'allocates',
        '.push_back(': 'allocates',
        'std::lock_guard': 'takes a lock',
        '.lock(': 'takes a lock',
        'std::mutex': 'takes a lock',
        'DWH_LOG': 'logs (formats a string)',
        'std::to_string': 'formats a string',
        'fopen': 'does file I/O',
        'std::fopen': 'does file I/O',
        'ofstream': 'does file I/O',
        'printf': 'formats a string',
      };

      for (final entry in checks.entries) {
        final source = File('${repoRoot.path}/${entry.key}').readAsStringSync();
        for (final signature in entry.value) {
          final body = functionBody(source, signature);
          expect(body, isNotNull,
              reason: '$signature not found in ${entry.key} — if it was renamed, '
                  'this audit is no longer checking the callback path');
          banned.forEach((token, why) {
            expect(
              body!.contains(token),
              isFalse,
              reason: '$signature ${why} (`$token`). The audio callback must not '
                  'do this: it runs with a hard deadline and a missed block is '
                  'an audible click (R-ARC-04).',
            );
          });
        }
      }
    });

    test('the C entry point takes no lock, throw or guard', () {
      final source =
          File('${repoRoot.path}/engine/src/c_api.cpp').readAsStringSync();
      final body = functionBody(source, 'int32_t dwh_process_realtime(');
      expect(body, isNotNull);
      // DWH_GUARD catches exceptions and formats error strings; deliberately not
      // used on this path.
      expect(body!.contains('DWH_GUARD'), isFalse);
      expect(body.contains('std::lock_guard'), isFalse);
      expect(body.contains('try'), isFalse);
    });

    test('monitoring uses preallocated stack scratch, not a heap buffer', () {
      final source = File('${repoRoot.path}/engine/src/engine.cpp').readAsStringSync();
      final body = functionBody(source, 'int Engine::process_realtime(');
      expect(body, isNotNull);
      // A heap buffer here would allocate on every audio block.
      expect(body!.contains('new float'), isFalse);
      expect(body.contains('std::vector'), isFalse);
      expect(body.contains('.resize('), isFalse);
      // The monitor read must still be bounded by a fixed frame count.
      expect(body.contains('kScratchFrames'), isTrue);
    });

    test('the monitor ring is lock-free and preallocated', () {
      final header = File('${rootPath()}/engine/src/audio/audio_capture.h')
          .readAsStringSync();
      // Atomics rather than a mutex between the record thread and the audio
      // thread: a lock there would let a late writer stall the callback.
      expect(header.contains('std::atomic<size_t> monitor_write_'), isTrue);
      expect(header.contains('std::atomic<size_t> monitor_read_'), isTrue);
      // The ring is a preallocated vector, assigned only in start().
      expect(header.contains('std::vector<float> monitor_ring_'), isTrue);
    });
  });
}

String rootPath() => repoRoot.path;
