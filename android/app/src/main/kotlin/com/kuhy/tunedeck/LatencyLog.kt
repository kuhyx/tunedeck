package com.kuhy.tunedeck

import android.content.Context
import android.util.Log
import java.io.File

/**
 * Tap-to-audible records from Dart (`tunedeck/latency`) and extraction
 * timings from the Python core: one JSON object per line, written to logcat
 * (tag [TAG]) and appended to `latency.jsonl`, trimmed to the newest [KEEP]
 * lines once it passes [MAX] so the file stays small for good.
 *
 * Two copies: the private `files/` one (`adb run-as`, debug builds) and the
 * app-specific external one, which `adb pull` / `adb exec-out cat` can read
 * from a release build too (`/sdcard/Android/data/<pkg>/files/`).
 * `scripts/latency_report.sh` tries both.
 */
object LatencyLog {
    const val TAG = "tunedeck.latency"
    const val FILE = "latency.jsonl"
    private const val MAX = 2000
    private const val KEEP = 1000
    private val counts = HashMap<String, Int>()

    @Synchronized
    fun write(context: Context, line: String) {
        Log.i(TAG, line)
        append(File(context.filesDir, FILE), line)
        context.getExternalFilesDir(null)?.let { append(File(it, FILE), line) }
    }

    private fun append(file: File, line: String) {
        try {
            val key = file.path
            var n = counts[key] ?: if (file.exists()) file.readLines().size else 0
            file.appendText(line + "\n")
            if (++n > MAX) {
                val kept = file.readLines().takeLast(KEEP)
                file.writeText(kept.joinToString("\n", postfix = "\n"))
                n = kept.size
            }
            counts[key] = n
        } catch (e: java.io.IOException) {
            Log.w(TAG, "cannot append to ${file.path}: $e")
        }
    }
}
