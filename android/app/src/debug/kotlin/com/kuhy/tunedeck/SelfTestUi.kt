package com.kuhy.tunedeck

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * DEBUG BUILDS ONLY: forwards a self-test command to the Dart side
 * (`lib/app/selftest.dart`) on the engine audio_service caches for the
 * activity, so playback is driven through the real PlayerController.
 * The app must already be running (`am start`), or there is no UI to drive.
 */
object SelfTestUi {
    fun invoke(context: Context, method: String, paramsJson: String, done: (String) -> Unit) {
        val params = JSONObject(paramsJson)
        val args = HashMap<String, Any?>()
        params.keys().forEach { args[it] = plain(params.get(it)) }
        Handler(Looper.getMainLooper()).post {
            val engine = AudioServicePlugin.getFlutterEngine(context)
            MethodChannel(engine.dartExecutor.binaryMessenger, "tunedeck/selftest")
                .invokeMethod(method, args, object : MethodChannel.Result {
                    override fun success(result: Any?) = done(result?.toString() ?: "{}")

                    override fun error(code: String, message: String?, details: Any?) =
                        done(JSONObject().put("error", "$code: $message").toString())

                    override fun notImplemented() =
                        done(JSONObject().put("error", "selftest channel not attached").toString())
                })
        }
    }

    /** JSON arrays as lists: the method channel codec has no JSONArray. */
    private fun plain(value: Any?): Any? = when (value) {
        is JSONArray -> List(value.length()) { plain(value.get(it)) }
        JSONObject.NULL -> null
        else -> value
    }
}
