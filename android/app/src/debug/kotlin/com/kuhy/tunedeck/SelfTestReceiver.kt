package com.kuhy.tunedeck

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.chaquo.python.Python
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * DEBUG BUILDS ONLY: lets scripts/check_android_host.sh drive the Python host
 * over adb (`am broadcast ... --es method M --es params JSON --es out NAME`).
 * The report lands in files/selftest/NAME.json, read back with `run-as`.
 *
 * With `--ez probe true` it also fetches the first KiB of the returned stream
 * URL with the returned headers: `adb shell` has no TLS client, so this is
 * how the check proves googlevideo actually serves the URL.
 *
 * With `--ez ui true` the command goes to the running Flutter UI instead
 * (SelfTestUi -> Dart `SelfTestChannel` -> the real PlayerController).
 */
class SelfTestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val method = intent.getStringExtra("method").orEmpty()
        val params = intent.getStringExtra("params") ?: "{}"
        val out = intent.getStringExtra("out") ?: method
        val probe = intent.getBooleanExtra("probe", false)
        val pending = goAsync()
        if (intent.getBooleanExtra("ui", false)) {
            SelfTestUi.invoke(app, method, params) { json ->
                write(app, out, json)
                pending.finish()
            }
            return
        }
        if (method == FAULT_TITLE_LOOKUP) {
            CoreHost.executor.execute {
                try {
                    write(app, out, faultTitleLookup(app, JSONObject(params)))
                } finally {
                    pending.finish()
                }
            }
            return
        }
        CoreHost.executor.execute {
            try {
                val result = JSONObject(CoreHost.call(app, method, params))
                val host = CoreHost.module(app)
                val warnings = host.callAttr("last_warnings").toString()
                val report = JSONObject()
                    .put("result", result)
                    .put("warnings", JSONArray(warnings))
                    .put("js_runtime", JSONObject(host.callAttr("js_runtime_status").toString()))
                if (probe && result.has("url")) report.put("probe", probe(result))
                write(app, out, report.toString())
            } finally {
                pending.finish()
            }
        }
    }

    /** `fault_title_lookup {on, tag}`: debug tunedeck_selftest.py, after the host is up. */
    private fun faultTitleLookup(app: Context, params: JSONObject): String = try {
        CoreHost.module(app)
        val state = Python.getInstance().getModule("tunedeck_selftest").callAttr(
            "title_lookup_fault",
            params.optBoolean("on"),
            params.optString("tag"),
        ).toString()
        JSONObject().put("result", JSONObject(state)).toString()
    } catch (e: Throwable) {
        val error = JSONObject().put("code", "internal").put("message", e.toString())
        JSONObject().put("result", JSONObject().put("error", error)).toString()
    }

    private fun probe(result: JSONObject): JSONObject {
        val report = JSONObject()
        try {
            val conn = URL(result.getString("url")).openConnection() as HttpURLConnection
            val headers = result.optJSONObject("headers") ?: JSONObject()
            headers.keys().forEach { conn.setRequestProperty(it, headers.getString(it)) }
            conn.setRequestProperty("Range", "bytes=0-1023")
            conn.connectTimeout = 15_000
            conn.readTimeout = 15_000
            report.put("status", conn.responseCode)
            val buffer = ByteArray(1024)
            val read = conn.inputStream.use { it.read(buffer) }
            report.put("bytes", maxOf(read, 0))
            conn.disconnect()
        } catch (e: Exception) {
            report.put("error", e.toString())
        }
        return report
    }

    fun write(context: Context, name: String, json: String) {
        val dir = File(context.filesDir, "selftest").apply { mkdirs() }
        val part = File(dir, "$name.json.part")
        part.writeText(json)
        part.renameTo(File(dir, "$name.json"))
    }

    private companion object {
        const val FAULT_TITLE_LOOKUP = "fault_title_lookup"
    }
}
