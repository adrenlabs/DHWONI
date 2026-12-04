// Copyright (c) 2026 Adren Labs. All rights reserved.
package com.adrenlabs.dhwoni

import android.content.Intent
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Hosts the Flutter UI and registers [AudioServicePlugin], which owns the
 * low-latency output stream and forwards lifecycle interruptions to the engine,
 * plus [FileImportPlugin], which provides the Storage Access Framework picker
 * used by the MEDIA workspace.
 */
class MainActivity : FlutterActivity() {
    private val audioPlugin = AudioServicePlugin()
    private var filePlugin: FileImportPlugin? = null
    private var exportPlugin: ExportDirectoryPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(audioPlugin)

        val importer = FileImportPlugin(this)
        importer.attach(flutterEngine.dartExecutor.binaryMessenger)
        filePlugin = importer

        // R-EXP-01: the export destination picker.
        val exporter = ExportDirectoryPlugin(this)
        methodChannel(flutterEngine.dartExecutor.binaryMessenger, ExportDirectoryPlugin.CHANNEL)
            .setMethodCallHandler(exporter)
        exportPlugin = exporter
    }

    private fun methodChannel(
        messenger: io.flutter.plugin.common.BinaryMessenger,
        name: String
    ): io.flutter.plugin.common.MethodChannel =
        io.flutter.plugin.common.MethodChannel(messenger, name)

    /**
     * Forwards the document-picker reply to [FileImportPlugin]. FlutterActivity's
     * own onActivityResult returns Unit, so the plugin's Boolean "consumed"
     * signal is intentionally discarded.
     */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        // Unit-returning override (Activity contract); the plugin reports whether
        // it consumed the result, which we intentionally ignore here.
        filePlugin?.onActivityResult(requestCode, resultCode, data)
        exportPlugin?.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        filePlugin?.detach()
        filePlugin = null
        exportPlugin = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onPause() {
        // Android 12+ pauses the whole process; tell the engine so it stops
        // rendering instead of filling the ring with stale audio.
        NativeAudio.onSessionInterruption(true)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        NativeAudio.onSessionInterruption(false)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        NativeAudio.onRouteChanged()
    }

    override fun onDestroy() {
        NativeAudio.stop()
        super.onDestroy()
    }
}
