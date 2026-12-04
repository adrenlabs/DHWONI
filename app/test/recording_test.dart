// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-REC-01/03/05 at the Dart layer.
//
// The FFI path is exercised against the real engine: samples are pushed into
// the engine's capture ring through the same entry point the Android record
// thread uses, then the file is re-opened. The permission and platform-failure
// paths are exercised with a mocked MethodChannel, because those decisions are
// made in Dart and must not silently succeed.
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dhwoni/ffi/engine_bindings.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/recording_service.dart';
import 'package:ffi/ffi.dart' as ffi;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';
const String kChannel = 'dhwoni/audio';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final available = File(kLibPath).existsSync();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('dhwoni_rec_'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(kChannel), null);
  });

  void mockChannel(Future<Object?> Function(MethodCall) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(kChannel), handler);
  }

  /// Pushes [frames] of a 440 Hz tone through the engine's real capture ring.
  void pushTone(EngineService engine, {int frames = 4800, double amplitude = 0.5}) {
    final block = ffi.malloc<Float>(frames * 2);
    try {
      for (var i = 0; i < frames; i++) {
        final v = amplitude * math.sin(2 * math.pi * 440 * i / 48000);
        block[i * 2] = v;
        block[i * 2 + 1] = v;
      }
      engine.capturePushRaw(block, frames);
    } finally {
      ffi.malloc.free(block);
    }
  }

  group('capture through the real engine', () {
    test('pushed samples are written to a readable WAV', () {
      if (!available) return;
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final path = '${tmp.path}/take.wav';

      engine.captureStart(path: path, sampleRate: 48000, channels: 2);
      pushTone(engine);
      expect(engine.capturePump(), greaterThan(0));
      engine.captureStop();

      final probe = engine.probeMedia(path);
      expect(probe.sampleRate, 48000);
      expect(probe.channels, 2);
      expect(probe.frames, 4800);
      expect(probe.peakDb, greaterThan(-10.0),
          reason: 'a 0.5 amplitude tone is about -6 dBFS');
      expect(probe.peakDb, lessThan(-2.0));
    });

    test('the capture state reports frames and a clean overrun count', () {
      if (!available) return;
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final path = '${tmp.path}/state.wav';

      engine.captureStart(path: path, sampleRate: 48000, channels: 2);
      pushTone(engine, frames: 2048);
      engine.capturePump();

      final state = engine.captureState();
      expect(state.isRecording, isTrue);
      expect(state.framesCaptured, 2048);
      expect(state.isClean, isTrue, reason: 'no frames should be dropped');
      expect(state.peakDb, greaterThan(-10.0));
      engine.captureStop();
    });

    test('an aborted take leaves a recoverable .part file, not a fake WAV', () {
      if (!available) return;
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final path = '${tmp.path}/aborted.wav';

      engine.captureStart(path: path, sampleRate: 48000, channels: 2);
      pushTone(engine, frames: 2048);
      engine.capturePump();
      engine.captureAbort();

      expect(File('$path.part').existsSync(), isTrue,
          reason: 'an interrupted take must not be silently discarded');
      expect(File(path).existsSync(), isFalse,
          reason: 'a partial take must not masquerade as a complete file');
    });

    test('capture rejects an impossible format', () {
      if (!available) return;
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      expect(
        () => engine.captureStart(
          path: '${tmp.path}/bad.wav',
          sampleRate: 0,
          channels: 2,
        ),
        throwsA(isA<EngineException>()),
      );
    });
  });

  group('RecordingService decisions', () {
    test('start fails with a stated reason when permission is refused', () async {
      if (!available) return;
      mockChannel((call) async {
        if (call.method == 'hasRecordPermission') return false;
        if (call.method == 'requestRecordPermission') return false;
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await expectLater(
        recorder.start(directory: tmp, startSamples: 0),
        throwsA(isA<RecordingFailure>().having(
          (f) => f.message,
          'message',
          contains('Microphone access was refused'),
        )),
      );
      expect(recorder.isRecording, isFalse);
    });

    test('start fails when the device refuses the microphone', () async {
      if (!available) return;
      mockChannel((call) async {
        switch (call.method) {
          case 'hasRecordPermission':
            return true;
          case 'startCapture':
            return {
              'sampleRate': 0,
              'error': 'the device refused 48000Hz/2 ch input',
            };
          case 'stopCapture':
            return null;
        }
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await expectLater(
        recorder.start(directory: tmp, startSamples: 0),
        throwsA(isA<RecordingFailure>().having(
          (f) => f.message,
          'message',
          contains('refused 48000Hz'),
        )),
      );
      // The engine must have been rolled back, not left holding an open file.
      expect(engine.captureState().isRecording, isFalse);
    });

    test('a device clock mismatch is negotiated, not fatal (R-REC-04)',
        () async {
      if (!available) return;
      // The device will only run at 44100. Refusing the take used to be the
      // behaviour, which meant recording simply never worked on such hardware.
      // The right answer is to record at the device's own clock and convert on
      // import, and to say so rather than converting silently.
      var starts = 0;
      final requested = <int>[];
      mockChannel((call) async {
        switch (call.method) {
          case 'hasRecordPermission':
            return true;
          case 'startCapture':
            starts++;
            requested.add((call.arguments as Map)['sampleRate'] as int);
            return {'sampleRate': 44100, 'error': ''};
          case 'stopCapture':
            return null;
        }
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await recorder.start(directory: tmp, startSamples: 0);

      expect(recorder.isRecording, isTrue,
          reason: 'a mismatched clock must not lose the take');
      expect(recorder.clockMismatch, isTrue);
      expect(recorder.grantedRate, 44100);
      expect(recorder.requestedRate, 48000);
      // The device opened once, at the rate it was first asked for; it is the
      // engine's capture *file* that had to be reopened so the header describes
      // the samples it actually holds.
      expect(starts, 1);
      expect(requested, [48000]);
      final state = engine.captureState();
      expect(state.isRecording, isTrue);
      expect(state.sampleRate, 44100,
          reason: 'the engine writes the take at the device clock');
    });

    test('a take recorded at the device rate is converted on import', () async {
      if (!available) return;
      mockChannel((call) async {
        switch (call.method) {
          case 'hasRecordPermission':
            return true;
          case 'startCapture':
            return {'sampleRate': 44100, 'error': ''};
          case 'stopCapture':
            return null;
        }
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await recorder.start(directory: tmp, startSamples: 0);
      pushTone(engine, frames: 8820);
      final file = await recorder.stop();
      expect(file, isNotNull);

      // The take is written, so it carries the device's clock.
      expect(engine.probeMedia(file!.path).sampleRate, 44100);

      // Importing it must land it on the project clock, which is the whole point
      // of negotiating instead of refusing.
      expect(await engine.importMediaInBackground(file.path, 'take44'), dwhOk);
      final imported = engine.project().assetById('take44');
      expect(imported, isNotNull);
      expect(imported!.sampleRate, 48000,
          reason: 'the take must enter the timeline at the project rate');
    });

    test('stop refuses a take that captured no audio', () async {
      if (!available) return;
      mockChannel((call) async {
        switch (call.method) {
          case 'hasRecordPermission':
            return true;
          case 'startCapture':
            return {'sampleRate': 48000, 'error': ''};
          case 'stopCapture':
            return null;
        }
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await recorder.start(directory: tmp, startSamples: 0);
      expect(recorder.isRecording, isTrue);
      // No samples are pushed: a silent microphone must not become a clip.
      await expectLater(
        recorder.stop(),
        throwsA(isA<RecordingFailure>()),
      );
    });

    test('a complete take returns a real file with audio in it', () async {
      if (!available) return;
      mockChannel((call) async {
        switch (call.method) {
          case 'hasRecordPermission':
            return true;
          case 'startCapture':
            return {'sampleRate': 48000, 'error': ''};
          case 'stopCapture':
            return null;
        }
        return null;
      });
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      final recorder = RecordingService(engine: engine);
      addTearDown(recorder.dispose);

      await recorder.start(directory: tmp, startSamples: 0);
      pushTone(engine, frames: 9600);
      final file = await recorder.stop();

      expect(file, isNotNull);
      expect(file!.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(44));
      final probe = engine.probeMedia(file.path);
      expect(probe.frames, 9600);
      expect(probe.peakDb, greaterThan(-10.0));
    });
  });
}
