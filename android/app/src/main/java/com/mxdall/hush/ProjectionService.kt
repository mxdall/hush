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
 * Android 14 refuses to hand out a MediaProjection unless a service of type mediaProjection is
 * already running in the foreground. This is that service: it exists only for the length of a
 * screen share.
 */
class ProjectionService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notifier.ensureChannels(this)
        val notification: Notification = NotificationCompat.Builder(this, Notifier.CHANNEL_CALLS)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle("Sharing your screen")
            .setContentText("Hush is sharing your screen in this call")
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setSilent(true)
            .build()
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFIER_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else {
                startForeground(NOTIFIER_ID, notification)
            }
        }.onFailure {
            runCatching { startForeground(NOTIFIER_ID, notification) }
        }
        return START_NOT_STICKY
    }

    companion object {
        private const val NOTIFIER_ID = 3001

        fun start(context: Context) {
            runCatching {
                val intent = Intent(context, ProjectionService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, ProjectionService::class.java)) }
        }
    }
}
