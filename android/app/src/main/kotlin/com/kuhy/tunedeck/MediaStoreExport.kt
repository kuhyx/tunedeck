package com.kuhy.tunedeck

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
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
 * remembers the size, mtime and row of its last export (SharedPreferences), so
 * a re-sync after every finished job is cheap, and a file that audit_downloads
 * re-downloaded or retagged since is rewritten into that same row (never a
 * duplicate). Android < 10 has no RELATIVE_PATH and would need
 * WRITE_EXTERNAL_STORAGE, so there the export is skipped.
 */
object MediaStoreExport {
    private const val TAG = "tunedeck"
    private const val PREFS = "mediastore_export"
    private const val KEY = "exported"
    private const val LEGACY_KEY = "paths" // path-only record from before re-export
    const val RELATIVE_DIR = "Music/tunedeck/"

    private val MIME = mapOf(
        "m4a" to "audio/mp4", "mp3" to "audio/mpeg", "aac" to "audio/aac",
        "ogg" to "audio/ogg", "oga" to "audio/ogg", "opus" to "audio/ogg",
    )

    private val collection: Uri
        get() = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

    /** Exports every core download that is new or changed. Blocking: worker thread. */
    @Synchronized
    fun sync(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val result = JSONObject(CoreHost.call(context, "downloads_list", "{}"))
        val items = result.optJSONArray("items") ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val records = decodeExported(prefs.getString(KEY, null))
        // Migrated rows have no size/mtime/uri: UPDATE finds them by name once.
        for (path in prefs.getStringSet(LEGACY_KEY, emptySet())!!) {
            records.putIfAbsent(path, Exported(-1, -1, null))
        }
        // Rows already owned by a record: a name lookup must never hand them to another path.
        val claimed = records.values.mapNotNull { it.uri }.toMutableSet()
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            val path = item.optString("path")
            // "local" = a file the core found but did not download; ours only.
            if (item.optString("source") == "local") continue
            val file = File(path)
            if (!file.isFile) continue
            // Read before copying: a file changing mid-copy is caught next sweep.
            val size = file.length()
            val mtime = file.lastModified()
            val previous = records[path]
            val action = exportAction(previous, size, mtime)
            if (action == ExportAction.SKIP) continue
            try {
                val name = displayName(item, file)
                val updated = if (action == ExportAction.UPDATE) {
                    update(context, previous!!, file, name, claimed)
                } else {
                    null
                }
                val uri = updated ?: insert(context, file, name)
                records[path] = Exported(size, mtime, uri.toString())
                claimed.add(uri.toString())
            } catch (e: Exception) {
                Log.w(TAG, "MediaStore export of $path failed: $e")
            }
        }
        prefs.edit().putString(KEY, encodeExported(records)).remove(LEGACY_KEY).apply()
    }

    private fun displayName(item: JSONObject, file: File): String {
        if (item.optString("source") != "youtube") return file.name
        val title = item.optString("title").replace(Regex("[\\\\/:*?\"<>|]"), "").trim().take(80)
        return if (title.isEmpty()) file.name else "$title [${file.nameWithoutExtension}].${file.extension}"
    }

    /** The row [previous] went into, rewritten; null when there is none any more. */
    private fun update(context: Context, previous: Exported, file: File, name: String, claimed: Set<String>): Uri? {
        val known = previous.uri?.let(Uri::parse) ?: findRow(context, file, claimed) ?: return null
        return if (rewrite(context, known, file, name)) known else null
    }

    /**
     * The row a path-only (legacy) export went into. Matched in Kotlin, not SQL
     * LIKE: video ids contain `_`. The title part may since have been retitled.
     * Rows in [claimed] belong to another path (e.g. two `ep.mp3` in two feeds).
     */
    private fun findRow(context: Context, file: File, claimed: Set<String>): Uri? {
        val suffix = "[${file.nameWithoutExtension}].${file.extension}"
        val projection = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME)
        val selection = "${MediaStore.MediaColumns.RELATIVE_PATH}=?"
        val cursor = context.contentResolver.query(collection, projection, selection, arrayOf(RELATIVE_DIR), null)
        cursor?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(1) ?: continue
                val uri = ContentUris.withAppendedId(collection, c.getLong(0))
                if ((name == file.name || name.endsWith(suffix)) && uri.toString() !in claimed) return uri
            }
        }
        return null
    }

    private fun insert(context: Context, file: File, name: String): Uri {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, MIME[file.extension.lowercase()] ?: "audio/mpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, RELATIVE_DIR)
            // Hidden from queries until the bytes are complete.
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: error("insert returned null")
        try {
            copy(context, uri, file)
            resolver.update(uri, pending(0), null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return uri
    }

    /**
     * Rewrites an existing row in place (new bytes and display name). False when
     * the row is gone (the user deleted it): the caller inserts a fresh one. A
     * failed copy never deletes the user's row; the next sweep retries it.
     */
    private fun rewrite(context: Context, uri: Uri, file: File, name: String): Boolean {
        val resolver = context.contentResolver
        val start = pending(1).apply { put(MediaStore.MediaColumns.DISPLAY_NAME, name) }
        if (resolver.update(uri, start, null, null) == 0) return false
        try {
            copy(context, uri, file)
        } finally {
            resolver.update(uri, pending(0), null, null) // also triggers the tag rescan
        }
        return true
    }

    private fun pending(value: Int) = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, value) }

    /** "wt": plain "w" does not truncate on some MediaProviders (a shorter file kept the old tail). */
    private fun copy(context: Context, uri: Uri, file: File) {
        context.contentResolver.openOutputStream(uri, "wt")!!.use { out -> file.inputStream().use { it.copyTo(out) } }
    }
}
