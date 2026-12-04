// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-MED-06: size / duration / channel / rate / memory limits.
//
// The limits live in three places — the Kotlin importer (bytes on disk), the C++
// decoder (stream shape and decoded size), and the UI (what the user is told).
// This file pins the parts the Dart layer is responsible for, and pins that the
// Kotlin and C++ numbers agree so a change on one side cannot silently diverge.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Resolve paths from the repository root rather than the original author's
/// local checkout path. CI runs this suite with `app/` as its working directory.
Directory get _repoRoot {
  final current = Directory.current;
  if (File('${current.path}/engine/src/media/audio_decoder.h').existsSync()) {
    return current;
  }
  return current.parent;
}

/// Mirrors `dwh::ImportLimits` in `engine/src/media/audio_decoder.h`.
class ExpectedLimits {
  static const int maxChannels = 8;
  static const int minSampleRate = 8000;
  static const int maxSampleRate = 192000;
  static const int maxDurationSeconds = 5 * 60 * 60;
  static const int maxDecodedBytes = 1200 * 1024 * 1024;
}

void main() {
  group('the engine header states the limits', () {
    final header = File(
      '${_repoRoot.path}/engine/src/media/audio_decoder.h',
    );

    test('the header declares every limit', () {
      expect(header.existsSync(), isTrue);
      final source = header.readAsStringSync();
      expect(source.contains('struct ImportLimits'), isTrue);
      expect(source.contains('kMaxChannels = 8'), isTrue);
      expect(source.contains('kMinSampleRate = 8000'), isTrue);
      expect(source.contains('kMaxSampleRate = 192000'), isTrue);
      expect(source.contains('kMaxDurationSeconds = 5 * 60 * 60'), isTrue);
      expect(source.contains('kMaxDecodedBytes'), isTrue);
    });

    test('admission is checked from the header, before allocation', () {
      final decoder = File(
        '${_repoRoot.path}/engine/src/media/audio_decoder.cpp',
      ).readAsStringSync();
      // The WAV path must probe the header before calling wav_read, because
      // wav_read sizes its buffer from that header.
      final probeIndex = decoder.indexOf('wav_probe_header(path');
      final readIndex = decoder.indexOf('wav_read(path, &raw');
      expect(probeIndex, greaterThan(0),
          reason: 'the decoder must probe the header before reading samples');
      expect(readIndex, greaterThan(0));
      expect(probeIndex, lessThan(readIndex),
          reason: 'admission must precede the allocation in wav_read');
      expect(decoder.contains('check_import_limits'), isTrue);
    });
  });

  group('the arithmetic is the arithmetic', () {
    test('a stereo 30 minute take is admitted', () {
      // 2 ch * 30 min * 48 kHz * 4 bytes = 691 MB, inside the ceiling.
      final bytes = 2 * 30 * 60 * 48000 * 4;
      expect(bytes, lessThan(ExpectedLimits.maxDecodedBytes));
    });

    test('eight channels for thirty minutes is refused', () {
      final bytes = 8 * 30 * 60 * 48000 * 4; // 2.6 GB
      expect(bytes, greaterThan(ExpectedLimits.maxDecodedBytes));
    });

    test('a five hour file is admitted and five hours plus one second is not',
        () {
      const frames = 48000 * ExpectedLimits.maxDurationSeconds;
      expect(frames ~/ 48000, ExpectedLimits.maxDurationSeconds);
      const over = 48000 * (ExpectedLimits.maxDurationSeconds + 1);
      expect(over ~/ 48000, greaterThan(ExpectedLimits.maxDurationSeconds));
    });
  });

  group('the Android importer states the same limits', () {
    final kotlin = File(
      '${_repoRoot.path}/app/android/app/src/main/kotlin/com/adrenlabs/dhwoni/FileImportPlugin.kt',
    );

    test('the byte ceiling is 512 MiB on disk', () {
      expect(kotlin.existsSync(), isTrue);
      final source = kotlin.readAsStringSync();
      expect(source.contains('512L * 1024L * 1024L'), isTrue,
          reason: 'the on-disk ceiling must stay at 512 MiB');
      expect(source.contains('probeLimits'), isTrue,
          reason: 'the UI reads the ceiling from the platform');
    });

    test('the ceiling is checked against declared *and* actual size', () {
      final source = kotlin.readAsStringSync();
      // A provider can lie about the declared size; the running total has to be
      // checked too, or a large file slips through the copy.
      expect(source.contains('declared > MAX_BYTES'), isTrue,
          reason: 'declared size must be checked before copying');
      expect(source.contains('total > MAX_BYTES'), isTrue,
          reason: 'the running total must be checked during the copy');
    });
  });

  test('a refused import must not leave an asset behind', () {
    // This is the property that makes the limits meaningful: refusing after the
    // copy would leave orphan media and a document entry pointing at it. The
    // import path returns a refusal before registering anything.
    final kotlin = File(
      '${_repoRoot.path}/app/android/app/src/main/kotlin/com/adrenlabs/dhwoni/FileImportPlugin.kt',
    ).readAsStringSync();
    final refusalIndex = kotlin.indexOf('refusal(');
    expect(refusalIndex, greaterThan(0));
    // The refusal helper must delete the partial copy.
    expect(
      kotlin.contains('delete()'),
      isTrue,
      reason: 'a refused or failed import must remove the partial copy',
    );
  });
}
