package com.kuhy.tunedeck

import org.json.JSONObject

/**
 * What [MediaStoreExport] last copied for one private path: the file's size
 * and mtime at that moment, and the MediaStore row it went into. `uri` is null
 * for entries migrated from the old path-only record (found again by name).
 */
data class Exported(val size: Long, val mtime: Long, val uri: String?)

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

/** `{path: {size, mtime, uri?}}` as kept in SharedPreferences. */
fun decodeExported(json: String?): MutableMap<String, Exported> {
    val out = mutableMapOf<String, Exported>()
    val root = json?.let { JSONObject(it) } ?: return out
    for (path in root.keys()) {
        val e = root.getJSONObject(path)
        val uri = if (e.isNull("uri")) null else e.optString("uri")
        out[path] = Exported(e.optLong("size", -1), e.optLong("mtime", -1), uri)
    }
    return out
}

fun encodeExported(records: Map<String, Exported>): String {
    val root = JSONObject()
    for ((path, e) in records) {
        val record = JSONObject().put("size", e.size).put("mtime", e.mtime)
        root.put(path, record.put("uri", e.uri ?: JSONObject.NULL))
    }
    return root.toString()
}
