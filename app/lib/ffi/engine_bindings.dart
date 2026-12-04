// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Raw dart:ffi bindings for the Dhwoni engine C ABI (version 1).
//
// Rules honoured here:
//  * No `package:ffi` (BSD-3-Clause is outside the dependency policy), so UTF-8
//    encoding and native string allocation are implemented locally.
//  * Every struct mirrors include/dhwoni/dhwoni.h field for field, in order.
//    They are allocated with calloc and freed by the caller.
//  * Nothing above this file may touch a raw pointer.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

// ---------------------------------------------------------------- constants
const int dwhAbiVersion = 1;
const int dwhMaxTracks = 64;
const int dwhMaxChannels = 64;

const int dwhOk = 0;
const int dwhErrInvalidArgument = -1;
const int dwhErrOutOfMemory = -2;
const int dwhErrIo = -3;
const int dwhErrUnsupported = -4;
const int dwhErrCorrupt = -5;
const int dwhErrNotFound = -6;
const int dwhErrState = -7;
const int dwhErrRange = -8;
const int dwhErrBusy = -9;
const int dwhErrCancelled = -10;

const int dwhCapWav = 1 << 0;
const int dwhCapAiff = 1 << 1;
const int dwhCapFlac = 1 << 2;
const int dwhCapMp3 = 1 << 3;
const int dwhCapAac = 1 << 4;
const int dwhCapRealtime = 1 << 5;
const int dwhCapRender = 1 << 6;
const int dwhCapAutomation = 1 << 7;
const int dwhCapPeaks = 1 << 8;

const int dwhFormatUnknown = 0;
const int dwhFormatWav = 1;
const int dwhFormatAiff = 2;
const int dwhFormatFlac = 3;
const int dwhFormatMp3 = 4;
const int dwhFormatM4a = 5;

const int dwhTransportStopped = 0;
const int dwhTransportPlaying = 1;
const int dwhTransportPaused = 2;
const int dwhTransportScanning = 3;

const int dwhSampleFormatPcm16 = 0;
const int dwhSampleFormatPcm24 = 1;
const int dwhSampleFormatPcm32 = 2;
const int dwhSampleFormatFloat32 = 3;

const int dwhRenderIdle = 0;
const int dwhRenderRunning = 1;
const int dwhRenderDone = 2;
const int dwhRenderCancelled = 3;
const int dwhRenderFailed = 4;

// ------------------------------------------------------------------ structs
final class MediaInfoStruct extends Struct {
  @Int32()
  external int sampleRate;
  @Int32()
  external int channels;
  @Int64()
  external int frames;
  @Int32()
  external int bitDepth;
  @Int32()
  external int format;
  @Double()
  external double durationSec;
  @Int32()
  external int peakLevelOk;
  @Float()
  external double peakDb;
  @Float()
  external double rmsDb;
}

final class TransportSnapshotStruct extends Struct {
  @Int64()
  external int positionSamples;
  @Double()
  external double positionSeconds;
  @Int32()
  external int state;
  @Int32()
  external int loopEnabled;
  @Int64()
  external int loopStart;
  @Int64()
  external int loopEnd;
  @Int32()
  external int sampleRate;
  @Int64()
  external int framesSinceStart;
  @Double()
  external double cpuLoad;
  @Int32()
  external int underruns;
}

final class TrackMeterStruct extends Struct {
  @Float()
  external double peakDb;
  @Float()
  external double rmsDb;
  @Int32()
  external int clipping;
  @Float()
  external double peakHoldDb;
}

final class MeterSnapshotStruct extends Struct {
  @Int32()
  external int masterClipping;
  @Float()
  external double masterPeakDb;
  @Float()
  external double masterRmsDb;
  @Float()
  external double masterLufsShort;
  @Float()
  external double masterPeakHoldDb;
  @Int32()
  external int trackCount;
  @Array(dwhMaxChannels)
  external Array<TrackMeterStruct> tracks;
}

