// Copyright (c) 2026 Adren Labs. All rights reserved.
package com.adrenlabs.dhwoni

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRouting
import android.media.AudioTrack
import android.media.MediaRecorder
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Real-time output for the Dhwoni engine.
 *
 * Layout:
 *   Dart --FFI--> dwh_process_realtime (same engine handle)
 *   AudioTrack writer thread --JNI--> nativeRenderPcm16 (same engine handle)
 *
 * The writer thread calls into the engine directly, so the audio callback never
 * waits for the Dart isolate. Dart only issues control calls (transport, edits)
 * which the engine serialises against the mixer.
 */
object NativeAudio {
    private const val TAG = "DhwoniAudio"

    @Volatile
    private var track: AudioTrack? = null
    private var writer: Thread? = null
    private val running = AtomicBoolean(false)

    @Volatile
    private var engineHandle: Long = 0

    init {
        try {
            System.loadLibrary("dhwoni_engine")
            Log.i(TAG, "engine ${nativeVersion()} loaded")
        } catch (error: UnsatisfiedLinkError) {
            Log.e(TAG, "engine library missing: ${error.message}")
        }
    }

    /** Application context, supplied once so capture can check permissions. */
    @Volatile
    private var appContext: Context? = null

    fun attachContext(context: Context) {
        appContext = context.applicationContext
    }

    /** The context captured at plugin attach, for permission checks. */
    fun applicationContextOrNull(): Context? = appContext

    /** Written by Dart once the engine exists. */
    fun setEngineHandle(handle: Long) {
        engineHandle = handle
    }

    fun isAvailable(): Boolean = engineHandle != 0L

    fun isRunning(): Boolean = running.get()

    /** Rate granted by the open stream, or 0 when the stream is closed. */
    fun currentSampleRate(): Int = track?.sampleRate ?: 0

    /**
     * Opens a low-latency stream. Returns the hardware sample rate that was
     * actually granted, which may differ from the requested one.
     */
    /**
     * Frames actually granted by the device, as reported by AudioTrack.
     *
     * R-SET-03 requires requested and granted to stay distinct: the requested
     * buffer and the buffer the device gave us are frequently different, and
     * showing only the request would misrepresent real latency.
     */
    fun grantedBufferFrames(): Int = track?.bufferSizeInFrames ?: 0

    fun start(sampleRate: Int, blockFrames: Int, channels: Int): Int {
        if (running.get()) return track?.sampleRate ?: sampleRate
        engineHandle.takeIf { it != 0L } ?: return sampleRate

        val channelMask =
            if (channels == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        val minBytes =
            AudioTrack.getMinBufferSize(sampleRate, channelMask, AudioFormat.ENCODING_PCM_16BIT)
        if (minBytes <= 0) {
            Log.w(TAG, "AudioTrack rejected ${sampleRate}Hz/$channels ch")
            return sampleRate
        }
        // Four blocks of slack: enough to absorb scheduler jitter on a phone
        // without adding audible latency (4 * 256 frames ≈ 21 ms at 48 kHz).
        val bufferBytes = maxOf(minBytes * 2, blockFrames * channels * 2 * 4)

        val newTrack = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(channelMask)
                        .build()
                )
                .setBufferSizeInBytes(bufferBytes)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                .build()
        } else {
            @Suppress("DEPRECATION")
            AudioTrack(
                AudioManager.STREAM_MUSIC,
                sampleRate,
                channelMask,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferBytes,
                AudioTrack.MODE_STREAM
            )
        }

