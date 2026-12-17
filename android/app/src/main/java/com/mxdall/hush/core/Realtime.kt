package com.mxdall.hush.core

import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * Supabase Realtime over a raw websocket, the same phoenix protocol the iOS
 * client uses (ios/Hush/Realtime.swift): join realtime:public:messages with an
 * INSERT subscription, heartbeat every 25s, and report every insert.
 *
 * The poll in [Session] stays as the safety net, so a dropped socket costs
 * latency, never correctness.
 */
class Realtime(
    private val onInsert: () -> Unit,
    private val onChannels: () -> Unit = {}
) {

    private val endpoint =
        "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket" +
            "?apikey=" + Api.ANON + "&vsn=1.0.0"

    private var socket: WebSocket? = null
    private var ref = 0
    @Volatile private var stopped = true
    private var token: String? = null
    private var heartbeat: Thread? = null

    val isRunning: Boolean get() = !stopped

    fun start(token: String) {
        stop()
        this.token = token
        stopped = false
        open()
        heartbeat = Thread {
            while (!stopped) {
                try {
                    Thread.sleep(25_000)
                } catch (e: InterruptedException) {
                    return@Thread
                }
                if (stopped) return@Thread
                send(JSONObject().apply {
                    put("topic", "phoenix")
                    put("event", "heartbeat")
                    put("payload", JSONObject())
                    put("ref", nextRef())
                })
            }
        }.apply { isDaemon = true; start() }
    }

    fun stop() {
        stopped = true
        heartbeat?.interrupt()
        heartbeat = null
        runCatching { socket?.close(1000, "bye") }
        socket = null
    }

    private fun open() {
        val client = Api.client.newBuilder()
            .pingInterval(20, TimeUnit.SECONDS)
            .build()
        val request = Request.Builder().url(endpoint).build()
        socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                join(webSocket)
                joinChannels(webSocket)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                handle(text)
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                socket = null
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                socket = null
            }
        })
    }

    private fun join(webSocket: WebSocket) {
        val t = token ?: return
        val change = JSONObject().apply {
            put("event", "INSERT")
            put("schema", "public")
            put("table", "messages")
        }
        val payload = JSONObject().apply {
            put("config", JSONObject().put("postgres_changes", org.json.JSONArray().put(change)))
            put("access_token", t)
        }
        val frame = JSONObject().apply {
            put("topic", "realtime:public:messages")
            put("event", "phx_join")
            put("payload", payload)
            put("ref", nextRef())
        }
        webSocket.send(frame.toString())
    }

    /** A second join on the same socket, so a channel someone else creates or renames shows up now. */
    private fun joinChannels(webSocket: WebSocket) {
        val t = token ?: return
        val changes = org.json.JSONArray()
        listOf("INSERT", "UPDATE", "DELETE").forEach { ev ->
            changes.put(JSONObject().apply {
                put("event", ev)
                put("schema", "public")
                put("table", "group_channels")
            })
        }
        val payload = JSONObject().apply {
            put("config", JSONObject().put("postgres_changes", changes))
            put("access_token", t)
        }
        webSocket.send(JSONObject().apply {
            put("topic", "realtime:public:group_channels")
            put("event", "phx_join")
            put("payload", payload)
            put("ref", nextRef())
        }.toString())
    }

    private fun handle(text: String) {
        val o = runCatching { JSONObject(text) }.getOrNull() ?: return
        val event = o.optString("event")
        if (event != "postgres_changes") return
        if (o.optString("topic").endsWith("group_channels")) onChannels() else onInsert()
    }

    private fun send(frame: JSONObject) {
        runCatching { socket?.send(frame.toString()) }
    }

    private fun nextRef(): String {
        ref += 1
        return ref.toString()
    }
}
