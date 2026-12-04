// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EXP-01/03: where an export goes and what it is.
//
// Export used to be a single button that wrote a timestamped 24-bit stereo WAV
// into the app's private documents directory. That is a file the user cannot
// find from a file manager, at a format they never chose, with a name they did
// not pick. This file holds the choices and their rules.
//
// Two deliberate constraints:
//   * A name is sanitised rather than rejected. A user who types "Final mix v2"
//     means a file called that; silently writing `dhwoni_mix_2026-12-03T07-12`
//     instead would be the bug this requirement exists to fix. Characters that
//     cannot appear in a file name are replaced, and the result is never empty.
//   * The extension follows the format. A `.wav` that contains float32 is fine,
//     but a name ending in something else would make the file lie about itself.
import 'dart:io';

/// Bit depths the engine can write, with the `dwh_sample_format` each maps to.
enum ExportDepth {
  pcm16(0, 16, 'PCM 16'),
  pcm24(1, 24, 'PCM 24'),
  float32(2, 32, 'FLOAT 32');

  const ExportDepth(this.sampleFormat, this.bits, this.label);
  final int sampleFormat;
  final int bits;
  final String label;

  /// Whether dither is meaningful: it is only applied when reducing to a short
  /// integer word, so it is not offered for float output.
  bool get canDither => this != ExportDepth.float32;
}

/// What the user chose to export.
class ExportSettings {
  const ExportSettings({
    this.name = 'mix',
    this.depth = ExportDepth.pcm24,
    this.sampleRate,
    this.channels = 2,
    this.dither = true,
    this.normalize = false,
    this.directory,
  });

  /// File name without extension.
  final String name;
  final ExportDepth depth;

  /// Null means "the project's own rate", which is the safe default: resampling
  /// on export is a decision, not a convenience.
  final int? sampleRate;
  final int channels;
  final bool dither;
  final bool normalize;

  /// Where the user chose to put it (R-EXP-01). Null means the app's exports
  /// folder, which is still a real, announced location rather than a hidden one.
  final Directory? directory;

  /// Rates worth offering. Their presence is checked against what the engine
  /// accepts (8 kHz to 192 kHz) rather than offered freely and rejected later.
  static const List<int> rateChoices = [44100, 48000, 88200, 96000, 192000];

  ExportSettings copyWith({
    String? name,
    ExportDepth? depth,
    int? sampleRate,
    int? channels,
    bool? dither,
    bool? normalize,
    Directory? directory,
  }) {
    return ExportSettings(
      name: name ?? this.name,
      depth: depth ?? this.depth,
      sampleRate: sampleRate ?? this.sampleRate,
      channels: channels ?? this.channels,
      dither: dither ?? this.dither,
      normalize: normalize ?? this.normalize,
      directory: directory ?? this.directory,
    );
  }

  /// The file name to write, with characters a file system cannot hold
  /// replaced and the format's extension appended.
  String get fileName => '${sanitiseName(name)}.wav';

  /// Replaces anything unwritable, collapses runs of separators, and never
  /// returns an empty string.
  static String sanitiseName(String raw) {
    var cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // A leading dot would make the file hidden on Linux and awkward on Android.
    while (cleaned.startsWith('.')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.isEmpty) return 'mix';
    // Leave room for the extension and the " (2)" a duplicate would need.
    if (cleaned.length > 96) cleaned = cleaned.substring(0, 96).trim();
    return cleaned.isEmpty ? 'mix' : cleaned;
  }

  /// The rate actually written: the chosen one, or the project's.
  int effectiveRate(int projectRate) => sampleRate ?? projectRate;

  /// Whether the project rate is being changed by the export, which is the case
  /// worth stating in the interface rather than leaving implicit.
  bool resamples(int projectRate) =>
      sampleRate != null && sampleRate != projectRate;
}
