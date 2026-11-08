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
 * Copies finished downloads into the shared `Music/tunedeck/` collection (a slot build: its own
 * `Music/tunedeck-slotN/`, see [exportRelativeDir]) so
 * other players and file managers see them.
 *
 * Decision (DOCS-spec.md Findings): the app keeps playing and listing its
 * app-private copy (`downloads_list` is unchanged, no storage permission,
 * works offline); the MediaStore copy is an export, and deleting the download
 * (`delete_local`) deletes it too ([delete]). Each private path remembers the
 * size, mtime, row and display name of its last export (SharedPreferences), so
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

    private val MIME = mapOf(
        "m4a" to "audio/mp4", "mp3" to "audio/mpeg", "aac" to "audio/aac",
        "ogg" to "audio/ogg", "oga" to "audio/ogg", "opus" to "audio/ogg",
    )

    /** Prod: `Music/tunedeck/`; a slot build: its own directory (see [exportRelativeDir]). */
    private fun relativeDir(context: Context) = exportRelativeDir(context.packageName)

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
                records[path] = Exported(size, mtime, uri.toString(), name)
                claimed.add(uri.toString())
            } catch (e: Exception) {
                Log.w(TAG, "MediaStore export of $path failed: $e")
            }
        }
        prefs.edit().putString(KEY, encodeExported(records)).remove(LEGACY_KEY).apply()
    }

    /**
     * Deletes the rows [sync] exported for these private paths (already deleted
     * by the core) and returns the bytes that freed. Only ever the recorded row
     * id, and only while it still sits in [relativeDir] under the display name
     * this app wrote (exports recorded before names were kept: a name
     * [isExportOf] that file). Never a query-wide delete; a legacy record
     * without a row id is left alone. Rows this install inserted are its own:
     * deleting them needs no consent prompt. The app holds no storage
     * permission, so on Android 10+ a row it does not own (left over from an
     * earlier install, records restored by Auto Backup) is invisible to its
     * query: counted 0 and the record dropped, the copy stays, and no
     * createDeleteRequest prompt is ever shown. Any other failure is logged,
     * counted 0 and keeps the record. Synchronized
     * with [sync], so a sweep cannot write the dropped record back.
     */
    @Synchronized
    fun delete(context: Context, paths: List<String>): Long {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val records = decodeExported(prefs.getString(KEY, null))
        var freed = 0L
        var changed = false
        for (path in paths) {
            val record = records[path] ?: continue
            val uri = record.uri?.let(Uri::parse) ?: continue
            try {
                freed += deleteRow(context, uri, record.name, File(path))
                records.remove(path)
                changed = true
            } catch (e: Exception) {
                Log.w(TAG, "MediaStore delete of $path ($uri) failed: $e")
            }
        }
        if (changed) prefs.edit().putString(KEY, encodeExported(records)).apply()
        return freed
    }

    /**
     * Deletes [uri] if it is still ours, or returns 0: in [relativeDir] and
     * named [name]; without a recorded name, a name [isExportOf] [file].
     * Returns the row's size when deleted.
     */
    private fun deleteRow(context: Context, uri: Uri, name: String?, file: File): Long {
        val resolver = context.contentResolver
        val dir = "${MediaStore.MediaColumns.RELATIVE_PATH}=?"
        val projection = arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DISPLAY_NAME)
        val (size, shown) = resolver.query(uri, projection, dir, arrayOf(relativeDir(context)), null)?.use { c ->
            if (c.moveToFirst()) c.getLong(0) to c.getString(1) else null
        } ?: return 0 // gone, or moved out of Music/tunedeck/ by the user
        val expected = name ?: shown?.takeIf { isExportOf(it, file.name) }
        if (expected == null || shown != expected) return 0 // renamed: not ours to delete
        val selection = "$dir AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?"
        return if (resolver.delete(uri, selection, arrayOf(relativeDir(context), expected)) > 0) size else 0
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
        val projection = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME)
        val selection = "${MediaStore.MediaColumns.RELATIVE_PATH}=?"
        val cursor = context.contentResolver.query(collection, projection, selection, arrayOf(relativeDir(context)), null)
        cursor?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(1) ?: continue
                val uri = ContentUris.withAppendedId(collection, c.getLong(0))
                if (isExportOf(name, file.name) && uri.toString() !in claimed) return uri
            }
        }
        return null
    }

    private fun insert(context: Context, file: File, name: String): Uri {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, MIME[file.extension.lowercase()] ?: "audio/mpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDir(context))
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
