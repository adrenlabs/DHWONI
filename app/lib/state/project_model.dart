// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Dart mirror of the engine's project document (engine/src/timeline/project.h).
//
// The engine owns the document; the app only needs a read model for painting.
// Everything here is derived from the JSON the engine emits, so the two can
// never disagree about ranges, ids or effect parameters.
import 'dart:convert';

class ProjectSettings {
  const ProjectSettings({
    required this.sampleRate,
    required this.bitDepth,
    required this.frameRate,
    required this.bufferFrames,
    required this.snapEnabled,
    required this.snapDivision,
    required this.bpm,
    required this.beatsPerBar,
    required this.startTimecodeSamples,
    required this.deliveryFormat,
    required this.loudnessTargetLufs,
    required this.truePeakTargetDb,
    required this.autosaveSeconds,
    required this.loopEnabled,
    required this.loopStart,
    required this.loopEnd,
  });

  factory ProjectSettings.fromJson(Map<String, dynamic> json) =>
      ProjectSettings(
        sampleRate: (json['sample_rate'] as num?)?.toInt() ?? 48000,
        bitDepth: (json['bit_depth'] as num?)?.toInt() ?? 24,
        frameRate: (json['frame_rate'] as num?)?.toDouble() ?? 24.0,
        bufferFrames: (json['buffer_frames'] as num?)?.toInt() ?? 256,
        snapEnabled: json['snap_enabled'] as bool? ?? true,
        snapDivision: (json['snap_division'] as num?)?.toInt() ?? 4,
        bpm: (json['bpm'] as num?)?.toDouble() ?? 120.0,
        beatsPerBar: (json['beats_per_bar'] as num?)?.toInt() ?? 4,
        startTimecodeSamples:
            (json['start_timecode_samples'] as num?)?.toInt() ?? 0,
        deliveryFormat: json['delivery_format'] as String? ?? 'BWF',
        loudnessTargetLufs:
            (json['loudness_target_lufs'] as num?)?.toDouble() ?? -24.0,
        truePeakTargetDb:
            (json['true_peak_target_db'] as num?)?.toDouble() ?? -2.0,
        autosaveSeconds: (json['autosave_seconds'] as num?)?.toInt() ?? 120,
        loopEnabled: json['loop_enabled'] as bool? ?? false,
        loopStart: (json['loop_start'] as num?)?.toInt() ?? 0,
        loopEnd: (json['loop_end'] as num?)?.toInt() ?? 0,
      );

  final int sampleRate;
  final int bitDepth;
  final double frameRate;
  final int bufferFrames;
  final bool snapEnabled;
  final int snapDivision;

  /// Tempo and metre: the grid `snapDivision` subdivides (R-EDT-06).
  final double bpm;
  final int beatsPerBar;

  final int startTimecodeSamples;
  final String deliveryFormat;
  final double loudnessTargetLufs;
  final double truePeakTargetDb;
  final int autosaveSeconds;
  final bool loopEnabled;
  final int loopStart;
  final int loopEnd;
}

class MediaAssetModel {
  const MediaAssetModel({
    required this.id,
    required this.name,
    required this.path,
    required this.frames,
    required this.sampleRate,
    required this.channels,
    required this.bitDepth,
    required this.durationSec,
    required this.codec,
    required this.peakDb,
    required this.rmsDb,
    required this.missing,
    required this.fileSize,
  });

  factory MediaAssetModel.fromJson(Map<String, dynamic> json) =>
      MediaAssetModel(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Media',
        path: json['path'] as String? ?? '',
        frames: (json['frames'] as num?)?.toInt() ?? 0,
        sampleRate: (json['sample_rate'] as num?)?.toInt() ?? 48000,
        channels: (json['channels'] as num?)?.toInt() ?? 2,
        bitDepth: (json['bit_depth'] as num?)?.toInt() ?? 24,
        durationSec: (json['duration_sec'] as num?)?.toDouble() ?? 0.0,
        codec: json['codec'] as String? ?? '',
        peakDb: (json['peak_db'] as num?)?.toDouble() ?? -120.0,
        rmsDb: (json['rms_db'] as num?)?.toDouble() ?? -120.0,
        missing: json['missing'] as bool? ?? false,
        fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String name;
  final String path;
  final int frames;
  final int sampleRate;
  final int channels;
  final int bitDepth;
  final double durationSec;
  final String codec;
  final double peakDb;
  final double rmsDb;
  final bool missing;
  final int fileSize;
}

class ClipModel {
  const ClipModel({
    required this.id,
    required this.assetId,
    required this.name,
    required this.start,
    required this.offset,
    required this.duration,
    required this.sourceFrames,
    required this.gainDb,
    required this.fadeInFrames,
    required this.fadeOutFrames,
    required this.muted,
  });

