// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Recording orchestration (R-REC-01/03/05).
//
// Responsibilities are split deliberately:
//   * the engine owns the sample ring and the WAV file (real-time safe);
//   * the platform owns the microphone (AudioRecord);
//   * this class owns the *coordination* — permission, arming, pumping the ring
//     into the file, and turning a finished take into a timeline clip.
//
// Nothing here fabricates audio. If the platform cannot record, the caller gets
// a reason and no clip.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'engine_service.dart';

/// Why a take could not start, in words an operator can act on.
class RecordingFailure implements Exception {
  const RecordingFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The state of the input path.
enum RecordingState { idle, recording, finalising }

/// One microphone the platform reports (R-REC-03).
class InputDevice {
  const InputDevice({
    required this.name,
    required this.type,
    required this.address,
    required this.maxSampleRate,
    required this.channels,
    required this.isDefault,
    required this.selected,
  });

  final String name;

  /// The platform's device *type*. Never an id: ids are renumbered whenever the
  /// device list changes, so a remembered id can point at a different
  /// microphone the next time a take is armed. Type + address identify a device
  /// across that renumbering.
  final int type;
  final String address;
  final int maxSampleRate;
  final int channels;

  /// What the platform itself would pick.
  final bool isDefault;

  /// What this app will actually record from.
  final bool selected;

  factory InputDevice.fromMap(Map<dynamic, dynamic> map) {
    return InputDevice(
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? map['name'] as String
          : 'Input ${map['id'] ?? '?'}',
      type: (map['type'] as num?)?.toInt() ?? -1,
      address: (map['address'] as String?) ?? '',
      maxSampleRate: (map['maxSampleRate'] as num?)?.toInt() ?? 0,
      channels: (map['channels'] as num?)?.toInt() ?? 0,
      isDefault: (map['isDefault'] as bool?) ?? false,
      selected: (map['selected'] as bool?) ?? false,
    );
  }
}

class RecordingService {
  RecordingService({required this.engine, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('dhwoni/audio');

  final EngineService engine;
  final MethodChannel _channel;

  RecordingState _state = RecordingState.idle;
  Timer? _pumpTimer;
  String? _takePath;
  int _requestedRate = 48000;
  /// The rate the device actually delivered. Differs from [_requestedRate] when
  /// the hardware would not run at the project rate; the take is then converted
  /// on import rather than refused (R-REC-04).
  int _grantedRate = 48000;
  bool _clockMismatch = false;
  int _startedAtSamples = 0;

  RecordingState get state => _state;
  bool get isRecording => _state == RecordingState.recording;

  /// The microphones this device offers, for the input selector (R-REC-03).
  ///
  /// An empty list is a real answer — some devices report none, and a
  /// simulator reports none — so the UI must be able to say "no choice, using
  /// the default" rather than treating it as an error.
  Future<List<InputDevice>> listInputs() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listInputs');
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(InputDevice.fromMap)
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      // Host tests and desktop: no platform audio, so no devices.
      return const [];
    }
  }

