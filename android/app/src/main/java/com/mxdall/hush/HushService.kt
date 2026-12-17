package com.mxdall.hush

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.content.ContextCompat
import com.mxdall.hush.core.Api
import com.mxdall.hush.core.Hush
import com.mxdall.hush.core.Notifier
import com.mxdall.hush.core.Ringer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * Keeps a Hush connection alive while the app is not on screen, so a call can
 * ring and a message can arrive. Without a push service the only honest way to
 * do that on Android is a foreground service with a quiet ongoing notification.
 */
class HushService : Service() {

    companion object {
        fun start(context: Context) {
            runCatching {
                ContextCompat.startForegroundService(context, Intent(context, HushService::class.java))
            }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, HushService::class.java)) }
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var socket: WebSocket? = null
    private var ringingId: String? = null
    private var messageCounter = 4100
    private val seenMessages = HashSet<String>()

    override fun onCreate() {
        super.onCreate()
        Notifier.ensureChannels(this)
        startForeground(Notifier.ONGOING_ID, Notifier.ongoing(this))
        connect()
        scope.launch { watch() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        Ringer.stop()
        runCatching { socket?.close(1000, "bye") }
        socket = null
        scope.cancel()
        super.onDestroy()
    }

    // ------------------------------------------------------------ socket

    private fun connect() {
        scope.launch {
            val token = Hush.session.accessTokenOrNull() ?: return@launch
            val url = "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket" +
                "?apikey=" + Api.ANON + "&vsn=1.0.0"
            val client = Api.client.newBuilder().pingInterval(25, TimeUnit.SECONDS).build()
            socket = client.newWebSocket(
                Request.Builder().url(url).build(),
                object : WebSocketListener() {
                    override fun onOpen(webSocket: WebSocket, response: Response) {
                        join(webSocket, "realtime:public:calls", "calls", token)
                        join(webSocket, "realtime:public:messages", "messages", token)
                    }

                    override fun onMessage(webSocket: WebSocket, text: String) {
                        handle(text)
                    }

                    override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                        socket = null
                    }
                }
            )
        }
    }

    private fun join(webSocket: WebSocket, topic: String, table: String, token: String) {
        val change = JSONObject().apply {
            put("event", "INSERT")
            put("schema", "public")
            put("table", table)
        }
        val payload = JSONObject().apply {
            put("config", JSONObject().put("postgres_changes", org.json.JSONArray().put(change)))
            put("access_token", token)
        }
        webSocket.send(
            JSONObject().apply {
                put("topic", topic)
                put("event", "phx_join")
                put("payload", payload)
                put("ref", System.currentTimeMillis().toString())
            }.toString()
        )
    }

    private fun handle(text: String) {
        val root = runCatching { JSONObject(text) }.getOrNull() ?: return
        if (root.optString("event") != "postgres_changes") return
        val data = root.optJSONObject("payload")?.optJSONObject("data") ?: return
        val table = data.optString("table")
        val record = data.optJSONObject("record") ?: return
        val me = Hush.session.me?.id ?: return

        when (table) {
            "calls" -> {
                if (record.optString("callee") != me) return
                if (record.optString("status") != "ringing") return
                ringFor(
                    callId = record.optString("id"),
                    callerId = record.optString("caller"),
                    video = record.optString("kind") == "video"
                )
            }

            "messages" -> {
                if (record.optString("recipient") != me) return
                val id = record.optString("id")
                if (id.isEmpty() || !seenMessages.add(id)) return
                if (Hush.session.isForeground) return
                val sender = record.optString("sender")
                if (Hush.session.isMuted(sender)) return
                val name = Hush.session.profileFor(sender).name
                val body = record.optString("body").ifBlank {
                    when (record.optString("attachment_type")) {
                        "image" -> "Photo"
                        "video" -> "Video"
                        "audio" -> "Voice note"
                        "file" -> "File"
                        else -> "New message"
                    }
                }
                runCatching {
                    getSystemService(android.app.NotificationManager::class.java)
                        ?.notify(messageCounter++, Notifier.message(this, messageCounter, sender, name, body))
                }
            }
        }
    }

    // ------------------------------------------------------------ ringing

    private fun ringFor(callId: String, callerId: String, video: Boolean) {
        if (callId.isEmpty() || callId == ringingId) return
        ringingId = callId
        val name = Hush.session.profileFor(callerId).name
        runCatching {
            getSystemService(android.app.NotificationManager::class.java)
                ?.notify(Notifier.CALL_ID, Notifier.call(this, callId, name, video))
        }
        Ringer.startIncoming(this)
        Hush.session.onServiceRinging(callId)
    }

    private fun stopRinging() {
        if (ringingId == null) return
        ringingId = null
        Ringer.stop()
        Notifier.cancel(this, Notifier.CALL_ID)
    }

    /** The socket can drop; this keeps the ringing state honest. */
    private suspend fun watch() {
        while (true) {
            delay(15_000)
            val token = Hush.session.accessTokenOrNull() ?: continue
            val me = Hush.session.me?.id ?: continue
            val ringing = runCatching { Api.ringingCalls(me, token) }.getOrNull()
            if (ringing == null) continue
            val row = ringing.firstOrNull()
            if (row == null) {
                stopRinging()
            } else if (row.id != ringingId) {
                ringFor(row.id, row.caller ?: "", row.kind == "video")
            }
            if (socket == null) connect()
        }
    }
}
