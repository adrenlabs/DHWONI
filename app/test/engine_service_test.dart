// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// End-to-end tests of the Dart <-> engine boundary against a real
// libdhwoni_engine.so. They are skipped when the library has not been built, so
// `flutter test` still passes on a machine without a native build.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dhwoni/ffi/engine_bindings.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

String? _locateEngine() {
  final override = Platform.environment['DHWONI_ENGINE_PATH'];
  if (override != null && File(override).existsSync()) return override;
  final candidates = <String>[
    '../engine/build/libdhwoni_engine.so',
    '../../engine/build/libdhwoni_engine.so',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

void main() {
  final path = _locateEngine();
  if (path == null) {
    test(
      'engine shared library is not built - skipping FFI tests',
      () {},
      skip: true,
    );
    return;
  }

  _audioPathTests(path);
  _importControlTests(path);

  group('engine ABI', () {
    late EngineService engine;

    setUp(() => engine = EngineService.create(libraryPath: path));
    tearDown(() => engine.dispose());

    test('reports a matching ABI and version', () {
      expect(engine.abiVersion, 1);
      expect(engine.version, isNotEmpty);
      expect(engine.supportsFlac, isTrue);
      expect(engine.supportsMp3, isTrue);
    });

    test('default project mirrors into the model', () {
      final project = engine.project();
      expect(project.formatVersion, 2);
      expect(project.tracks.length, 8);
      expect(project.settings.sampleRate, 48000);
      final master = project.masterBus;
      expect(master, isNotNull);
      expect(master!.isMaster, isTrue);
      expect(master.effects.any((e) => e.type == 'limiter'), isTrue);
    });

    test('edits round-trip through JSON and undo', () {
      final project = engine.project();
      final trackId = project.tracks.first.id;
      engine.applyEdit({
        'op': 'update_track',
        'track_id': trackId,
        'name': 'DIALOG',
      });
      expect(engine.project().trackById(trackId)!.name, 'DIALOG');
      expect(engine.undo(), isTrue);
      expect(engine.project().trackById(trackId)!.name, isNot('DIALOG'));
    });

    test('effect parameter edits reach the document', () {
      final project = engine.project();
      final track = project.tracks.first;
      engine.applyEdit({
        'op': 'add_effect',
        'track_id': track.id,
        'type': 'parametric_eq',
      });
      final effect = engine.project().trackById(track.id)!.effects.first;
      expect(effect.params, isNotEmpty);
      final param = effect.params.first;
      final target = param.value == param.min ? param.max : param.min;
      engine.applyEdit({
        'op': 'update_effect',
        'track_id': track.id,
        'effect_id': effect.id,
        'params': {param.id: target},
      });
      final updated = engine
          .project()
          .trackById(track.id)!
          .effects
          .firstWhere((e) => e.id == effect.id)
          .params
          .firstWhere((p) => p.id == param.id);
      expect(updated.value, closeTo(target, 0.001));
    });

    test('the transport advances only while blocks are pulled', () {
      // The position is produced by the audio callback, exactly as on device.
      expect(engine.transport().positionSamples, 0);
      engine.play();
      _pull(engine, blocks: 20);
      final advanced = engine.transport();
      expect(advanced.isPlaying, isTrue);
      expect(advanced.positionSamples, 20 * 256);
      expect(advanced.positionSeconds, closeTo(20 * 256 / 48000, 0.0001));
      expect(advanced.sampleRate, 48000);

      engine.pause();
      final paused = engine.transport().positionSamples;
      _pull(engine, blocks: 5);
      expect(engine.transport().positionSamples, paused);
      expect(engine.transport().isPaused, isTrue);

      // Seeks are applied by the next block, never mid-stream.
      engine.seekSeconds(1.5);
      _pull(engine, blocks: 1);
      expect(engine.transport().positionSeconds, closeTo(1.5, 0.001));
    });

    test('meter snapshot returns one meter per track', () {
      engine.play();
      _pull(engine, blocks: 4);
      final meters = engine.meters();
      expect(meters.tracks.length, 8);
      expect(meters.masterPeakDb, isNotNull);
      expect(engine.transport().cpuLoad, greaterThanOrEqualTo(0.0));
      engine.pause();
    });

    test('imports a generated WAV, places it and renders a mix', () async {
      final directory = await Directory.systemTemp.createTemp('dhwoni_test');
      final source = File('${directory.path}/tone.wav');
      _writeSineWav(source, seconds: 0.5);
      final probe = engine.probeMedia(source.path);
      expect(probe.sampleRate, 48000);
      expect(probe.channels, 2);

      engine.importMedia(source.path, 'asset_tone');
      expect(engine.hasAsset('asset_tone'), isTrue);
      final frames = engine.assetFrameCount('asset_tone');
      expect(frames.frames, 24000);

      final track = engine.project().tracks.first;
      engine.applyEdit({
        'op': 'add_clip',
        'track_id': track.id,
        'asset_id': 'asset_tone',
        'start': 0,
        'duration': 24000,
      });
      final clip = engine.project().trackById(track.id)!.clips.first;
      expect(clip.duration, 24000);

      final peaks = engine.readPeaks(
        'asset_tone',
        level: 0,
        firstBin: 0,
        bins: 64,
      );
      expect(peaks, isNotNull);
      expect(peaks!.binCount, greaterThan(0));

      final output = File('${directory.path}/mix.wav');
      await engine.renderToFile(output.path, dither: false);
      expect(output.existsSync(), isTrue);
      expect(output.lengthSync(), greaterThan(24000));
      await directory.delete(recursive: true);
    });
  });
}

/// Pulls [blocks] of audio through the engine's realtime callback path.
void _pull(EngineService engine, {required int blocks, int frames = 256}) {
  final buffer = allocDirectFloats(frames * 2);
  try {
    for (var i = 0; i < blocks; ++i) {
      expect(engine.processRealtime(buffer, frames, 2), 0);
    }
  } finally {
    buffer.free();
  }
}

/// Writes a small 48 kHz / 16-bit stereo sine WAV so the import path has real
/// media to decode.
void _writeSineWav(File file, {double seconds = 0.5, double frequency = 440}) {
  const sampleRate = 48000;
  const channels = 2;
  final frames = (sampleRate * seconds).round();
  final data = ByteData(frames * channels * 2);
  for (var i = 0; i < frames; ++i) {
    final value = math.sin(2 * math.pi * frequency * i / sampleRate) * 0.5;
    final pcm = (value * 32767).round().clamp(-32768, 32767);
    for (var c = 0; c < channels; ++c) {
      data.setInt16((i * channels + c) * 2, pcm, Endian.little);
    }
  }
  final payload = data.buffer.asUint8List();
  final header = ByteData(44);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; ++i) {
      header.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + payload.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * channels * 2, Endian.little);
  header.setUint16(32, channels * 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, payload.length, Endian.little);

  final bytes = BytesBuilder()
    ..add(header.buffer.asUint8List())
    ..add(payload);
  file.writeAsBytesSync(bytes.takeBytes());
}

/// A-07: the import surface a UI can actually drive.
void _importControlTests(String path) {
  group('import control (A-07)', () {
    late EngineService engine;
    late Directory directory;
    setUp(() {
      engine = EngineService.create(libraryPath: path);
      directory = Directory.systemTemp.createTempSync('dwh_import');
    });
    tearDown(() {
      engine.dispose();
      directory.deleteSync(recursive: true);
    });

    test('progress reports a real total and reaches completion', () async {
      final source = File('${directory.path}/long.wav');
      _writeSineWav(source, seconds: 2.0);

      expect(engine.importProgress().total, 0, reason: 'nothing imported yet');
      final rc = await engine.importMediaInBackground(source.path, 'long');
      expect(rc, dwhOk);

      final progress = engine.importProgress();
      expect(progress.total, 96000);
      expect(progress.done, 96000);
      expect(progress.fraction, 1.0);
      expect(progress.phase, 2);
      expect(engine.hasAsset('long'), isTrue);
    });

    test('cancelling before the import starts leaves no asset behind', () async {
      final source = File('${directory.path}/cancel.wav');
      _writeSineWav(source, seconds: 0.3);

      engine.cancelImport();
      final rc = await engine.importMediaInBackground(source.path, 'cancelled');
      expect(rc, dwhErrCancelled);
      expect(engine.hasAsset('cancelled'), isFalse,
          reason: 'a cancelled import must not register a partial asset');
    });

    test('a cancel is consumed by one import and does not poison the next',
        () async {
      final source = File('${directory.path}/again.wav');
      _writeSineWav(source, seconds: 0.3);

      engine.cancelImport();
      expect(await engine.importMediaInBackground(source.path, 'first'),
          dwhErrCancelled);
      expect(await engine.importMediaInBackground(source.path, 'second'), dwhOk);
      expect(engine.hasAsset('second'), isTrue);
    });

    test('progress snapshot describes an undeclared length honestly', () {
      const unknown = ImportProgressSnapshot(done: 0, total: 0, phase: 0);
      expect(unknown.fraction, isNull,
          reason: 'no total means no fraction, not a fabricated zero');
      expect(unknown.phaseLabel, 'reading');
      const converting = ImportProgressSnapshot(done: 5, total: 10, phase: 1);
      expect(converting.fraction, 0.5);
      expect(converting.phaseLabel, 'converting');
    });
  });
}

/// Audio-path verification: interruption, routing and export, driven through the
/// same C ABI the Android writer thread uses.
void _audioPathTests(String path) {
  group('audio path', () {
    late EngineService engine;
    setUp(() => engine = EngineService.create(libraryPath: path));
    tearDown(() => engine.dispose());

    test('realtime blocks carry signal, not silence', () {
      _loadTone(engine);
      engine.play();
      _pull(engine, blocks: 8);
      final peak = _pullPeak(engine, blocks: 4);
      expect(peak, greaterThan(0.05), reason: 'output should contain the imported tone');
      expect(peak, lessThanOrEqualTo(1.0));
    });

    test('interruption silences output and recovery resumes it', () {
      _loadTone(engine);
      engine.play();
      _pull(engine, blocks: 4);
      expect(_pullPeak(engine, blocks: 2), greaterThan(0.05));

      engine.sessionInterruption(true);
      expect(_pullPeak(engine, blocks: 4), 0.0, reason: 'interrupted engine must emit silence');
      expect(engine.transport().isPaused, isTrue, reason: 'the engine pauses on focus loss');

      engine.sessionInterruption(false);
      engine.play();
      _pull(engine, blocks: 2);
      expect(_pullPeak(engine, blocks: 4), greaterThan(0.05), reason: 'playback resumes');
    });

    test('route change preserves transport and keeps rendering', () {
      _loadTone(engine);
      engine.play();
      _pull(engine, blocks: 6);
      final before = engine.transport().positionSamples;
      engine.routeChanged();
      _pull(engine, blocks: 2);
      expect(engine.transport().positionSamples, greaterThan(before));
      expect(_pullPeak(engine, blocks: 2), greaterThan(0.05));
    });

    test('export writes a playable WAV with the expected format and content', () async {
      final directory = await Directory.systemTemp.createTemp('dhwoni_export');
      _loadTone(engine);
      final output = File('${directory.path}/mix.wav');
      await engine.renderToFile(output.path, dither: false);

      final probe = engine.probeMedia(output.path);
      expect(probe.sampleRate, 48000);
      expect(probe.channels, 2);
      expect(probe.frames, greaterThan(20000));
      expect(probe.peakDb, greaterThan(-60.0), reason: 'the mix must not be silent');

      // The rendered file is re-importable, which is what the export panel and
      // the browser both promise.
      engine.importMedia(output.path, 'asset_export');
      expect(engine.hasAsset('asset_export'), isTrue);
      await directory.delete(recursive: true);
    });
  });
}

/// Imports a tone onto the first track so the mixer has something to render.
void _loadTone(EngineService engine) {
  final directory = Directory.systemTemp.createTempSync('dhwoni_tone');
  final source = File('${directory.path}/tone.wav');
  _writeSineWav(source, seconds: 0.5);
  engine.importMedia(source.path, 'asset_tone');
  final track = engine.project().tracks.first;
  engine.applyEdit({
    'op': 'add_clip',
    'track_id': track.id,
    'asset_id': 'asset_tone',
    'start': 0,
    'duration': engine.assetFrameCount('asset_tone').frames,
  });
  directory.deleteSync(recursive: true);
}

/// Peak absolute sample of [blocks] rendered blocks.
double _pullPeak(EngineService engine, {required int blocks, int frames = 256}) {
  final buffer = allocDirectFloats(frames * 2);
  try {
    var peak = 0.0;
    for (var i = 0; i < blocks; ++i) {
      expect(engine.processRealtime(buffer, frames, 2), 0);
      for (final sample in buffer.view) {
        final magnitude = sample.abs();
        if (magnitude > peak) peak = magnitude;
      }
    }
    return peak;
  } finally {
    buffer.free();
  }
}
