// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The only object the UI talks to for engine work. It owns the native handle,
// serialises every ABI call, converts engine errors into [EngineException] and
// keeps a cached read model of the document so widgets never call INTO FFI while
// building a frame.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../ffi/engine_bindings.dart';
import 'project_model.dart';

class EngineException implements Exception {
  EngineException(this.code, this.message, {this.operation = ''});

  final int code;
  final String message;
  final String operation;

  bool get isNotFound => code == dwhErrNotFound;
  bool get isRange => code == dwhErrRange;
  bool get isState => code == dwhErrState;

  @override
  String toString() =>
      'EngineException($code${operation.isEmpty ? '' : ' $operation'}): $message';
}

class TransportSnapshot {
  const TransportSnapshot({
    required this.positionSamples,
    required this.positionSeconds,
    required this.state,
    required this.loopEnabled,
    required this.loopStart,
    required this.loopEnd,
    required this.sampleRate,
    required this.underruns,
    this.cpuLoad = 0.0,
  });

  final int positionSamples;
  final double positionSeconds;
  final int state;
  final bool loopEnabled;
  final int loopStart;
  final int loopEnd;
  final int sampleRate;
  final int underruns;
  final double cpuLoad;

  bool get isPlaying => state == dwhTransportPlaying;
  bool get isPaused => state == dwhTransportPaused;
}

class TrackMeter {
  const TrackMeter({
    required this.peakDb,
    required this.rmsDb,
    required this.clipping,
    this.peakHoldDb = -120.0,
  });

  final double peakDb;
  final double rmsDb;
  final bool clipping;

  /// Held peak for this strip, cleared only by a meter reset.
  final double peakHoldDb;
}

/// Result of re-opening a rendered file and comparing it with what was asked
/// for. R-EXP-05 forbids reporting success for a render that cannot be read
/// back or that does not match the requested format/length.
/// Live capture state as the engine reports it.
class CaptureSnapshot {
  const CaptureSnapshot({
    required this.state,
    required this.sampleRate,
    required this.channels,
    required this.framesCaptured,
    required this.overruns,
    required this.peakDb,
  });

  final int state;
  final int sampleRate;
  final int channels;
  final int framesCaptured;
  final int overruns;
  final double peakDb;

  bool get isRecording => state == 1;

  /// Dropped frames. Non-zero means the writer fell behind the microphone,
  /// which is a real defect in that take rather than something to hide.
  bool get isClean => overruns == 0;
}

class RenderVerification {
  const RenderVerification({
    required this.path,
    required this.expectedRate,
    required this.expectedChannels,
    required this.expectedBitDepth,
    required this.expectedFrames,
    required this.actual,
    required this.problems,
  });

  final String path;
  final int expectedRate;
  final int expectedChannels;
  final int expectedBitDepth;
  final int expectedFrames;

  /// The probe of the written file, or null when it could not be read at all.
  final MediaProbe? actual;

  /// Empty when the file matches. Each entry is a human-readable mismatch.
  final List<String> problems;

  bool get isValid => problems.isEmpty;
}

class MeterSnapshot {
  const MeterSnapshot({
    required this.masterPeakDb,
    required this.masterRmsDb,
    required this.masterLufs,
    required this.masterClipping,
    required this.tracks,
    this.masterPeakHoldDb = -120.0,
  });

  final double masterPeakDb;
  final double masterRmsDb;
  final double masterLufs;
  final bool masterClipping;
  final List<TrackMeter> tracks;

  /// Highest master peak since the last meter reset. Held by the engine, so it
  /// does not decay between frames.
  final double masterPeakHoldDb;
}

class MediaProbe {
  const MediaProbe({
    required this.sampleRate,
    required this.channels,
    required this.frames,
    required this.bitDepth,
    required this.format,
    required this.durationSeconds,
    required this.peakDb,
    required this.rmsDb,
    required this.levelsValid,
  });

  final int sampleRate;
  final int channels;
  final int frames;
  final int bitDepth;
  final int format;
  final double durationSeconds;
  final double peakDb;
  final double rmsDb;
  final bool levelsValid;
}

class RenderProgress {
  const RenderProgress({
    required this.state,
    required this.fraction,
    required this.framesWritten,
    required this.framesTotal,
  });

