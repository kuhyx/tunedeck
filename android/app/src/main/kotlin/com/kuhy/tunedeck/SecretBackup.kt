package com.kuhy.tunedeck

import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.util.Base64
import android.util.Log
import java.io.File
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * The Keystore vaults ([CookieVault], [UploadVault]) die with the app, so each secret also gets a
 * copy in the backup dir that survives an uninstall (next to the core's state mirror).
 *
 * The copy is AES-256-GCM under a key derived from ANDROID_ID, which a reinstall with the same
 * signing key keeps and other apps cannot read: it keeps the secret off casual reads of shared
 * storage, it is not a Keystore-grade guard. A copy that no longer decrypts (new signing key)
 * reads as "nothing backed up", never as an error. All calls are no-ops without all-files access.
 */
object SecretBackup {
    private const val TAG = "tunedeck"
    private const val GCM_TAG_BITS = 128

    /** The backup dir, or null while the all-files grant is missing. */
    fun dir(context: Context): File? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || !Environment.isExternalStorageManager()) return null
        return File(Environment.getExternalStorageDirectory(), backupRelativeDir(context.packageName))
    }

    private fun key(context: Context): SecretKeySpec {
        val id = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID).orEmpty()
        val seed = "tunedeck-secret-backup-v1:${context.packageName}:$id".toByteArray(Charsets.UTF_8)
        return SecretKeySpec(MessageDigest.getInstance("SHA-256").digest(seed), "AES")
    }

    /** Stores [secret] as [name]; null deletes the copy. Failures are logged, never thrown. */
    fun write(context: Context, name: String, secret: String?) {
        val dir = dir(context) ?: return
        val target = File(dir, name)
        try {
            if (secret == null) {
                target.delete()
                return
            }
            dir.mkdirs()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key(context))
            val data = cipher.doFinal(secret.toByteArray(Charsets.UTF_8))
            val part = File(dir, "$name.part")
            part.writeText(encode(cipher.iv) + ":" + encode(data))
            if (!part.renameTo(target)) error("rename failed")
        } catch (e: Exception) {
            Log.w(TAG, "secret backup write of $name failed: $e")
        }
    }

    /** The backed-up secret, or null when absent, unreadable or no access. */
    fun read(context: Context, name: String): String? {
        val file = File(dir(context) ?: return null, name)
        if (!file.isFile) return null
        return try {
            val (iv, data) = file.readText().split(":", limit = 2)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(context), GCMParameterSpec(GCM_TAG_BITS, decode(iv)))
            String(cipher.doFinal(decode(data)), Charsets.UTF_8)
        } catch (e: Exception) {
            Log.w(TAG, "secret backup $name unreadable, ignored: $e")
            null
        }
    }

    fun exists(context: Context, name: String): Boolean = dir(context)?.let { File(it, name).isFile } ?: false

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun decode(text: String) = Base64.decode(text, Base64.NO_WRAP)
}
