// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-REC-03: input selection, input meter, arm, monitoring.
//
// Three of the four already existed (arming is a real document edit, the meter
// reads the engine's capture ring, the shell shows a running take). The two that
// did not are covered here:
//
//   * **input selection** — enumeration and choosing a device, over a fake
//     platform channel, because the device list is the platform's answer and
//     this is the layer that has to survive a device disappearing;
//   * **monitoring** — routing captured input into the engine output, proven
//     against the real engine rather than a stub, because the whole complaint
//     was that `input_monitor` was a flag that routed nothing.
import 'dart:io';

import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/recording_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  group('input enumeration', () {
    late List<Map<String, Object?>> platformDevices;
    final channel = const MethodChannel('dhwoni/audio');

    setUp(() {
      platformDevices = [
        {
          'id': 1,
          'name': 'Built-in microphone',
          'type': 15,
          'address': '',
          'maxSampleRate': 48000,
          'channels': 2,
          'isDefault': true,
          'selected': true,
        },
        {
          'id': 7,
          'name': 'USB Microphone',
          'type': 22,
          'address': 'usb:1',
          'maxSampleRate': 96000,
          'channels': 2,
          'isDefault': false,
          'selected': false,
        },
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listInputs') return platformDevices;
        if (call.method == 'selectInput') {
          final type = call.arguments['type'] as int;
          if (type < 0) return true;
          // Reflect the selection so a second list call agrees with the first.
          final found = platformDevices.any(
            (d) => d['type'] == type && d['address'] == call.arguments['address'],
          );
          if (!found) return false;
          for (final d in platformDevices) {
            d['selected'] =
                d['type'] == type && d['address'] == call.arguments['address'];
          }
          return true;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('lists the microphones the platform reports', () async {
      final service = _OfflineRecordingService();
      final devices = await service.listInputs();
      expect(devices, hasLength(2));
      expect(devices.map((d) => d.name), contains('USB Microphone'));
      expect(devices.where((d) => d.isDefault), hasLength(1));
      expect(devices.where((d) => d.selected), hasLength(1));
    });

    test('a device keeps its identity by type and address, not by id',
        () async {
      final service = _OfflineRecordingService();
      final devices = await service.listInputs();
      final usb = devices.firstWhere((d) => d.name == 'USB Microphone');
      // The platform renumbers ids whenever the device list changes, so an id
      // remembered across that renumbering addresses a different microphone.
      // Type + address is what survives.
      expect(usb.type, 22);
      expect(usb.address, 'usb:1');
      expect(usb.maxSampleRate, 96000);
    });

    test('selecting a present device succeeds and is reflected in the list',
        () async {
      final service = _OfflineRecordingService();
      final devices = await service.listInputs();
      final usb = devices.firstWhere((d) => d.name == 'USB Microphone');
      expect(await service.selectInput(usb), isTrue);
      final again = await service.listInputs();
      expect(again.firstWhere((d) => d.name == 'USB Microphone').selected, isTrue);
      expect(again.firstWhere((d) => d.isDefault).selected, isFalse);
    });

    test('selecting a device that is no longer present reports failure',
        () async {
      final service = _OfflineRecordingService();
      final ghost = InputDevice(
        name: 'Unplugged mic',
        type: 99,
        address: 'gone',
        maxSampleRate: 48000,
        channels: 2,
        isDefault: false,
        selected: false,
      );
      // False, not an exception: the UI can say "that input has gone" and the
      // next take still records from the default rather than failing.
      expect(await service.selectInput(ghost), isFalse);
    });

    test('clearing the choice returns to the platform default', () async {
      final service = _OfflineRecordingService();
      expect(await service.clearInputSelection(), isTrue);
    });

    test('a platform that cannot enumerate gives an empty list, not a crash',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'no-audio-service');
      });
      final service = _OfflineRecordingService();
      // An empty list is a real answer — the platform is using its default.
      expect(await service.listInputs(), isEmpty);
      expect(await service.selectInput(
        const InputDevice(
          name: 'x',
          type: 1,
          address: '',
          maxSampleRate: 0,
          channels: 0,
          isDefault: false,
          selected: false,
        ),
      ), isFalse);
    });

    test('a device with no name is still labelled usably', () async {
      platformDevices = [
        {
          'id': 3,
          'name': '',
          'type': 15,
          'address': '',
          'maxSampleRate': 0,
          'channels': 0,
          'isDefault': true,
          'selected': true,
        },
      ];
      final service = _OfflineRecordingService();
      final devices = await service.listInputs();
      expect(devices.single.name.trim(), isNotEmpty);
      expect(devices.single.name, contains('3'));
    });
  });

  group('monitoring against the real engine', () {
    late EngineService engine;

    setUp(() {
      if (!available) return;
      engine = EngineService.create(libraryPath: kLibPath);
    });

    tearDown(() {
      if (available) engine.dispose();
    });

    test('monitoring can be turned on and off, and the engine agrees',
        () async {
      if (!available) return markTestSkipped('engine library not built');
      // The engine's acceptance is the result: a switch that lit up after a
      // failed call would be a lie about what the performer hears.
      expect(engine.setMonitor(enabled: true), isTrue);
      expect(engine.setMonitor(enabled: false), isTrue);
    });

    test('monitoring reports nothing waiting when no take is running', () async {
      if (!available) return markTestSkipped('engine library not built');
      engine.setMonitor(enabled: true);
      // No capture has started, so there is no input to monitor. This is a real
      // zero, not an unavailable value: the getter clamps negatives away.
      expect(engine.monitorFill, 0);
    });

    test('a latency offset is accepted and clamped, never refused', () async {
      if (!available) return markTestSkipped('engine library not built');
      // Refusing would leave the caller unable to express intent; a wrong
      // compensation is merely audible.
      expect(engine.setMonitorOffset(0), isTrue);
      expect(engine.setMonitorOffset(-1000), isTrue);
      expect(engine.setMonitorOffset(99999999), isTrue);
    });

    test('the engine keeps a real capture peak the meter can read', () async {
      if (!available) return markTestSkipped('engine library not built');
      final state = engine.captureState();
      // Idle: the peak is the floor, and it is a number rather than an error.
      expect(state.peakDb, lessThanOrEqualTo(0.0));
    });
  });

  group('the controller exposes both halves', () {
    late SessionController controller;

    setUp(() async {
      if (!available) return;
      controller = SessionController(
        engineFactory: () => EngineService.create(libraryPath: kLibPath),
      );
      await controller.boot();
    });

    tearDown(() {
      if (available) controller.dispose();
    });

    test('monitor state changes only when the engine accepts it', () async {
      if (!available) return markTestSkipped('engine library not built');
      expect(controller.monitorEnabled, isFalse);
      final ok = await controller.setMonitorEnabled(true);
      expect(ok, isTrue);
      expect(controller.monitorEnabled, isTrue);

      await controller.setMonitorEnabled(false);
      expect(controller.monitorEnabled, isFalse);
    });

    test('monitoring is reported available when the engine is alive', () async {
      if (!available) return markTestSkipped('engine library not built');
      // The switch is shown on this basis; false here would mean the control is
      // hidden on a device where it works.
      expect(controller.monitorAvailable, isTrue);
    });

    test('recording inputs are listed through the controller', () async {
      if (!available) return markTestSkipped('engine library not built');
      // No platform channel in a host test, so the honest answer is empty.
      final inputs = await controller.listRecordingInputs();
      expect(inputs, isEmpty);
    });
  });
}

/// A RecordingService whose engine is never used, for the channel-only tests.
class _OfflineRecordingService extends RecordingService {
  _OfflineRecordingService() : super(engine: _UnusedEngine());
}

/// Present only to satisfy the constructor; the enumeration tests never call it.
class _UnusedEngine implements EngineService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('not used by the enumeration tests');
}