// The C struct is {int32, int32, int32, int64, int64, float}. Default alignment
// would pad after `channels` to offset 8 and waste 4 bytes; C compacts the three
// int32 together, so this layout must be packed to match.
@Packed(8)
final class CaptureStateStruct extends Struct {
  @Int32()
  external int state;
  @Int32()
  external int sampleRate;
  @Int32()
  external int channels;
  @Int64()
  external int framesCaptured;
  @Int64()
  external int overruns;
  @Float()
  external double peakDb;
}

final class RenderOptionsStruct extends Struct {
  external Pointer<Utf8Bytes> outputPath;
  @Int32()
  external int startSample;
  @Int32()
  external int endSample;
  @Int32()
  external int sampleRate;
  @Int32()
  external int sampleFormat;
  @Int32()
  external int channels;
  @Int32()
  external int includeAutomation;
  @Int32()
  external int normalizeToPeak;
  @Int32()
  external int dither;
  @Int32()
  external int progressIntervalMs;
}

final class RenderProgressStruct extends Struct {
  @Int32()
  external int state;
  @Double()
  external double fraction;
  @Int64()
  external int framesWritten;
  @Int64()
  external int framesTotal;
}

final class EngineStatsStruct extends Struct {
  @Int64()
  external int framesProcessed;
  @Int32()
  external int callbackCount;
  @Int32()
  external int underrunCount;
  @Int32()
  external int peakBlockFrames;
  @Double()
  external double cpuLoad;
  @Double()
  external double renderRate;
  @Int32()
  external int workerThreads;
  @Int64()
  external int memoryBytes;
}

/// A single byte, used as the element type of a UTF-8 buffer.
final class Utf8Bytes extends Struct {
  @Uint8()
  external int byte;
}

// ------------------------------------------------------------- alloc helpers
/// Local stand-ins for `package:ffi`'s allocator (BSD-3-Clause is outside the
/// dependency policy): libc `malloc`/`calloc`/`free` looked up once per process.
DynamicLibrary _libc() {
  if (Platform.isAndroid || Platform.isLinux) return DynamicLibrary.process();
  if (Platform.isMacOS) return DynamicLibrary.process();
  if (Platform.isWindows) return DynamicLibrary.open('msvcrt.dll');
  throw UnsupportedError('no C allocator on this platform');
}

final DynamicLibrary _allocLib = _libc();

/// `void* malloc(size_t)`
final Pointer<Void> Function(int) _malloc = _allocLib
    .lookupFunction<
      Pointer<Void> Function(IntPtr),
      Pointer<Void> Function(int)
    >('malloc');

/// `void* calloc(size_t, size_t)`
final Pointer<Void> Function(int, int) _calloc = _allocLib
    .lookupFunction<
      Pointer<Void> Function(IntPtr, IntPtr),
      Pointer<Void> Function(int, int)
    >('calloc');

/// `void free(void*)`
final void Function(Pointer<Void>) _free = _allocLib
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'free',
    );

/// Element sizes for the structs this app allocates. `sizeOf` needs a constant
/// type argument, so the sizes are resolved once here.
final Map<Type, int> _structSizes = <Type, int>{
  MediaInfoStruct: sizeOf<MediaInfoStruct>(),
  TransportSnapshotStruct: sizeOf<TransportSnapshotStruct>(),
  MeterSnapshotStruct: sizeOf<MeterSnapshotStruct>(),
  RenderOptionsStruct: sizeOf<RenderOptionsStruct>(),
  RenderProgressStruct: sizeOf<RenderProgressStruct>(),
  CaptureStateStruct: sizeOf<CaptureStateStruct>(),
  EngineStatsStruct: sizeOf<EngineStatsStruct>(),
  Utf8Bytes: sizeOf<Uint8>(),
  Uint8: sizeOf<Uint8>(),
  Int32: sizeOf<Int32>(),
  Int64: sizeOf<Int64>(),
  Float: sizeOf<Float>(),
  Double: sizeOf<Double>(),
  Pointer: sizeOf<Pointer<Void>>(),
  Pointer<Void>: sizeOf<Pointer<Void>>(),
  Pointer<Pointer<Void>>: sizeOf<Pointer<Void>>(),
};

