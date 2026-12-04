// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Dart side of the platform audio bridge (`dhwoni/audio`).
//
// The engine's render callback is driven from native code on both mobile
// platforms, so this class only opens and closes the stream and reports what the
// device granted us:
//
//   * Android: a Java writer thread pulls `dwh_process_realtime` over JNI and
//     writes PCM16 to AudioTrack. Dart hands over the engine handle it created.
//   * iOS: AVAudioEngine pulls an AVAudioSourceNode render block on the audio
//     thread. The *native* side owns the engine instance, so `createEngine` runs
//     first and the Dart FFI engine is not used for monitoring there.
//
// On desktop the channel is absent; [start] reports "unavailable" and the
// controller surfaces a banner instead of failing the boot.
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

class NativeAudio {
  static const MethodChannel _channel = MethodChannel('dhwoni/audio');

  bool _attached = false;
  int _hardwareRate = 0;
  int _requestedRate = 0;
  int _requestedFrames = 0;
  int _grantedFrames = 0;

  bool get isAvailable => _attached;
  int get hardwareRate => _hardwareRate;

  /// What we asked for, kept separate from what we got (R-SET-03).
  int get requestedRate => _requestedRate;
  int get requestedFrames => _requestedFrames;

  /// Frames per buffer the device actually granted; 0 when unknown or when no
  /// stream is open. Never a guess — an unknown value stays 0.
  int get grantedFrames => _grantedFrames;

  /// True when the platform layer owns the engine instance (iOS).
  static bool get platformOwnsEngine => Platform.isIOS;

  /// Creates the engine inside the platform audio layer.
  ///
  /// Only meaningful on iOS, where the render block needs an engine that lives
  /// for as long as the AVAudioEngine. Returns true when the platform created one.
  Future<bool> createEngine({required int sampleRate, required int blockFrames}) async {
    if (!Platform.isIOS) return false;
    try {
      return await _channel.invokeMethod<bool>('createEngine', {
            'sampleRate': sampleRate,
            'blockFrames': blockFrames,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Hands an engine handle to the platform layer (Android writer thread).
  Future<void> attachEngine(Pointer<Void> handle) async {
    try {
      final ok = await _channel.invokeMethod<bool>('attachEngine', {
        'handle': handle.address,
      });
      _attached = ok ?? false;
    } on MissingPluginException {
      _attached = false;
    }
  }

  /// Opens the output stream. Returns the granted hardware sample rate.
  ///
  /// The platform reports the granted rate *and* the granted buffer together.
  /// An older platform bridge that still returns a bare int is accepted, in
  /// which case the granted buffer stays unknown (0) rather than being filled
  /// in with the requested value — that would erase the distinction the
  /// requirements care about.
  Future<int> start({
    required int sampleRate,
    required int blockFrames,
    int channels = 2,
  }) async {
    _requestedRate = sampleRate;
    _requestedFrames = blockFrames;
    try {
      final result = await _channel.invokeMethod<dynamic>('start', {
        'sampleRate': sampleRate,
        'blockFrames': blockFrames,
        'channels': channels,
      });
      if (result is Map) {
        _hardwareRate = (result['sampleRate'] as num?)?.toInt() ?? sampleRate;
        _grantedFrames = (result['grantedFrames'] as num?)?.toInt() ?? 0;
      } else if (result is int) {
        _hardwareRate = result;
        _grantedFrames = 0;
      } else {
        _hardwareRate = sampleRate;
        _grantedFrames = 0;
      }
      return _hardwareRate;
    } on MissingPluginException {
      _hardwareRate = 0;
      _grantedFrames = 0;
      throw StateError('no platform audio bridge on this platform');
    } on PlatformException catch (error) {
      _hardwareRate = 0;
      _grantedFrames = 0;
      throw StateError('audio start failed: ${error.message}');
    }
  }

  Future<void> stop() async {
    _grantedFrames = 0;
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Nothing to stop.
    }
  }

  Future<bool> isRunning() async {
    try {
      return await _channel.invokeMethod<bool>('isRunning') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
