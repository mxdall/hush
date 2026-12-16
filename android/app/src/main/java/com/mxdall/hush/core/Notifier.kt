package com.mxdall.hush.core

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import androidx.core.app.NotificationCompat
import com.mxdall.hush.MainActivity
import com.mxdall.hush.R

/**
 * Notification channels and the two notifications this app posts: a ringing
 * call, and a message from someone else.
 *
 * The call channel is silent on purpose: the ringtone is played by [Ringer] so
 * it loops and stops exactly with the call, instead of firing once.
 */
object Notifier {

    const val CHANNEL_CALLS = "hush_calls"
    const val CHANNEL_MESSAGES = "hush_messages"
    const val ONGOING_ID = 1001
    const val CALL_ID = 2001
    const val MISSED_ID = 2002

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return

        val calls = NotificationChannel(CHANNEL_CALLS, "Incoming calls", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Ringing calls from your Hush contacts"
            setSound(null, null)
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 700, 900)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setBypassDnd(false)
        }
        val messages = NotificationChannel(CHANNEL_MESSAGES, "Messages", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "New messages from your Hush contacts"
            enableVibration(true)
        }
        manager.createNotificationChannel(calls)
        manager.createNotificationChannel(messages)
    }

    private fun openApp(context: Context, peer: String? = null): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (peer != null) putExtra("peer", peer)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(context, peer?.hashCode() ?: 0, intent, flags)
    }

    /** The quiet, ongoing row that keeps the socket alive in the background. */
    fun ongoing(context: Context): Notification =
        NotificationCompat.Builder(context, CHANNEL_MESSAGES)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle("Hush")
            .setContentText("Listening for messages and calls")
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setOngoing(true)
            .setSilent(true)
            .setShowWhen(false)
            .build()

    /** A ringing call: full screen, answers the phone's call UI as far as an app can. */
    fun call(context: Context, callId: String, name: String, video: Boolean): Notification {
        val full = openApp(context)
        return NotificationCompat.Builder(context, CHANNEL_CALLS)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle(name)
            .setContentText(if (video) "Incoming video call" else "Incoming voice call")
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(full)
            .setFullScreenIntent(full, true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()
    }

    fun message(context: Context, id: Int, peerId: String, name: String, text: String): Notification =
        NotificationCompat.Builder(context, CHANNEL_MESSAGES)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle(name)
            .setContentText(text)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(openApp(context, peerId))
            .build()

    /** A call that rang out or was declined while the user was not there. */
    fun missed(context: Context, name: String, video: Boolean): Notification =
        NotificationCompat.Builder(context, CHANNEL_CALLS)
            .setSmallIcon(R.drawable.ic_stat_hush)
            .setContentTitle("Missed " + if (video) "video call" else "call")
            .setContentText("from " + name)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MISSED_CALL)
            .setAutoCancel(true)
            .setContentIntent(openApp(context, null))
            .build()

    fun cancel(context: Context, id: Int) {
        runCatching {
            context.getSystemService(NotificationManager::class.java)?.cancel(id)
        }
    }
}