  factory ClipModel.fromJson(Map<String, dynamic> json) => ClipModel(
    id: json['id'] as String? ?? '',
    assetId: json['asset_id'] as String? ?? '',
    name: json['name'] as String? ?? 'Clip',
    start: (json['start'] as num?)?.toInt() ?? 0,
    offset: (json['offset'] as num?)?.toInt() ?? 0,
    duration: (json['duration'] as num?)?.toInt() ?? 0,
    sourceFrames: (json['source_frames'] as num?)?.toInt() ?? 0,
    gainDb: (json['gain_db'] as num?)?.toDouble() ?? 0.0,
    fadeInFrames: (json['fade_in'] as num?)?.toDouble() ?? 0.0,
    fadeOutFrames: (json['fade_out'] as num?)?.toDouble() ?? 0.0,
    muted: json['muted'] as bool? ?? false,
  );

  final String id;
  final String assetId;
  final String name;
  final int start;
  final int offset;
  final int duration;
  final int sourceFrames;
  final double gainDb;
  final double fadeInFrames;
  final double fadeOutFrames;
  final bool muted;

  int get end => start + duration;
}

class EffectParamModel {
  const EffectParamModel({
    required this.id,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.unit,
    required this.logarithmic,
  });

  factory EffectParamModel.fromJson(Map<String, dynamic> json) =>
      EffectParamModel(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        value: (json['value'] as num?)?.toDouble() ?? 0.0,
        min: (json['min'] as num?)?.toDouble() ?? 0.0,
        max: (json['max'] as num?)?.toDouble() ?? 1.0,
        defaultValue: (json['default'] as num?)?.toDouble() ?? 0.0,
        unit: json['unit'] as String? ?? '',
        logarithmic: json['log'] as bool? ?? false,
      );

  final String id;
  final String label;
  final double value;
  final double min;
  final double max;
  final double defaultValue;
  final String unit;
  final bool logarithmic;
}

class EffectModel {
  const EffectModel({
    required this.id,
    required this.type,
    required this.name,
    required this.enabled,
    required this.params,
  });

  factory EffectModel.fromJson(Map<String, dynamic> json) {
    final params = <EffectParamModel>[];
    final defs = json['param_defs'];
    if (defs is List) {
      for (final entry in defs) {
        if (entry is Map<String, dynamic>)
          params.add(EffectParamModel.fromJson(entry));
      }
    } else if (json['params'] is Map<String, dynamic>) {
      final values = json['params'] as Map<String, dynamic>;
      values.forEach((key, value) {
        params.add(
          EffectParamModel(
            id: key,
            label: key.toUpperCase(),
            value: (value as num).toDouble(),
            min: 0,
            max: 1,
            defaultValue: 0,
            unit: '',
            logarithmic: false,
          ),
        );
      });
    }
    return EffectModel(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'gain',
      name: json['name'] as String? ?? 'Effect',
      enabled: json['enabled'] as bool? ?? true,
      params: params,
    );
  }

  final String id;
  final String type;
  final String name;
  final bool enabled;
  final List<EffectParamModel> params;
}

class AutomationPointModel {
  const AutomationPointModel({
    required this.time,
    required this.value,
    required this.curve,
  });

  factory AutomationPointModel.fromJson(Map<String, dynamic> json) =>
      AutomationPointModel(
        time: (json['t'] as num?)?.toInt() ?? 0,
        value: (json['v'] as num?)?.toDouble() ?? 0.0,
        curve: (json['curve'] as num?)?.toInt() ?? 0,
      );

  final int time;
  final double value;
  final int curve;
}

class AutomationLaneModel {
  const AutomationLaneModel({
    required this.id,
    required this.target,
    required this.effectId,
    required this.parameterId,
    required this.enabled,
    required this.points,
  });