int _elementSize<T>() {
  final size = _structSizes[T];
  if (size == null) throw ArgumentError('no native size registered for $T');
  return size;
}

/// `calloc` for the types listed in [_structSizes].
Pointer<T> calloc<T extends NativeType>([int count = 1]) {
  final pointer = _calloc(count, _elementSize<T>());
  if (pointer == nullptr)
    throw StateError('native allocation of $count x $T failed');
  return pointer.cast<T>();
}

/// `malloc` for the types listed in [_structSizes].
Pointer<T> malloc<T extends NativeType>([int count = 1]) {
  final pointer = _malloc(count * _elementSize<T>());
  if (pointer == nullptr)
    throw StateError('native allocation of $count x $T failed');
  return pointer.cast<T>();
}

void freePointer(Pointer<NativeType> pointer) => _free(pointer.cast<Void>());

/// Allocates a null-terminated UTF-8 copy of [text]. Free with [freeUtf8].
Pointer<Utf8Bytes> toNativeUtf8(String text) {
  final bytes = utf8.encode(text);
  final pointer = calloc<Uint8>(bytes.length + 1);
  final view = pointer.asTypedList(bytes.length + 1);
  view.setRange(0, bytes.length, bytes);
  view[bytes.length] = 0;
  return pointer.cast<Utf8Bytes>();
}

/// Reads a null-terminated UTF-8 string and frees it with the engine's own
/// deallocator, so ownership never crosses allocators.
String readAndFreeString(Pointer<Utf8Bytes> pointer) {
  if (pointer == nullptr) return '';
  final text = _readCString(pointer.cast<Char>());
  _freeEngineString(pointer.cast<Char>());
  return text;
}

/// `dwh_string_free`, resolved once per process: the engine's allocator is the
/// only one allowed to free strings it handed out.
void Function(Pointer<Char>)? _stringFreeFn;

void _freeEngineString(Pointer<Char> pointer) {
  final free = _stringFreeFn;
  if (free == null) throw StateError('string deallocator not resolved');
  free(pointer);
}

// ---------------------------------------------------------------- the ABI
typedef PtrPtr = Pointer<Pointer<Void>>;

class DhwoniBindings {
  DhwoniBindings._(this._lib);

  final DynamicLibrary _lib;

  /// Opens the shared library. Android ships it as `libdhwoni_engine.so` in the
  /// app's native library directory; desktop builds load it from the build tree
  /// or from the system library path.
  factory DhwoniBindings.load({String? overridePath}) {
    final lib = _openLibrary(overridePath);
    final bindings = DhwoniBindings._(lib);
    bindings._resolve();
    return bindings;
  }

  static DynamicLibrary _openLibrary(String? overridePath) {
    if (overridePath != null && overridePath.isNotEmpty) {
      return DynamicLibrary.open(overridePath);
    }
    if (Platform.isAndroid) return DynamicLibrary.open('libdhwoni_engine.so');
    if (Platform.isLinux) {
      for (final candidate in const [
        'libdhwoni_engine.so',
        'engine/build/libdhwoni_engine.so',
        '../engine/build/libdhwoni_engine.so',
      ]) {
        try {
          return DynamicLibrary.open(candidate);
        } on ArgumentError {
          continue;
        }
      }
      return DynamicLibrary.open('libdhwoni_engine.so');
    }
    if (Platform.isMacOS) return DynamicLibrary.open('libdhwoni_engine.dylib');
    if (Platform.isWindows) return DynamicLibrary.open('dhwoni_engine.dll');
    throw UnsupportedError('Dhwoni engine is not available on this platform');
  }

  // global
  late final Pointer<Char> Function() versionString;
  late final int Function() abiVersion;
  late final int Function() capabilities;
  late final Pointer<Char> Function() lastError;
  late final void Function(int) setLogLevel;

  // engine
  late final int Function(int, int, PtrPtr) create;
  late final void Function(Pointer<Void>) destroy;
  late final int Function(Pointer<Void>) reset;

