package com.kuhy.tunedeck

import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

/**
 * `tunedeck/diagnostics`: what the Dart error reports need from Android.
 *
 * - `info`: files dir, version, baked-in git sha, device
 * - `snapshot`: network / power state, i.e. everything that can make
 *   Android block this UID's sockets (EACCES / EPERM on connect): Doze,
 *   app standby, data saver, background restriction, a lockdown VPN
 * - `logcat`: this process's own logcat tail (apps may read their own
 *   logs), which includes the Python core's stderr tracebacks
 * - `networkBlocked`: the default network's blocked status (true / false,
 *   null = unknown); every change is also pushed to Dart as
 *   `networkBlockedChanged(Boolean?)`, so error texts have the real signal
 *   (a blocked UID usually fails DNS first, with no EACCES anywhere)
 * - `credentialLoad` / `credentialSave`: [UploadVault]
 *
 * Every probe is caught on its own: one failing field never drops the rest.
 */
object DiagnosticsChannel {
    private const val NAME = "tunedeck/diagnostics"
    private val mainThread = Handler(Looper.getMainLooper())

    /** Latest `onBlockedStatusChanged` for the default network (API 29+). */
    @Volatile private var defaultBlocked: Boolean? = null
    @Volatile private var callbackRegistered = false

    /** The latest engine's channel: where blocked-status changes are pushed. */
    @Volatile private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger, app: Context) {
        val ch = MethodChannel(messenger, NAME)
        channel = ch
        watchDefaultNetwork(app)
        ch.setMethodCallHandler { call, result ->
            val work: (() -> Any?)? = when (call.method) {
                "info" -> { -> info(app) }
                "networkBlocked" -> { -> defaultBlocked }
                "snapshot" -> { -> snapshot(app) }
                "logcat" -> { -> logcat((call.arguments as? Int) ?: 2000) }
                "credentialLoad" -> { -> UploadVault.load(app) }
                "credentialSave" -> { -> UploadVault.save(app, call.arguments as? String) }
                else -> null
            }
            if (work == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            // logcat and the Keystore block: never on the main looper.
            CoreHost.executor.execute {
                try {
                    val value = work()
                    mainThread.post { result.success(if (value is Unit) null else value) }
                } catch (e: Exception) {
                    mainThread.post { result.error("diagnostics", e.toString(), null) }
                }
            }
        }
    }

    private fun watchDefaultNetwork(app: Context) {
        if (callbackRegistered || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        try {
            val cm = app.getSystemService(ConnectivityManager::class.java)
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onBlockedStatusChanged(network: Network, blocked: Boolean) {
                    publish(blocked)
                }

                override fun onLost(network: Network) {
                    publish(null)
                }
            })
            callbackRegistered = true
        } catch (e: Exception) {
            // Missing ACCESS_NETWORK_STATE or a vendor quirk: the snapshot says so.
        }
    }

    /** Called on ConnectivityThread; channels may only be used on the main looper. */
    private fun publish(blocked: Boolean?) {
        defaultBlocked = blocked
        mainThread.post { channel?.invokeMethod("networkBlockedChanged", blocked) }
    }

    private fun info(app: Context): Map<String, Any?> {
        val pkg = app.packageManager.getPackageInfo(app.packageName, 0)
        @Suppress("DEPRECATION")
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) pkg.longVersionCode else pkg.versionCode.toLong()
        return linkedMapOf(
            "files_dir" to app.filesDir.absolutePath,
            "version_name" to pkg.versionName,
            "version_code" to code,
            "git_sha" to gitSha(app),
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "release" to Build.VERSION.RELEASE,
            "sdk_int" to Build.VERSION.SDK_INT,
            "pid" to Process.myPid(),
        )
    }

    /** The build's commit, written by the tunedeckGitShaAsset gradle task. */
    private fun gitSha(app: Context): String =
        try {
            app.assets.open("tunedeck_git_sha.txt").bufferedReader().use { it.readText().trim() }
        } catch (_: java.io.IOException) {
            "unknown"
        }

    private fun MutableMap<String, Any?>.probe(key: String, read: () -> Any?) {
        this[key] = try {
            read()
        } catch (e: Exception) {
            "error: $e"
        }
    }

    private fun transports(caps: NetworkCapabilities): List<String> = listOf(
        NetworkCapabilities.TRANSPORT_WIFI to "WIFI",
        NetworkCapabilities.TRANSPORT_CELLULAR to "CELLULAR",
        NetworkCapabilities.TRANSPORT_ETHERNET to "ETHERNET",
        NetworkCapabilities.TRANSPORT_VPN to "VPN",
        NetworkCapabilities.TRANSPORT_BLUETOOTH to "BLUETOOTH",
    ).filter { caps.hasTransport(it.first) }.map { it.second }

    private fun describe(caps: NetworkCapabilities?): Map<String, Any?>? = caps?.let {
        linkedMapOf(
            "transports" to transports(it),
            "internet" to it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET),
            "validated" to it.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            "not_metered" to it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED),
            "not_vpn" to it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN),
            "capabilities" to it.toString(),
        )
    }

    @Suppress("DEPRECATION") // allNetworks / activeNetworkInfo: still the only per-UID view
    private fun snapshot(app: Context): Map<String, Any?> {
        val out = linkedMapOf<String, Any?>()
        val cm = app.getSystemService(ConnectivityManager::class.java)
        val power = app.getSystemService(PowerManager::class.java)
        val am = app.getSystemService(ActivityManager::class.java)
        out.probe("active_network") { describe(cm.getNetworkCapabilities(cm.activeNetwork)) ?: "none" }
        out.probe("vpn_network") {
            cm.allNetworks.map { cm.getNetworkCapabilities(it) }
                .firstOrNull { it?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true }
                .let { describe(it) ?: "none" }
        }
        out.probe("active_network_info") {
            cm.activeNetworkInfo?.let { "${it.detailedState} connected=${it.isConnected}" } ?: "none"
        }
        out.probe("default_network_blocked") { defaultBlocked ?: "unknown" }
        out.probe("metered") { cm.isActiveNetworkMetered }
        out.probe("restrict_background") {
            when (cm.restrictBackgroundStatus) {
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED -> "DISABLED"
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_WHITELISTED -> "WHITELISTED"
                ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED -> "ENABLED (data saver)"
                else -> "${cm.restrictBackgroundStatus}"
            }
        }
        out.probe("device_idle") { power.isDeviceIdleMode }
        out.probe("power_save") { power.isPowerSaveMode }
        out.probe("interactive") { power.isInteractive }
        out.probe("ignoring_battery_optimizations") { power.isIgnoringBatteryOptimizations(app.packageName) }
        out.probe("background_restricted") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) am.isBackgroundRestricted else "n/a"
        }
        out.probe("importance") {
            val info = ActivityManager.RunningAppProcessInfo()
            ActivityManager.getMyMemoryState(info)
            importanceName(info.importance)
        }
        out.probe("standby_bucket") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                bucketName(app.getSystemService(UsageStatsManager::class.java).appStandbyBucket)
            } else {
                "n/a"
            }
        }
        out.probe("always_on_vpn_app") {
            Settings.Secure.getString(app.contentResolver, "always_on_vpn_app") ?: "none/unreadable"
        }
        return out
    }

    private fun importanceName(i: Int) = when (i) {
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "FOREGROUND"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE -> "FOREGROUND_SERVICE"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "VISIBLE"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_PERCEPTIBLE -> "PERCEPTIBLE"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_SERVICE -> "SERVICE"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_CACHED -> "CACHED (background)"
        ActivityManager.RunningAppProcessInfo.IMPORTANCE_GONE -> "GONE"
        else -> "$i"
    }

    private fun bucketName(b: Int) = when (b) {
        UsageStatsManager.STANDBY_BUCKET_ACTIVE -> "ACTIVE"
        UsageStatsManager.STANDBY_BUCKET_WORKING_SET -> "WORKING_SET"
        UsageStatsManager.STANDBY_BUCKET_FREQUENT -> "FREQUENT"
        UsageStatsManager.STANDBY_BUCKET_RARE -> "RARE"
        45 -> "RESTRICTED" // STANDBY_BUCKET_RESTRICTED, API 30
        else -> "$b"
    }

    /** Own-process logcat tail, oldest first. */
    private fun logcat(lines: Int): List<String> {
        val proc = ProcessBuilder(
            "logcat", "-d", "-v", "threadtime", "-t", lines.toString(), "--pid=${Process.myPid()}",
        ).redirectErrorStream(true).start()
        val out = proc.inputStream.bufferedReader().readLines()
        proc.waitFor(5, TimeUnit.SECONDS)
        return out
    }
}