  factory AutomationLaneModel.fromJson(Map<String, dynamic> json) {
    final points = <AutomationPointModel>[];
    final raw = json['points'];
    if (raw is List) {
      for (final p in raw) {
        if (p is Map<String, dynamic>)
          points.add(AutomationPointModel.fromJson(p));
      }
    }
    return AutomationLaneModel(
      id: json['id'] as String? ?? '',
      target: (json['target'] as num?)?.toInt() ?? 0,
      effectId: json['effect_id'] as String? ?? '',
      parameterId: json['parameter_id'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
      points: points,
    );
  }

  final String id;
  final int target;
  final String effectId;
  final String parameterId;
  final bool enabled;
  final List<AutomationPointModel> points;

  static const int targetTrackGain = 0;
  static const int targetTrackPan = 1;
  static const int targetTrackMute = 2;
  static const int targetSendLevel = 3;
  static const int targetEffectParam = 4;

  /// Every target, in the order the engine's enum declares them, so the lane
  /// selector lists them the way the document numbers them.
  static const List<int> targets = [
    targetTrackGain,
    targetTrackPan,
    targetTrackMute,
    targetSendLevel,
    targetEffectParam,
  ];
}

/// A post-fader send from a track into an aux bus.
class SendModel {
  const SendModel({
    required this.busId,
    required this.levelDb,
    required this.enabled,
    required this.preFader,
  });

  factory SendModel.fromJson(Map<String, dynamic> json) => SendModel(
        busId: json['bus_id'] as String? ?? '',
        levelDb: (json['level_db'] as num?)?.toDouble() ?? -6.0,
        enabled: json['enabled'] as bool? ?? true,
        preFader: json['pre_fader'] as bool? ?? false,
      );

  final String busId;
  final double levelDb;
  final bool enabled;
  final bool preFader;
}

class TrackModel {
  const TrackModel({
    required this.id,
    required this.name,
    required this.kind,
    required this.colour,
    required this.gainDb,
    required this.pan,
    required this.mute,
    required this.polarity,
    required this.law,
    required this.solo,
    required this.armed,
    required this.heightPx,
    required this.order,
    required this.outputBusId,
    required this.sends,
    required this.clips,
    required this.effects,
    required this.automation,
  });

  factory TrackModel.fromJson(Map<String, dynamic> json) {
    final clips = <ClipModel>[];
    final rawClips = json['clips'];
    if (rawClips is List) {
      for (final c in rawClips) {
        if (c is Map<String, dynamic>) clips.add(ClipModel.fromJson(c));
      }
    }
    final sends = <SendModel>[];
    final rawSends = json['sends'];
    if (rawSends is List) {
      for (final sn in rawSends) {
        if (sn is Map<String, dynamic>) sends.add(SendModel.fromJson(sn));
      }
    }
    final effects = <EffectModel>[];
    final rawEffects = json['effects'];
    if (rawEffects is List) {
      for (final e in rawEffects) {
        if (e is Map<String, dynamic>) effects.add(EffectModel.fromJson(e));
      }
    }
    final automation = <AutomationLaneModel>[];
    final rawAutomation = json['automation'];
    if (rawAutomation is List) {
      for (final a in rawAutomation) {
        if (a is Map<String, dynamic>)
          automation.add(AutomationLaneModel.fromJson(a));
      }
    }
    final gainPan = json['gain_pan'] as Map<String, dynamic>? ?? const {};
    return TrackModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Track',
      kind: json['kind'] as String? ?? 'AUX',
      colour: (json['colour'] as num?)?.toInt() ?? 0xFF3B82F6,
      gainDb: (gainPan['gain_db'] as num?)?.toDouble() ?? 0.0,
      pan: (gainPan['pan'] as num?)?.toDouble() ?? 0.0,
      mute: gainPan['mute'] as bool? ?? false,
      polarity: gainPan['polarity'] as bool? ?? false,
      law: (gainPan['law'] as num?)?.toInt() ?? 2,
      solo: json['solo'] as bool? ?? false,
      armed: json['armed'] as bool? ?? false,
      heightPx: (json['height_px'] as num?)?.toInt() ?? 56,
      order: (json['order'] as num?)?.toInt() ?? 0,
      outputBusId: json['output_bus_id'] as String? ?? '',
      sends: sends,
      clips: clips,
      effects: effects,
      automation: automation,
    );
  }

  final String id;
  final String name;
  final String kind;
  final int colour;
  final double gainDb;
  final double pan;
  final bool mute;
  final bool polarity;
  final int law;
  final bool solo;
  final bool armed;
  final int heightPx;
  final int order;
  final String outputBusId;
  final List<SendModel> sends;
  final List<ClipModel> clips;
  final List<EffectModel> effects;
  final List<AutomationLaneModel> automation;

