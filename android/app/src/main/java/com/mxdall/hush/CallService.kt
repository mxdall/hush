package com.mxdall.hush

import android.app.Notification
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.mxdall.hush.core.Notifier

/**
 * Keeps a call alive while the app is in the background.
 *
 * Android 11 and later cut microphone access for an app in the background unless it runs a
 * foreground service of type microphone, and the camera has the same rule. Without this the
 * capture kept running but produced silence as soon as the activity went away, which is exactly
 * "the call stays up and the other side can no longer hear me".
 */
class CallService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notifier.ensureChannels(this)
        val video = intent?.getBooleanExtra("video", false) ?: false
        val notification: Notification = NotificationCompat.Builder(this, Notifier.CHANNEL_CALLS)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle("In a call")
            .setContentText(if (video) "Hush video call in progress" else "Hush voice call in progress")
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setSilent(true)
            .build()
        // A missing runtime permission makes the typed startForeground throw SecurityException,
        // which would take the whole app down mid-call. Fall back rather than crash.
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val type = if (video) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                } else {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                }
                startForeground(NOTIFIER_ID, notification, type)
            } else {
                startForeground(NOTIFIER_ID, notification)
            }
        }.onFailure {
            runCatching { startForeground(NOTIFIER_ID, notification) }
        }
        return START_NOT_STICKY
    }

    companion object {
        private const val NOTIFIER_ID = 3002

        fun start(context: Context, video: Boolean) {
            runCatching {
                val intent = Intent(context, CallService::class.java).putExtra("video", video)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, CallService::class.java)) }
        }
    }
}
