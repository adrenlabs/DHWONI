// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EXP-01 (user-selectable destination), R-EXP-03 (channel config, rate, depth,
// naming), and the parts of R-EXP-04/05 that are about telling the truth after a
// render.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/export_settings.dart';
import 'package:dhwoni/state/project_repository.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

/// Writes a real one-second 48 kHz stereo WAV, so imports and renders exercise
/// the engine rather than a stub.
void _writeTone(File file, {int seconds = 1, int rate = 48000}) {
  const channels = 2;
  final frames = rate * seconds;
  final dataBytes = frames * channels * 2;
  final bytes = ByteData(44 + dataBytes);
  void tag(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, channels, Endian.little);
  bytes.setUint32(24, rate, Endian.little);
  bytes.setUint32(28, rate * channels * 2, Endian.little);
  bytes.setUint16(32, channels * 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < frames; i++) {
    final value = (8000 * math.sin(2 * math.pi * 440 * i / rate)).round();
    for (var c = 0; c < channels; c++) {
      bytes.setInt16(44 + (i * channels + c) * 2, value, Endian.little);
    }
  }
  file.writeAsBytesSync(bytes.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  group('naming', () {
    test('a name the user typed is kept, not replaced by a timestamp', () {
      // The bug this requirement fixes: the export ignored the name and wrote
      // dhwoni_mix_<date>.wav instead.
      const settings = ExportSettings(name: 'Final mix v2');
      expect(settings.fileName, 'Final mix v2.wav');
    });

    test('characters a file system cannot hold are replaced', () {
      const settings = ExportSettings(name: 'a/b:c*d?e"f<g>h|i');
      final name = settings.fileName;
      for (final bad in ['/', ':', '*', '?', '"', '<', '>', '|']) {
        expect(name.contains(bad), isFalse, reason: 'no $bad in $name');
      }
      expect(name, endsWith('.wav'));
    });

    test('an empty or whitespace-only name becomes "mix", not "."', () {
      expect(const ExportSettings(name: '').fileName, 'mix.wav');
      expect(const ExportSettings(name: '   ').fileName, 'mix.wav');
    });

    test('a leading dot cannot make the export a hidden file', () {
      expect(const ExportSettings(name: '.secret').fileName, 'secret.wav');
    });

    test('a very long name is shortened but keeps its extension', () {
      final long = 'x' * 400;
      final name = ExportSettings(name: long).fileName;
      expect(name.length, lessThan(110));
      expect(name, endsWith('.wav'));
    });

    test('runs of whitespace collapse, so names stay readable', () {
      expect(const ExportSettings(name: 'my    mix').fileName, 'my mix.wav');
    });
  });

  group('format choices', () {
    test('each depth maps to the engine sample format and its real bit count',
        () {
      expect(ExportDepth.pcm16.sampleFormat, 0);
      expect(ExportDepth.pcm16.bits, 16);
      expect(ExportDepth.pcm24.sampleFormat, 1);
      expect(ExportDepth.pcm24.bits, 24);
      expect(ExportDepth.float32.sampleFormat, 2);
      expect(ExportDepth.float32.bits, 32);
    });

    test('dither is only offered where it means something', () {
      expect(ExportDepth.pcm16.canDither, isTrue);
      expect(ExportDepth.pcm24.canDither, isTrue);
      // Dithering a float export is meaningless, so it is not applied.
      expect(ExportDepth.float32.canDither, isFalse);
    });

    test('the project rate is the default and is not called a resample', () {
      const settings = ExportSettings();
      expect(settings.effectiveRate(48000), 48000);
      expect(settings.resamples(48000), isFalse);
      // 44.1 kHz project, no choice made: still the project rate.
      expect(settings.effectiveRate(44100), 44100);
      expect(settings.resamples(44100), isFalse);
    });

    test('choosing another rate is reported as a resample', () {
      const settings = ExportSettings(sampleRate: 48000);
      expect(settings.effectiveRate(44100), 48000);
      expect(settings.resamples(44100), isTrue);
      // Choosing the project's own rate is not a resample, whatever the default.
      expect(settings.resamples(48000), isFalse);
    });

    test('offered rates are ones the engine accepts', () {
      // `op_update_settings` accepts 8000..192000; nothing outside that is
      // offered, so a choice cannot be made and then rejected.
      for (final rate in ExportSettings.rateChoices) {
        expect(rate, greaterThanOrEqualTo(8000));
        expect(rate, lessThanOrEqualTo(192000));
      }
    });

    test('copyWith changes one field and leaves the rest', () {
      const base = ExportSettings(name: 'mix', channels: 2);
      final mono = base.copyWith(channels: 1);
      expect(mono.channels, 1);
      expect(mono.name, 'mix');
      expect(mono.depth, base.depth);
    });
  });

  group('rendering with the chosen settings', () {
    late SessionController controller;
    late Directory documents;

    setUp(() async {
      if (!available) return;
      documents = Directory.systemTemp.createTempSync('dhwoni_export_');
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
        repository: ProjectRepository(directory: documents),
      );
      await controller.boot();
      // An empty timeline has nothing to render — the engine says so, which is
      // correct — so every export test needs real audio on a track.
      final wav = File('${documents.path}/tone.wav');
      _writeTone(wav, seconds: 1);
      final asset = await controller.importMedia(wav.path);
      final trackId = controller.project!.tracks.first.id;
      await controller.addClipFromAsset(asset!.id, 0);
      expect(controller.project!.trackById(trackId)!.clips, isNotEmpty);
    });

    tearDown(() {
      if (available) controller.dispose();
      if (documents.existsSync()) documents.deleteSync(recursive: true);
    });

    test('the file is written with the name the user chose', () async {
      if (!available) return;
      final dir = Directory('${documents.path}/chosen')
        ..createSync(recursive: true);
      final file = await controller.renderMix(
        name: 'Final mix v2',
        directory: dir,
        sampleRate: controller.sampleRateOfProject,
        channels: 2,
      );
      expect(file.path, endsWith('Final mix v2.wav'));
      expect(file.existsSync(), isTrue);
    });

    test('a chosen destination is where the file lands', () async {
      if (!available) return;
      final dir = Directory('${documents.path}/somewhere_else')
        ..createSync(recursive: true);
      final file = await controller.renderMix(
        name: 'mix',
        directory: dir,
        sampleRate: controller.sampleRateOfProject,
        channels: 2,
      );
      expect(file.parent.path, dir.path);
    });

    test('16-bit output is really 16-bit, verified by re-opening the file',
        () async {
      if (!available) return;
      final dir = Directory('${documents.path}/deep')
        ..createSync(recursive: true);
      final file = await controller.renderMix(
        name: 'sixteen',
        sampleFormat: ExportDepth.pcm16.sampleFormat,
        directory: dir,
        sampleRate: controller.sampleRateOfProject,
        channels: 2,
      );
      final verification = controller.lastRenderVerification!;
      expect(verification.actual!.bitDepth, 16);
      expect(verification.path, file.path);
    });

    test('a mono export is verified as mono, not reported as broken', () async {
      if (!available) return;
      // The verification used to compare against a hard-coded 2 channels, which
      // would have called a correct mono file wrong.
      final dir = Directory('${documents.path}/mono')
        ..createSync(recursive: true);
      await controller.renderMix(
        name: 'mono',
        directory: dir,
        sampleRate: controller.sampleRateOfProject,
        channels: 1,
      );
      final actual = controller.lastRenderVerification!.actual!;
      expect(actual.channels, 1);
    });

    test('a resampled export reports the rate it was asked for', () async {
      if (!available) return;
      final dir = Directory('${documents.path}/resample')
        ..createSync(recursive: true);
      await controller.renderMix(
        name: 'resampled',
        directory: dir,
        sampleRate: 44100,
        channels: 2,
      );
      final actual = controller.lastRenderVerification!.actual!;
      expect(actual.sampleRate, 44100);
    });

    test('the verification states duration and peak, not just a path',
        () async {
      if (!available) return;
      final dir = Directory('${documents.path}/probe')
        ..createSync(recursive: true);
      await controller.renderMix(
        name: 'probe',
        directory: dir,
        sampleRate: controller.sampleRateOfProject,
        channels: 2,
      );
      final actual = controller.lastRenderVerification!.actual!;
      expect(actual.durationSeconds, greaterThanOrEqualTo(0));
      expect(actual.frames, greaterThan(0));
      // Peak is a real measurement of the file, in a sensible dBFS range.
      expect(actual.peakDb, lessThanOrEqualTo(0.1));
      expect(actual.peakDb, greaterThan(-144.0));
    });

    test('a render error is reported with a reason', () async {
      if (!available) return;
      // A destination that cannot be created must fail loudly, with the reason
      // kept for the panel, rather than yielding an empty success.
      final bad = Directory('/proc/dhwoni_cannot_write_here');
      var threw = false;
      try {
        await controller.renderMix(
          name: 'nope',
          directory: bad,
          sampleRate: controller.sampleRateOfProject,
          channels: 2,
        );
      } catch (_) {
        threw = true;
      }
      expect(threw || controller.renderError != null, isTrue);
    });
  });

  group('the destination picker', () {
    // A plain test, not testWidgets: a platform-channel call under the fake
    // clock testWidgets installs never completes, so the answer has to be
    // awaited on the real clock.
    test('reports no picker instead of pretending a folder was chosen',
        () async {
      if (!available) return;
      // On a test host there is no platform channel; the controller must return
      // null so the caller keeps its default and says so.
      final controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
        repository: ProjectRepository(
          directory: Directory.systemTemp.createTempSync('dhwoni_pick_'),
        ),
      );
      final chosen = await controller.chooseExportDirectory();
      expect(chosen, isNull);
      controller.dispose();
    });
  });
}
