// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-REC-05: file finalisation *and recovery*.
//
// The engine already wrote takes atomically — audio goes to `<path>.part` and is
// renamed only once the header is complete, and an abandoned take is left on
// disk on purpose. What was missing is the half that makes that worth doing:
// finding those leftovers. These tests are written against the actual bytes the
// engine writes, including an unfinalised header, whose data-chunk size is the
// placeholder 0xFFFFFFFF rather than a real length.
import 'dart:io';
import 'dart:typed_data';

import 'package:dhwoni/state/recording_recovery.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds a WAV header the way `engine/src/media/wav_io.cpp` does, with the
/// `bext` chunk present (so `data` is not at a fixed 44-byte offset) and the
/// sizes left as placeholders when [finalised] is false.
Uint8List _wav({
  required int sampleRate,
  required int channels,
  required int frames,
  int bytesPerSample = 2,
  bool finalised = true,
  bool withBext = true,
}) {
  final builder = BytesBuilder();
  void tag(String s) => builder.add(s.codeUnits);
  void u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    builder.add(b.buffer.asUint8List());
  }

  void u16(int v) {
    final b = ByteData(2)..setUint16(0, v, Endian.little);
    builder.add(b.buffer.asUint8List());
  }

  final dataBytes = frames * channels * bytesPerSample;

  tag('RIFF');
  u32(finalised ? 4 + (withBext ? 8 + 602 : 0) + 24 + 8 + dataBytes : 0xFFFFFFFF);
  tag('WAVE');

  if (withBext) {
    tag('bext');
    u32(602);
    builder.add(Uint8List(602));
  }

  tag('fmt ');
  u32(16);
  u16(1); // PCM
  u16(channels);
  u32(sampleRate);
  u32(sampleRate * channels * bytesPerSample);
  u16(channels * bytesPerSample);
  u16(bytesPerSample * 8);

  tag('data');
  u32(finalised ? dataBytes : 0xFFFFFFFF);
  // Audio: a quiet ramp, so the file is not mistaken for an empty one.
  final audio = Uint8List(dataBytes);
  for (var i = 0; i < dataBytes; i++) {
    audio[i] = i % 64;
  }
  builder.add(audio);
  return builder.toBytes();
}