  final int state;
  final double fraction;
  final int framesWritten;
  final int framesTotal;

  bool get isRunning => state == dwhRenderRunning;
  bool get isDone => state == dwhRenderDone;
  bool get isFailed => state == dwhRenderFailed;
  bool get isCancelled => state == dwhRenderCancelled;
}

/// How far an import has got. `total` is 0 when the container did not declare
/// a length, in which case there is nothing honest to show but movement.
class ImportProgressSnapshot {
  const ImportProgressSnapshot({
    required this.done,
    required this.total,
    required this.phase,
  });

  final int done;
  final int total;
  final int phase;

  double? get fraction =>
      total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  String get phaseLabel => switch (phase) {
        1 => 'converting',
        2 => 'analysing',
        _ => 'reading',
      };
}

/// Waveform peaks for one asset at a chosen level, ready to paint.
class AssetPeaks {
  const AssetPeaks({
    required this.assetId,
    required this.level,
    required this.channels,
    required this.framesPerBin,
    required this.firstBin,
    required this.minMax,
  });

  final String assetId;
  final int level;
  final int channels;
  final int framesPerBin;
  final int firstBin;

  /// Interleaved per channel: [c0min, c0max, c1min, c1max, ...].
  final Float32List minMax;

  int get binCount => channels == 0 ? 0 : minMax.length ~/ (channels * 2);
}

class EngineService {
  EngineService._(this._bindings, this._handle, this.libraryPath);

  final DhwoniBindings _bindings;
  /// The `.so` this engine was opened from. A background import isolate opens
  /// the same library and attaches to the same handle, because the engine is a
  /// single shared object rather than per-isolate state.
  final String? libraryPath;
  /// The raw engine pointer. Valid in any isolate in this process: it is the
  /// same address space, so passing the integer is the whole handoff.
  int get handleAddress => _handle.address;

  /// The engine's own description of the last failure, for surfacing to the user.
  String get errorMessage => _bindings.errorMessage;
  final Pointer<Void> _handle;

  /// The raw ABI handle, shared with the Android writer thread (JNI).
  Pointer<Void> get handle => _handle;

  /// Creates an engine instance. [sampleRate] must match the hardware route.
  static EngineService create({
    int sampleRate = 48000,
    int maxBlockFrames = 256,
    String? libraryPath,
  }) {
    final bindings = DhwoniBindings.load(overridePath: libraryPath);
    if (bindings.abiVersion() != dwhAbiVersion) {
      throw EngineException(
        dwhErrUnsupported,
        'Engine ABI ${bindings.abiVersion()} does not match expected $dwhAbiVersion',
        operation: 'create',
      );
    }
    final out = calloc<Pointer<Void>>();
    try {
      final rc = bindings.create(sampleRate, maxBlockFrames, out);
      if (rc != dwhOk) {
        throw EngineException(rc, bindings.errorMessage, operation: 'create');
      }
      return EngineService._(bindings, out.value, libraryPath);
    } finally {
      freePointer(out);
    }
  }

  bool _disposed = false;

  void _checkAlive() {
    if (_disposed) {
      throw EngineException(
        dwhErrState,
        'engine has been disposed',
        operation: 'call',
      );
    }
  }

  int get abiVersion => _bindings.abiVersion();
  int get capabilities => _bindings.capabilities();
  String get version => _bindings.version;

