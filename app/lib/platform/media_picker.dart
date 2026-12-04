// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Dart side of the `dhwoni/files` platform channel: the Android Storage Access
// Framework picker and validated media import.
//
// The channel returns descriptors for files already copied into app-private
// storage. Nothing here persists a provider URI into the project, so a revoked
// or expired SAF grant can never silently break a saved session.
import 'package:flutter/services.dart';

/// One file the user picked, already copied and validated on the native side.
class PickedAudioFile {
  const PickedAudioFile({
    required this.name,
    required this.localPath,
    required this.bytes,
    required this.sha256,
    required this.container,
    required this.duplicate,
    this.rejected,
  });

  /// Final on-disk name (may differ from the provider name if a collision
  /// occurred, e.g. `take 2.wav`).
  final String name;

  /// Absolute path to the managed app-private copy.
  final String localPath;

  final int bytes;

  /// SHA-256 of the copied bytes, used for duplicate detection.
  final String sha256;

  /// Container identified by content sniffing: wav, aiff, flac or mp3.
  final String container;

  /// True when an identical file (same SHA-256) already exists in the inbox.
  final bool duplicate;

  /// A pick that was refused before import, with a user-facing reason.
  final String? rejected;

  factory PickedAudioFile.fromMap(Map<Object?, Object?> map) {
    return PickedAudioFile(
      name: (map['name'] as String?) ?? 'unknown',
      localPath: (map['localPath'] as String?) ?? '',
      bytes: (map['bytes'] as num?)?.toInt() ?? 0,
      sha256: (map['sha256'] as String?) ?? '',
      container: (map['container'] as String?) ?? '',
      duplicate: (map['duplicate'] as bool?) ?? false,
      rejected: map['rejected'] as String?,
    );
  }
}

/// Thrown when the platform has no usable document provider.
class MediaPickerUnavailable implements Exception {
  const MediaPickerUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'MediaPickerUnavailable: $reason';
}

class MediaPicker {
  const MediaPicker();

  static const MethodChannel _channel = MethodChannel('dhwoni/files');

  /// Opens the system document picker for audio files.
  ///
  /// Returns an empty list if the user cancels — cancellation is not an error.
  /// Entries with a non-null [PickedAudioFile.rejected] were refused during
  /// import (too large, empty, or not a decodable container) and should be shown
  /// to the user rather than silently dropped.
  Future<List<PickedAudioFile>> pickAudio() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('pickAudio');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(PickedAudioFile.fromMap)
          .toList(growable: false);
    } on PlatformException catch (error) {
      throw MediaPickerUnavailable(error.message ?? error.code);
    } on MissingPluginException {
      // Desktop/test targets do not register the Android plugin.
      throw const MediaPickerUnavailable('the document picker is only available on Android');
    }
  }

  /// The per-file size ceiling enforced natively, for display in the UI.
  Future<int> maxBytes() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('probeLimits');
      return (raw?['maxBytes'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }
}
