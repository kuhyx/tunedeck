package com.kuhy.tunedeck

import android.content.Context
import com.chaquo.python.PyObject
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import org.json.JSONObject
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The one door into the Python host (`tunedeck_host.py`).
 *
 * Every API method goes through [call] as `(method, paramsJson) -> json`, so
 * neither this class nor the MethodChannel changes when the API grows. Calls
 * run on [executor], never on the main thread: an extraction takes seconds.
 */
object CoreHost {
    val executor: ExecutorService = Executors.newCachedThreadPool()

    @Volatile
    private var module: PyObject? = null

    @Synchronized
    fun module(context: Context): PyObject {
        module?.let { return it }
        val app = context.applicationContext
        if (!Python.isStarted()) Python.start(AndroidPlatform(app))
        val host = Python.getInstance().getModule("tunedeck_host")
        host.callAttr("init", app.filesDir.absolutePath, app.applicationInfo.nativeLibraryDir)
        module = host
        return host
    }

    /** Blocking; returns the JSON result or an `internal` error envelope. */
    fun call(context: Context, method: String, paramsJson: String): String =
        try {
            module(context).callAttr("call", method, paramsJson).toString()
        } catch (e: Throwable) {
            val error = JSONObject().put("code", "internal").put("message", e.toString())
            JSONObject().put("error", error).toString()
        }

    /** Pulls the newest yt-dlp master build in the background (app launch). */
    fun updateInBackground(context: Context) {
        val app = context.applicationContext
        executor.execute { call(app, "ytdlp_update", "{}") }
    }
}
