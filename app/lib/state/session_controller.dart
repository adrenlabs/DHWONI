// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// SessionController: the app's single source of UI truth.
//
// It owns the EngineService, mirrors the document into an immutable ProjectModel
// after every mutation, polls transport and meters while playing, and exposes
// intent-level actions (import media, move clip, set fader, apply effect param)
// so no screen has to know the engine's edit-op JSON.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_file.dart';

import '../audio/native_audio.dart';
import '../ffi/engine_bindings.dart';
import 'engine_service.dart';
import 'recording_recovery.dart';
import 'recording_service.dart';
import 'project_migration.dart';
import 'project_model.dart';
import 'project_repository.dart';

enum EditTool { select, trim, split, slip, fade }

enum AppPhase { booting, ready, failed }

class ClipSelection {
  const ClipSelection(this.trackId, this.clipId);

  final String trackId;
  final String clipId;
}

class SessionController extends ChangeNotifier {
  SessionController({
    EngineServiceFactory? engineFactory,
    NativeAudio? nativeAudio,
    ProjectRepository? repository,
  }) : _engineFactory = engineFactory ?? EngineService.create,
       _nativeAudio = nativeAudio ?? NativeAudio(),
       _repository = repository ?? ProjectRepository();

  static const int sampleRate = 48000;
  static const int blockFrames = 256;

  final EngineServiceFactory _engineFactory;
  final NativeAudio _nativeAudio;

  EngineService? _engine;
  ProjectModel? _project;
  AppPhase _phase = AppPhase.booting;
  String _status = 'Starting engine';
  String? _fatalError;
  bool _busy = false;

  // transport + meters
  Timer? _pollTimer;

  /// Where the open project lives on disk, so autosave/recovery writes to the
  /// right identity and recents can be maintained.
  File? _projectFile;
  File? get projectFile => _projectFile;

  final ProjectRepository _repository;
  ProjectRepository get repository => _repository;

  Timer? _autosaveDebounce;
  Timer? _autosaveTimer;
  DateTime? _lastAutosave;
  TransportSnapshot _transport = const TransportSnapshot(
    positionSamples: 0,
    positionSeconds: 0,
    state: 0,
    loopEnabled: false,
    loopStart: 0,
    loopEnd: 0,
    sampleRate: sampleRate,
    underruns: 0,
  );
  MeterSnapshot _meters = const MeterSnapshot(
    masterPeakDb: -120,
    masterRmsDb: -120,
    masterLufs: -70,
    masterClipping: false,
    tracks: <TrackMeter>[],
  );

  // editing state
  EditTool _tool = EditTool.select;
  ClipSelection? _selection;
  bool _snapEnabled = true;
  double _pixelsPerSecond = 48;
  int _hardwareRate = 0;
  bool _undoAvailable = false;
  bool _redoAvailable = false;
  String _timelineBanner = '';

  EngineService get engine => _engine ?? (throw StateError('engine not ready'));
  ProjectModel? get project => _project;
  AppPhase get phase => _phase;
  String get status => _status;
  String? get fatalError => _fatalError;
  bool get busy => _busy;
  TransportSnapshot get transport => _transport;
  MeterSnapshot get meters => _meters;
  EditTool get tool => _tool;
  ClipSelection? get selection => _selection;
  bool get snapEnabled => _snapEnabled;
  double get pixelsPerSecond => _pixelsPerSecond;
  bool get canUndo => _undoAvailable;
  bool get canRedo => _redoAvailable;
  String get timelineBanner => _timelineBanner;
  NativeAudio get nativeAudio => _nativeAudio;

  /// Rate the device actually granted (0 when there is no live output).
  int get hardwareRate => _hardwareRate;

  /// What we requested, kept separate from what the device granted (R-SET-03).
  int get requestedRate => _nativeAudio.requestedRate;
  int get requestedBufferFrames => _nativeAudio.requestedFrames;
  int get grantedBufferFrames => _nativeAudio.grantedFrames;

  /// True when the device gave us something other than what we asked for.
  bool get deviceRateMismatch =>
      hardwareRate != 0 && requestedRate != 0 && hardwareRate != requestedRate;

  /// Engine release string, shown on the settings page.
  String get engineVersion {
    try {
      return _engine?.version ?? '—';
    } catch (_) {
      return '—';
    }
  }

  /// 0..1 while a render runs, else null.
  double? get renderProgress => _renderProgress?.fraction;
  String? get renderError => _renderError;
  String? get lastRenderPath => _lastRenderPath;

  int get sampleRateOfProject => _project?.settings.sampleRate ?? sampleRate;

  // ------------------------------------------------------------------ boot
  Future<void> boot() async {
    try {
      _phase = AppPhase.booting;
      _status = 'Opening audio engine';
      notifyListeners();

      final engine = _engineFactory();
      _engine = engine;

      _status = 'Preparing native audio output';
      notifyListeners();
      try {
        if (NativeAudio.platformOwnsEngine) {
          // iOS: the platform layer creates the engine that its render block
          // pulls from; the Dart FFI instance below is only used for document
          // and transport work, never for the live callback.
          await _nativeAudio.createEngine(sampleRate: sampleRate, blockFrames: blockFrames);
        } else {
          await _nativeAudio.attachEngine(engine.handle);
        }
        final hardwareRate = await _nativeAudio.start(
          sampleRate: sampleRate,
          blockFrames: blockFrames,
        );
        _hardwareRate = hardwareRate;
        engine.setHardwareSampleRate(hardwareRate);
      } catch (error) {
        // A missing platform plugin (desktop preview, unit test) must not stop
        // editing; only live monitoring is unavailable.
        _timelineBanner = 'Live output unavailable: ${_short(error)}';
      }

      _status = 'Loading project';
      notifyListeners();
      // Remove debris from a previous process that died mid-write before we
      // look for an autosave, so recovery sees only complete files.
      try {
        await AtomicFile.cleanStaleTemps(
          (await getApplicationDocumentsDirectory()),
        );
      } catch (_) {
        // Cleanup is best effort and must never block boot.
      }

      // No autosave restore here on purpose: the Project Browser offers the
      // crash copy, so recovery is a visible, user-confirmed action rather
      // than a silent overwrite of whatever the engine just booted.
      _project = engine.project();
      _refreshHistoryFlags();

      _phase = AppPhase.ready;
      _status = 'Ready';
      _startPolling();
      _startAutosave();
      notifyListeners();
    } catch (error) {
      _phase = AppPhase.failed;
      _fatalError = _describe(error);
      _status = 'Engine failed to start';
      notifyListeners();
    }
  }

  /// Periodic crash-recovery write. Uses the repository's resume location so
  /// the Project Browser can offer it at boot. Deliberately independent of the
  /// user's own Save: an unsaved session is exactly what recovery is for.
  void _startAutosave() {
    _autosaveTimer?.cancel();
    // The interval comes from the project (`autosave_seconds`), not a constant:
    // a setting the UI displays but the timer ignores would be a fake control.
    final seconds = (_project?.settings.autosaveSeconds ?? 120).clamp(10, 3600);
    _autosaveTimer = Timer.periodic(Duration(seconds: seconds), (_) {
      autosave();
    });
  }

