package com.kuhy.tunedeck

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Regression: a phone slot build (com.kuhy.slotN, phone_deploy.sh --slot)
 * exported into kuhy's real Music/tunedeck/ and, on cleanup, deleted his
 * files from it (2026-11-08). A slot must never touch the prod collection.
 */
class ExportDirTest {
    @Test
    fun prodKeepsTheSharedCollection() {
        assertEquals("Music/tunedeck/", exportRelativeDir("com.kuhy.tunedeck"))
    }

    @Test
    fun slotGetsItsOwnCollection() {
        assertEquals("Music/tunedeck-slot3/", exportRelativeDir("com.kuhy.slot3"))
        assertNotEquals(exportRelativeDir("com.kuhy.slot3"), exportRelativeDir("com.kuhy.slot4"))
    }

    @Test
    fun anyOtherPackageIsIsolatedToo() {
        val dir = exportRelativeDir("org.example.Odd-Build")
        assertNotEquals("Music/tunedeck/", dir)
        assertTrue(dir, dir.matches(Regex("Music/tunedeck-[A-Za-z0-9_]+/")))
    }

    @Test
    fun noPackageCanEscapeOrPrefixTheProdDir() {
        for (pkg in listOf("com.kuhy.tunedeck.slot", "com.kuhy.tunedeck/../x", "com.kuhy.tunedeck2", "")) {
            val dir = exportRelativeDir(pkg)
            assertNotEquals(pkg, "Music/tunedeck/", dir)
            assertTrue(dir, dir.matches(Regex("Music/tunedeck-[A-Za-z0-9_]+/")))
        }
    }

    @Test
    fun backupDirFollowsTheExportCollection() {
        assertEquals("tunedeck/backup", backupRelativeDir("com.kuhy.tunedeck"))
        assertEquals("tunedeck-slot3/backup", backupRelativeDir("com.kuhy.slot3"))
    }
}