  /// Chooses the input device for the next take.
  ///
  /// Returns false if the platform does not have that device any more, so the
  /// caller can say so instead of the next take quietly using a different
  /// microphone. A take already running is unaffected: switching mid-take would
  /// put two microphones in one file.
  Future<bool> selectInput(InputDevice device) async {
    try {
      final ok = await _channel.invokeMethod<bool>('selectInput', {
        'type': device.type,
        'address': device.address,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Clears the choice and returns to the platform default.
  Future<bool> clearInputSelection() async {
    try {
      final ok = await _channel.invokeMethod<bool>('selectInput', {
        'type': -1,
        'address': '',
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Where the current or last take is being written.
  String? get takePath => _takePath;

  /// Timeline position the take will be placed at.
  int get startedAtSamples => _startedAtSamples;

  /// The rate we asked the device for; the granted rate is reported on failure.
  int get requestedRate => _requestedRate;

  /// The rate the take is actually being written at.
  int get grantedRate => _grantedRate;

  /// True when the input clock did not match the project rate and the take will
  /// be sample-rate converted on import.
  bool get clockMismatch => _clockMismatch;

  /// Checks the microphone permission without opening a stream.
  Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasRecordPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Requests the microphone permission. Returns whether it was granted.
  Future<bool> requestPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestRecordPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Begins a take at [startSamples] on the timeline.
  ///
  /// Throws [RecordingFailure] with a specific reason when the microphone
  /// cannot be opened — a silent no-op would look like a working arm button.
  Future<void> start({
    required Directory directory,
    required int startSamples,
    int sampleRate = 48000,
    int channels = 2,
  }) async {
    if (_state != RecordingState.idle) {
      throw const RecordingFailure('A take is already running.');
    }
    if (!await hasPermission()) {
      final granted = await requestPermission();
      if (!granted) {
        throw const RecordingFailure(
          'Microphone access was refused. Dhwoni cannot record without it.',
        );
      }
    }

    _requestedRate = sampleRate;
    _startedAtSamples = startSamples;
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/take_$stamp.wav';
    _takePath = path;

    // The engine opens the file first, so a failure here never leaves a
    // half-open capture behind.
    engine.captureStart(path: path, sampleRate: sampleRate, channels: channels);

    final result = await _channel.invokeMethod<dynamic>('startCapture', {
      'sampleRate': sampleRate,
      'channels': channels,
    });
    final granted = result is Map
        ? (result['sampleRate'] as num?)?.toInt() ?? 0
        : 0;
    final error = result is Map ? (result['error'] as String? ?? '') : '';

    if (granted == 0) {
      // Roll the engine back: no file, no ring, no stale state.
      engine.captureAbort();
      _takePath = null;
      throw RecordingFailure(
        error.isEmpty ? 'The microphone could not be opened.' : error,
      );
    }
    if (granted != sampleRate) {
      // R-REC-04: the input clock is not the project clock. The device is
      // authoritative about its own hardware rate, so record at the rate it
      // actually runs and close the capture *at that rate*, then reopen it at the
      // granted one. The previous behaviour aborted the take outright, which lost
      // the recording entirely rather than solving anything: on hardware that
      // will not run at the project rate, recording simply never worked.
      //
      // The mismatch is resolved at the boundary where it belongs. The take is a
      // file; import already resamples decoded media to the project rate
      // (decode_media -> Resampler), so the take is converted exactly once, when
      // it enters the timeline. Nothing downstream has to know the take's rate,
      // and the project rate never changes under the user.
      engine.captureAbort();
      final stamp2 = DateTime.now().millisecondsSinceEpoch;
      final path2 = '${directory.path}/take_$stamp2.wav';
      _takePath = path2;
      engine.captureStart(path: path2, sampleRate: granted, channels: channels);
      _grantedRate = granted;
      _clockMismatch = true;
    } else {
      _grantedRate = sampleRate;
      _clockMismatch = false;
    }

    _state = RecordingState.recording;
    // Drain the ring steadily; 60 ms is well inside the two-second ring.
    _pumpTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      try {
        engine.capturePump();
      } catch (_) {
        // A pump error is surfaced by stop(); the timer must not throw.
      }
    });
  }

  /// Stops the take and returns the finished file, or null if nothing usable
  /// was captured.
  ///
  /// The file is validated by re-opening it: a take that contains no frames is
  /// reported as a failure rather than imported as an empty clip.
  Future<File?> stop() async {
    if (_state != RecordingState.recording) {
      throw const RecordingFailure('No take is running.');
    }
    _state = RecordingState.finalising;
    _pumpTimer?.cancel();
    _pumpTimer = null;

    try {
      await _channel.invokeMethod<void>('stopCapture');
    } on MissingPluginException {
      // Nothing to stop on a platform without the bridge.
    }

    final path = _takePath;
    engine.capturePump();
    engine.captureStop();
    _state = RecordingState.idle;
    _takePath = null;

    if (path == null) {
      throw const RecordingFailure('The take was not written.');
    }
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() == 0) {
      throw const RecordingFailure(
        'The take produced no audio. Check that a microphone is connected and '
        'the input level is not at silence.',
      );
    }
    final probe = engine.probeMedia(path);
    if (probe.frames <= 0) {
      throw const RecordingFailure('The take contains no audio frames.');
    }
    return file;
  }

  /// Abandons the take, leaving a recoverable `.part` file on disk.
  Future<void> abort() async {
    _pumpTimer?.cancel();
    _pumpTimer = null;
    try {
      await _channel.invokeMethod<void>('stopCapture');
    } on MissingPluginException {
      // Ignored.
    } on PlatformException {
      // Ignored: aborting must not itself throw.
    }
    engine.captureAbort();
    _state = RecordingState.idle;
    _takePath = null;
  }

  void dispose() {
    _pumpTimer?.cancel();
    _pumpTimer = null;
  }
}
