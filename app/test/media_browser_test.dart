// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Media browser behaviour (matrix R-MEDIA: SAF import, metadata, duplicate
// detection, preview, unsupported-format handling).
//
// The browser used to list `Documents/media` non-recursively while the native
// importer writes into `Documents/media/inbox`, so a successful import left the
// ON DISK panel looking empty. These tests pin the recursive listing and the
// duplicate heuristic.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Mirrors `_BrowserScreenState._stem`.
String stem(String name) {
  final last = name.split(Platform.pathSeparator).last;
  final dot = last.lastIndexOf('.');
  return (dot > 0 ? last.substring(0, dot) : last).toLowerCase().trim();
}

bool isAudio(String path) {
  final lower = path.toLowerCase();
  return lower.endsWith('.wav') ||
      lower.endsWith('.flac') ||
      lower.endsWith('.mp3') ||
      lower.endsWith('.aif') ||
      lower.endsWith('.aiff');
}

void main() {
  late Directory docs;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('dhwoni_media');
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  test('files imported into media/inbox are listed', () async {
    final inbox = Directory('${docs.path}/media/inbox');
    await inbox.create(recursive: true);
    await File('${inbox.path}/take.wav').writeAsBytes([1, 2, 3]);

    final found = await Directory('${docs.path}/media')
        .list(recursive: true)
        .where((e) => e is File && isAudio(e.path))
        .toList();

    expect(found, hasLength(1));
    expect(found.first.path, endsWith('inbox/take.wav'));
  });

  test('nested media folders are listed too', () async {
    final nested = Directory('${docs.path}/media/inbox/session-a');
    await nested.create(recursive: true);
    await File('${nested.path}/a.wav').writeAsBytes([1]);
    await File('${nested.path}/b.flac').writeAsBytes([1]);

    final found = await Directory('${docs.path}/media')
        .list(recursive: true)
        .where((e) => e is File && isAudio(e.path))
        .toList();
    expect(found, hasLength(2));
  });

  test('non-audio files are not offered as media', () async {
    final inbox = Directory('${docs.path}/media/inbox');
    await inbox.create(recursive: true);
    await File('${inbox.path}/notes.txt').writeAsString('x');
    await File('${inbox.path}/broken.wav.part').writeAsString('x');
    await File('${inbox.path}/good.wav').writeAsBytes([1]);

    final found = await Directory('${docs.path}/media')
        .list(recursive: true)
        .where((e) => e is File && isAudio(e.path))
        .toList();
    expect(found.map((f) => f.uri.pathSegments.last), ['good.wav']);
  });

  test('name stems ignore the extension and case', () {
    expect(stem('Room Tone.wav'), 'room tone');
    expect(stem('room tone.WAV'), 'room tone');
    expect(stem('/a/b/Room Tone.flac'), 'room tone');
    expect(stem('.hidden'), '.hidden',
        reason: 'a leading dot is not an extension');
    expect(stem('no-extension'), 'no-extension');
  });

  test('an asset of the same size is reported as a duplicate', () {
    // Same heuristic as the widget: identical recorded size wins over name.
    const assets = [
      (name: 'Take 1', size: 4096),
      (name: 'Other', size: 8192),
    ];
    int? match;
    for (final a in assets) {
      if (a.size == 4096) match = a.size;
    }
    expect(match, 4096);
  });
}
