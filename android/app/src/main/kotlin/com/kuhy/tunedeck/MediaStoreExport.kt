package com.kuhy.tunedeck

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import org.json.JSONObject
import java.io.File

/**
 * Copies finished downloads into the shared `Music/tunedeck/` collection so
 * other players and file managers see them.
 *
 * Decision (DOCS-spec.md Findings): the app keeps playing and listing its
 * app-private copy (`downloads_list` is unchanged, no storage permission,
 * works offline); the MediaStore copy is a one-way export. Each private path
 * is exported once (remembered in SharedPreferences), so a re-sync after
 * every finished job is cheap. Android < 10 has no RELATIVE_PATH and would
 * need WRITE_EXTERNAL_STORAGE, so there the export is skipped.
 */
object MediaStoreExport {
    private const val TAG = "tunedeck"
    private const val PREFS = "mediastore_export"
    const val RELATIVE_DIR = "Music/tunedeck/"

    private val MIME = mapOf(
        "m4a" to "audio/mp4", "mp3" to "audio/mpeg", "aac" to "audio/aac",
        "ogg" to "audio/ogg", "oga" to "audio/ogg", "opus" to "audio/ogg",
    )

    /** Exports every core download not exported yet. Blocking: worker thread. */
    @Synchronized
    fun sync(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val result = JSONObject(CoreHost.call(context, "downloads_list", "{}"))
        val items = result.optJSONArray("items") ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val done = prefs.getStringSet("paths", emptySet())!!.toMutableSet()
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            val path = item.optString("path")
            // "local" = a file the core found but did not download; ours only.
            if (item.optString("source") == "local" || path in done) continue
            val file = File(path)
            if (!file.isFile) continue
            try {
                export(context, file, displayName(item, file))
                done.add(path)
            } catch (e: Exception) {
                Log.w(TAG, "MediaStore export of $path failed: $e")
            }
        }
        prefs.edit().putStringSet("paths", done).apply()
    }

    private fun displayName(item: JSONObject, file: File): String {
        if (item.optString("source") != "youtube") return file.name
        val title = item.optString("title").replace(Regex("[\\\\/:*?\"<>|]"), "").trim().take(80)
        return if (title.isEmpty()) file.name else "$title [${file.nameWithoutExtension}].${file.extension}"
    }

    private fun export(context: Context, file: File, name: String) {
        val resolver = context.contentResolver
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, MIME[file.extension.lowercase()] ?: "audio/mpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, RELATIVE_DIR)
            // Hidden from queries until the bytes are complete.
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: error("insert returned null")
        try {
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }
}
