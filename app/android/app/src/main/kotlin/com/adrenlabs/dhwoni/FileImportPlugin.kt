// Copyright (c) 2026 Adren Labs. All rights reserved.
package com.adrenlabs.dhwoni

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest

/**
 * Platform channel `dhwoni/files`.
 *
 * Gives the MEDIA workspace a real Android Storage Access Framework picker and a
 * validated import path, without broad storage permissions.
 *
 * Methods:
 *   pickAudio()  – opens the system document picker (multi-select, audio MIME)
 *                  and returns one descriptor per accepted file:
 *                  {name, localPath, bytes, sha256, duplicate}
 *   probeLimits() – the enforced size ceiling, so the UI can explain refusals
 *
 * Design notes:
 *  - Nothing is read until the user has actually picked something (SAF grants
 *    temporary read permission for the returned URIs only).
 *  - Imported bytes are copied into an app-private `media/inbox` directory. A
 *    transient provider URI is never persisted into the project: the project only
 *    ever references the managed local copy, so a revoked or expired grant cannot
 *    silently break a saved session.
 *  - File type is validated by magic bytes via [AudioSniffer], not by extension,
 *    so a renamed .mp4 cannot reach the decoder as a "wav".
 *  - Size is bounded before reading, and the copy runs off the UI thread.
 *  - Duplicates are detected by SHA-256 of the copied bytes and reported, never
 *    silently overwritten.
 */
class FileImportPlugin(private val activity: Activity) :
    MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val CHANNEL = "dhwoni/files"
        private const val REQUEST_PICK = 0x4448 // 'DH'
        private const val MAX_BYTES = 512L * 1024L * 1024L // 512 MiB per file
    }

    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null

    /**
     * Installs the channel. The activity-result listener is supplied by
     * [com.adrenlabs.dhwoni.MainActivity], which delegates its own
     * `onActivityResult` to [onActivityResult] below.
     */
    fun attach(messenger: io.flutter.plugin.common.BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        pending?.error("detached", "Plugin detached before the picker returned", null)
        pending = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickAudio" -> beginPick(result)
            "probeLimits" -> result.success(mapOf("maxBytes" to MAX_BYTES))
            else -> result.notImplemented()
        }
    }

    private fun beginPick(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            // Ask the provider for durable read access; we copy immediately, so a
            // caller that never persists the grant is still correct.
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST_PICK)
        } catch (error: Exception) {
            pending = null
            result.error("no_picker", "No document provider available: ${error.message}", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK) return false
        val result = pending ?: return true
        pending = null

        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Map<String, Any?>>()) // user cancelled: not an error
            return true
        }

        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (index in 0 until clip.itemCount) uris.add(clip.getItemAt(index).uri)
        }
        data.data?.let { uris.add(it) }
        if (uris.isEmpty()) {
            result.success(emptyList<Map<String, Any?>>())
            return true
        }

        // Copying is I/O bound: keep it off the platform/main thread.
        Thread {
            try {
                val imported = uris.mapNotNull { importOne(it) }
                activity.runOnUiThread { result.success(imported) }
            } catch (error: Exception) {
                activity.runOnUiThread {
                    result.error("import_failed", error.message ?: "import failed", null)
                }
            }
        }.start()
        return true
    }

    /** Copies one URI into app-private storage and describes the result. */
    private fun importOne(uri: Uri): Map<String, Any?>? {
        val resolver = activity.contentResolver
        val displayName = queryName(uri) ?: "imported_${System.currentTimeMillis()}.bin"

        // Bound the size before transferring anything.
        val declared = querySize(uri)
        if (declared != null && declared > MAX_BYTES) {
            return refusal(displayName, "file is larger than 512 MiB")
        }

        val inbox = File(activity.filesDir, "media/inbox").apply { mkdirs() }
        val safeName = sanitize(displayName)
        val staged = File(inbox, ".incoming_${System.currentTimeMillis()}_$safeName")

        val digest = MessageDigest.getInstance("SHA-256")
        var total = 0L
        resolver.openInputStream(uri)?.use { input ->
            FileOutputStream(staged).use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    total += read
                    if (total > MAX_BYTES) {
                        staged.delete()
                        return refusal(displayName, "file exceeds 512 MiB")
                    }
                    digest.update(buffer, 0, read)
                    output.write(buffer, 0, read)
                }
            }
        } ?: return refusal(displayName, "provider returned no data")

        if (total == 0L) {
            staged.delete()
            return refusal(displayName, "file is empty")
        }

        // Content sniffing, not extension: reject anything the engine cannot decode.
        val kind = AudioSniffer.sniff(staged)
        if (kind == null) {
            staged.delete()
            return refusal(displayName, "not a WAV, AIFF, FLAC or MP3 file")
        }

        val sha = digest.digest().joinToString("") { "%02x".format(it) }
        val destination = uniqueDestination(inbox, safeName)
        val duplicate = sha in existingHashes(inbox, destination)

        if (!staged.renameTo(destination)) {
            staged.copyTo(destination, overwrite = true)
            staged.delete()
        }

        return mapOf(
            "name" to destination.name,
            "localPath" to destination.absolutePath,
            "bytes" to total,
            "sha256" to sha,
            "container" to kind,
            "duplicate" to duplicate,
        )
    }

    private fun refusal(name: String, reason: String): Map<String, Any?> =
        mapOf("name" to name, "rejected" to reason)

    private fun queryName(uri: Uri): String? =
        query(uri, OpenableColumns.DISPLAY_NAME)?.let { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) cursor.getString(index) else null
            } else null
        }

    private fun querySize(uri: Uri): Long? =
        query(uri, OpenableColumns.SIZE)?.let { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (index >= 0 && !cursor.isNull(index)) cursor.getLong(index) else null
            } else null
        }

    private fun query(uri: Uri, column: String): Cursor? = try {
        activity.contentResolver.query(uri, arrayOf(column), null, null, null)
    } catch (error: Exception) {
        null
    }

    /** Keeps the name readable but strips path separators and control characters. */
    private fun sanitize(name: String): String {
        val cleaned = name.replace(Regex("[/\\\\\\u0000-\\u001f]"), "_").trim()
        return if (cleaned.isEmpty()) "imported.bin" else cleaned.take(120)
    }

    private fun uniqueDestination(dir: File, name: String): File {
        var candidate = File(dir, name)
        if (!candidate.exists()) return candidate
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var copy = 2
        while (candidate.exists()) {
            candidate = File(dir, "$stem ($copy)$ext")
            copy++
        }
        return candidate
    }

    private fun existingHashes(dir: File, exclude: File): Set<String> =
        dir.listFiles()?.filter { it.isFile && it != exclude }
            ?.mapNotNull { file ->
                try {
                    MessageDigest.getInstance("SHA-256").let { md ->
                        file.inputStream().use { input ->
                            val buffer = ByteArray(64 * 1024)
                            while (true) {
                                val read = input.read(buffer)
                                if (read <= 0) break
                                md.update(buffer, 0, read)
                            }
                        }
                        md.digest().joinToString("") { "%02x".format(it) }
                    }
                } catch (error: Exception) {
                    null
                }
            }?.toSet() ?: emptySet()
}

