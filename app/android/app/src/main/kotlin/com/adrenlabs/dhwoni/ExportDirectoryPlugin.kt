// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EXP-01: a user-selectable export destination, through the Storage Access
// Framework.
//
// Exports used to land in the app's private documents directory, which no file
// manager can browse. This plugin asks the user for a folder with
// ACTION_OPEN_DOCUMENT_TREE and reports it back as a path the renderer can write
// into.
//
// Why a path and not a document URI: the engine renders to a file path through
// `fopen`, and it must not learn about content:// URIs or run an Android picker
// on its render thread. The chosen tree is therefore taken as a *persisted*
// grant and, where the platform allows it, resolved to a real filesystem path
// (the primary-storage case, which is where a user picks in practice). When it
// cannot be resolved the call fails with a stated reason rather than handing
// back a path that would not be writable.
package com.adrenlabs.dhwoni

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File

class ExportDirectoryPlugin(private val activity: Activity) :
    MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {

    companion object {
        const val CHANNEL = "dhwoni/export"
        private const val REQUEST_TREE = 4711
    }

    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "chooseDirectory" -> beginChoose(result)
            else -> result.notImplemented()
        }
    }

    private fun beginChoose(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "a folder picker is already open", null)
            return
        }
        pending = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        try {
            activity.startActivityForResult(intent, REQUEST_TREE)
        } catch (e: Exception) {
            pending = null
            result.error(
                "no_picker",
                "this device has no folder picker: ${e.message}",
                null
            )
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_TREE) return false
        val result = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            // A cancel is not an error: null tells the caller to keep its default.
            result.success(null)
            return true
        }
        val treeUri = data.data!!
        try {
            activity.contentResolver.takePersistableUriPermission(
                treeUri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
        } catch (_: SecurityException) {
            // The grant is optional; the path below still works this session.
        }
        val path = resolveToPath(treeUri)
        if (path == null) {
            result.error(
                "not_a_folder",
                "that location cannot be written by this app; choose a folder " +
                    "on internal storage",
                null
            )
            return true
        }
        Handler(Looper.getMainLooper()).post { result.success(path) }
        return true
    }

    /**
     * Resolves a document-tree URI to a filesystem path.
     *
     * Only the primary-storage form (`primary:Foo/Bar`) is supported, because
     * that is the one that maps to a path the engine can write; a tree on a
     * provider that does not expose a path returns null and the user is told
     * rather than given a path that would fail mid-render.
     */
    private fun resolveToPath(treeUri: Uri): String? {
        val docId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (_: Exception) {
            return null
        }
        val parts = docId.split(":", limit = 2)
        val volume = parts[0]
        val relative = if (parts.size > 1) parts[1] else ""
        val root: File = when (volume) {
            "primary" -> Environment.getExternalStorageDirectory()
            "home" -> Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOCUMENTS
            )
            else -> return null
        }
        val dir = if (relative.isEmpty()) root else File(root, relative)
        if (!dir.isDirectory && !dir.mkdirs()) return null
        if (!dir.canWrite()) return null
        return dir.absolutePath
    }
}
