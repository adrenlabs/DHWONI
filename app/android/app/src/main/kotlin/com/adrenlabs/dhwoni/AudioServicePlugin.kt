// Copyright (c) 2026 Adren Labs. All rights reserved.
package com.adrenlabs.dhwoni

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Platform channel `dhwoni/audio`.
 *
 * Methods:
 *   attachEngine(handle)          – Dart hands over the C ABI handle
 *   start(sampleRate, blockFrames) – opens the low-latency stream
 *   stop()                        – closes it
 *   hardwareSampleRate()          – rate actually granted by the device
 *   isRunning()                   – writer thread state
 *
 * Also registers an [AudioDeviceCallback] so a route change (headphones, USB
 * interface) resets the engine's DSP tails instead of leaving stale reverb.
 */
class AudioServicePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private companion object {
        const val RECORD_PERMISSION_REQUEST = 4101
    }

    private var activity: Activity? = null

    private var channel: MethodChannel? = null
    private var audioManager: AudioManager? = null
    private var deviceCallback: AudioDeviceCallback? = null
    private var focusRequest: AudioFocusRequest? = null

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        // Loss of focus is exactly an interruption: the engine pauses, the stream
        // keeps running so the app resumes instantly when focus returns.
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> NativeAudio.onSessionInterruption(true)
            AudioManager.AUDIOFOCUS_GAIN -> NativeAudio.onSessionInterruption(false)
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "dhwoni/audio").also {
            it.setMethodCallHandler(this)
        }
        // Capture needs the context for its runtime permission check.
        NativeAudio.attachContext(binding.applicationContext)
        audioManager = binding.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        deviceCallback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                NativeAudio.onRouteChanged()
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                NativeAudio.onRouteChanged()
            }
        }.also { callback ->
            audioManager?.registerAudioDeviceCallback(callback, Handler(Looper.getMainLooper()))
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        deviceCallback?.let { audioManager?.unregisterAudioDeviceCallback(it) }
        deviceCallback = null
        abandonFocus()
        NativeAudio.stop()
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun requestFocus() {
        val manager = audioManager ?: return
        if (focusRequest != null) return
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(
                android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MOVIE)
                    .build()
            )
            .setOnAudioFocusChangeListener(focusListener)
            .setWillPauseWhenDucked(false)
            .build()
        focusRequest = request
        manager.requestAudioFocus(request)
    }

    private fun abandonFocus() {
        val manager = audioManager ?: return
        focusRequest?.let { manager.abandonAudioFocusRequest(it) }
        focusRequest = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attachEngine" -> {
                NativeAudio.setEngineHandle(call.argument<Number>("handle")?.toLong() ?: 0L)
                result.success(NativeAudio.isAvailable())
            }
            "start" -> {
                val rate = call.argument<Int>("sampleRate") ?: 48000
                val blocks = call.argument<Int>("blockFrames") ?: 256
                val channels = call.argument<Int>("channels") ?: 2
                requestFocus()
                val grantedRate = NativeAudio.start(rate, blocks, channels)
                // Return both facts so the UI can show requested vs granted.
                result.success(
                    mapOf(
                        "sampleRate" to grantedRate,
                        "requestedSampleRate" to rate,
                        "requestedFrames" to blocks,
                        "grantedFrames" to NativeAudio.grantedBufferFrames()
                    )
                )
            }
            "stop" -> {
                NativeAudio.stop()
                abandonFocus()
                result.success(null)
            }
            "hasRecordPermission" -> {
                val ctx = NativeAudio.applicationContextOrNull()
                result.success(
                    ctx != null && ContextCompat.checkSelfPermission(
                        ctx,
                        Manifest.permission.RECORD_AUDIO
                    ) == PackageManager.PERMISSION_GRANTED
                )
            }
            "requestRecordPermission" -> {
                val activity = activity
                if (activity == null) {
                    result.success(false)
                } else {
                    ActivityCompat.requestPermissions(
                        activity,
                        arrayOf(Manifest.permission.RECORD_AUDIO),
                        RECORD_PERMISSION_REQUEST
                    )
                    // The Dart side re-checks with hasRecordPermission after the
                    // user answers; returning the current state here would race
                    // the dialog.
                    result.success(true)
                }
            }
            "startCapture" -> {
                val rate = call.argument<Int>("sampleRate") ?: 48000
                val chans = call.argument<Int>("channels") ?: 2
                val granted = NativeAudio.startCapture(rate, chans)
                result.success(
                    mapOf(
                        "sampleRate" to granted,
                        "requestedSampleRate" to rate,
                        "channels" to chans,
                        "error" to if (granted == 0) NativeAudio.captureStartError else ""
                    )
                )
            }
            "stopCapture" -> {
                NativeAudio.stopCapture()
                result.success(null)
            }
            // R-REC-03: input selection.
            "listInputs" -> result.success(NativeAudio.listInputDevices())
            "selectInput" -> {
                val type = call.argument<Int>("type") ?: -1
                val address = call.argument<String>("address")
                result.success(NativeAudio.selectInputDevice(type, address))
            }
            "hardwareSampleRate" -> result.success(NativeAudio.currentSampleRate())
            "isRunning" -> result.success(NativeAudio.isRunning())
            else -> result.notImplemented()
        }
    }

    // ActivityAware: the permission dialog needs an Activity, not just a context.
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}
