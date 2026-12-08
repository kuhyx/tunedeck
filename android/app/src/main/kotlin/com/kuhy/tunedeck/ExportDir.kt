package com.kuhy.tunedeck

private const val PROD_PACKAGE = "com.kuhy.tunedeck"

/**
 * The shared MediaStore directory [MediaStoreExport] writes to and deletes
 * from, derived from the build's package: prod keeps `Music/tunedeck/`; every
 * other package (a phone slot, `com.kuhy.slotN`, built by `phone_deploy.sh
 * --slot`) gets `Music/tunedeck-<suffix>/`, so a scratch build never reads,
 * writes or deletes kuhy's real downloads (it once did, 2026-11-08).
 * Fail closed: the suffix is sanitized and never empty, so no package name
 * can map back to (or into) the prod directory. Pure, for a JVM unit test.
 */
fun exportRelativeDir(packageName: String): String {
    if (packageName == PROD_PACKAGE) return "Music/tunedeck/"
    val suffix = packageName.removePrefix("com.kuhy.").replace(Regex("[^A-Za-z0-9_]"), "_")
    return "Music/tunedeck-${suffix.ifEmpty { "unknown" }}/"
}

/**
 * The directory under shared storage that holds the state backup ([SecretBackup], the core's
 * `backup_dir`): prod `tunedeck/backup`, a slot build its own `tunedeck-<suffix>/backup`, so a
 * scratch install never restores from or overwrites kuhy's real backup.
 */
fun backupRelativeDir(packageName: String): String =
    exportRelativeDir(packageName).removePrefix("Music/").removeSuffix("/") + "/backup"