        track = newTrack
        running.set(true)
        newTrack.play()
        writer = Thread({ writeLoop(newTrack, blockFrames, channels) }, "dhwoni-audio").also {
            it.priority = Thread.MAX_PRIORITY
            it.start()
        }
        Log.i(TAG, "stream open: ${newTrack.sampleRate} Hz, $channels ch, ${bufferBytes} B")
        return newTrack.sampleRate
    }

    fun stop() {
        running.set(false)
        writer?.join(500)
        writer = null
        track?.let {
            try {
                it.pause()
                it.flush()
            } catch (error: IllegalStateException) {
                Log.w(TAG, "flush failed: ${error.message}")
            }
            it.release()
        }
        track = null
    }

    private fun writeLoop(track: AudioTrack, blockFrames: Int, channels: Int) {
        val pcm = ShortArray(blockFrames * channels)
        val silence = ShortArray(blockFrames * channels)
        while (running.get()) {
            val handle = engineHandle
            if (handle == 0L) {
                track.write(silence, 0, silence.size)
                continue
            }
            val rc = nativeRenderPcm16(handle, pcm, blockFrames, channels)
            if (rc == 0) {
                track.write(pcm, 0, pcm.size)
            } else {
                // Engine refused the block (paused/suspended/interrupted): keep
                // the device fed with silence instead of underrunning it.
                track.write(silence, 0, silence.size)
            }
        }
    }

    /**
     * Forwards an audio-session interruption to the engine.
     *
     * The writer thread is deliberately left alone: the engine pauses and emits
     * silence while a call is in progress, and stopping the thread here would
     * leave the stream permanently unrendered after the interruption ends.
     */
    fun onSessionInterruption(began: Boolean) {
        val handle = engineHandle
        if (handle != 0L) nativeSessionInterruption(handle, began)
        Log.i(TAG, "session interruption ${if (began) "began" else "ended"}")
    }

    fun onRouteChanged() {
        val handle = engineHandle
        if (handle != 0L) nativeRouteChanged(handle)
    }

    // ---------------------------------------------------------------- capture

    private var record: AudioRecord? = null
    private var recordThread: Thread? = null
    @Volatile private var capturing = false

    /**
     * Opens the microphone and starts pushing blocks into the engine.
     *
     * Returns the granted sample rate, or 0 when capture could not start. The
     * caller learns *why* through captureStartError rather than a silent zero.
     */
    @Volatile var captureStartError: String = ""

    /**
     * R-REC-03: the input device the user chose, by the platform's stable
     * address rather than by the transient id AudioDeviceInfo hands out.
     *
     * An AudioDeviceInfo id is only valid until the device list changes — a
     * headset connected or removed renumbers everything — so storing the id
     * would point at a different microphone (or at nothing) the next time a take
     * began. The type and address together survive that.
     */
    @Volatile private var preferredInputType: Int = -1
    @Volatile private var preferredInputAddress: String? = null

    /**
     * R-REC-03: every input the platform reports, so the user can choose a
     * microphone instead of being given whichever one the OS ranked first.
     *
     * An empty list is returned rather than an exception when the context or the
     * service is unavailable: a recording screen that cannot list devices must
     * still be able to record with the default, so enumeration failure is a
     * degraded state, not an error state.
     */
    fun listInputDevices(): List<Map<String, Any>> {
        val ctx = appContext ?: return emptyList()
        val manager = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return emptyList()
        return try {
            manager.getDevices(AudioManager.GET_DEVICES_INPUTS).map { device ->
                mapOf(
                    "id" to device.id,
                    "name" to inputName(device),
                    // sampleRates/channelCounts are arrays and may be empty; a
                    // device that reports nothing is still selectable, the OS
                    // resamples.
                    "maxSampleRate" to (device.sampleRates.maxOrNull() ?: 0),
                    "channels" to (device.channelCounts.maxOrNull() ?: 0),
                    "isDefault" to (device.type == AudioDeviceInfo.TYPE_BUILTIN_MIC),
                    "type" to device.type,
                    "address" to (device.address ?: ""),
                    "selected" to isSelected(device)
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun isSelected(device: AudioDeviceInfo): Boolean {
        if (preferredInputType < 0) {
            // Nothing chosen: the platform default is what we use.
            return device.type == AudioDeviceInfo.TYPE_BUILTIN_MIC
        }
        return device.type == preferredInputType &&
            device.address == preferredInputAddress
    }

    private fun inputName(device: AudioDeviceInfo): String {
        // productName is the user-facing name on most devices but is empty on
        // some; a type name is the honest fallback.
        val product = device.productName?.toString()?.trim().orEmpty()
        if (product.isNotEmpty()) return product
        return when (device.type) {
            AudioDeviceInfo.TYPE_BUILTIN_MIC -> "Built-in microphone"
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth headset"
            AudioDeviceInfo.TYPE_BLE_HEADSET -> "Bluetooth LE headset"
            AudioDeviceInfo.TYPE_USB_DEVICE -> "USB microphone"
            AudioDeviceInfo.TYPE_USB_HEADSET -> "USB headset"
            AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Wired headset"
            else -> "Input ${device.id}"
        }
    }

    /**
     * R-REC-03: choose the input device for subsequent takes.
     *
     * Takes the device type and address, not the id, for the reason given on
     * [preferredInputType]. Type -1 clears the choice and returns to the platform
     * default.
     *
     * Returns false when the requested device is not currently present, so the
     * UI can say so rather than silently recording from a different microphone.
     */
    fun selectInputDevice(type: Int, address: String?): Boolean {
        val ctx = appContext ?: return false
        if (type < 0) {
            preferredInputType = -1
            preferredInputAddress = null
            return true
        }
        val manager = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return false
        val found = try {
            manager.getDevices(AudioManager.GET_DEVICES_INPUTS).any {
                it.type == type && it.address == address
            }
        } catch (e: Exception) {
            false
        }
        if (!found) return false
        preferredInputType = type
        preferredInputAddress = address
        // A take already running keeps its device: switching mid-take would put
        // two microphones in one file. The change applies to the next take.
        return true
    }

    fun startCapture(sampleRate: Int, channels: Int): Int {
        if (capturing) return record?.sampleRate ?: sampleRate
        val handle = engineHandle
        if (handle == 0L) {
            captureStartError = "engine is not attached"
            return 0
        }
        val context = appContext
        if (context == null) {
            captureStartError = "no application context; capture cannot check permission"
            return 0
        }
        if (ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            captureStartError = "microphone permission has not been granted"
            return 0
        }

        val channelMask =
            if (channels == 1) AudioFormat.CHANNEL_IN_MONO else AudioFormat.CHANNEL_IN_STEREO
        val minBytes = AudioRecord.getMinBufferSize(
            sampleRate,
            channelMask,
            AudioFormat.ENCODING_PCM_FLOAT
        )
        if (minBytes <= 0) {
            captureStartError = "the device refused ${sampleRate}Hz/$channels ch input"
            return 0
        }

        // R-REC-03: use the microphone the user chose. Resolved by type+address
        // each time a take starts, because the platform renumbers device ids
        // whenever the device list changes. If the chosen device has since gone
        // (a headset unplugged), capture falls back to the default rather than
        // failing: losing the take is worse than using the built-in microphone.
        val chosen: AudioDeviceInfo? =
            if (preferredInputType >= 0) {
                val manager =
                    context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                manager
                    ?.getDevices(AudioManager.GET_DEVICES_INPUTS)
                    ?.firstOrNull {
                        it.type == preferredInputType &&
                            it.address == preferredInputAddress
                    }
            } else {
                null
            }
        if (preferredInputType >= 0 && chosen == null) {
            // Say so once, but record anyway: an empty file is never better.
            Log.w(TAG, "preferred input is gone; recording from the default")
        }

        val newRecord = try {
            AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.UNPROCESSED)
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(channelMask)
                        .build()
                )
                .setBufferSizeInBytes(maxOf(minBytes * 2, blockFramesFor(sampleRate) * channels * 4 * 4))
                .build()
        } catch (e: Exception) {
            captureStartError = "cannot open the microphone: ${e.message}"
            return 0
        }

        // Choosing the input device is an AudioRouting operation on the built
        // record, not part of the builder: calling it inside `apply` resolves
        // against AudioRecord.Builder, which has no such method.
        if (chosen != null) {
            val routed = (newRecord as AudioRouting).setPreferredDevice(chosen)
            if (!routed) {
                Log.w(TAG, "could not prefer the selected input; using the default")
            }
        }

        if (newRecord.state == AudioRecord.STATE_UNINITIALIZED) {
            captureStartError = "the microphone did not initialise"
            newRecord.release()
            return 0
        }

        record = newRecord
        captureStartError = ""
        newRecord.startRecording()
        if (newRecord.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            captureStartError = "recording did not start"
            newRecord.release()
            record = null
            return 0
        }
        capturing = true
        val grantedRate = newRecord.sampleRate

        recordThread = Thread({
            val block = FloatArray(blockFramesFor(grantedRate) * channels)
            while (capturing) {
                val read = newRecord.read(block, 0, block.size, AudioRecord.READ_BLOCKING)
                if (read > 0) {
                    val h = engineHandle
                    if (h != 0L) nativeCaptureFrames(h, block, read / channels)
                } else if (read < 0) {
                    Log.w(TAG, "AudioRecord read error $read")
                    break
                }
            }
        }, "dhwoni-capture").also { it.priority = Thread.MAX_PRIORITY; it.start() }

        return grantedRate
    }

    /** Stops the record thread. The engine finalises the file separately. */
    fun stopCapture() {
        capturing = false
        recordThread?.join(500)
        recordThread = null
        record?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
            }
            it.release()
        }
        record = null
    }

    private fun blockFramesFor(sampleRate: Int): Int = if (sampleRate >= 96000) 512 else 256

    private external fun nativeCaptureFrames(handle: Long, block: FloatArray, frames: Int)

    private external fun nativeRenderPcm16(
        handle: Long,
        out: ShortArray,
        frames: Int,
        channels: Int,
    ): Int

    private external fun nativeSessionInterruption(handle: Long, began: Boolean)

    private external fun nativeRouteChanged(handle: Long)

    private external fun nativeVersion(): String
}