void main() {
  late Directory dir;
  late RecordingRecovery scanner;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dhwoni_take_');
    scanner = RecordingRecovery(directory: dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  File writeTake(String name, Uint8List bytes) =>
      File('${dir.path}/$name')..writeAsBytesSync(bytes);

  group('reading a header', () {
    test('a finalised take reports its real length and format', () {
      final bytes = _wav(sampleRate: 48000, channels: 2, frames: 48000);
      final summary = RecordingRecovery.parseWavHeader(bytes, bytes.length)!;
      expect(summary.sampleRate, 48000);
      expect(summary.channels, 2);
      expect(summary.frames, 48000);
      expect(summary.bitsPerSample, 16);
    });

    test('an unfinalised take is sized from the bytes on disk, not from the '
        '0xFFFFFFFF placeholder', () {
      // This is the interrupted case: the audio is complete, the header is not.
      final bytes = _wav(
        sampleRate: 48000,
        channels: 1,
        frames: 96000,
        finalised: false,
      );
      final summary = RecordingRecovery.parseWavHeader(bytes, bytes.length)!;
      expect(summary.frames, 96000);
      // A parser that trusted the placeholder would report about four billion
      // frames, which is the bug this pins.
      expect(summary.frames, lessThan(1000000));
    });

    test('the data chunk is found even with a bext chunk before fmt', () {
      // With a 602-byte bext the canonical 44-byte offset is wrong; a parser
      // that assumed it would read a frame count out of the description.
      final bytes = _wav(
        sampleRate: 44100,
        channels: 1,
        frames: 4410,
        withBext: true,
      );
      final summary = RecordingRecovery.parseWavHeader(bytes, bytes.length)!;
      expect(summary.frames, 4410);
      expect(summary.sampleRate, 44100);
    });

    test('a file that is not a RIFF WAVE is rejected', () {
      final junk = Uint8List.fromList(List.filled(100, 7));
      expect(RecordingRecovery.parseWavHeader(junk, 100), isNull);
    });

    test('a truncated header is rejected rather than guessed at', () {
      final bytes = Uint8List.fromList('RIFF'.codeUnits);
      expect(RecordingRecovery.parseWavHeader(bytes, 4), isNull);
    });
  });

  group('finding takes', () {
    test('an interrupted take is found with its length in seconds', () async {
      writeTake(
        'take1.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 28800, finalised: false),
      );
      final takes = await scanner.findTakes();
      expect(takes, hasLength(1));
      expect(takes.single.seconds, closeTo(0.6, 0.001));
      expect(takes.single.name, 'take1.wav.part');
    });

    test('a finished .wav is not offered as a recovery', () async {
      writeTake('done.wav', _wav(sampleRate: 48000, channels: 1, frames: 100));
      expect(await scanner.findTakes(), isEmpty);
    });

    test('an empty .part is a failed start, not lost work', () async {
      // Offering a zero-length take would train the user to dismiss the prompt.
      writeTake('empty.wav.part', Uint8List(0));
      expect(await scanner.findTakes(), isEmpty);
    });

    test('a .part with no audio frames is not offered', () async {
      writeTake(
        'headeronly.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 0, finalised: false),
      );
      expect(await scanner.findTakes(), isEmpty);
    });

    test('a .part that is not a WAV is ignored rather than offered', () async {
      writeTake('junk.wav.part', Uint8List.fromList(List.filled(200, 3)));
      expect(await scanner.findTakes(), isEmpty);
    });

    test('several takes come back newest first', () async {
      final older = writeTake(
        'older.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 48000, finalised: false),
      );
      await older.setLastModified(DateTime.now().subtract(const Duration(hours: 2)));
      writeTake(
        'newer.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 48000, finalised: false),
      );
      final takes = await scanner.findTakes();
      expect(takes.map((t) => t.name), ['newer.wav.part', 'older.wav.part']);
    });

    test('a missing directory yields no takes and does not throw', () async {
      final missing = RecordingRecovery(
        directory: Directory('${dir.path}/does_not_exist'),
      );
      expect(await missing.findTakes(), isEmpty);
    });
  });

  group('recovering a take', () {
    test('recovery copies to a .wav and leaves the .part as evidence', () async {
      writeTake(
        'take1.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 4800, finalised: false),
      );
      final take = (await scanner.findTakes()).single;
      final recovered = await scanner.recover(take);

      expect(recovered, isNotNull);
      expect(recovered!.path, endsWith('.wav'));
      expect(recovered.existsSync(), isTrue);
      // The original stays: if a second crash happened, the first take is still
      // identifiable as interrupted rather than looking finished.
      expect(take.file.existsSync(), isTrue);
      // And the copy really holds the audio.
      final bytes = recovered.readAsBytesSync();
      final summary = RecordingRecovery.parseWavHeader(
        Uint8List.fromList(bytes),
        bytes.length,
      )!;
      expect(summary.frames, 4800);
    });

    test('a recovered copy is byte-identical to the original', () async {
      final original = _wav(
        sampleRate: 48000,
        channels: 2,
        frames: 2400,
        finalised: false,
      );
      writeTake('take2.wav.part', original);
      final take = (await scanner.findTakes()).single;
      final recovered = await scanner.recover(take);
      expect(recovered!.readAsBytesSync(), original);
    });

    test('discarding a take removes the file', () async {
      writeTake(
        'take3.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 480, finalised: false),
      );
      final take = (await scanner.findTakes()).single;
      expect(await scanner.discard(take), isTrue);
      expect(take.file.existsSync(), isFalse);
      expect(await scanner.findTakes(), isEmpty);
    });

    test('a name with path characters cannot escape the recordings folder',
        () async {
      // The recovered name is user-visible; it must not be able to address
      // another directory.
      writeTake(
        'take..4.wav.part',
        _wav(sampleRate: 48000, channels: 1, frames: 480, finalised: false),
      );
      final take = (await scanner.findTakes()).single;
      final recovered = await scanner.recover(take);
      expect(recovered!.parent.path, dir.path);
    });
  });
}
