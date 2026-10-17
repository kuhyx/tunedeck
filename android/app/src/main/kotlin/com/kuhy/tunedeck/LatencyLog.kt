package com.kuhy.tunedeck

import android.content.Context
import android.util.Log
import java.io.File

/**
 * Tap-to-audible records from Dart (`tunedeck/latency`) and extraction
 * timings from the Python core: one JSON object per line, written to logcat
 * (tag [TAG]) and appended to `files/latency.jsonl`, trimmed to the newest
 * [KEEP] lines once it passes [MAX] so the file stays small for good.
 * `scripts/latency_report.sh` reads it back with `run-as` (debuggable builds).
 */
object LatencyLog {
    const val TAG = "tunedeck.latency"
    const val FILE = "latency.jsonl"
    private const val MAX = 2000
    private const val KEEP = 1000
    private var lines = -1

    @Synchronized
    fun write(context: Context, line: String) {
        Log.i(TAG, line)
        val file = File(context.filesDir, FILE)
        try {
            if (lines < 0) lines = if (file.exists()) file.readLines().size else 0
            file.appendText(line + "\n")
            if (++lines > MAX) {
                val kept = file.readLines().takeLast(KEEP)
                file.writeText(kept.joinToString("\n", postfix = "\n"))
                lines = kept.size
            }
        } catch (e: java.io.IOException) {
            Log.w(TAG, "cannot append to $FILE: $e")
        }
    }
}
