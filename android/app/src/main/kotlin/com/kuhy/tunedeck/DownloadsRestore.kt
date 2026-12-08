package com.kuhy.tunedeck

import android.content.Context
import android.os.Build
import android.os.Environment
import android.util.Log
import org.json.JSONArray
import java.io.File

/**
 * After a reinstall the restored downloads.json lists files the uninstall deleted from the
 * app-private downloads dir. The exports in `Music/tunedeck/` survive, so this copies each one
 * back to the private path the index names ([isExportOf] matches `<title> [<id>].<ext>` to
 * `<id>.<ext>`), and records it in [MediaStoreExport]'s ledger so the next sweep does not export
 * it a second time. Needs the all-files grant (a new install cannot see the old rows otherwise);
 * without it, or with nothing missing, it does nothing.
 */
object DownloadsRestore {
    private const val TAG = "tunedeck"

    /** Blocking; worker thread. Returns how many files were copied back. */
    @Synchronized
    fun run(context: Context): Int {
        if (SecretBackup.dir(context) == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
        val index = File(context.filesDir, "state/downloads.json")
        val exports = File(Environment.getExternalStorageDirectory(), exportRelativeDir(context.packageName))
            .listFiles { f -> f.isFile && !f.name.endsWith(".pending") }
        if (!index.isFile || exports.isNullOrEmpty()) return 0
        val entries = try {
            JSONArray(index.readText())
        } catch (e: Exception) {
            Log.w(TAG, "downloads restore: unreadable index: $e")
            return 0
        }
        val prefs = context.getSharedPreferences("mediastore_export", Context.MODE_PRIVATE)
        val records = decodeExported(prefs.getString("exported", null))
        var copied = 0
        for (i in 0 until entries.length()) {
            val path = entries.optJSONObject(i)?.optString("path").orEmpty()
            if (path.isEmpty()) continue
            val target = File(path)
            if (target.exists() || target.parentFile?.path?.startsWith(context.filesDir.path) != true) continue
            val source = exports.firstOrNull { isExportOf(it.name, target.name) } ?: continue
            try {
                target.parentFile?.mkdirs()
                val part = File(target.path + ".part")
                source.copyTo(part, overwrite = true)
                if (!part.renameTo(target)) error("rename failed")
                records[path] = Exported(target.length(), target.lastModified(), null, source.name)
                copied++
            } catch (e: Exception) {
                Log.w(TAG, "downloads restore of $path failed: $e")
            }
        }
        if (copied > 0) prefs.edit().putString("exported", encodeExported(records)).apply()
        return copied
    }
}