  TrackModel copyWith({
    String? name,
    double? gainDb,
    double? pan,
    bool? mute,
    bool? solo,
    bool? armed,
    int? heightPx,
  }) => TrackModel(
    id: id,
    name: name ?? this.name,
    kind: kind,
    colour: colour,
    gainDb: gainDb ?? this.gainDb,
    pan: pan ?? this.pan,
    mute: mute ?? this.mute,
    polarity: polarity,
    law: law,
    solo: solo ?? this.solo,
    armed: armed ?? this.armed,
    heightPx: heightPx ?? this.heightPx,
    order: order,
    outputBusId: outputBusId,
    sends: sends,
    clips: clips,
    effects: effects,
    automation: automation,
  );

  /// SMPTE-ish display code used on track headers ("DX", "FOL", ...).
  String get kindCode => kind;

  int get clipCount => clips.length;

  int get lengthSamples {
    var longest = 0;
    for (final clip in clips) {
      if (clip.end > longest) longest = clip.end;
    }
    return longest;
  }
}

class BusModel {
  const BusModel({
    required this.id,
    required this.name,
    required this.isMaster,
    required this.gainDb,
    required this.mute,
    required this.effects,
  });

  factory BusModel.fromJson(Map<String, dynamic> json) {
    final gainPan = json['gain_pan'] as Map<String, dynamic>? ?? const {};
    final effects = <EffectModel>[];
    final raw = json['effects'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map<String, dynamic>) effects.add(EffectModel.fromJson(e));
      }
    }
    return BusModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Bus',
      isMaster: json['is_master'] as bool? ?? false,
      gainDb: (gainPan['gain_db'] as num?)?.toDouble() ?? 0.0,
      mute: gainPan['mute'] as bool? ?? false,
      effects: effects,
    );
  }

  final String id;
  final String name;
  final bool isMaster;
  final double gainDb;
  final bool mute;
  final List<EffectModel> effects;
}

class ProjectModel {
  /// The application version this build reports. Kept as a model-level constant
  /// so the About panel never hardcodes a display string.
  static const String appVersion = '1.0.0';

  const ProjectModel({
    required this.formatVersion,
    required this.id,
    required this.name,
    required this.settings,
    required this.tracks,
    required this.buses,
    required this.assets,
  });

  factory ProjectModel.fromJson(Map<String, dynamic> json) {
    final tracks = <TrackModel>[];
    final rawTracks = json['tracks'];
    if (rawTracks is List) {
      for (final t in rawTracks) {
        if (t is Map<String, dynamic>) tracks.add(TrackModel.fromJson(t));
      }
    }
    final buses = <BusModel>[];
    final rawBuses = json['buses'];
    if (rawBuses is List) {
      for (final b in rawBuses) {
        if (b is Map<String, dynamic>) buses.add(BusModel.fromJson(b));
      }
    }
    final assets = <MediaAssetModel>[];
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final a in rawAssets) {
        if (a is Map<String, dynamic>) assets.add(MediaAssetModel.fromJson(a));
      }
    }
    return ProjectModel(
      formatVersion: (json['format_version'] as num?)?.toInt() ?? 2,
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Session',
      settings: ProjectSettings.fromJson(
        json['settings'] as Map<String, dynamic>? ?? const {},
      ),
      tracks: tracks,
      buses: buses,
      assets: assets,
    );
  }

  factory ProjectModel.fromJsonString(String source) =>
      ProjectModel.fromJson(jsonDecode(source) as Map<String, dynamic>);

  final int formatVersion;
  final String id;
  final String name;
  final ProjectSettings settings;
  final List<TrackModel> tracks;
  final List<BusModel> buses;
  final List<MediaAssetModel> assets;

  BusModel? get masterBus {
    for (final bus in buses) {
      if (bus.isMaster) return bus;
    }
    return buses.isEmpty ? null : buses.first;
  }

  TrackModel? trackById(String id) {
    for (final track in tracks) {
      if (track.id == id) return track;
    }
    return null;
  }

  MediaAssetModel? assetById(String id) {
    for (final asset in assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  ClipModel? clipById(String clipId) {
    for (final track in tracks) {
      for (final clip in track.clips) {
        if (clip.id == clipId) return clip;
      }
    }
    return null;
  }

  TrackModel? trackForClip(String clipId) {
    for (final track in tracks) {
      for (final clip in track.clips) {
        if (clip.id == clipId) return track;
      }
    }
    return null;
  }

  int get lengthSamples {
    var longest = 0;
    for (final track in tracks) {
      final length = track.lengthSamples;
      if (length > longest) longest = length;
    }
    return longest;
  }
}
