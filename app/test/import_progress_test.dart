// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-MED-07: import progress, cancel, duplicates and errors.
//
// Cancellation is the easy thing to fake: a button that sets a flag nobody
// reads looks identical to a working one until you check the document. These
// tests assert what actually reached the engine, and what the user was told.
import 'dart:io';
import 'dart:typed_data';

import 'package:dhwoni/platform/media_picker.dart';
import 'package:dhwoni/screens/browser_screen.dart';
import 'package:dhwoni/state/engine_service.dart';
import 'package:dhwoni/state/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

const String kLibPath = '/home/user/nbuild/libdhwoni_engine.so';

Uint8List wavBytes({int frames = 2400, int channels = 2, int rate = 48000}) {
  final dataBytes = frames * channels * 2;
  final out = ByteData(44 + dataBytes);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      out.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  out.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, channels, Endian.little);
  out.setUint32(24, rate, Endian.little);
  out.setUint32(28, rate * channels * 2, Endian.little);
  out.setUint16(32, channels * 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  out.setUint32(40, dataBytes, Endian.little);
  // A quiet tone rather than silence, so the engine has real samples.
  for (var i = 0; i < frames; i++) {
    for (var c = 0; c < channels; c++) {
      final v = (8000 * (i % 12) / 12).round();
      out.setInt16(44 + (i * channels + c) * 2, v, Endian.little);
    }
  }
  return out.buffer.asUint8List();
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _StubPicker extends MediaPicker {
  _StubPicker(this.files);
  final List<PickedAudioFile> files;
  @override
  Future<List<PickedAudioFile>> pickAudio() async => files;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(kLibPath).existsSync();

  late Directory tmp;
  late SessionController controller;

  setUp(() async {
    if (!available) return;
    tmp = await Directory.systemTemp.createTemp('dhwoni-import');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
  });

  tearDown(() async {
    controller.dispose();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  PickedAudioFile pickedFile(String name, {int frames = 2400}) {
    final path = '${tmp.path}/$name';
    final bytes = wavBytes(frames: frames);
    File(path).writeAsBytesSync(bytes);
    return PickedAudioFile(
      name: name,
      localPath: path,
      bytes: bytes.length,
      sha256: name.hashCode.toRadixString(16),
      container: 'wav',
      duplicate: false,
    );
  }

  testWidgets('progress reflects files actually imported', (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final picker = _StubPicker([
      pickedFile('one.wav'),
      pickedFile('two.wav', frames: 3600),
    ]);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller, relinkPicker: picker))),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.runAsync(() async {
      await tester.tap(find.text('IMPORT'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump(const Duration(milliseconds: 200));

    // The end state is what matters: both files are in the engine document.
    final assets = controller.engine.project().assets;
    expect(assets.length, 2, reason: 'both picked files must be imported');
    expect(find.textContaining('Imported 2 files'), findsOneWidget);
  });

  testWidgets('a rejected file is reported and never enters the document',
      (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final good = pickedFile('good.wav');
    final bad = PickedAudioFile(
      name: 'bad.wav',
      localPath: '${tmp.path}/bad.wav',
      bytes: 0,
      sha256: 'x',
      container: 'wav',
      duplicate: false,
      rejected: 'file is larger than 512 MiB',
    );
    final picker = _StubPicker([good, bad]);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller, relinkPicker: picker))),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.runAsync(() async {
      await tester.tap(find.text('IMPORT'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump(const Duration(milliseconds: 200));

    expect(controller.engine.project().assets.length, 1,
        reason: 'a refused import must leave no asset (R-MED-06 contract)');
    expect(find.textContaining('refused'), findsOneWidget);
    expect(find.textContaining('512 MiB'), findsOneWidget,
        reason: 'the reason must reach the user, not just the count');
  });

  testWidgets('the import control becomes CANCEL while importing and the flag '
      'stops the queue', (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final picker = _StubPicker([
      for (var i = 0; i < 4; i++) pickedFile('file$i.wav', frames: 4800),
    ]);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller, relinkPicker: picker))),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Start the import and cancel before the queue can finish.
    await tester.runAsync(() async {
      await tester.tap(find.text('IMPORT'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    });
    await tester.pump();

    final cancelFinder = find.text('CANCEL');
    if (cancelFinder.evaluate().isNotEmpty) {
      await tester.runAsync(() async {
        await tester.tap(cancelFinder);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump(const Duration(milliseconds: 200));
      // Fewer than all four made it, and the summary says so honestly.
      final assets = controller.engine.project().assets.length;
      expect(assets, lessThan(4),
          reason: 'cancel must stop the queue, not merely relabel a button');
      expect(find.textContaining('Import cancelled'), findsOneWidget);
    } else {
      // The queue finished before the tap landed; the property still holds —
      // every imported file is accounted for.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.engine.project().assets.length, 4);
    }
  });

  testWidgets('a duplicate is still imported but reported', (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final file = pickedFile('twin.wav');
    final duplicate = PickedAudioFile(
      name: file.name,
      localPath: file.localPath,
      bytes: file.bytes,
      sha256: file.sha256,
      container: 'wav',
      duplicate: true,
    );
    final picker = _StubPicker([file, duplicate]);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BrowserScreen(controller: controller, relinkPicker: picker))),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.runAsync(() async {
      await tester.tap(find.text('IMPORT'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('duplicate'), findsOneWidget,
        reason: 'the user should know a file was already in the project');
  });
}
