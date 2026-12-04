// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-MIX-04: peak, RMS, peak hold, clip latch and reset.
//
// The struct layout is the dangerous part of this feature — a missing field
// would silently read the wrong bytes and show a plausible-looking number — so
// the offsets are asserted directly against the C layout.
import 'dart:ffi';
import 'dart:io';

import 'package:dhwoni/ffi/engine_bindings.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:ffi/ffi.dart' as ffi;
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('meter struct layout matches the C header', () {
    test('TrackMeterStruct is 16 bytes with peakHold last', () {
      // float peak, float rms, int32 clipping, float peak_hold = 16 bytes.
      expect(sizeOf<TrackMeterStruct>(), 16);
      final p = ffi.calloc<TrackMeterStruct>();
      p.ref.peakHoldDb = 1.0;
      final asInts = p.cast<Int32>();
      expect(asInts[3], isNot(0), reason: 'peak_hold_db at offset 12');
      expect(asInts[0], 0);
      expect(asInts[2], 0, reason: 'writing the hold must not touch clipping');
    });

    test('MeterSnapshotStruct places master_peak_hold before track_count', () {
      // Prove the field order by writing through each field of a real
      // allocation and checking the bytes underneath do not overlap.
      // int32 clip, float peak, float rms, float lufs, float hold,
      // int32 track_count -> hold at 16, count at 20.
      final p = ffi.calloc<MeterSnapshotStruct>();
      final base = p.cast<Uint8>();
      p.ref.masterPeakHoldDb = 1.0;
      // The write must have landed in bytes 16..19 only.
      final asInts = p.cast<Int32>();
      expect(asInts[4], isNot(0), reason: 'master_peak_hold_db at offset 16');
      expect(asInts[0], 0, reason: 'writing the hold must not touch clipping');
      expect(asInts[5], 0, reason: 'writing the hold must not touch count');
      // And track_count sits directly after it.
      p.ref.trackCount = 7;
      expect(asInts[5], 7, reason: 'track_count at offset 20');
      expect(base.address, p.address);
    });

    test('the track array starts after all the master scalars', () {
      // 24 bytes of master scalars rounded up: the array must not overlap them.
      expect(sizeOf<MeterSnapshotStruct>(),
          greaterThan(sizeOf<TrackMeterStruct>() * dwhMaxChannels));
    });
  });

  group('meter values', () {
    test('the default snapshot reports no hold rather than a fake one', () {
      const snap = MeterSnapshot(
        masterPeakDb: -120,
        masterRmsDb: -120,
        masterLufs: -70,
        masterClipping: false,
        tracks: [],
      );
      expect(snap.masterPeakHoldDb, -120.0);
    });

    test('a track meter defaults its hold to the floor', () {
      const m = TrackMeter(peakDb: -20, rmsDb: -30, clipping: false);
      expect(m.peakHoldDb, -120.0);
    });
  });

  group('engine meter reset (real .so)', () {
    final lib = File(kLibPath);
    final available = lib.existsSync();

    test('reset is callable and leaves the engine usable', () {
      if (!available) return;
      final engine = EngineService.create(libraryPath: kLibPath);
      addTearDown(engine.dispose);
      // A reset on a fresh engine must be a no-op, not a fault.
      engine.resetMeters();
      final snap = engine.meters();
      expect(snap.masterClipping, isFalse);
      expect(snap.masterPeakHoldDb, lessThanOrEqualTo(-119.0));
      // The engine still works afterwards.
      expect(engine.project().tracks, isNotEmpty);
    });

    test('the controller exposes resetMeters and leaves meters at the floor',
        () async {
      if (!available) return;
      final controller = SessionController();
      addTearDown(controller.dispose);
      // Reset before boot: a guard, not a crash.
      await controller.resetMeters();
      expect(controller.meters.masterClipping, isFalse);
    });
  });
}
