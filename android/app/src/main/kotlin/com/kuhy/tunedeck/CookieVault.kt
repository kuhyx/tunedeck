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
 * The YouTube login cookies at rest: AES-256-GCM under an Android Keystore
 * key that never leaves the keystore (DOCS-spec.md "Cookies").
 *
 * The core only ever holds them in memory: [CoreHost] passes the decrypted
 * header to `init`, and saves / forgets it when `auth_set_cookies` /
 * `auth_logout` succeed. A file that no longer decrypts (key lost on a
 * restore) is treated as "logged out", never as an error. [SecretBackup] keeps a copy that
 * survives an uninstall; [load] restores from it into a fresh vault.
 */
object CookieVault {
    private const val TAG = "tunedeck"
    private const val KEY_ALIAS = "tunedeck_cookies"
    private const val GCM_TAG_BITS = 128

    private fun file(context: Context) = File(context.filesDir, "state/cookies.enc")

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

    /** Cookie header, or null when logged out / undecryptable. */
    fun load(context: Context): String? {
        val own = loadOwn(context)
        if (own != null) {
            // Granted after the secret was saved: put the copy there now.
            if (!SecretBackup.exists(context, "cookies.enc")) SecretBackup.write(context, "cookies.enc", own)
            return own
        }
        // Fresh install (or a key that no longer decrypts): the copy that survived the uninstall.
        val restored = SecretBackup.read(context, "cookies.enc") ?: return null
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
            Log.w(TAG, "cookie vault unreadable, treating as logged out: $e")
            null
        }
    }

    fun save(context: Context, cookies: String) {
        store(context, cookies)
        SecretBackup.write(context, "cookies.enc", cookies)
    }

    private fun store(context: Context, cookies: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val data = cipher.doFinal(cookies.toByteArray(Charsets.UTF_8))
        val f = file(context).apply { parentFile?.mkdirs() }
        val part = File(f.path + ".part")
        part.writeText(encode(cipher.iv) + ":" + encode(data))
        part.renameTo(f)
    }

    fun clear(context: Context) {
        file(context).delete()
        SecretBackup.write(context, "cookies.enc", null)
    }

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun decode(text: String) = Base64.decode(text, Base64.NO_WRAP)
}