/**
 * Identifies an audio container from its leading bytes.
 *
 * This deliberately mirrors what the C++ decoder actually accepts. Advertising a
 * format that the engine then refuses is exactly the "fake feature" the release
 * requirements forbid, so AAC/M4A is rejected here rather than imported and
 * failing later.
 */
object AudioSniffer {
    fun sniff(file: File): String? {
        val header = ByteArray(12)
        val read = file.inputStream().use { it.read(header) }
        if (read < 4) return null
        fun ascii(from: Int, to: Int) = String(header, from, to - from, Charsets.US_ASCII)

        // RIFF/WAVE and RF64/WAVE
        if (read >= 12 && (ascii(0, 4) == "RIFF" || ascii(0, 4) == "RF64") && ascii(8, 12) == "WAVE") {
            return "wav"
        }
        // FLAC
        if (ascii(0, 4) == "fLaC") return "flac"
        // AIFF / AIFC
        if (read >= 12 && ascii(0, 4) == "FORM" &&
            (ascii(8, 12) == "AIFF" || ascii(8, 12) == "AIFC")
        ) {
            return "aiff"
        }
        // MP3: ID3 tag, or a bare MPEG frame sync (0xFFE)
        if (ascii(0, 3) == "ID3") return "mp3"
        if (read >= 2) {
            val b0 = header[0].toInt() and 0xFF
            val b1 = header[1].toInt() and 0xFF
            if (b0 == 0xFF && (b1 and 0xE0) == 0xE0) return "mp3"
        }
        // AAC/ADTS is intentionally not returned: the v1.0.0 native decoder has no
        // AAC path, so importing it would only fail later.
        return null
    }
}