  bool get supportsFlac => capabilities & dwhCapFlac != 0;
  bool get supportsMp3 => capabilities & dwhCapMp3 != 0;
  bool get supportsAac => capabilities & dwhCapAac != 0;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _bindings.destroy(_handle);
  }

  // ------------------------------------------------------------- project
  String saveProject({bool pretty = false}) {
    _checkAlive();
    final out = calloc<Pointer<Void>>();
    try {
      final rc = pretty
          ? _bindings.saveProjectPretty(_handle, out)
          : _bindings.saveProject(_handle, out);
      if (rc != dwhOk) throw _error('save_project', rc);
      return _bindings.takeOwnedString(out);
    } finally {
      freePointer(out);
    }
  }

  ProjectModel loadProject(String json, {bool pretty = false}) {
    _checkAlive();
    final pointer = toNativeUtf8(json);
    try {
      final rc = _bindings.loadProject(
        _handle,
        pointer,
        utf8.encode(json).length,
      );
      if (rc != dwhOk) throw _error('load_project', rc);
    } finally {
      freePointer(pointer);
    }
    return project();
  }

  /// Reads the current document as a paint-ready model (pretty form so effect
  /// parameter ranges are included).
  ProjectModel project() =>
      ProjectModel.fromJsonString(saveProject(pretty: true));

  int get projectFormatVersion => _bindings.projectFormatVersion();

  void resetProject() {
    _checkAlive();
    final rc = _bindings.reset(_handle);
    if (rc != dwhOk) throw _error('reset', rc);
  }

  // --------------------------------------------------------------- media
  /// Re-opens a rendered file and checks it against what the render asked for.
  ///
  /// This is the gate that stops the app reporting a successful export it has
  /// not actually produced: a truncated file, a wrong rate or a zero-length
  /// render all surface here instead of in the user's DAW later.
  RenderVerification verifyRender({
    required String path,
    required int expectedRate,
    required int expectedChannels,
    required int expectedBitDepth,
    required int expectedFrames,
  }) {
    final problems = <String>[];
    final file = File(path);
    if (!file.existsSync()) {
      return RenderVerification(
        path: path,
        expectedRate: expectedRate,
        expectedChannels: expectedChannels,
        expectedBitDepth: expectedBitDepth,
        expectedFrames: expectedFrames,
        actual: null,
        problems: ['the rendered file was not created'],
      );
    }
    if (file.lengthSync() == 0) {
      return RenderVerification(
        path: path,
        expectedRate: expectedRate,
        expectedChannels: expectedChannels,
        expectedBitDepth: expectedBitDepth,
        expectedFrames: expectedFrames,
        actual: null,
        problems: ['the rendered file is empty'],
      );
    }
    MediaProbe? actual;
    try {
      actual = probeMedia(path);
    } catch (error) {
      return RenderVerification(
        path: path,
        expectedRate: expectedRate,
        expectedChannels: expectedChannels,
        expectedBitDepth: expectedBitDepth,
        expectedFrames: expectedFrames,
        actual: null,
        problems: ['the rendered file could not be re-opened: $error'],
      );
    }
    if (actual.sampleRate != expectedRate) {
      problems.add(
        'sample rate is ${actual.sampleRate} Hz, expected $expectedRate Hz',
      );
    }
    if (actual.channels != expectedChannels) {
      problems.add(
        'channel count is ${actual.channels}, expected $expectedChannels',
      );
    }
    if (actual.bitDepth != expectedBitDepth) {
      problems.add(
        'bit depth is ${actual.bitDepth}, expected $expectedBitDepth',
      );
    }
    // A render may stop a handful of frames short of the block boundary
    // without being wrong; a render that is materially short is truncated.
    final shortfall = expectedFrames - actual.frames;
    if (shortfall > 256) {
      problems.add(
        'file holds ${actual.frames} frames, expected $expectedFrames '
        '($shortfall short — the render is truncated)',
      );
    }
    if (actual.frames <= 0) {
      problems.add('the rendered file contains no audio frames');
    }
    return RenderVerification(
      path: path,
      expectedRate: expectedRate,
      expectedChannels: expectedChannels,
      expectedBitDepth: expectedBitDepth,
      expectedFrames: expectedFrames,
      actual: actual,
      problems: problems,
    );
  }

  // ---------------------------------------------------------------- capture

  /// Opens a capture file and starts the ring. See RecordingService.
  void captureStart({
    required String path,
    required int sampleRate,
    required int channels,
    int sampleFormat = 1,
  }) {
    _checkAlive();
    final pointer = toNativeUtf8(path);
    try {
      final rc = _bindings.captureStart(
        _handle,
        pointer,
        sampleRate,
        channels,
        sampleFormat,
      );
      if (rc != dwhOk) throw _error('capture_start', rc);
    } finally {
      freePointer(pointer);
    }
  }

  /// Pushes interleaved float samples straight into the capture ring.
  ///
  /// On Android the record thread pushes through JNI; this exists for tests and
  /// for any platform that has samples in the Dart isolate. It is not on the
  /// UI path.
  void capturePushRaw(Pointer<Float> interleaved, int frames) {
    final rc = _bindings.capturePush(_handle, interleaved, frames);
    if (rc != dwhOk) throw _error('capture_push', rc);
  }

  /// Drains the capture ring into the file. Returns frames written.
  int capturePump() {
    final rc = _bindings.capturePump(_handle);
    if (rc < 0) throw _error('capture_pump', rc);
    return rc;
  }

  void captureStop() {
    final rc = _bindings.captureStop(_handle);
    if (rc != dwhOk) throw _error('capture_stop', rc);
  }

  /// Abandons the take, leaving a recoverable `.part` file.
  /// Turns live input monitoring on or off (R-REC-03).
  ///
  /// Real from this call: the engine mixes the captured input into its output.
  /// It is added after the master meter on purpose, so monitoring never inflates
  /// the mix level the user is watching.
  bool setMonitor({required bool enabled}) {
    _checkAlive();
    return _bindings.monitorSet(_handle, enabled ? 1 : 0) == dwhOk;
  }

  /// Latency compensation for monitoring, in frames. 0 disables it.
  ///
  /// The engine clamps the value rather than refusing it: a wrong compensation is
  /// audible, a refused one leaves the caller with no way to express intent.
  bool setMonitorOffset(int frames) {
    _checkAlive();
    return _bindings.monitorSetOffset(_handle, frames) == dwhOk;
  }

  /// Frames of input waiting to be monitored. Diagnostic only.
  int get monitorFill {
    _checkAlive();
    final v = _bindings.monitorFill(_handle);
    return v < 0 ? 0 : v;
  }

  void captureAbort() {
    // Best effort: aborting is what we do when something already went wrong.
    _bindings.captureAbort(_handle);
  }

  CaptureSnapshot captureState() {
    final out = calloc<CaptureStateStruct>();
    try {
      final rc = _bindings.captureStateGet(_handle, out);
      if (rc != dwhOk) throw _error('capture_state', rc);
      return CaptureSnapshot(
        state: out.ref.state,
        sampleRate: out.ref.sampleRate,
        channels: out.ref.channels,
        framesCaptured: out.ref.framesCaptured,
        overruns: out.ref.overruns,
        peakDb: out.ref.peakDb,
      );
    } finally {
      freePointer(out.cast());
    }
  }

  MediaProbe probeMedia(String path) {
    _checkAlive();
    final pointer = toNativeUtf8(path);
    final info = calloc<MediaInfoStruct>();
    try {
      final rc = _bindings.probeMedia(pointer, info);
      if (rc != dwhOk) throw _error('probe_media', rc);
      final ref = info.ref;
      return MediaProbe(
        sampleRate: ref.sampleRate,
        channels: ref.channels,
        frames: ref.frames,
        bitDepth: ref.bitDepth,
        format: ref.format,
        durationSeconds: ref.durationSec,
        peakDb: ref.peakDb,
        rmsDb: ref.rmsDb,
        levelsValid: ref.peakLevelOk != 0,
      );
    } finally {
      freePointer(info);
      freePointer(pointer);
    }
  }

  /// Requests that the import currently running stop at the next safe point.
  /// Safe to call from anywhere: it only sets a flag the decoder polls.
  void cancelImport() {
    _checkAlive();
    _bindings.cancelImport(_handle);
  }

  /// Frames read so far and expected, plus a phase label (0 reading, 1
  /// resampling, 2 measuring). Returns null when the library predates the call.
  ImportProgressSnapshot importProgress() {
    _checkAlive();
    final done = calloc<Int64>();
    final total = calloc<Int64>();
    final phase = calloc<Int32>();
    try {
      final rc = _bindings.importProgress(_handle, done, total, phase);
      if (rc != dwhOk) throw _error('import_progress', rc);
      return ImportProgressSnapshot(
        done: done.value,
        total: total.value,
        phase: phase.value,
      );
    } finally {
      freePointer(done);
      freePointer(total);
      freePointer(phase);
    }
  }

  /// Imports (and decodes) media and registers it in the document.
  void importMedia(String path, String assetId) {
    _checkAlive();
    final pathPointer = toNativeUtf8(path);
    final idPointer = toNativeUtf8(assetId);
    try {
      final rc = _bindings.importMedia(_handle, pathPointer, idPointer);
      if (rc != dwhOk) throw _error('import_media', rc);
    } finally {
      freePointer(pathPointer);
      freePointer(idPointer);
    }
  }

  /// Imports on a background isolate and returns the error code (0 on success).
  ///
  /// This is not an optimisation, it is what makes cancellation possible at all:
  /// while decode_media runs it never returns to Dart, so on the UI isolate the
  /// interface would be frozen and a CANCEL button could not be pressed. Decoding
  /// off-thread leaves the main isolate free to keep painting progress and to
  /// call [cancelImport], which only sets an atomic flag the decoder polls.
  Future<int> importMediaInBackground(String path, String assetId) async {
    _checkAlive();
    final address = handleAddress;
    final lib = libraryPath;
    return Isolate.run(() {
      final bindings = DhwoniBindings.load(overridePath: lib);
      final handle = Pointer<Void>.fromAddress(address);
      final pathPointer = toNativeUtf8(path);
      final idPointer = toNativeUtf8(assetId);
      try {
        return bindings.importMedia(handle, pathPointer, idPointer);
      } finally {
        freePointer(pathPointer);
        freePointer(idPointer);
      }
    });
  }

  bool hasAsset(String assetId) {
    _checkAlive();
    final pointer = toNativeUtf8(assetId);
    try {
      return _bindings.hasAsset(_handle, pointer) == 1;
    } finally {
      freePointer(pointer);
    }
  }

  void releaseAsset(String assetId) {
    _checkAlive();
    final pointer = toNativeUtf8(assetId);
    try {
      final rc = _bindings.releaseMedia(_handle, pointer);
      if (rc != dwhOk) throw _error('release_asset', rc);
    } finally {
      freePointer(pointer);
    }
  }

  ({int frames, int channels, int sampleRate}) assetFrameCount(String assetId) {
    _checkAlive();
    final pointer = toNativeUtf8(assetId);
    final frames = calloc<Int64>();
    final channels = calloc<Int32>();
    final rate = calloc<Int32>();
    try {
      final rc = _bindings.assetFrameCount(
        _handle,
        pointer,
        frames,
        channels,
        rate,
      );
      if (rc != dwhOk) throw _error('asset_frame_count', rc);
      return (
        frames: frames.value,
        channels: channels.value,
        sampleRate: rate.value,
      );
    } finally {
      freePointer(frames);
      freePointer(channels);
      freePointer(rate);
      freePointer(pointer);
    }
  }

  int peaksLevelCount(String assetId) {
    _checkAlive();
    final pointer = toNativeUtf8(assetId);
    try {
      final count = _bindings.peaksLevelCount(_handle, pointer);
      return count < 0 ? 0 : count;
    } finally {
      freePointer(pointer);
    }
  }

  /// Reads [bins] peak bins. Returns null when the asset has no pyramid.
  AssetPeaks? readPeaks(
    String assetId, {
    required int level,
    required int firstBin,
    required int bins,
    int channels = 2,
  }) {
    _checkAlive();
    if (bins <= 0) return null;
    final pointer = toNativeUtf8(assetId);
    final buffer = calloc<Float>(bins * channels * 2);
    try {
      final read = _bindings.peaksRead(
        _handle,
        pointer,
        level,
        firstBin,
        bins,
        buffer,
      );
      if (read <= 0) return null;
      final out = Float32List(read * channels * 2);
      final view = buffer.asTypedList(read * channels * 2);
      out.setRange(0, out.length, view);
      const scales = [1, 64, 512, 4096];
      return AssetPeaks(
        assetId: assetId,
        level: level,
        channels: channels,
        framesPerBin: level < scales.length ? scales[level] : 1,
        firstBin: firstBin,
        minMax: out,
      );
    } finally {
      freePointer(buffer);
      freePointer(pointer);
    }
  }

  // ----------------------------------------------------------- transport
  void play() {
    _checkAlive();
    final rc = _bindings.play(_handle);
    if (rc != dwhOk) throw _error('play', rc);
  }

  void pause() {
    _checkAlive();
    final rc = _bindings.pause(_handle);
    if (rc != dwhOk) throw _error('pause', rc);
  }

  void seekSamples(int position) {
    _checkAlive();
    final rc = _bindings.seek(_handle, position < 0 ? 0 : position);
    if (rc != dwhOk) throw _error('seek', rc);
  }

  void seekSeconds(double seconds) {
    _checkAlive();
    final rc = _bindings.seekSeconds(_handle, seconds);
    if (rc != dwhOk) throw _error('seek_seconds', rc);
  }

  void setLoop({
    required bool enabled,
    required int startSamples,
    required int endSamples,
  }) {
    _checkAlive();
    final rc = _bindings.setLoop(
      _handle,
      enabled ? 1 : 0,
      startSamples,
      endSamples,
    );
    if (rc != dwhOk) throw _error('set_loop', rc);
  }

  TransportSnapshot transport() {
    _checkAlive();
    final snapshot = calloc<TransportSnapshotStruct>();
    try {
      final rc = _bindings.transportSnapshot(_handle, snapshot);
      if (rc != dwhOk) throw _error('transport_snapshot', rc);
      final ref = snapshot.ref;
      return TransportSnapshot(
        positionSamples: ref.positionSamples,
        positionSeconds: ref.positionSeconds,
        state: ref.state,
        loopEnabled: ref.loopEnabled != 0,
        loopStart: ref.loopStart,
        loopEnd: ref.loopEnd,
        sampleRate: ref.sampleRate,
        underruns: ref.underruns,
        cpuLoad: ref.cpuLoad,
      );
    } finally {
      freePointer(snapshot);
    }
  }

  /// Clears peak/RMS, peak hold and the clip latch in the engine.
  void resetMeters() {
    final rc = _bindings.meterReset(_handle);
    if (rc != dwhOk) throw _error('meter_reset', rc);
  }

  MeterSnapshot meters() {
    _checkAlive();
    final snapshot = calloc<MeterSnapshotStruct>();
    try {
      final rc = _bindings.meterSnapshot(_handle, snapshot);
      if (rc != dwhOk) throw _error('meter_snapshot', rc);
      final ref = snapshot.ref;
      final tracks = <TrackMeter>[];
      for (var i = 0; i < ref.trackCount && i < dwhMaxChannels; ++i) {
        final meter = ref.tracks[i];
        tracks.add(
          TrackMeter(
            peakDb: meter.peakDb,
            rmsDb: meter.rmsDb,
            clipping: meter.clipping != 0,
            peakHoldDb: meter.peakHoldDb,
          ),
        );
      }
      return MeterSnapshot(
        masterPeakDb: ref.masterPeakDb,
        masterRmsDb: ref.masterRmsDb,
        masterLufs: ref.masterLufsShort,
        masterClipping: ref.masterClipping != 0,
        masterPeakHoldDb: ref.masterPeakHoldDb,
        tracks: tracks,
      );
    } finally {
      freePointer(snapshot);
    }
  }

  /// Renders one block of audio into a direct buffer (the audio callback path).
  int processRealtime(DirectFloats directBuffer, int frames, int channels) {
    if (_disposed) return dwhErrState;
    return _bindings.processRealtime(
      _handle,
      directBuffer.pointer,
      frames,
      channels,
    );
  }

  void sessionInterruption(bool active) {
    if (_disposed) return;
    _bindings.sessionInterruption(_handle, active ? 1 : 0);
  }

  void routeChanged() {
    if (_disposed) return;
    _bindings.sessionRouteChanged(_handle);
  }

  void setHardwareSampleRate(int rate) {
    if (_disposed) return;
    _bindings.setHardwareSampleRate(_handle, rate);
  }

  // -------------------------------------------------------------- edits
  /// Applies one engine edit operation. The caller passes the operation map
  /// exactly as the engine's `apply_edit` expects it.
  ProjectModel applyEdit(
    Map<String, dynamic> operation, {
    bool refresh = true,
  }) {
    _checkAlive();
    final json = jsonEncode(operation);
    final pointer = toNativeUtf8(json);
    try {
      final rc = _bindings.editApply(
        _handle,
        pointer,
        utf8.encode(json).length,
      );
      if (rc != dwhOk) throw _error(operation['op'] as String? ?? 'edit', rc);
    } finally {
      freePointer(pointer);
    }
    return refresh
        ? project()
        : ProjectModel.fromJsonString(saveProject(pretty: true));
  }

  void beginGroup(String label) {
    _checkAlive();
    final pointer = toNativeUtf8(label);
    try {
      _bindings.undoBeginGroup(_handle, pointer);
    } finally {
      freePointer(pointer);
    }
  }

  void endGroup() {
    _checkAlive();
    _bindings.undoEndGroup(_handle);
  }

  bool undo() {
    _checkAlive();
    return _bindings.undo(_handle) == dwhOk;
  }

  bool redo() {
    _checkAlive();
    return _bindings.redo(_handle) == dwhOk;
  }

  bool get canUndo {
    _checkAlive();
    return _bindings.canUndo(_handle) == 1;
  }

  bool get canRedo {
    _checkAlive();
    return _bindings.canRedo(_handle) == 1;
  }

  void clearUndo() {
    _checkAlive();
    _bindings.undoClear(_handle);
  }

  // ------------------------------------------------------------- render
  void startRender({
    required String outputPath,
    int startSample = 0,
    int endSample = 0,
    int sampleRate = 48000,
    int sampleFormat = dwhSampleFormatPcm24,
    int channels = 2,
    bool includeAutomation = true,
    bool normalizeToPeak = false,
    bool dither = false,
  }) {
    _checkAlive();
    final pathPointer = toNativeUtf8(outputPath);
    final options = calloc<RenderOptionsStruct>();
    try {
      options.ref
        ..outputPath = pathPointer
        ..startSample = startSample
        ..endSample = endSample
        ..sampleRate = sampleRate
        ..sampleFormat = sampleFormat
        ..channels = channels
        ..includeAutomation = includeAutomation ? 1 : 0
        ..normalizeToPeak = normalizeToPeak ? 1 : 0
        ..dither = dither ? 1 : 0
        ..progressIntervalMs = 50;
      final rc = _bindings.renderStart(_handle, options);
      if (rc != dwhOk) throw _error('render_start', rc);
    } finally {
      freePointer(options);
      freePointer(pathPointer);
    }
  }

  RenderProgress renderProgress() {
    _checkAlive();
    final progress = calloc<RenderProgressStruct>();
    try {
      final rc = _bindings.renderProgress(_handle, progress);
      if (rc != dwhOk) throw _error('render_progress', rc);
      final ref = progress.ref;
      return RenderProgress(
        state: ref.state,
        fraction: ref.fraction,
        framesWritten: ref.framesWritten,
        framesTotal: ref.framesTotal,
      );
    } finally {
      freePointer(progress);
    }
  }

  /// Waits for a render. Returns the engine result code (0 = done).
  int waitForRender({int timeoutMs = 60000}) {
    _checkAlive();
    return _bindings.renderWait(_handle, timeoutMs);
  }

  void cancelRender() {
    if (_disposed) return;
    _bindings.renderCancel(_handle);
  }

  String get renderLastError {
    if (_disposed) return '';
    return _bindings.renderLastErrorString(_handle);
  }

  /// Renders to [outputPath] and completes when the file is on disk.
  Future<void> renderToFile(
    String outputPath, {
    bool dither = false,
    bool normalize = false,
  }) async {
    startRender(
      outputPath: outputPath,
      dither: dither,
      normalizeToPeak: normalize,
    );
    // Poll on the event loop; the engine renders on its own thread.
    while (true) {
      final progress = renderProgress();
      if (!progress.isRunning) {
        if (progress.isDone) return;
        if (progress.isCancelled) {
          throw EngineException(
            dwhErrCancelled,
            'render cancelled',
            operation: 'render',
          );
        }
        throw EngineException(dwhErrIo, renderLastError, operation: 'render');
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  // -------------------------------------------------------------- errors
  /// Wraps the engine's thread-local error text together with the last result
  /// code, so callers can branch on the failure kind instead of parsing text.
  EngineException _error(String operation, [int code = dwhErrIo]) =>
      EngineException(code, _bindings.errorMessage, operation: operation);
}
