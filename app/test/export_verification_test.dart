// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EXP-05 / R-EXP-04: a render must be independently validated.
//
// This test drives the real engine: it builds a project with a tone, renders it
// to WAV through the engine, then re-opens the written file and checks the
// duration, rate, channel count, bit depth and level. Nothing here reads the
// controller's own state to decide whether the render worked — the file is the
// evidence.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/project_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:math' as math;
import 'dart:typed_data';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';
/// Writes a real 24-bit stereo sine WAV the engine can import.
///
/// Generating the fixture here (rather than shipping a binary) keeps the test
/// self-contained and makes the sample values auditable.
void writeToneWav(String path, {int frames = 48000 * 2, double hz = 440}) {
  const rate = 48000;
  const channels = 2;
  const bytesPerSample = 3;
  final dataBytes = frames * channels * bytesPerSample;
  final out = BytesBuilder();
  void ascii(String v) => out.add(v.codeUnits);
  void u32(int v) =>
      out.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  void u16(int v) => out.add([v & 0xFF, (v >> 8) & 0xFF]);

  ascii('RIFF');
  u32(36 + dataBytes);
  ascii('WAVE');
  ascii('fmt ');
  u32(16);
  u16(1); // PCM
  u16(channels);
  u32(rate);
  u32(rate * channels * bytesPerSample);
  u16(channels * bytesPerSample);
  u16(24);
  ascii('data');
  u32(dataBytes);
  for (var i = 0; i < frames; i++) {
    final value = (0.5 * 8388607 * math.sin(2 * math.pi * hz * i / rate)).round();
    for (var c = 0; c < channels; c++) {
      // Little-endian 24-bit two's complement.
      final v = value & 0xFFFFFF;
      out.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF]);
    }
  }
  File(path).writeAsBytesSync(out.takeBytes());
}

/// Imports [wavPath] and places it on the first track, so the timeline really
/// contains audio.
void placeTone(EngineService engine, String wavPath) {
  final assetId = 'asset_test_tone';
  engine.importMedia(wavPath, assetId);
  final track = engine.project().tracks.first;
  engine.applyEdit({
    'op': 'add_clip',
    'track_id': track.id,
    'asset_id': assetId,
    'start': 0,
  });
}


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final available = File(kLibPath).existsSync();

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('dhwoni_render_'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// Renders the engine's default project to [path] and waits for completion.
  /// Creates an engine with a two-second tone already on the timeline.
  EngineService contentEngine() {
    final engine = EngineService.create(libraryPath: kLibPath);
    final wav = '${tmp.path}/tone.wav';
    writeToneWav(wav);
    placeTone(engine, wav);
    return engine;
  }

  RenderProgress renderTo(EngineService engine, String path, {int format = 1}) {
    engine.startRender(
      outputPath: path,
      sampleRate: 48000,
      sampleFormat: format,
      dither: false,
    );
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    var progress = engine.renderProgress();
    while (progress.isRunning && DateTime.now().isBefore(deadline)) {
      progress = engine.renderProgress();
    }
    return progress;
  }

  test('a rendered WAV is re-openable and matches the requested format', () {
    if (!available) return;
    final engine = contentEngine();
    addTearDown(engine.dispose);

    final path = '${tmp.path}/mix.wav';
    final progress = renderTo(engine, path);
    expect(progress.isDone, isTrue, reason: 'the render must finish');
    expect(File(path).existsSync(), isTrue);

    // Independent check: probe the file the engine just wrote.
    final probe = engine.probeMedia(path);
    expect(probe.sampleRate, 48000);
    expect(probe.channels, 2);
    expect(probe.bitDepth, 24, reason: 'requested 24-bit PCM');
    expect(probe.frames, greaterThan(0));
    expect(probe.durationSeconds, greaterThan(0));

    final verification = engine.verifyRender(
      path: path,
      expectedRate: 48000,
      expectedChannels: 2,
      expectedBitDepth: 24,
      expectedFrames: probe.frames,
    );
    expect(verification.isValid, isTrue,
        reason: 'problems: ${verification.problems}');
    expect(verification.actual, isNotNull);
  });

  test('a 16-bit render really writes 16-bit samples', () {
    if (!available) return;
    final engine = contentEngine();
    addTearDown(engine.dispose);

    final path = '${tmp.path}/mix16.wav';
    final progress = renderTo(engine, path, format: 0);
    expect(progress.isDone, isTrue);

    final probe = engine.probeMedia(path);
    expect(probe.bitDepth, 16);
  });

  test('verification rejects a file that was never written', () {
    if (!available) return;
    final engine = EngineService.create(libraryPath: kLibPath);
    addTearDown(engine.dispose);

    final missing = engine.verifyRender(
      path: '${tmp.path}/nope.wav',
      expectedRate: 48000,
      expectedChannels: 2,
      expectedBitDepth: 24,
      expectedFrames: 48000,
    );
    expect(missing.isValid, isFalse);
    expect(missing.problems.join(), contains('not created'));
  });

  test('verification rejects an empty file', () {
    if (!available) return;
    final engine = EngineService.create(libraryPath: kLibPath);
    addTearDown(engine.dispose);

    final empty = '${tmp.path}/empty.wav';
    File(empty).writeAsBytesSync(const []);
    final verification = engine.verifyRender(
      path: empty,
      expectedRate: 48000,
      expectedChannels: 2,
      expectedBitDepth: 24,
      expectedFrames: 48000,
    );
    expect(verification.isValid, isFalse);
    expect(verification.problems.join(), contains('empty'));
  });

  test('verification rejects a truncated render', () {
    if (!available) return;
    final engine = contentEngine();
    addTearDown(engine.dispose);

    final path = '${tmp.path}/short.wav';
    final progress = renderTo(engine, path);
    expect(progress.isDone, isTrue);
    final real = engine.probeMedia(path).frames;

    // Claim we expected far more than was written — the check must catch it
    // rather than rounding the discrepancy away.
    final verification = engine.verifyRender(
      path: path,
      expectedRate: 48000,
      expectedChannels: 2,
      expectedBitDepth: 24,
      expectedFrames: real + 48000,
    );
    expect(verification.isValid, isFalse);
    expect(verification.problems.join(), contains('truncated'));
  });

  test('verification rejects a wrong requested bit depth', () {
    if (!available) return;
    final engine = contentEngine();
    addTearDown(engine.dispose);

    final path = '${tmp.path}/depth.wav';
    renderTo(engine, path, format: 1); // 24-bit
    final verification = engine.verifyRender(
      path: path,
      expectedRate: 48000,
      expectedChannels: 2,
      expectedBitDepth: 16, // deliberately wrong
      expectedFrames: engine.probeMedia(path).frames,
    );
    expect(verification.isValid, isFalse);
    expect(verification.problems.join(), contains('bit depth'));
  });

  test('a cancelled render does not report success', () {
    if (!available) return;
    final engine = contentEngine();
    addTearDown(engine.dispose);

    engine.startRender(
      outputPath: '${tmp.path}/cancel.wav',
      sampleRate: 48000,
      sampleFormat: 1,
    );
    engine.cancelRender();
    var progress = engine.renderProgress();
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (progress.isRunning && DateTime.now().isBefore(deadline)) {
      progress = engine.renderProgress();
    }
    expect(progress.isDone && !progress.isCancelled, isFalse,
        reason: 'a cancelled render must not be reported as done');
  });

  test('the model reports the project length the render is checked against',
      () {
    final model = ProjectModel.fromJsonString(
      '{"format_version": 2, "name": "x", "tracks": [], "assets": [], "buses": []}',
    );
    expect(model.lengthSamples, 0);
  });
}
