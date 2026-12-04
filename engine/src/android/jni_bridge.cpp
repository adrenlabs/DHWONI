// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Android JNI bridge. Compiled into libdhwoni_engine.so so that the platform
// audio writer thread can render straight into a PCM buffer without a trip
// through the Dart isolate.
//
// Contract:
//   * Java owns the AudioTrack and its writer thread.
//   * Dart creates the engine through the C ABI and hands the pointer to Java as
//     a jlong; both sides then address the same engine instance.
//   * Only render_pcm16 crosses the JNI boundary in steady state; every other
//     control call goes through Dart's FFI bindings.
#if defined(__ANDROID__)
#include <jni.h>

#include <cstring>
#include <vector>

#include "dhwoni/dhwoni.h"

namespace {

constexpr int kScratchFrames = 4096;

thread_local std::vector<float> g_scratch;

inline dwh_engine* as_engine(jlong handle) {
  return reinterpret_cast<dwh_engine*>(static_cast<intptr_t>(handle));
}

}  // namespace

extern "C" {

/// int nativeRenderPcm16(long handle, short[] out, int frames, int channels)
JNIEXPORT jint JNICALL
Java_com_adrenlabs_dhwoni_NativeAudio_nativeRenderPcm16(JNIEnv* env, jclass, jlong handle,
                                                       jshortArray out, jint frames,
                                                       jint channels) {
  dwh_engine* engine = as_engine(handle);
  if (engine == nullptr || out == nullptr || frames <= 0 || channels <= 0) {
    return DWH_ERR_INVALID_ARGUMENT;
  }
  const int limit = frames > kScratchFrames ? kScratchFrames : frames;
  const size_t samples = static_cast<size_t>(limit) * static_cast<size_t>(channels);
  if (g_scratch.size() < samples) g_scratch.resize(samples);

  const int rc = dwh_process_realtime(engine, g_scratch.data(), limit, channels);
  if (rc != DWH_OK) {
    return rc;
  }
  // Convert float -> signed 16-bit with a symmetric scale, clipping at full
  // scale. AudioTrack consumes PCM16 here because it is the lowest-latency
  // format every device guarantees.
  jshort local[kScratchFrames * 2];
  const int n = static_cast<int>(samples);
  for (int i = 0; i < n; ++i) {
    float v = g_scratch[static_cast<size_t>(i)];
    if (v > 1.0f) v = 1.0f;
    if (v < -1.0f) v = -1.0f;
    local[i] = static_cast<jshort>(v * 32767.0f);
  }
  env->SetShortArrayRegion(out, 0, n, local);
  return DWH_OK;
}

/// void nativeSessionInterruption(long handle, boolean began)
JNIEXPORT void JNICALL
Java_com_adrenlabs_dhwoni_NativeAudio_nativeSessionInterruption(JNIEnv*, jclass, jlong handle,
                                                               jboolean began) {
  dwh_engine* engine = as_engine(handle);
  if (engine == nullptr) return;
  dwh_session_interruption(engine, began ? 1 : 0);
}

/// void nativeRouteChanged(long handle)
JNIEXPORT void JNICALL
Java_com_adrenlabs_dhwoni_NativeAudio_nativeRouteChanged(JNIEnv*, jclass, jlong handle) {
  dwh_engine* engine = as_engine(handle);
  if (engine == nullptr) return;
  dwh_session_route_changed(engine);
}

/// String nativeVersion()
JNIEXPORT jstring JNICALL
Java_com_adrenlabs_dhwoni_NativeAudio_nativeVersion(JNIEnv* env, jclass) {
  return env->NewStringUTF(dwh_version_string());
}

/// void nativeCaptureFrames(long handle, float[] block, int frames)
///
/// Called from the AudioRecord thread with interleaved float samples already
/// converted on the Java side. Deliberately returns nothing and allocates
/// nothing: this is the real-time path, and a JNI exception here would kill the
/// take. Any error is reported through the capture state instead.
JNIEXPORT void JNICALL
Java_com_adrenlabs_dhwoni_NativeAudio_nativeCaptureFrames(JNIEnv* env, jclass, jlong handle,
                                                          jfloatArray block, jint frames) {
  dwh_engine* engine = as_engine(handle);
  if (engine == nullptr || block == nullptr || frames <= 0) return;
  const jsize length = env->GetArrayLength(block);
  if (length < frames) return;
  // A stack buffer sized for the largest block we ever ask AudioRecord for.
  jfloat local[kScratchFrames * 2];
  const int wanted = frames * 2 > kScratchFrames * 2 ? kScratchFrames * 2 : frames * 2;
  env->GetFloatArrayRegion(block, 0, wanted, local);
  dwh_capture_push(engine, local, wanted / 2);
}

}  // extern "C"
#endif  // __ANDROID__