  // project
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>, int) loadProject;
  late final int Function(Pointer<Void>, PtrPtr) saveProject;
  late final int Function(Pointer<Void>, PtrPtr) saveProjectPretty;
  late final int Function() projectFormatVersion;

  // media
  late final int Function(Pointer<Utf8Bytes>, Pointer<MediaInfoStruct>)
  probeMedia;
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>, Pointer<Utf8Bytes>)
  importMedia;
  late final int Function(Pointer<Void>) cancelImport;
  late final int Function(Pointer<Void>, Pointer<Int64>, Pointer<Int64>,
      Pointer<Int32>) importProgress;
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>) releaseMedia;
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>) hasAsset;

  // transport
  late final int Function(Pointer<Void>) play;
  late final int Function(Pointer<Void>) pause;
  late final int Function(Pointer<Void>, int) seek;
  late final int Function(Pointer<Void>, double) seekSeconds;
  late final int Function(Pointer<Void>, int, int, int) setLoop;
  late final int Function(Pointer<Void>) transportState;
  late final int Function(Pointer<Void>, Pointer<TransportSnapshotStruct>)
  transportSnapshot;

  // session
  late final int Function(Pointer<Void>, int) sessionInterruption;
  late final int Function(Pointer<Void>) sessionRouteChanged;
  late final int Function(Pointer<Void>, int) setHardwareSampleRate;
  late final int Function(Pointer<Void>, Pointer<Float>, int, int)
  processRealtime;
  late final int Function(Pointer<Void>, Pointer<MeterSnapshotStruct>)
  meterSnapshot;
  late final int Function(Pointer<Void>) meterReset;

  // capture
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>, int, int, int)
  captureStart;
  late final int Function(Pointer<Void>, Pointer<Float>, int) capturePush;
  late final int Function(Pointer<Void>) capturePump;
  late final int Function(Pointer<Void>) captureStop;
  late final int Function(Pointer<Void>) captureAbort;
  late final int Function(Pointer<Void>, Pointer<CaptureStateStruct>)
  captureStateGet;
  late final int Function(Pointer<Void>, int) monitorSet;
  late final int Function(Pointer<Void>, int) monitorSetOffset;
  late final int Function(Pointer<Void>) monitorFill;

  // peaks
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>) peaksLevelCount;
  late final int Function(
    Pointer<Void>,
    Pointer<Utf8Bytes>,
    int,
    int,
    int,
    Pointer<Float>,
  )
  peaksRead;
  late final int Function(
    Pointer<Void>,
    Pointer<Utf8Bytes>,
    Pointer<Int64>,
    Pointer<Int32>,
    Pointer<Int32>,
  )
  assetFrameCount;

  // editing + undo
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>, int) editApply;
  late final int Function(Pointer<Void>) undo;
  late final int Function(Pointer<Void>) redo;
  late final int Function(Pointer<Void>) canUndo;
  late final int Function(Pointer<Void>) canRedo;
  late final int Function(Pointer<Void>, Pointer<Utf8Bytes>) undoBeginGroup;
  late final int Function(Pointer<Void>) undoEndGroup;
  late final int Function(Pointer<Void>) undoClear;

  // render
  late final int Function(Pointer<Void>, Pointer<RenderOptionsStruct>)
  renderStart;
  late final int Function(Pointer<Void>, Pointer<RenderProgressStruct>)
  renderProgress;
  late final int Function(Pointer<Void>) renderCancel;
  late final int Function(Pointer<Void>, int) renderWait;
  late final Pointer<Char> Function(Pointer<Void>) _renderLastErrorRaw;

  /// Engine-owned render error text for [handle] as a Dart string.
  String renderLastErrorString(Pointer<Void> handle) =>
      _readCString(_renderLastErrorRaw(handle));

  // stats
  late final int Function(Pointer<Void>, Pointer<EngineStatsStruct>) stats;

  void _resolve() {
    _stringFreeFn ??= _lib
        .lookupFunction<
          Void Function(Pointer<Char>),
          void Function(Pointer<Char>)
        >('dwh_string_free');

    versionString = _lib
        .lookupFunction<Pointer<Char> Function(), Pointer<Char> Function()>(
          'dwh_version_string',
        );
    abiVersion = _lib.lookupFunction<Int32 Function(), int Function()>(
      'dwh_abi_version',
    );
    capabilities = _lib.lookupFunction<Uint32 Function(), int Function()>(
      'dwh_capabilities',
    );
    lastError = _lib
        .lookupFunction<Pointer<Char> Function(), Pointer<Char> Function()>(
          'dwh_last_error',
        );
    setLogLevel = _lib.lookupFunction<Void Function(Int32), void Function(int)>(
      'dwh_set_log_level',
    );

    create = _lib
        .lookupFunction<
          Int32 Function(Int32, Int32, PtrPtr),
          int Function(int, int, Pointer<Pointer<Void>>)
        >('dwh_engine_create');
    destroy = _lib
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('dwh_engine_destroy');
    reset = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_engine_reset');

    loadProject = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>, IntPtr),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>, int)
        >('dwh_project_load_json');
    saveProject = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, PtrPtr),
          int Function(Pointer<Void>, Pointer<Pointer<Void>>)
        >('dwh_project_save_json');
    saveProjectPretty = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, PtrPtr),
          int Function(Pointer<Void>, Pointer<Pointer<Void>>)
        >('dwh_project_save_json_pretty');
    projectFormatVersion = _lib
        .lookupFunction<Int32 Function(), int Function()>(
          'dwh_project_format_version',
        );

    probeMedia = _lib
        .lookupFunction<
          Int32 Function(Pointer<Utf8Bytes>, Pointer<MediaInfoStruct>),
          int Function(Pointer<Utf8Bytes>, Pointer<MediaInfoStruct>)
        >('dwh_media_probe');
    importMedia = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>, Pointer<Utf8Bytes>),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>, Pointer<Utf8Bytes>)
        >('dwh_media_import');
    cancelImport = _lib.lookupFunction<Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)>('dwh_media_cancel_import');
    importProgress = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Int64>, Pointer<Int64>, Pointer<Int32>),
        int Function(Pointer<Void>, Pointer<Int64>, Pointer<Int64>,
            Pointer<Int32>)>('dwh_media_import_progress');
    releaseMedia = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>)
        >('dwh_media_release');
    hasAsset = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>)
        >('dwh_media_has_asset');

    play = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_transport_play');
    pause = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_transport_pause');
    seek = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int64),
          int Function(Pointer<Void>, int)
        >('dwh_transport_seek');
    seekSeconds = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Double),
          int Function(Pointer<Void>, double)
        >('dwh_transport_seek_seconds');
    setLoop = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32, Int64, Int64),
          int Function(Pointer<Void>, int, int, int)
        >('dwh_transport_set_loop');
    transportState = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_transport_get_state');
    transportSnapshot = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<TransportSnapshotStruct>),
          int Function(Pointer<Void>, Pointer<TransportSnapshotStruct>)
        >('dwh_transport_snapshot_get');

    sessionInterruption = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)
        >('dwh_session_interruption');
    sessionRouteChanged = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_session_route_changed');
    setHardwareSampleRate = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)
        >('dwh_set_hardware_sample_rate');
    processRealtime = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Int32),
          int Function(Pointer<Void>, Pointer<Float>, int, int)
        >('dwh_process_realtime');
    meterSnapshot = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<MeterSnapshotStruct>),
          int Function(Pointer<Void>, Pointer<MeterSnapshotStruct>)
        >('dwh_meter_snapshot_get');
    meterReset = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_meter_reset');

    captureStart = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>, Int32, Int32, Int32),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>, int, int, int)
        >('dwh_capture_start');
    capturePush = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Float>, Int32),
          int Function(Pointer<Void>, Pointer<Float>, int)
        >('dwh_capture_push');
    capturePump = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_capture_pump');
    captureStop = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_capture_stop');
    captureAbort = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_capture_abort');
    captureStateGet = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<CaptureStateStruct>),
          int Function(Pointer<Void>, Pointer<CaptureStateStruct>)
        >('dwh_capture_state_get');
    monitorSet = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)
        >('dwh_monitor_set');
    monitorSetOffset = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)
        >('dwh_monitor_set_offset');
    monitorFill = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_monitor_fill');

    peaksLevelCount = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>)
        >('dwh_peaks_level_count');
    peaksRead = _lib
        .lookupFunction<
          Int32 Function(
            Pointer<Void>,
            Pointer<Utf8Bytes>,
            Int32,
            Int64,
            Int32,
            Pointer<Float>,
          ),
          int Function(
            Pointer<Void>,
            Pointer<Utf8Bytes>,
            int,
            int,
            int,
            Pointer<Float>,
          )
        >('dwh_peaks_read');
    assetFrameCount = _lib
        .lookupFunction<
          Int32 Function(
            Pointer<Void>,
            Pointer<Utf8Bytes>,
            Pointer<Int64>,
            Pointer<Int32>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<Void>,
            Pointer<Utf8Bytes>,
            Pointer<Int64>,
            Pointer<Int32>,
            Pointer<Int32>,
          )
        >('dwh_asset_frame_count');

    editApply = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>, IntPtr),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>, int)
        >('dwh_edit_apply');
    undo = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_undo');
    redo = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_redo');
    canUndo = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_can_undo');
    canRedo = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_can_redo');
    undoBeginGroup = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8Bytes>),
          int Function(Pointer<Void>, Pointer<Utf8Bytes>)
        >('dwh_undo_begin_group');
    undoEndGroup = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_undo_end_group');
    undoClear = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_undo_clear');

    renderStart = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<RenderOptionsStruct>),
          int Function(Pointer<Void>, Pointer<RenderOptionsStruct>)
        >('dwh_render_start');
    renderProgress = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<RenderProgressStruct>),
          int Function(Pointer<Void>, Pointer<RenderProgressStruct>)
        >('dwh_render_progress_get');
    renderCancel = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('dwh_render_cancel');
    renderWait = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)
        >('dwh_render_wait');
    _renderLastErrorRaw = _lib
        .lookupFunction<
          Pointer<Char> Function(Pointer<Void>),
          Pointer<Char> Function(Pointer<Void>)
        >('dwh_render_last_error');

    stats = _lib
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<EngineStatsStruct>),
          int Function(Pointer<Void>, Pointer<EngineStatsStruct>)
        >('dwh_stats_get');
  }

  String get version => _readCString(versionString());
  String get errorMessage => _readCString(lastError());

  /// Copies a native UTF-8 buffer owned by the engine into a Dart string.
  String takeOwnedString(Pointer<Pointer<Void>> outPointer) {
    final raw = outPointer.value;
    if (raw == nullptr) return '';
    final text = _readCString(raw.cast<Char>());
    _freeEngineString(raw.cast<Char>());
    outPointer.value = nullptr;
    return text;
  }
}

