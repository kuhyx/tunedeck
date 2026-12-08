package com.kuhy.tunedeck

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * AudioServiceActivity (not FlutterActivity): audio_service keeps one cached
 * engine so the media notification and the UI share the same player.
 */
class MainActivity : AudioServiceActivity() {
    private val mainThread = Handler(Looper.getMainLooper())

    /** Ask once for all-files access: the state backup must outlive an uninstall. */
    private fun askBackupAccess() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || Environment.isExternalStorageManager()) return
        val prefs = getSharedPreferences("backup", MODE_PRIVATE)
        if (prefs.getBoolean("asked", false)) return
        prefs.edit().putBoolean("asked", true).apply()
        startActivity(
            Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")),
        )
    }

    override fun onResume() {
        super.onResume()
        if (CoreHost.needsRestartForBackup()) restartApp()
    }

    /** Fresh process => the core starts with the backup dir and restores subscriptions, queue, settings. */
    private fun restartApp() {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        startActivity(launch)
        finishAffinity()
        Process.killProcess(Process.myPid())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        askBackupAccess()
        val app = applicationContext
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Non-blocking: the UI comes up on whatever yt-dlp build is installed.
        CoreHost.onLaunch(app)
        MethodChannel(messenger, CORE_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "call") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val method = call.argument<String>("method").orEmpty()
            val params = call.argument<String>("params") ?: "{}"
            // Python never runs on the main looper: hand off, answer on main.
            CoreHost.executor.execute {
                val json = CoreHost.call(app, method, params)
                mainThread.post { result.success(json) }
            }
        }
        // Tap-to-audible records from Dart: logcat + the capped latency.jsonl.
        MethodChannel(messenger, LATENCY_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "log") {
                LatencyLog.write(app, call.arguments as? String ?: "")
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        // Error-report probes: network/power snapshot, own logcat, upload vault.
        DiagnosticsChannel.attach(messenger, app)
        // The login WebView's jar: httpOnly cookies (SAPISID, ...) are only
        // readable natively. Same Cookie-header form the core expects.
        MethodChannel(messenger, COOKIE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "cookiesFor" -> result.success(
                    CookieManager.getInstance().getCookie(call.arguments as? String ?: ""),
                )
                else -> result.notImplemented()
            }
        }
    }

    private companion object {
        const val CORE_CHANNEL = "tunedeck/core"
        const val COOKIE_CHANNEL = "tunedeck/cookies"
        const val LATENCY_CHANNEL = "tunedeck/latency"
    }
}
