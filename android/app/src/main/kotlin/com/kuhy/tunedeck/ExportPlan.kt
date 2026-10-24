package com.kuhy.tunedeck

import org.json.JSONObject

/**
 * What [MediaStoreExport] last copied for one private path: the file's size
 * and mtime at that moment, the MediaStore row it went into and the display
 * name it wrote there. `uri` is null for entries migrated from the old
 * path-only record (found again by name); `name` is null for exports recorded
 * before names were kept.
 */
data class Exported(val size: Long, val mtime: Long, val uri: String?, val name: String? = null)

enum class ExportAction { SKIP, INSERT, UPDATE }

/**
 * Pure (no Android or org.json types), so it can move into a JVM unit test as is.
 * Insert a never-exported file, rewrite a known row when the private file's
 * size or mtime moved since the export (audit re-download / retag), else skip.
 */
fun exportAction(previous: Exported?, size: Long, mtime: Long): ExportAction = when {
    previous == null -> ExportAction.INSERT
    previous.size == size && previous.mtime == mtime -> ExportAction.SKIP
    else -> ExportAction.UPDATE
}

/**
 * Whether [displayName] is a name [MediaStoreExport] gives the export of the
 * private file [fileName]: the file name itself (podcasts, untitled), or
 * `<title> [<stem>].<ext>` (YouTube; the stem is the video id). Matched in
 * Kotlin, not SQL LIKE: video ids contain `_`.
 */
fun isExportOf(displayName: String, fileName: String): Boolean {
    val dot = fileName.lastIndexOf('.')
    val suffix = if (dot < 0) "[$fileName]." else "[${fileName.substring(0, dot)}]${fileName.substring(dot)}"
    return displayName == fileName || displayName.endsWith(suffix)
}

/** `{path: {size, mtime, uri?, name?}}` as kept in SharedPreferences. */
fun decodeExported(json: String?): MutableMap<String, Exported> {
    val out = mutableMapOf<String, Exported>()
    val root = json?.let { JSONObject(it) } ?: return out
    for (path in root.keys()) {
        val e = root.getJSONObject(path)
        val uri = if (e.isNull("uri")) null else e.optString("uri")
        val name = if (e.isNull("name")) null else e.optString("name")
        out[path] = Exported(e.optLong("size", -1), e.optLong("mtime", -1), uri, name)
    }
    return out
}

fun encodeExported(records: Map<String, Exported>): String {
    val root = JSONObject()
    for ((path, e) in records) {
        val record = JSONObject().put("size", e.size).put("mtime", e.mtime)
        record.put("uri", e.uri ?: JSONObject.NULL).put("name", e.name ?: JSONObject.NULL)
        root.put(path, record)
    }
    return root.toString()
}
