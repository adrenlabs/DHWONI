// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-PROJ-06: missing-media detection and relink *inside an open project*.
//
// The project browser could already relink before opening a project, which
// meant a user who discovered a missing file while working had to close and
// reopen. These tests drive the live path: detect from the open document,
// relink, and confirm the engine document — not a copy of the logic — now
// reports the asset as present.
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

/// Minimal valid 16-bit PCM WAV header + silence.
Uint8List wavBytes({int frames = 2400, int channels = 2}) {
  const rate = 48000;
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

/// A picker that returns a fixed file without a platform chooser.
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

  Future<void> boot() async {
    tmp = await Directory.systemTemp.createTemp('dhwoni-relink');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    controller = SessionController(
      engineFactory: () => EngineService.create(libraryPath: kLibPath),
    );
    await controller.boot();
    controller.engine.applyEdit({
      'op': 'add_asset',
      'id': 'a1',
      'name': 'Kick',
      'path': 'kick.wav',
      'frames': 48000,
      'channels': 2,
      'sample_rate': 48000,
      'missing': true,
    });
    controller.engine.applyEdit({
      'op': 'add_clip',
      'track_id': 'trk_dx',
      'asset_id': 'a1',
      'start': 0,
      'duration': 48000,
    });
    controller.syncProject();
  }

  setUp(() async {
    if (available) await boot();
  });

  tearDown(() async {
    controller.dispose();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('the open document reports a missing asset', () async {
    if (!available) return;
    expect(controller.missingAssets.map((a) => a.id), contains('a1'));
  });

  test('relink copies the file, clears missing, and keeps the clip', () async {
    if (!available) return;
    final replacement = File('${tmp.path}/take.wav')
      ..writeAsBytesSync(wavBytes());

    final ok = await controller.relinkAsset('a1', replacement);
    expect(ok, isTrue);

    // Assert through the engine document, not the controller's cached model.
    final asset = controller.engine
        .project()
        .assets
        .firstWhere((a) => a.id == 'a1');
    expect(asset.missing, isFalse, reason: 'the engine must clear the flag');
    expect(asset.path, isNotEmpty);
    expect(asset.path, isNot('kick.wav'),
        reason: 'the asset must point at the copy, not the dead name');

    // The copy is a real file in the managed inbox.
    final stored = File('${tmp.path}/media/inbox/${asset.path}');
    expect(stored.existsSync(), isTrue,
        reason: 'relink must copy into the inbox (R-PROJ-08)');
    expect(stored.lengthSync(), greaterThan(44));

    // The clip survived and still references the asset.
    final clip = controller.engine.project().tracks.first.clips.first;
    expect(clip.assetId, 'a1');
    expect(controller.missingAssets, isEmpty);
  });

  test('relinking the same asset twice never overwrites the first copy',
      () async {
    if (!available) return;
    final first = File('${tmp.path}/a.wav')..writeAsBytesSync(wavBytes());
    final second = File('${tmp.path}/b.wav')..writeAsBytesSync(wavBytes());

    expect(await controller.relinkAsset('a1', first), isTrue);
    final pathOne = controller.engine
        .project()
        .assets
        .firstWhere((a) => a.id == 'a1')
        .path;
    expect(await controller.relinkAsset('a1', second), isTrue);
    final pathTwo = controller.engine
        .project()
        .assets
        .firstWhere((a) => a.id == 'a1')
        .path;

    expect(pathTwo, isNot(pathOne),
        reason: 'a second relink must not overwrite the first copy');
    expect(File('${tmp.path}/media/inbox/$pathOne').existsSync(), isTrue);
    expect(File('${tmp.path}/media/inbox/$pathTwo').existsSync(), isTrue);
  });

  test('a replacement that does not exist is refused', () async {
    if (!available) return;
    final ghost = File('${tmp.path}/nope.wav');
    expect(await controller.relinkAsset('a1', ghost), isFalse);
    // The asset is still missing and the message says why.
    expect(
      controller.engine.project().assets.firstWhere((a) => a.id == 'a1').missing,
      isTrue,
    );
    expect(controller.timelineBanner, contains('does not exist'));
  });

  test('relinking an asset that is not in the project is refused', () async {
    if (!available) return;
    final file = File('${tmp.path}/x.wav')..writeAsBytesSync(wavBytes());
    expect(await controller.relinkAsset('not-an-asset', file), isFalse);
    expect(controller.timelineBanner, contains('No such asset'));
  });

  testWidgets('a missing asset offers relink instead of add-to-timeline',
      (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrowserScreen(controller: controller),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('MEDIA MISSING'), findsOneWidget,
        reason: 'the user must be told the file is gone');
    expect(find.byKey(const Key('asset-relink-a1')), findsOneWidget,
        reason: 'the remedy must be reachable from where the problem is shown');
  });

  testWidgets('tapping relink with a chosen file clears the missing state',
      (tester) async {
    if (!available) return;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final replacement = File('${tmp.path}/chosen.wav')
      ..writeAsBytesSync(wavBytes());
    final picker = _StubPicker([
      PickedAudioFile(
        name: 'chosen.wav',
        localPath: replacement.path,
        bytes: replacement.lengthSync(),
        sha256: 'deadbeef',
        container: 'wav',
        duplicate: false,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrowserScreen(controller: controller, relinkPicker: picker),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // The relink does real file I/O, so the tap and the work it starts must
    // both happen inside runAsync — an async chain begun in the fake-async zone
    // never completes, which would make this test pass vacuously.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('asset-relink-a1')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(const Duration(milliseconds: 100));

    final asset = controller.engine
        .project()
        .assets
        .firstWhere((a) => a.id == 'a1');
    expect(asset.missing, isFalse,
        reason: 'a successful pick must reach the engine document');
  });
}
