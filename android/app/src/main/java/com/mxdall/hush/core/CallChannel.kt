package com.mxdall.hush.core

import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * The call signalling channel: a Supabase Realtime broadcast topic per call.
 * The topic and the event names have to match the web client and the iOS client
 * exactly, or the three cannot call each other:
 *
 *   topic  realtime:hush-call-<callId>
 *   events offer / answer / ice / accept / end
 */
class CallChannel(private val callId: String, topicOverride: String? = null) {

    var onEvent: ((String, JSONObject) -> Unit)? = null
    var onStatus: ((String) -> Unit)? = null
    var onJoined: (() -> Unit)? = null

    // one-to-one calls use realtime:hush-call-<id>; a group call passes its own topic
    private val topic = topicOverride ?: "realtime:hush-call-$callId"
    private val endpoint =
        "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket" +
            "?apikey=" + Api.ANON + "&vsn=1.0.0"

    private var socket: WebSocket? = null
    private var ref = 0
    @Volatile private var joined = false
    @Volatile private var closed = false
    private val queued = mutableListOf<Pair<String, JSONObject>>()
    private var heartbeat: Thread? = null

    fun join(token: String) {
        closed = false
        joined = false
        val client = Api.client.newBuilder().pingInterval(20, TimeUnit.SECONDS).build()
        socket = client.newWebSocket(Request.Builder().url(endpoint).build(), object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                val payload = JSONObject().apply {
                    put(
                        "config",
                        JSONObject()
                            .put("broadcast", JSONObject().put("self", false))
                            .put("presence", JSONObject().put("key", ""))
                    )
                    put("access_token", token)
                }
                val frame = JSONObject().apply {
                    put("topic", topic)
                    put("event", "phx_join")
                    put("payload", payload)
                    put("ref", nextRef())
                }
                webSocket.send(frame.toString())
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                handle(text)
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (!closed) onStatus?.invoke("Signalling dropped.")
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {}
        })

        heartbeat = Thread {
            while (!closed) {
                try {
                    Thread.sleep(25_000)
                } catch (e: InterruptedException) {
                    return@Thread
                }
                if (closed) return@Thread
                sendFrame(
                    JSONObject().apply {
                        put("topic", "phoenix")
                        put("event", "heartbeat")
                        put("payload", JSONObject())
                        put("ref", nextRef())
                    }
                )
            }
        }.apply { isDaemon = true; start() }
    }

    fun broadcast(name: String, body: JSONObject) {
        if (!joined) {
            synchronized(queued) { queued.add(name to body) }
            return
        }
        sendFrame(
            JSONObject().apply {
                put("topic", topic)
                put("event", "broadcast")
                put(
                    "payload",
                    JSONObject()
                        .put("type", "broadcast")
                        .put("event", name)
                        .put("payload", body)
                )
                put("ref", nextRef())
            }
        )
    }

    fun close() {
        closed = true
        heartbeat?.interrupt()
        heartbeat = null
        runCatching { socket?.close(1000, "bye") }
        socket = null
    }

    private fun handle(text: String) {
        val o = runCatching { JSONObject(text) }.getOrNull() ?: return
        val event = o.optString("event")
        val payload = o.optJSONObject("payload") ?: JSONObject()

        if (event == "phx_reply" || payload.optString("status") == "ok") {
            if (!joined && payload.optString("status") == "ok") {
                joined = true
                flushQueue()
                onJoined?.invoke()
            }
            return
        }

        if (event == "broadcast") {
            val name = payload.optString("event")
            val body = payload.optJSONObject("payload") ?: JSONObject()
            if (name.isNotEmpty()) onEvent?.invoke(name, body)
        }
    }

    private fun flushQueue() {
        val pending = synchronized(queued) {
            val copy = queued.toList()
            queued.clear()
            copy
        }
        pending.forEach { (name, body) -> broadcast(name, body) }
    }

    private fun sendFrame(frame: JSONObject) {
        runCatching { socket?.send(frame.toString()) }
    }

    private fun nextRef(): String {
        ref += 1
        return ref.toString()
    }
}
