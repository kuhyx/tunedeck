package com.kuhy.tunedeck

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The log-upload credential (`{"url","user","password"}` JSON) at rest:
 * AES-256-GCM under its own Android Keystore key, the same scheme as
 * [CookieVault]. Dart never writes the password to disk itself. A file that
 * no longer decrypts reads as "no credential" (uploads off), never an error. [SecretBackup] keeps
 * a copy that survives an uninstall; [load] restores from it into a fresh vault.
 */
object UploadVault {
    private const val TAG = "tunedeck"
    private const val KEY_ALIAS = "tunedeck_upload"
    private const val GCM_TAG_BITS = 128

    private fun file(context: Context) = File(context.filesDir, "state/upload.enc")

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    /** The credential JSON, or null when none / undecryptable. */
    fun load(context: Context): String? {
        val own = loadOwn(context)
        if (own != null) {
            // Granted after the secret was saved: put the copy there now.
            if (!SecretBackup.exists(context, "upload.enc")) SecretBackup.write(context, "upload.enc", own)
            return own
        }
        // Fresh install (or a key that no longer decrypts): the copy that survived the uninstall.
        val restored = SecretBackup.read(context, "upload.enc") ?: return null
        store(context, restored)
        return restored
    }

    private fun loadOwn(context: Context): String? {
        val f = file(context)
        if (!f.isFile) return null
        return try {
            val (iv, data) = f.readText().split(":", limit = 2)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(GCM_TAG_BITS, decode(iv)))
            String(cipher.doFinal(decode(data)), Charsets.UTF_8)
        } catch (e: Exception) {
            Log.w(TAG, "upload vault unreadable, treating as unset: $e")
            null
        }
    }

    /** Stores [json]; null deletes the credential. */
    fun save(context: Context, json: String?) {
        if (json == null) {
            file(context).delete()
        } else {
            store(context, json)
        }
        SecretBackup.write(context, "upload.enc", json)
    }

    private fun store(context: Context, json: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val data = cipher.doFinal(json.toByteArray(Charsets.UTF_8))
        val f = file(context).apply { parentFile?.mkdirs() }
        val part = File(f.path + ".part")
        part.writeText(encode(cipher.iv) + ":" + encode(data))
        part.renameTo(f)
    }

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun decode(text: String) = Base64.decode(text, Base64.NO_WRAP)
}
