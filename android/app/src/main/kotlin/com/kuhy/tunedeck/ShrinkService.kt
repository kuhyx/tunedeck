package com.kuhy.tunedeck

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log

/**
 * Keeps the process awake to Android while the shrink pass (shrink.py) re-encodes downloads.
 *
 * Without it Android freezes the app about 90 s after it leaves the screen, and one long
 * episode takes ~10 min to encode, so no file ever finished. [AudioShrink.run] calls [hold]
 * before each file and [release] after it; the service stops [LINGER_MS] after the last file,
 * so the core's tagging and swap between two files does not drop it. Starting it from the
 * background is not allowed (Android 12+): the pass then runs as before, until it is frozen.
 */
class ShrinkService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val notification = notification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, foregroundType())
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            Log.w(TAG, "shrink service could not go foreground: $e")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    /** Android 15+ caps media processing at 6 h a day; it must stop at once when told. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        Log.i(TAG, "shrink service hit its daily limit")
        stopSelf()
    }

    private fun foregroundType(): Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
    } else {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Shrinking downloads", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("Shrinking downloads")
            .setContentText("Re-encoding files over 10 MB")
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val TAG = "tunedeck"
        private const val CHANNEL = "shrink"
        private const val NOTIFICATION_ID = 7310
        private const val LINGER_MS = 60_000L

        private val main = Handler(Looper.getMainLooper())
        private val stop = Runnable { stopNow() }

        @Volatile
        private var app: Context? = null

        @Volatile
        private var running = false

        /** Files being encoded now (shrink.py runs several side by side). */
        private var active = 0

        /** Remember the app context; CoreHost calls it once at launch. */
        fun init(context: Context) {
            app = context.applicationContext
        }

        /** A file is about to be encoded: start (or keep) the service; never throws. */
        @Synchronized
        fun hold() {
            val context = app ?: return
            active++
            main.removeCallbacks(stop)
            if (running) return
            try {
                val intent = Intent(context, ShrinkService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                running = true
            } catch (e: Exception) {
                Log.w(TAG, "shrink service not started: $e")
            }
        }

        /** A file is done: stop the service unless another file starts within [LINGER_MS]. */
        @Synchronized
        fun release() {
            active = maxOf(0, active - 1)
            if (active > 0) return
            main.removeCallbacks(stop)
            main.postDelayed(stop, LINGER_MS)
        }

        private fun stopNow() {
            val context = app ?: return
            running = false
            context.stopService(Intent(context, ShrinkService::class.java))
        }
    }
}
