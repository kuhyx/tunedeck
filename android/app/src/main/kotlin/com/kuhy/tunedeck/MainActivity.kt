package com.kuhy.tunedeck

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val mainThread = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val app = applicationContext
        // Non-blocking: the UI comes up on whatever build is installed.
        CoreHost.updateInBackground(app)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "call") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val method = call.argument<String>("method").orEmpty()
                val params = call.argument<String>("params") ?: "{}"
                CoreHost.executor.execute {
                    val json = CoreHost.call(app, method, params)
                    mainThread.post { result.success(json) }
                }
            }
    }

    private companion object {
        const val CHANNEL = "tunedeck/core"
    }
}
