// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-REC-05: file finalisation *and recovery*.
//
// Finalisation was already honest — a take is written to `<path>.part` and only
// renamed once its header is complete, and an aborted take is deliberately left
// behind rather than deleted. What was missing was the other half: nothing ever
// looked for those leftovers, so an interrupted take was unrecoverable in
// practice even though its audio was still on disk.
//
// This file finds them and makes them offerable. Two rules matter:
//   * A `.part` file is only offered if it is a real take: it must parse as WAV
//     and contain at least one frame. A zero-length `.part` is a failed start,
//     not lost work, and offering it would train the user to dismiss the prompt.
//   * Recovery copies the audio to a clean file with a `.wav` extension. The
//     `.part` is never renamed in place, because a `.part` that still exists is
//     the evidence that the take was interrupted; rewriting it would make a
//     second crash indistinguishable from the first.
import 'dart:io';
import 'dart:typed_data';

/// An interrupted take found on disk.
class RecoverableTake {
  const RecoverableTake({
    required this.file,
    required this.frames,
    required this.sampleRate,
    required this.channels,
    required this.modified,
  });

  /// The `.part` file the engine left behind.
  final File file;
  final int frames;
  final int sampleRate;
  final int channels;
  final DateTime modified;

  /// Length in seconds, from the header, so the user can tell a one-second
  /// mistake from a whole performance before choosing.
  double get seconds => sampleRate == 0 ? 0 : frames / sampleRate;

  String get name => file.uri.pathSegments.last;
}

/// What a WAV header says about a file.
class WavSummary {
  const WavSummary({
    required this.sampleRate,
    required this.channels,
    required this.frames,
    required this.bitsPerSample,
  });
  final int sampleRate;
  final int channels;
  final int frames;
  final int bitsPerSample;
}

/// Scans for and recovers interrupted takes.
class RecordingRecovery {
  RecordingRecovery({required this.directory});

  /// Where takes are written: `<documents>/recordings`.
  final Directory directory;

  /// Every `.part` file in the recordings directory that holds a playable take.
  ///
  /// Never throws: a directory that cannot be read yields no candidates, because
  /// a recovery scan must not be able to stop the app from opening.
  Future<List<RecoverableTake>> findTakes() async {
    try {
      if (!await directory.exists()) return const [];
      final found = <RecoverableTake>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        if (!entity.path.endsWith('.part')) continue;
        final summary = await _summarise(entity);
        if (summary == null) continue;
        // A header with no frames is a take that never started.
        if (summary.frames <= 0) continue;
        found.add(
          RecoverableTake(
            file: entity,
            frames: summary.frames,
            sampleRate: summary.sampleRate,
            channels: summary.channels,
            modified: (await entity.stat()).modified,
          ),
        );
      }
      found.sort((a, b) => b.modified.compareTo(a.modified));
      return found;
    } catch (_) {
      return const [];
    }
  }

  /// Reads just enough of a RIFF file to say whether it holds audio.
  static Future<WavSummary?> _summarise(File file) async {
    try {
      final length = await file.length();
      // 44 bytes is the smallest canonical WAV header; anything less cannot be
      // a take, whatever it is.
      if (length < 44) return null;
      final handle = await file.open();
      try {
        final head = await handle.read(64 * 1024);
        return parseWavHeader(head, length);
      } finally {
        await handle.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// Parses a WAV header from [bytes], using [fileLength] to size the data when
  /// the header was never finalised (which is exactly the interrupted case: the
  /// `data` chunk size is zero until `finalize()`, so the true frame count has
  /// to come from the file length).
  static WavSummary? parseWavHeader(Uint8List bytes, int fileLength) {
    if (bytes.length < 12) return null;
    final bd = ByteData.sublistView(bytes);
    if (bytes[0] != 0x52 || bytes[1] != 0x49 || bytes[2] != 0x46 ||
        bytes[3] != 0x46) {
      return null; // "RIFF"
    }
    if (bytes[8] != 0x57 || bytes[9] != 0x41 || bytes[10] != 0x56 ||
        bytes[11] != 0x45) {
      return null; // "WAVE"
    }

    var offset = 12;
    int? channels;
    int? sampleRate;
    int? bitsPerSample;
    int? blockAlign;
    var dataBytes = 0;
    var dataOffset = -1;

    // Walk the chunk list rather than assuming the canonical 44-byte layout:
    // the engine writes a "bext"-style description chunk, so `data` is not at a
    // fixed offset.
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final declared = bd.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        channels = bd.getUint16(body + 2, Endian.little);
        sampleRate = bd.getUint32(body + 4, Endian.little);
        blockAlign = bd.getUint16(body + 12, Endian.little);
        bitsPerSample = bd.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        dataOffset = body;
        // An unfinalised header leaves the data size as 0xFFFFFFFF — a
        // placeholder to be patched by finalize() — so any size that cannot be
        // true (or zero) means "trust the bytes actually on disk". This is the
        // whole interrupted-take case: the audio is all there, only the header
        // never learned how much.
        final available = fileLength - body;
        final impossible = declared == 0 || declared == 0xFFFFFFFF ||
            declared > available;
        dataBytes = impossible ? (available > 0 ? available : 0) : declared;
        break;
      }
      // Chunks are word-aligned.
      offset = body + declared + (declared.isOdd ? 1 : 0);
      if (declared == 0 && id != 'data') break;
    }

    if (channels == null || sampleRate == null || dataOffset < 0) return null;
    if (channels <= 0 || sampleRate <= 0) return null;
    final align = (blockAlign != null && blockAlign > 0)
        ? blockAlign
        : channels * ((bitsPerSample ?? 16) ~/ 8).clamp(1, 8);
    return WavSummary(
      sampleRate: sampleRate,
      channels: channels,
      frames: dataBytes ~/ align,
      bitsPerSample: bitsPerSample ?? 16,
    );
  }

  /// Copies a `.part` take to `name.wav` and returns the new file.
  ///
  /// The copy, not the original, is what gets imported: the `.part` stays as
  /// evidence, and if the copy is rejected the original is untouched.
  Future<File?> recover(RecoverableTake take, {String? asName}) async {
    try {
      final base = asName ??
          take.name.replaceAll('.part', '').replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      final target = File('${directory.path}/$base.wav');
      await take.file.copy(target.path);
      return target;
    } catch (_) {
      return null;
    }
  }

  /// Removes a take the user chose not to keep.
  Future<bool> discard(RecoverableTake take) async {
    try {
      await take.file.delete();
      return true;
    } catch (_) {
      return false;
    }
  }
}