  /// Re-arms the autosave timer after the interval changes.
  void rescheduleAutosave() => _startAutosave();

  @override
  void dispose() {
    _pollTimer?.cancel();
    _autosaveTimer?.cancel();
    _nativeAudio.stop();
    _engine?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- polling
  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      final engine = _engine;
      if (engine == null || _phase != AppPhase.ready) return;
      try {
        _transport = engine.transport();
        // Keep metering alive while recording even if the transport is stopped:
        // the input meter must move the moment the mic opens.
        if (_transport.isPlaying || isRecording) _meters = engine.meters();
        notifyListeners();
      } catch (_) {
        // A closed engine during shutdown is not an error worth surfacing.
      }
    });
  }

  // --------------------------------------------------------------- power
  /// Whether the audio output stream is running, as the platform reports it.
  ///
  /// Read from `NativeAudio` rather than kept as a UI flag: the power switch
  /// must show the engine's state, not a remembered intention (DS §2.10).
  bool get audioRunning => _audioRunning;
  bool _audioRunning = false;

  /// Where the last power change failed, if it did.
  String? get audioPowerError => _audioPowerError;
  String? _audioPowerError;

  /// Opens or closes the audio output stream.
  ///
  /// Returns the state actually reached. When the platform refuses to start the
  /// engine the reason is kept in [audioPowerError] and the switch returns to
  /// OFF, so it never shows ON over silence.
  Future<bool> setAudioPower(bool on) async {
    _audioPowerError = null;
    try {
      if (on) {
        await _nativeAudio.start(
          sampleRate: _project?.settings.sampleRate ?? 48000,
          blockFrames: _project?.settings.bufferFrames ?? 256,
        );
      } else {
        await _nativeAudio.stop();
      }
      _audioRunning = await _nativeAudio.isRunning();
    } catch (error) {
      _audioPowerError = 'The audio engine could not start: $error';
      _audioRunning = false;
    }
    notifyListeners();
    return _audioRunning;
  }

  // ------------------------------------------------------------ transport
  Future<void> togglePlay() async {
    final playing = _transport.isPlaying;
    await _guard('transport', () {
      if (playing) {
        engine.pause();
      } else {
        engine.play();
      }
      _transport = engine.transport();
    });
  }

  Future<void> stop() async {
    await _guard('transport', () {
      engine.pause();
      engine.seekSamples(0);
      _transport = engine.transport();
    });
  }

  Future<void> seekToSamples(int samples) async {
    await _guard('seek', () {
      engine.seekSamples(samples);
      _transport = engine.transport();
    });
  }

  Future<void> seekToSeconds(double seconds) async {
    await _guard('seek', () {
      engine.seekSeconds(seconds < 0 ? 0 : seconds);
      _transport = engine.transport();
    });
  }

  /// Loop switch used by Settings, which is a document setting as well as a
  /// transport flag.
  Future<void> setLoop(bool enabled) async {
    await _guard('loop', () {
      final length = math.max(_project?.lengthSamples ?? 0, sampleRate);
      engine.applyEdit({
        'op': 'update_settings',
        'settings': {
          'loop_enabled': enabled,
          'loop_start': 0,
          'loop_end': enabled ? length : 0,
        },
      });
      engine.setLoop(
        enabled: enabled,
        startSamples: 0,
        endSamples: enabled ? length : 0,
      );
      _transport = engine.transport();
      _project = engine.project();
    });
  }

  Future<void> toggleLoop() async {
    await _guard('loop', () {
      final length = _project?.lengthSamples ?? 0;
      final enable = !_transport.loopEnabled;
      engine.setLoop(
        enabled: enable,
        startSamples: 0,
        endSamples: enable ? math.max(length, sampleRate) : 0,
      );
      _transport = engine.transport();
    });
  }

  // --------------------------------------------------------------- edits
  void setTool(EditTool tool) {
    _tool = tool;
    notifyListeners();
  }

  void select(ClipSelection? selection) {
    _selection = selection;
    notifyListeners();
  }

  void setSnap(bool enabled) {
    _snapEnabled = enabled;
    _timelineBanner = enabled ? 'Snap on' : 'Snap off';
    notifyListeners();
    _pushSnapSetting(enabled);
  }

  Future<void> _pushSnapSetting(bool enabled) async {
    await _guard('snap', () {
      engine.applyEdit({
        'op': 'update_settings',
        'settings': {'snap_enabled': enabled},
      }, refresh: false);
    }, quiet: true);
  }

  /// Zoom limits (R-EDT-05). 8 px/s shows several minutes across a phone; 400
  /// px/s shows individual cycles at 48 kHz.
  static const double zoomMin = 8;
  static const double zoomMax = 400;
  static const double zoomDefault = 48;

  void setZoom(double pixelsPerSecond) {
    if (pixelsPerSecond.isNaN) return;
    _pixelsPerSecond = pixelsPerSecond.clamp(zoomMin, zoomMax);
    notifyListeners();
  }

  /// Zooms and keeps the playhead where it is on screen (R-EDT-05).
  ///
  /// Zooming without an anchor makes the playhead slide out of view, which is
  /// the defect this exists to prevent: the user zooms in to work at the
  /// playhead and would otherwise have to scroll back to it every time.
  void zoomAroundPlayhead(double factor, {double viewportWidth = 0}) {
    if (factor.isNaN || factor <= 0) return;
    final before = _pixelsPerSecond;
    setZoom(before * factor);
    if (_pixelsPerSecond == before) return;
    // The scroll offset follows from the playhead's screen position, which
    // `scrollOffsetForPlayhead` derives from the *new* zoom. Nothing else to do
    // here — keeping the two in step is the caller's job via that offset.
    notifyListeners();
  }

  /// The scroll offset that puts the playhead a third of the way across.
  ///
  /// A third rather than the centre: the user is usually moving forward, so more
  /// of the visible timeline should be ahead of the playhead than behind it.
  double scrollOffsetForPlayhead(double viewportWidth) {
    if (viewportWidth <= 0) return 0;
    final seconds = transport.positionSamples / sampleRateOfProject;
    final offset = seconds * _pixelsPerSecond - viewportWidth / 3;
    return offset < 0 ? 0 : offset;
  }

  /// Current snap division and tempo, read from the engine document rather than
  /// cached here, so the UI cannot drift from what the engine will apply.
  int get snapDivision => _project?.settings.snapDivision ?? 4;
  double get bpm => _project?.settings.bpm ?? 120;
  int get beatsPerBar => _project?.settings.beatsPerBar ?? 4;

  Future<void> setSnapDivision(int division) async {
    if (division < 1 || division > 960) return;
    await _guard('snap division', () {
      engine.applyEdit({
        'op': 'update_settings',
        'settings': {'snap_division': division},
      }, refresh: false);
      _project = engine.project();
    }, quiet: true);
  }

  Future<void> setTempo(double bpm, {int? beatsPerBar}) async {
    if (bpm.isNaN || bpm < 20 || bpm > 400) return;
    await _guard('tempo', () {
      engine.applyEdit({
        'op': 'update_settings',
        'settings': {
          'bpm': bpm,
          if (beatsPerBar != null) 'beats_per_bar': beatsPerBar.clamp(1, 16),
        },
      }, refresh: false);
      _project = engine.project();
    }, quiet: true);
  }

  /// Imports [path] and places it on the first track at the playhead.
  /// Returns the new asset, or null when the import failed.
  Future<MediaAssetModel?> importMedia(String path) async {
    MediaAssetModel? imported;
    await _run('import ${path.split(Platform.pathSeparator).last}', () async {
      final name = path.split(Platform.pathSeparator).last;
      final assetId = 'asset_${name.hashCode.toUnsigned(32).toRadixString(16)}';
      final rc = await _importOffThread(path, assetId);
      if (rc == dwhErrCancelled) {
        _importProgress = null;
        _timelineBanner = 'Import cancelled';
        notifyListeners();
        return;
      }
      if (rc != dwhOk) {
        _importProgress = null;
        throw EngineException(rc, engine.errorMessage, operation: 'import');
      }
      _importProgress = null;
      _project = engine.project();
      final asset = _project?.assetById(assetId);
      if (asset == null || asset.frames <= 0) {
        throw EngineException(
          dwhErrUnsupported,
          'engine could not decode $name',
          operation: 'import',
        );
      }
      imported = asset;
      _project = engine.project();
      _timelineBanner =
          'Imported ${asset.name} (${_seconds(asset.durationSec)})';
      final track = _project?.tracks.firstOrNull;
      if (track != null) {
        engine.applyEdit({
          'op': 'add_clip',
          'track_id': track.id,
          'asset_id': assetId,
          'start': _transport.positionSamples,
          'duration': asset.frames,
        });
        _project = engine.project();
      }
    });
    return imported;
  }

  /// Runs the decode on a worker isolate and polls its progress here.
  ///
  /// Decoding off-thread is what makes CANCEL pressable: while the engine is
  /// inside decode_media it never returns to Dart, so on the UI isolate the
  /// interface would be frozen for the whole import and the cancel control could
  /// not be hit. The worker shares the engine pointer, which is one object in one
  /// address space - there is no second engine and no state to reconcile.
  Future<int> _importOffThread(String path, String assetId) async {
    _importProgress = 0;
    _importCancelled = false;
    notifyListeners();
    final future = engine.importMediaInBackground(path, assetId);
    var running = true;
    unawaited(future.then((_) {}, onError: (_) {}).whenComplete(() => running = false));
    while (running) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!running) break;
      try {
        _importProgress = engine.importProgress().fraction ?? _importProgress;
      } catch (_) {
        // Progress is cosmetic; never fail a working import over a readout.
      }
      notifyListeners();
    }
    return future;
  }

  /// Progress of the import in flight (0..1), or null when nothing is importing.
  double? get importProgress => _importProgress;
  double? _importProgress;
  bool _importCancelled = false;

  /// True while a decode is running, so the control can offer CANCEL.
  bool get isImporting => _importProgress != null;

  /// Stops the import in flight. The file is not registered and the document is
  /// left exactly as it was before the import began.
  void cancelImport() {
    if (_importProgress == null) return;
    _importCancelled = true;
    _engine?.cancelImport();
    _timelineBanner = 'Cancelling import…';
    notifyListeners();
  }

  /// Drop an already-imported asset onto the first track at [startSamples].
  Future<void> addClipFromAsset(String assetId, int startSamples) async {
    final asset = _project?.assetById(assetId);
    final track = _project?.tracks.firstOrNull;
    if (asset == null || track == null || asset.frames <= 0) return;
    await _guard('add clip', () {
      engine.applyEdit({
        'op': 'add_clip',
        'track_id': track.id,
        'asset_id': assetId,
        'start': math.max(0, startSamples),
        'duration': asset.frames,
      });
      _project = engine.project();
      _timelineBanner = 'Placed ${asset.name}';
    });
  }

  /// Groups a drag (fader, slider) into one undo step.
  void beginEditGroup() {
    try {
      engine.beginGroup('Gesture');
    } catch (_) {
      // An engine that is shutting down simply ignores the group.
    }
  }

  void endEditGroup() {
    try {
      engine.endGroup();
    } catch (_) {
      // Ignored for the same reason.
    }
  }

  /// Reads the peak pyramid for [assetId] at [level].
  AssetPeaks? readPeaks(
    String assetId, {
    required int level,
    int firstBin = 0,
    int bins = 4096,
  }) {
    try {
      return engine.readPeaks(
        assetId,
        level: level,
        firstBin: firstBin,
        bins: bins,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> addTrack({required String kind, required String name}) async {
    await _guard('add track', () {
      engine.applyEdit({
        'op': 'add_track',
        'name': name,
        'kind': kind,
        'order': _project?.tracks.length ?? 0,
      });
      _project = engine.project();
    });
  }

  Future<void> removeTrack(String trackId) async {
    await _guard('remove track', () {
      engine.applyEdit({'op': 'remove_track', 'track_id': trackId});
      _project = engine.project();
      if (_selection?.trackId == trackId) _selection = null;
    });
  }

  Future<void> renameTrack(String trackId, String name) async {
    await _guard('rename track', () {
      engine.applyEdit({
        'op': 'update_track',
        'track_id': trackId,
        'name': name,
      });
      _project = engine.project();
    });
  }

  Future<void> renameProject(String name) async {
    await _guard('rename project', () {
      engine.applyEdit({'op': 'rename_project', 'name': name});
      _project = engine.project();
    });
  }

  Future<void> setTrackGain(String trackId, double gainDb) =>
      _patchTrack(trackId, {'gain_db': _round(gainDb, 1)});

  Future<void> setTrackPan(String trackId, double pan) =>
      _patchTrack(trackId, {'pan': _round(pan, 2)});

  /// Inverts the track's polarity (the Ø rocker, R-DS-07).
  ///
  /// A real document flag the engine applies to the signal, so the hardware
  /// control drives it directly rather than holding a local impression of it.
  Future<void> setTrackPolarity(String trackId, bool inverted) =>
      _patchTrack(trackId, {'polarity': inverted});

  Future<void> toggleMute(String trackId) async {
    final track = _project?.trackById(trackId);
    if (track == null) return;
    await _patchTrack(trackId, {'mute': !track.mute});
  }

  Future<void> toggleSolo(String trackId) async {
    final track = _project?.trackById(trackId);
    if (track == null) return;
    await _patchTrack(trackId, {'solo': !track.solo});
  }

  /// Arms or disarms a track for recording.
  ///
  /// This is a real document edit, and the armed track is where the next take
  /// lands. Only one track is armed at a time — a multi-track take would need
  /// one input per track, which the capture path does not provide.
  Future<void> toggleArm(String trackId) async {
    final current = _project?.trackById(trackId);
    if (current == null) return;
    final arming = !current.armed;
    for (final track in _project?.tracks ?? const <TrackModel>[]) {
      if (track.armed && (arming || track.id == trackId)) {
        await _patchTrack(track.id, {'armed': false});
      }
    }
    if (arming) await _patchTrack(trackId, {'armed': true});
  }

  /// Renames an asset in the document (R-MED-11).
  Future<void> renameAsset(String assetId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      _timelineBanner = 'A name is required';
      notifyListeners();
      return;
    }
    await _guard('rename asset', () {
      engine.applyEdit({
        'op': 'rename_asset',
        'asset_id': assetId,
        'name': trimmed,
      });
      _project = engine.project();
    });
  }

  /// Removes an asset from the document (R-MED-11).
  ///
  /// The engine refuses while any clip still references it, and that refusal is
  /// surfaced rather than forced: deleting the media out from under a clip is
  /// how a project becomes unopenable. The caller is told how many clips block
  /// it so the message is actionable.
  Future<bool> removeAsset(String assetId) async {
    final users = <String>[];
    for (final track in _project?.tracks ?? const <TrackModel>[]) {
      for (final clip in track.clips) {
        if (clip.assetId == assetId) users.add(track.name);
      }
    }
    if (users.isNotEmpty) {
      final where = users.toSet().join(', ');
      _timelineBanner =
          'Used by $where — remove the clip first';
      notifyListeners();
      return false;
    }
    var ok = false;
    await _guard('remove asset', () {
      engine.applyEdit({'op': 'remove_asset', 'asset_id': assetId});
      _project = engine.project();
      ok = true;
    });
    return ok;
  }

  /// Re-reads the document from the engine and notifies listeners.
  ///
  /// Needed whenever the document changes outside this controller's own edit
  /// helpers — a batch applied directly through the ABI, or a reload.
  void syncProject() {
    final engine = _engine;
    if (engine == null) return;
    _project = engine.project();
    notifyListeners();
  }

  /// Assets in the *open* project whose backing file is gone (R-PROJ-06).
  ///
  /// Distinct from `ProjectRepository.findMissingMedia`, which inspects a saved
  /// file on disk before it is opened. This reads the live document, so the
  /// user can relink without closing and reopening the project.
  List<MediaAssetModel> get missingAssets =>
      (_project?.assets ?? const <MediaAssetModel>[])
          .where((a) => a.missing)
          .toList(growable: false);

  /// Copies a replacement into the media inbox and points the asset at it
  /// (R-PROJ-06).
  ///
  /// The replacement is *copied*, never referenced in place: a content-URI or a
  /// path on a removable volume would break again on the next launch
  /// (R-PROJ-08). The file copy happens first and is rolled back by the
  /// repository if the document edit fails, so a failed relink never leaves
  /// orphan media behind.
  Future<bool> relinkAsset(String assetId, File replacement) async {
    if (!await replacement.exists()) {
      _timelineBanner = 'Replacement file does not exist';
      notifyListeners();
      return false;
    }
    final asset = _project?.assetById(assetId);
    if (asset == null) {
      _timelineBanner = 'No such asset';
      notifyListeners();
      return false;
    }
    if (_engine == null) return false;
    _busy = true;
    notifyListeners();
    var ok = false;
    try {
      final stored = await _repository.relinkStored(
        replacement,
        name: asset.name.isEmpty ? 'audio' : asset.name,
        assetId: assetId,
      );
      engine.applyEdit({
        'op': 'relink_asset',
        'asset_id': assetId,
        'path': stored,
      });
      _project = engine.project();
      _timelineBanner = '';
      ok = true;
    } on EngineException catch (error) {
      _timelineBanner = '${error.operation}: ${error.message}';
    } catch (error) {
      _timelineBanner = 'relink failed: ${_short(error)}';
    } finally {
      _refreshHistoryFlags();
      _busy = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> setTrackHeight(String trackId, int heightPx) =>
      _patchTrack(trackId, {'height_px': heightPx.clamp(28, 240)});

  Future<void> _patchTrack(String trackId, Map<String, dynamic> patch) async {
    await _guard('track update', () {
      engine.applyEdit({'op': 'update_track', 'track_id': trackId, ...patch});
      _project = engine.project();
    }, quiet: true);
  }

  Future<void> moveClip(String clipId, String trackId, int startSamples) async {
    await _guard('move clip', () {
      engine.beginGroup('Move clip');
      engine.applyEdit({
        'op': 'move_clip',
        'clip_id': clipId,
        'track_id': trackId,
        'start': math.max(0, startSamples),
      });
      engine.endGroup();
      _project = engine.project();
    });
  }

  Future<void> trimClip(
    String clipId, {
    int? start,
    int? duration,
    bool leftTrim = false,
  }) async {
    await _guard('trim clip', () {
      engine.applyEdit({
        'op': 'trim_clip',
        'clip_id': clipId,
        if (start != null) 'start': math.max(0, start),
        if (duration != null) 'duration': duration,
        if (leftTrim) 'left_trim': true,
      });
      _project = engine.project();
    });
  }

  Future<void> slipClip(String clipId, int deltaSamples) async {
    await _guard('slip clip', () {
      engine.applyEdit({
        'op': 'slip_clip',
        'clip_id': clipId,
        'delta': deltaSamples,
      });
      _project = engine.project();
    });
  }

  Future<void> splitClipAt(String clipId, int atSamples) async {
    await _guard('split clip', () {
      engine.applyEdit({
        'op': 'split_clip',
        'clip_id': clipId,
        'at': atSamples,
      });
      _project = engine.project();
    });
  }

  Future<void> updateClip(
    String clipId, {
    String? name,
    double? gainDb,
    double? fadeInFrames,
    double? fadeOutFrames,
    bool? muted,
  }) async {
    await _guard('update clip', () {
      engine.applyEdit({
        'op': 'update_clip',
        'clip_id': clipId,
        if (name != null) 'name': name,
        if (gainDb != null) 'gain_db': _round(gainDb, 1),
        if (fadeInFrames != null) 'fade_in': fadeInFrames,
        if (fadeOutFrames != null) 'fade_out': fadeOutFrames,
        if (muted != null) 'muted': muted,
      });
      _project = engine.project();
    }, quiet: true);
  }

  Future<void> removeClip(String clipId) async {
    await _guard('remove clip', () {
      engine.applyEdit({'op': 'remove_clip', 'clip_id': clipId});
      _project = engine.project();
      if (_selection?.clipId == clipId) _selection = null;
    });
  }

  // ------------------------------------------------------------- effects
  /// Effect types the engine can actually build, in the order the browser
  /// presents them. Mirrors `kEffectNames` in `engine/src/timeline/project.cpp`;
  /// the engine rejects anything outside this set, so nothing unsupported is
  /// ever offered in the UI.
  static const List<({String type, String label})> effectCatalogue = [
    (type: 'parametric_eq', label: 'EQ-5'),
    (type: 'high_pass', label: 'HIGHPASS'),
    (type: 'low_pass', label: 'LOWPASS'),
    (type: 'compressor', label: 'COMPRESSOR'),
    (type: 'limiter', label: 'LIMITER'),
    (type: 'gate', label: 'GATE'),
    (type: 'de_esser', label: 'DE-ESSER'),
    (type: 'reverb', label: 'REVERB'),
    (type: 'delay', label: 'DELAY'),
    (type: 'gain', label: 'GAIN'),
  ];

  Future<void> addEffect({
    required String trackId,
    required String type,
    int? index,
    // Applying a preset supplies the parameters up front so the whole effect
    // arrives in one undo step rather than an add plus a dozen edits (R-FX-06).
    Map<String, double>? params,
    double? mix,
    String? effectId,
  }) async {
    await _guard('add effect', () {
      engine.applyEdit({
        'op': 'add_effect',
        'track_id': trackId,
        'type': type,
        if (index != null) 'index': index,
        if (effectId != null) 'id': effectId,
        if (params != null && params.isNotEmpty) 'params': params,
        if (mix != null) 'mix': mix,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  /// Moves an insert within its chain (R-FX-02). The engine supports
  /// `move_effect`; until now nothing called it.
  Future<void> moveEffect(
    String trackId,
    String effectId,
    int toIndex,
  ) async {
    await _guard('move effect', () {
      engine.applyEdit({
        'op': 'move_effect',
        'track_id': trackId,
        'effect_id': effectId,
        'index': toIndex,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  /// Resets one parameter to the engine's own default (R-FX-05).
  ///
  /// The default is read from the effect's parameters rather than assumed to be
  /// zero, because several are genuinely non-zero (EQ frequencies, compressor
  /// ratio).
  Future<void> resetEffectParam(
    String trackId,
    String effectId,
    String paramId,
  ) async {
    final track = _project?.trackById(trackId);
    final effect = track?.effects.where((e) => e.id == effectId).firstOrNull;
    final param = effect?.params.where((p) => p.id == paramId).firstOrNull;
    if (param == null) return;
    await setEffectParam(
      trackId,
      effectId,
      paramId,
      param.defaultValue,
      group: false,
    );
  }

  // ------------------------------------------------------------------ sends

  /// Adds a send to an aux bus. The engine rejects the master and duplicates,
  /// so the message it returns is surfaced rather than swallowed.
  Future<bool> addSend(String trackId, String busId, {double levelDb = -6}) async {
    var ok = false;
    await _guard('add send', () {
      // applyEdit throws on a rejected op and returns the new document on
      // success, so reaching the next line means the send was created.
      _project = engine.applyEdit({
        'op': 'add_send',
        'track_id': trackId,
        'bus_id': busId,
        'level_db': levelDb,
      });
      ok = true;
    });
    if (ok) scheduleAutosave();
    return ok;
  }

  Future<void> setSendLevel(String trackId, String busId, double levelDb) async {
    await _guard('send level', () {
      engine.beginGroup('Send level');
      engine.applyEdit({
        'op': 'update_send',
        'track_id': trackId,
        'bus_id': busId,
        'level_db': _round(levelDb, 2),
      });
      engine.endGroup();
      _project = engine.project();
    }, quiet: true);
  }

  Future<void> toggleSend(String trackId, String busId, bool enabled) async {
    await _guard('toggle send', () {
      engine.applyEdit({
        'op': 'update_send',
        'track_id': trackId,
        'bus_id': busId,
        'enabled': enabled,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  Future<void> removeSend(String trackId, String busId) async {
    await _guard('remove send', () {
      engine.applyEdit({
        'op': 'remove_send',
        'track_id': trackId,
        'bus_id': busId,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  /// Routes a track's output to an aux bus, or back to the master when
  /// [busId] is empty.
  Future<void> setTrackOutput(String trackId, String busId) async {
    await _guard('route track', () {
      engine.applyEdit({
        'op': 'update_track',
        'track_id': trackId,
        'output_bus_id': busId,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  /// Creates an aux bus and returns its id, so the UI can immediately send to
  /// it instead of guessing a identifier.
  Future<String?> addBus(String name) async {
    String? created;
    await _guard('add bus', () {
      final existing = _project?.buses.map((b) => b.id).toSet() ?? {};
      var n = _project?.buses.length ?? 1;
      String id;
      do {
        id = 'bus_${n++}';
      } while (existing.contains(id));
      _project = engine.applyEdit({'op': 'add_bus', 'id': id, 'name': name});
      created = id;
    });
    if (created != null) scheduleAutosave();
    return created;
  }

  Future<void> removeEffect(String trackId, String effectId) async {
    await _guard('remove effect', () {
      engine.applyEdit({
        'op': 'remove_effect',
        'track_id': trackId,
        'effect_id': effectId,
      });
      _project = engine.project();
    });
    scheduleAutosave();
  }

  Future<void> toggleEffect(
    String trackId,
    String effectId,
    bool enabled,
  ) async {
    await _guard('effect', () {
      engine.applyEdit({
        'op': 'update_effect',
        'track_id': trackId,
        'effect_id': effectId,
        'enabled': enabled,
      });
      _project = engine.project();
    }, quiet: true);
  }

  Future<void> setEffectParam(
    String trackId,
    String effectId,
    String paramId,
    double value, {
    bool group = true,
  }) async {
    await _guard('effect param', () {
      if (group) engine.beginGroup('Effect parameter');
      engine.applyEdit({
        'op': 'update_effect',
        'track_id': trackId,
        'effect_id': effectId,
        'params': {paramId: _round(value, 2)},
      });
      if (group) engine.endGroup();
      _project = engine.project();
    }, quiet: true);
  }

  // ---------------------------------------------------------- automation
  Future<void> setAutomationPoint({
    required String trackId,
    required String target,
    required int timeSamples,
    required double value,
    // CurveShape: 0 linear, 1 exponential, 2 hold, 3 S-curve (R-AUT-03). An
    // existing point keeps its shape unless one is given, so dragging a point
    // does not silently reset the segment's interpolation.
    int? curve,
    String effectId = '',
    String parameterId = '',
  }) async {
    await _guard('automation', () {
      engine.applyEdit({
        'op': 'set_automation',
        'track_id': trackId,
        'target': target,
        'action': 'set_point',
        'time': timeSamples,
        'value': value,
        if (curve != null) 'curve': curve,
        if (effectId.isNotEmpty) 'effect_id': effectId,
        if (parameterId.isNotEmpty) 'parameter_id': parameterId,
      });
      _project = engine.project();
    }, quiet: true);
  }

  /// Removes one point (R-AUT-02). The engine reports a missing point as an
  /// error rather than silently succeeding, so a stale tap does not look like
  /// it worked.
  Future<void> removeAutomationPoint({
    required String trackId,
    required String target,
    required int timeSamples,
  }) async {
    await _guard('automation', () {
      engine.applyEdit({
        'op': 'set_automation',
        'track_id': trackId,
        'target': target,
        'action': 'remove_point',
        'time': timeSamples,
      });
      _project = engine.project();
    }, quiet: true);
  }

  /// Turns a whole lane on or off (R-AUT-01). A disabled lane holds no value, so
  /// the parameter behaves as if unautomated.
  Future<void> setAutomationLaneEnabled({
    required String trackId,
    required String target,
    required bool enabled,
  }) async {
    await _guard('automation', () {
      engine.applyEdit({
        'op': 'set_automation',
        'track_id': trackId,
        'target': target,
        'action': 'set_enabled',
        'enabled': enabled,
      });
      _project = engine.project();
    }, quiet: true);
  }

  /// Replaces every point of a lane in one edit (R-AUT-02). Used by the shape
  /// tool: changing the interpolation of a whole lane is one undo, not one per
  /// point.
  Future<void> replaceAutomationPoints({
    required String trackId,
    required String target,
    required List<Map<String, num>> points,
  }) async {
    await _guard('automation', () {
      engine.applyEdit({
        'op': 'set_automation',
        'track_id': trackId,
        'target': target,
        'action': 'replace_points',
        'points': points,
      });
      _project = engine.project();
    }, quiet: true);
  }

  // ------------------------------------------------------------- settings
  Future<void> updateSettings(Map<String, dynamic> settings) async {
    await _guard('settings', () {
      engine.applyEdit({'op': 'update_settings', 'settings': settings});
      _project = engine.project();
    });
    // A changed autosave interval must take effect now, not at next launch.
    if (settings.containsKey('autosave_seconds')) rescheduleAutosave();
    scheduleAutosave();
  }

  // ----------------------------------------------------------- undo/redo
  /// Returns whether anything was actually undone, so callers (media preview,
  /// for one) can tell the user when the document could not be restored.
  Future<bool> undo() async {
    var changed = false;
    await _guard('undo', () {
      if (engine.undo()) {
        _project = engine.project();
        changed = true;
      }
      _refreshHistoryFlags();
    });
    return changed;
  }

  Future<bool> redo() async {
    var changed = false;
    await _guard('redo', () {
      if (engine.redo()) {
        _project = engine.project();
        changed = true;
      }
      _refreshHistoryFlags();
    });
    return changed;
  }

  void _refreshHistoryFlags() {
    final engine = _engine;
    if (engine == null) return;
    _undoAvailable = engine.canUndo;
    _redoAvailable = engine.canRedo;
  }

  // -------------------------------------------------------------- project
  Future<void> newProject({String name = 'Untitled Session'}) async {
    await _run('new project', () async {
      engine.resetProject();
      engine.applyEdit({'op': 'rename_project', 'name': name});
      _project = engine.project();
      _selection = null;
      _timelineBanner = 'New session created';
      _refreshHistoryFlags();
    });
  }

  /// Saves the project atomically.
  ///
  /// Returns the written file, or null when the write failed (in which case the
  /// previous file on disk is intact and the banner says so). Callers must not
  /// assume success.
  Future<File?> saveProjectToDisk({String? path}) async {
    final dir = await getApplicationDocumentsDirectory();
    final safeName = (_project?.name ?? 'session').replaceAll(
      RegExp(r'[^A-Za-z0-9 _-]'),
      '',
    );
    final file = File(
      path ??
          '${dir.path}/${safeName.trim().isEmpty ? 'session' : safeName}'
              '.dhwproject',
    );

    final result = await AtomicFile.writeString(
      file,
      engine.saveProject(pretty: true),
      keepBackup: true,
    );

    if (!result.ok) {
      _timelineBanner = 'Save failed: ${_short(result.error ?? 'unknown')}';
      notifyListeners();
      return null;
    }
    _projectFile = file;
    await _repository.recordOpen(file);
    _timelineBanner = 'Saved ${file.uri.pathSegments.last}';
    notifyListeners();
    return file;
  }

  /// Autosaves the live document to the crash-recovery location.
  ///
  /// This is what makes R-PROJ-04 real: on the next cold start the repository
  /// can hand this back, whether or not the user ever pressed Save.
  Future<File?> autosave() async {
    final engine = _engine;
    if (engine == null) return null;
    try {
      final project = _project;
      final ok = await _repository.writeResume(
        engine.saveProject(pretty: true),
        projectId: project?.id ?? '',
        name: project?.name ?? 'Untitled Session',
        sourcePath: _projectFile?.path ?? '',
      );
      if (!ok) {
        _timelineBanner = 'Autosave failed';
        notifyListeners();
        return null;
      }
      _lastAutosave = DateTime.now();
      return await _repository.resumeFile();
    } catch (error) {
      _timelineBanner = 'Autosave failed: ${_short(error)}';
      notifyListeners();
      return null;
    }
  }

  /// Debounced autosave for use on every document mutation. A burst of fader
  /// moves must not turn into a burst of disk writes.
  void scheduleAutosave({Duration delay = const Duration(seconds: 2)}) {
    _autosaveDebounce?.cancel();
    _autosaveDebounce = Timer(delay, () {
      autosave();
    });
  }

  DateTime? get lastAutosave => _lastAutosave;

  /// Short-term loudness of the master as measured by the engine (LUFS).
  ///
  /// Read straight from the meter snapshot; when the engine reports its floor
  /// there is no meaningful reading and null is returned rather than a number
  /// that looks like a measurement.
  double? get masterLufs {
    final value = _meters.masterLufs;
    if (!value.isFinite || value <= -69.0) return null;
    return value;
  }

  // ------------------------------------------------------------- recording

  RecordingService? _recorder;

  /// The recording service, created on first use because it needs the engine.
  RecordingService get recorder =>
      _recorder ??= RecordingService(engine: engine);

  RecordingState get recordingState =>
      _recorder?.state ?? RecordingState.idle;

  bool get isRecording => recordingState == RecordingState.recording;

  // ------------------------------------------------------- input (R-REC-03)

  /// The microphones available, for the input selector.
  Future<List<InputDevice>> listRecordingInputs() => recorder.listInputs();

  /// The input the user chose for this session, and whether their choice is
  /// still present.
  InputDevice? get selectedInput => _selectedInput;
  InputDevice? _selectedInput;

  /// Chooses the recording input. Returns false when the device has gone, so the
  /// UI can say so instead of the next take silently using another microphone.
  Future<bool> selectRecordingInput(InputDevice device) async {
    final ok = await recorder.selectInput(device);
    if (ok) {
      _selectedInput = device;
      notifyListeners();
    }
    return ok;
  }

  /// Monitoring, as a real engine route rather than a document flag.
  ///
  /// Monitoring is only offered when the engine can actually do it — see
  /// [monitorAvailable]. This getter reports what is *on*, not what is stored.
  bool get monitorEnabled => _monitorEnabled;
  bool _monitorEnabled = false;

  /// Whether monitoring can do anything right now. A control that cannot act
  /// must not be offered (R-REC-06), so the UI hides the switch when this is
  /// false instead of showing one that does nothing.
  bool get monitorAvailable {
    try {
      // The route exists when the engine is alive; the engine sets it. A host
      // test with no engine is honestly unavailable.
      engine.captureState();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Turns monitoring on or off, with the engine's answer as the result.
  ///
  /// The state only changes when the engine accepted it: a switch that lit up
  /// after a failed call would be a lie about the output the performer hears.
  Future<bool> setMonitorEnabled(bool on) async {
    if (!monitorAvailable) return false;
    final ok = engine.setMonitor(enabled: on);
    if (ok) {
      _monitorEnabled = on;
      notifyListeners();
    }
    return ok;
  }

  /// Live input peak while recording, read from the engine's capture ring.
  double get inputPeakDb {
    if (!isRecording) return -120.0;
    try {
      return engine.captureState().peakDb;
    } catch (_) {
      return -120.0;
    }
  }

  /// Frames captured in the current take, for the running duration display.
  int get recordedFrames {
    if (!isRecording) return 0;
    try {
      return engine.captureState().framesCaptured;
    } catch (_) {
      return 0;
    }
  }

  String? get recordingError => _recordingError;
  String? _recordingError;

  /// Arms and starts a take at the playhead on the armed track.
  ///
  /// Returns false with a stated reason when the microphone cannot be opened;
  /// the record button must never light up without audio actually flowing.
  Future<bool> startRecording({String? trackId}) async {
    _recordingError = null;
    final target = trackId ??
        (_project?.tracks.where((t) => t.armed).firstOrNull?.id) ??
        _project?.tracks.firstOrNull?.id;
    if (target == null) {
      _recordingError = 'There is no track to record onto.';
      notifyListeners();
      return false;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/recordings');
    try {
      await recorder.start(
        directory: dir,
        startSamples: transport.positionSamples,
        sampleRate: _project?.settings.sampleRate ?? 48000,
      );
      _recordingTrackId = target;
      // applyEdit is synchronous; awaiting it only hid that from the analyzer.
      engine.applyEdit({
        'op': 'update_track',
        'track_id': target,
        'armed': true,
      });
    } on RecordingFailure catch (failure) {
      _recordingError = failure.message;
      notifyListeners();
      return false;
    } catch (error) {
      _recordingError = 'Recording could not start: $error';
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  String? _recordingTrackId;

  /// Stops the take and places it on the timeline as a real clip.
  Future<bool> stopRecording() async {
    if (!isRecording) return false;
    _recordingError = null;
    File? file;
    try {
      file = await recorder.stop();
    } on RecordingFailure catch (failure) {
      _recordingError = failure.message;
      notifyListeners();
      return false;
    }
    if (file == null) return false;

    final trackId = _recordingTrackId;
    try {
      final asset = await importMedia(file.path);
      if (asset == null) {
        _recordingError = 'The take was written but could not be imported.';
        notifyListeners();
        return false;
      }
      if (recorder.clockMismatch) {
        // Say it plainly. The take is fine, but it was recorded at a different
        // rate than the project and has been converted, so nobody is surprised
        // by a sample-rate change they were not told about (R-REC-04).
        _timelineBanner = 'Take recorded at ${recorder.grantedRate} Hz '
            '(device rate) and converted to the project rate.';
      }
      if (trackId != null) {
        await addClipFromAsset(asset.id, recorder.startedAtSamples);
      }
    } catch (error) {
      _recordingError = 'The take could not be placed on the timeline: $error';
      notifyListeners();
      return false;
    }
    _recordingTrackId = null;
    scheduleAutosave();
    notifyListeners();
    return true;
  }

  Future<void> abortRecording() async {
    await _recorder?.abort();
    _recordingTrackId = null;
    notifyListeners();
  }

  /// Clears peak/RMS, peak hold and the clip latch.
  ///
  /// Routed to the engine rather than to local state: the latch is held in the
  /// engine, so a UI-only clear would reappear on the next snapshot.
  Future<void> resetMeters() async {
    await _guard('meter reset', () {
      engine.resetMeters();
      _meters = engine.meters();
    });
    notifyListeners();
  }

  /// The aux buses a track may route to (the master is implicit).
  List<BusModel> get routableBuses =>
      _project?.buses.where((b) => !b.isMaster).toList() ?? const [];

  /// Offers the crash copy found at boot. Null means the last run was clean.
  Future<RecoveryCandidate?> findRecovery() => _repository.findRecovery();

  /// Interrupted takes left behind by a crash during recording (R-REC-05).
  ///
  /// The engine deliberately leaves `<take>.part` on disk when a take is
  /// abandoned, because the audio is worth more than the tidiness; before this,
  /// nothing ever looked for those files, so the audio was unreachable.
  Future<List<RecoverableTake>> findRecoverableTakes() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final scanner = RecordingRecovery(
        directory: Directory('${docs.path}/recordings'),
      );
      return await scanner.findTakes();
    } catch (_) {
      // A recovery scan must never be able to stop the app opening.
      return const [];
    }
  }

  /// Copies an interrupted take to a clean `.wav` and imports it, so it becomes
  /// a real asset in the browser rather than a file on disk.
  Future<bool> recoverTake(RecoverableTake take) async {
    final docs = await getApplicationDocumentsDirectory();
    final scanner = RecordingRecovery(
      directory: Directory('${docs.path}/recordings'),
    );
    final file = await scanner.recover(take);
    if (file == null) {
      _recordingError = 'The take could not be copied.';
      notifyListeners();
      return false;
    }
    final asset = await importMedia(file.path);
    if (asset == null) {
      _recordingError = 'The take was copied to ${file.path} but could not be '
          'imported.';
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  /// Deletes an interrupted take the user does not want.
  Future<bool> discardTake(RecoverableTake take) async {
    final docs = await getApplicationDocumentsDirectory();
    final scanner = RecordingRecovery(
      directory: Directory('${docs.path}/recordings'),
    );
    return scanner.discard(take);
  }

  Future<File?> acceptRecovery(RecoveryCandidate candidate) async {
    final engine = _engine;
    final file = await _repository.acceptRecovery(candidate);
    if (engine != null) {
      await openProjectFile(file);
    }
    _timelineBanner = 'Recovered to ${file.uri.pathSegments.last}';
    notifyListeners();
    return file;
  }

  Future<void> discardRecovery(RecoveryCandidate candidate) =>
      _repository.discardRecovery(candidate);

  /// Ends the session cleanly so the next launch does not offer recovery.
  Future<void> finishCleanly() async {
    _autosaveDebounce?.cancel();
    await _repository.markCleanExit();
  }

  /// The current document as JSON, for the repository/Project Browser.
  /// Returns an empty-object payload when no engine is attached so callers
  /// never have to null-check a string.
  String exportProjectJson() {
    final engine = _engine;
    if (engine == null) return '{}';
    return engine.saveProject(pretty: true);
  }

  static String _describeMigrationFailure(MigrationFailure failure) {
    switch (failure) {
      case MigrationFailure.notAnObject:
        return 'the file is not a DHWONI project';
      case MigrationFailure.badVersion:
        return 'the project version is not a number';
      case MigrationFailure.fromTheFuture:
        return 'this project was saved by a newer version of DHWONI';
      case MigrationFailure.noPath:
        return 'no upgrade path exists for this project version';
    }
  }

  Future<ProjectModel?> openProjectFile(File file) async {
    ProjectModel? model;
    await _run('open ${file.uri.pathSegments.last}', () async {
      final raw = await file.readAsString();
      // Migrate before the engine sees the bytes: an old document must never
      // be handed to a reader that assumes the current schema (D4).
      final migration = ProjectMigration.migrateString(raw);
      if (!migration.ok) {
        throw StateError(_describeMigrationFailure(migration.failure!));
      }
      if (migration.migrated) {
        // Keep the pre-migration bytes: forward migration is a rewrite, and a
        // rewrite the user cannot undo is data loss.
        final backup = File('${file.path}.pre-v${migration.fromVersion}.bak');
        if (!await backup.exists()) await backup.writeAsString(raw);
      }
      model = engine.loadProject(jsonEncode(migration.json));
      _project = model;
      _projectFile = file;
      await _repository.recordOpen(file);
      _selection = null;
      _timelineBanner = 'Opened ${file.uri.pathSegments.last}';
      _refreshHistoryFlags();
    });
    return model;
  }

  // --------------------------------------------------------------- render
  /// Bit depth the engine writes for a given `dwh_sample_format`.
  int _bitDepthFor(int sampleFormat) {
    switch (sampleFormat) {
      case 0: // dwhSampleFormatPcm16
        return 16;
      case 1: // dwhSampleFormatPcm24
        return 24;
      case 2: // dwhSampleFormatFloat32
        return 32;
      default:
        return 24;
    }
  }

  /// Asks the platform for an export folder (R-EXP-01).
  ///
  /// Returns null when the platform offers no picker — on a build without the
  /// plugin, or when the user cancels — and the caller then keeps the app's own
  /// exports folder rather than exporting somewhere unexpected. The returned
  /// path is a real directory the caller writes into; on Android it is the
  /// document tree the user granted, materialised as a writable path by the
  /// plugin.
  Future<Directory?> chooseExportDirectory() async {
    try {
      final channel = const MethodChannel('dhwoni/export');
      final path = await channel.invokeMethod<String>('chooseDirectory');
      if (path == null || path.isEmpty) return null;
      final dir = Directory(path);
      if (!await dir.exists()) return null;
      return dir;
    } on MissingPluginException {
      // Not an error on a platform that has no picker: the caller falls back and
      // says so.
      return null;
    } catch (_) {
      return null;
    }
  }

  /// What the last render actually wrote, as verified from the file itself.
  RenderVerification? get lastRenderVerification => _lastRenderVerification;
  RenderVerification? _lastRenderVerification;

  /// Renders the mix with the user's choices (R-EXP-01/03).
  ///
  /// The destination, name, rate, depth and channel count all come from
  /// [settings]; the only default that is not a user choice is the folder, and
  /// even that is reported back through `lastRenderPath` so the file is never
  /// somewhere the user cannot find.
  Future<File> renderMix({
    required String name,
    int sampleFormat = 1,
    bool dither = true,
    bool normalize = false,
    bool includeAutomation = true,
    int? sampleRate,
    int? channels,
    Directory? directory,
  }) async {
    // Only reach for the documents directory when the caller did not supply
    // one: on a host without the platform channel that call throws, and an
    // explicit destination needs no default.
    final Directory exportDir;
    if (directory != null) {
      exportDir = directory;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      exportDir = Directory('${dir.path}/exports');
    }
    if (!await exportDir.exists()) await exportDir.create(recursive: true);
    final base = name.trim().isEmpty ? 'mix' : name;
    // A chosen rate is honoured; otherwise the project's own rate is written,
    // because silently resampling on export is a decision the user did not make.
    final rate = sampleRate ?? sampleRateOfProject;
    final outChannels = channels ?? 2;
    final path = '${exportDir.path}/$base.wav';
    _renderError = null;
    _lastRenderPath = null;
    try {
      engine.startRender(
        outputPath: path,
        sampleRate: rate,
        sampleFormat: sampleFormat,
        channels: outChannels,
        dither: dither,
        includeAutomation: includeAutomation,
        normalizeToPeak: normalize,
      );
      while (true) {
        final progress = engine.renderProgress();
        _renderProgress = progress;
        notifyListeners();
        if (!progress.isRunning) {
          if (progress.isDone) {
            // Never trust the render flag alone: re-open the file and check it
            // is really what we asked for before calling it a success.
            final expectedFrames = _project?.lengthSamples ?? 0;
            final verification = engine.verifyRender(
              path: path,
              expectedRate: rate,
              // Verify against what was *asked for*. Checking a mono export
              // against a hard-coded 2 would report a correct file as broken.
              expectedChannels: outChannels,
              expectedBitDepth: _bitDepthFor(sampleFormat),
              expectedFrames: expectedFrames > 0
                  ? expectedFrames
                  : (progress.framesTotal > 0 ? progress.framesTotal : 0),
            );
            _lastRenderVerification = verification;
            if (!verification.isValid) {
              throw EngineException(
                dwhRenderFailedCode,
                'Render did not match the request: '
                    '${verification.problems.join('; ')}',
                operation: 'render',
              );
            }
            _lastRenderPath = path;
            return File(path);
          }
          throw EngineException(
            progress.isCancelled ? dwhErrCancelled : dwhRenderFailedCode,
            progress.isCancelled
                ? 'render cancelled'
                : (engine.renderLastError.isEmpty
                      ? 'Render failed'
                      : engine.renderLastError),
            operation: 'render',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } catch (error) {
      _renderError = _short(error);
      rethrow;
    } finally {
      _renderProgress = null;
      notifyListeners();
    }
  }

  RenderProgress? _renderProgress;
  String? _renderError;
  String? _lastRenderPath;

  void cancelRender() {
    _engine?.cancelRender();
  }

  static const int dwhRenderFailedCode = 4;

  // -------------------------------------------------------------- helpers
  Future<void> _guard(
    String operation,
    void Function() body, {
    bool quiet = false,
  }) async {
    if (_engine == null) return;
    if (!quiet) {
      _busy = true;
      notifyListeners();
    }
    try {
      body();
      _timelineBanner = '';
    } on EngineException catch (error) {
      _timelineBanner = '${error.operation}: ${error.message}';
    } catch (error) {
      _timelineBanner = '$operation failed: ${_short(error)}';
    } finally {
      _refreshHistoryFlags();
      if (!quiet) _busy = false;
      notifyListeners();
    }
  }

  Future<void> _run(String operation, Future<void> Function() body) async {
    _busy = true;
    notifyListeners();
    try {
      await body();
    } catch (error) {
      _timelineBanner = '$operation failed: ${_short(error)}';
    } finally {
      _refreshHistoryFlags();
      _busy = false;
      notifyListeners();
    }
  }

  static String _short(Object error) {
    if (error is EngineException) return error.message;
    final text = error.toString();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  static String _describe(Object error) => _short(error);

  static double _round(double value, int digits) {
    final factor = math.pow(10, digits).toDouble();
    return (value * factor).roundToDouble() / factor;
  }

  static String _seconds(double seconds) => '${seconds.toStringAsFixed(2)} s';

  /// SMPTE timecode from sample position, using the project frame rate.
  String timecodeFor(int samples) {
    final rate = _project?.settings.frameRate ?? 24.0;
    final offset = _project?.settings.startTimecodeSamples ?? 0;
    return formatTimecode(samples + offset, sampleRateOfProject, rate);
  }

  static String formatTimecode(int samples, int sampleRate, double frameRate) {
    final totalSeconds = samples / sampleRate;
    final frames = (totalSeconds * frameRate).floor();
    final f = frames % frameRate.round();
    final totalSecs = frames ~/ frameRate.round();
    final s = totalSecs % 60;
    final m = (totalSecs ~/ 60) % 60;
    final h = totalSecs ~/ 3600;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}:${two(f)}';
  }

  String get positionLabel => timecodeFor(_transport.positionSamples);
}

typedef EngineServiceFactory = EngineService Function();
