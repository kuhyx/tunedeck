package com.kuhy.tunedeck

import android.content.Context
import com.chaquo.python.PyObject
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The one door into the Python host (`tunedeck_host.py` -> `tunedeck_core`).
 *
 * Every API method goes through [call] as `(method, paramsJson) -> json`, so
 * neither this class nor the MethodChannel changes when the API grows. Calls
 * run on [executor], never on the main looper: an extraction takes seconds.
 */
object CoreHost {
    val executor: ExecutorService = Executors.newCachedThreadPool()

    @Volatile
    private var module: PyObject? = null

    @Volatile
    private var appContext: Context? = null

    /** True when the running core was started with a backup dir (restored + mirroring). */
    @Volatile
    private var backupActive = false

    /** Called by the Python host: finished, deleted and shrunk downloads, latency records. */
    object DownloadListener {
        @JvmStatic
        fun downloadFinished() {
            val app = appContext ?: return
            executor.execute { MediaStoreExport.sync(app) }
        }

        /** `delete_local` removed these private paths (JSON array); bytes freed. */
        @JvmStatic
        fun deleteExports(pathsJson: String): Long {
            val app = appContext ?: return 0
            val array = JSONArray(pathsJson)
            return MediaStoreExport.delete(app, List(array.length()) { array.getString(it) })
        }

        /** The core's shrink hook (shrink.py): re-encode [src] into [dst] as Opus; never throws. */
        @JvmStatic
        fun shrink(src: String, dst: String, bitrate: Int, sampleRate: Int, channels: Int): Boolean =
            AudioShrink.run(src, dst, bitrate, sampleRate, channels)

        /** The PC encoder (remote_shrink.py) has a file: hold the foreground service meanwhile. */
        @JvmStatic
        fun shrinkHold(on: Boolean) {
            if (on) ShrinkService.hold() else ShrinkService.release()
        }

        @JvmStatic
        fun latency(line: String) {
            val app = appContext ?: return
            LatencyLog.write(app, line)
        }
    }

    /** Survives an uninstall; null until the all-files permission is granted. */
    private fun backupDir(): String? = appContext?.let { SecretBackup.dir(it)?.absolutePath }

    /**
     * True when the core is up without a backup dir but the all-files grant exists now
     * (first launch after a reinstall: the grant is given after the core started). Only a
     * fresh core start restores the backup, so the caller restarts the process.
     */
    @Synchronized
    fun needsRestartForBackup(): Boolean =
        module != null && !backupActive && backupDir() != null

    @Synchronized
    fun module(context: Context): PyObject {
        module?.let { return it }
        val app = context.applicationContext
        appContext = app
        ShrinkService.init(app)
        if (!Python.isStarted()) Python.start(AndroidPlatform(app))
        val host = Python.getInstance().getModule("tunedeck_host")
        val backup = backupDir()
        backupActive = backup != null
        host.callAttr(
            "init",
            app.filesDir.absolutePath,
            app.applicationInfo.nativeLibraryDir,
            CookieVault.load(app),
            DownloadListener,
            backup,
        )
        module = host
        return host
    }

    /** Blocking; returns the JSON result or an `internal` error envelope. */
    fun call(context: Context, method: String, paramsJson: String): String {
        val app = context.applicationContext
        val json = try {
            module(app).callAttr("call", method, paramsJson).toString()
        } catch (e: Throwable) {
            val error = JSONObject().put("code", "internal").put("message", e.toString())
            return JSONObject().put("error", error).toString()
        }
        persistAuth(app, method, paramsJson, json)
        return json
    }

    /** Mirrors a successful login / logout into the Keystore vault. */
    private fun persistAuth(app: Context, method: String, paramsJson: String, json: String) {
        if (method != "auth_set_cookies" && method != "auth_logout") return
        if (JSONObject(json).has("error")) return
        if (method == "auth_logout") {
            CookieVault.clear(app)
            return
        }
        val cookies = JSONObject(paramsJson).optString("cookies")
        if (cookies.isNotEmpty()) CookieVault.save(app, cookies)
    }

    /**
     * Pulls the newest yt-dlp master build, exports pending downloads, then starts the
     * background pass that shrinks every download over 10 MB (shrink.py).
     */
    fun onLaunch(context: Context) {
        val app = context.applicationContext
        executor.execute {
            module(app) // state restored from the backup first
            DownloadsRestore.run(app)
            call(app, "ytdlp_update", "{}")
            MediaStoreExport.sync(app)
            call(app, "downloads_shrink", "{}")
        }
    }
}