/// Reinterprets a direct [Float32List] as a native float pointer without a copy.
///
/// Only direct allocations (from [allocDirectFloats]) can be handed to the
/// engine: Dart's normal typed-data storage may move, so passing its address
/// would be undefined behaviour.
/// The native base address of a direct [DirectFloats] buffer, read through
/// `ByteData.getUint64` so no pointer arithmetic happens in Dart.
Pointer<Float> floatPointer(DirectFloats direct) => direct.pointer;

/// An unmanaged float buffer the native side can write into.
class DirectFloats {
  DirectFloats(this.pointer, this.view);

  final Pointer<Float> pointer;
  final Float32List view;

  void free() => freePointer(pointer);
}

/// Allocates a zero-filled buffer that survives being handed to native code.
DirectFloats allocDirectFloats(int length) {
  final pointer = calloc<Float>(length);
  return DirectFloats(pointer, pointer.asTypedList(length));
}

/// Reads a NUL-terminated UTF-8 string produced by the engine. The buffer stays
/// owned by the engine, so nothing is freed here.
String _readCString(Pointer<Char> pointer) {
  if (pointer == nullptr) return '';
  var length = 0;
  while (pointer[length] != 0) {
    ++length;
  }
  final bytes = pointer.cast<Uint8>().asTypedList(length);
  return utf8.decode(bytes, allowMalformed: true);
}
