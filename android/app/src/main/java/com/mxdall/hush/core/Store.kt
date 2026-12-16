package com.mxdall.hush.core

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Everything the app needs to show a usable screen with no network:
 * the session tokens, the last known chats and messages, and the queue of
 * messages written while offline.
 *
 * Plain JSON files rather than a database: the payload is small (the last 400
 * messages plus the threads that have been opened) and a file written and
 * renamed atomically is enough to survive a kill.
 */
class Store(context: Context) {

    private val dir: File = File(context.filesDir, "hush").apply { mkdirs() }
    private val sessionFile = File(dir, "session.json")
    private val cacheFile = File(dir, "cache.json")
    private val outboxFile = File(dir, "outbox.json")
    private val channelSeenFile = File(dir, "channel_seen.json")
    private val noticesFile = File(dir, "notices.json")
    private val streaksFile = File(dir, "streaks.json")

    // ------------------------------------------------------------ session

    fun loadSession(): SavedSession? {
        val raw = read(sessionFile) ?: return null
        return runCatching {
            val o = JSONObject(raw)
            val refresh = o.text("refresh") ?: return null
            val user = o.text("user") ?: return null
            SavedSession(
                refresh = refresh,
                userId = user,
                access = o.text("access"),
                expiresAt = o.optLong("expiresAt", 0L)
            )
        }.getOrNull()
    }

    fun saveSession(s: SavedSession) {
        write(
            sessionFile,
            JSONObject().apply {
                put("refresh", s.refresh)
                put("user", s.userId)
                s.access?.let { put("access", it) }
                put("expiresAt", s.expiresAt)
            }.toString()
        )
    }

    fun clearSession() {
        sessionFile.delete()
    }

    // ------------------------------------------------------------ cache

    fun loadCache(): Cache {
        val raw = read(cacheFile) ?: return Cache()
        return runCatching {
            val o = JSONObject(raw)
            val profiles = HashMap<String, Profile>()
            o.optJSONArray("profiles")?.toObjectList()?.forEach { profiles[it.optString("id")] = Profile.from(it) }

            val friendships = o.optJSONArray("friendships")?.toObjectList()?.map { Friendship.from(it) } ?: emptyList()

            val last = HashMap<String, Message>()
            o.optJSONObject("lastByPeer")?.let { obj ->
                obj.keys().forEach { peer ->
                    obj.optJSONObject(peer)?.let { last[peer] = Message.from(it) }
                }
            }

            val threads = HashMap<String, List<Message>>()
            o.optJSONObject("threads")?.let { obj ->
                obj.keys().forEach { peer ->
                    val arr = obj.optJSONArray(peer) ?: return@forEach
                    threads[peer] = arr.toObjectList().map { Message.from(it) }
                }
            }

            Cache(
                profiles = profiles,
                friendships = friendships,
                lastByPeer = last,
                threads = threads,
                meId = o.text("meId"),
                theme = o.text("theme")
            )
        }.getOrElse { Cache() }
    }

    fun saveCache(c: Cache) {
        write(
            cacheFile,
            JSONObject().apply {
                put("profiles", JSONArray().apply { c.profiles.values.forEach { put(it.toJson()) } })
                put("friendships", JSONArray().apply { c.friendships.forEach { put(it.toJson()) } })
                put("lastByPeer", JSONObject().apply {
                    c.lastByPeer.forEach { (peer, m) -> put(peer, m.toJson()) }
                })
                put("threads", JSONObject().apply {
                    c.threads.forEach { (peer, list) ->
                        put(peer, JSONArray().apply { list.forEach { put(it.toJson()) } })
                    }
                })
                c.meId?.let { put("meId", it) }
                c.theme?.let { put("theme", it) }
            }.toString()
        )
    }

    // ------------------------------------------------------------ outbox

    fun loadOutbox(): List<OutboxItem> {
        val raw = read(outboxFile) ?: return emptyList()
        return runCatching {
            JSONArray(raw).toObjectList().map {
                OutboxItem(
                    localId = it.optString("localId"),
                    peer = it.optString("peer"),
                    body = it.optString("body"),
                    replyTo = it.text("replyTo"),
                    createdAt = it.optLong("createdAt", 0L),
                    effect = it.text("effect")
                )
            }.filter { it.localId.isNotEmpty() && it.peer.isNotEmpty() }
        }.getOrDefault(emptyList())
    }

    fun saveOutbox(items: List<OutboxItem>) {
        write(
            outboxFile,
            JSONArray().apply {
                items.forEach { item ->
                    put(JSONObject().apply {
                        put("localId", item.localId)
                        put("peer", item.peer)
                        put("body", item.body)
                        item.replyTo?.let { put("replyTo", it) }
                        put("createdAt", item.createdAt)
                        item.effect?.let { put("effect", it) }
                    })
                }
            }.toString()
        )
    }

    // ------------------------------------------------------------ files

    private fun read(file: File): String? =
        runCatching { if (file.exists()) file.readText() else null }.getOrNull()

    /** Write to a sibling then rename, so a kill mid-write cannot truncate the real file. */
    private fun write(file: File, text: String) {
        runCatching {
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(text)
            if (!tmp.renameTo(file)) {
                file.writeText(text)
                tmp.delete()
            }
        }
    }

    /** How many messages each channel had when it was last opened, so an unread dot can be drawn. */
    fun loadChannelSeen(): Map<String, Int> {
        return runCatching {
            val raw = channelSeenFile.takeIf { it.exists() }?.readText() ?: return emptyMap()
            val o = org.json.JSONObject(raw)
            val out = HashMap<String, Int>()
            o.keys().forEach { k -> out[k] = o.optInt(k, 0) }
            out
        }.getOrDefault(emptyMap())
    }

    // ------------------------------------------------------------ streak history

    /** Last streak seen per peer, so a streak that lapses can be named as broken. */
    fun loadStreakHistory(): Map<String, StreakMemory> {
        val raw = read(streaksFile) ?: return emptyMap()
        return runCatching {
            val o = JSONObject(raw)
            val out = HashMap<String, StreakMemory>()
            o.keys().forEach { peer ->
                val row = o.optJSONObject(peer) ?: return@forEach
                out[peer] = StreakMemory(row.optInt("count", 0), row.optLong("at", 0L))
            }
            out
        }.getOrDefault(emptyMap())
    }

    fun saveStreakHistory(history: Map<String, StreakMemory>) {
        runCatching {
            val o = JSONObject()
            history.forEach { (peer, mem) ->
                o.put(peer, JSONObject().put("count", mem.count).put("at", mem.at))
            }
            streaksFile.writeText(o.toString())
        }
    }

    // ------------------------------------------------------------ announcements and notices

    /** Announcement ids dismissed on this device, so a banner does not nag on every launch. */
    fun loadDismissedAnnouncements(): Set<String> {
        val o = runCatching { JSONObject(read(noticesFile) ?: return emptySet()) }.getOrNull() ?: return emptySet()
        val arr = o.optJSONArray("dismissed") ?: return emptySet()
        return (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { v -> v.isNotEmpty() } }.toSet()
    }

    fun saveDismissedAnnouncements(ids: Set<String>) {
        writeNotices(dismissed = ids.toList())
    }

    /** Notice ids already shown, newest last, capped so the file stays small. */
    fun loadSeenNotices(): List<String> {
        val o = runCatching { JSONObject(read(noticesFile) ?: return emptyList()) }.getOrNull() ?: return emptyList()
        val arr = o.optJSONArray("seen") ?: return emptyList()
        return (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { v -> v.isNotEmpty() } }
    }

    fun saveSeenNotices(ids: List<String>) {
        writeNotices(seen = ids.takeLast(200))
    }

    /** When the last full-screen wave was shown, so one wave is not shown twice. */
    fun loadLastWave(): Long {
        val o = runCatching { JSONObject(read(noticesFile) ?: return 0L) }.getOrNull() ?: return 0L
        return o.optLong("lastWave", 0L)
    }

    fun saveLastWave(at: Long) {
        runCatching {
            val o = runCatching { JSONObject(read(noticesFile) ?: "{}") }.getOrNull() ?: JSONObject()
            o.put("lastWave", at)
            noticesFile.writeText(o.toString())
        }
    }

    private fun writeNotices(dismissed: List<String>? = null, seen: List<String>? = null) {
        runCatching {
            val o = runCatching { JSONObject(read(noticesFile) ?: "{}") }.getOrNull() ?: JSONObject()
            if (dismissed != null) o.put("dismissed", JSONArray(dismissed))
            if (seen != null) o.put("seen", JSONArray(seen))
            noticesFile.writeText(o.toString())
        }
    }

    fun saveChannelSeen(seen: Map<String, Int>) {
        runCatching {
            val o = org.json.JSONObject()
            seen.forEach { (k, v) -> o.put(k, v) }
            channelSeenFile.writeText(o.toString())
        }
    }

}

data class SavedSession(
    val refresh: String,
    val userId: String,
    val access: String?,
    val expiresAt: Long
)

data class Cache(
    val profiles: Map<String, Profile> = emptyMap(),
    val friendships: List<Friendship> = emptyList(),
    val lastByPeer: Map<String, Message> = emptyMap(),
    val threads: Map<String, List<Message>> = emptyMap(),
    val meId: String? = null,
    val theme: String? = null
)

data class OutboxItem(
    val localId: String,
    val peer: String,
    val body: String,
    val replyTo: String?,
    val createdAt: Long,
    /** A message effect chosen for this message, carried through the outbox so it survives offline. */
    val effect: String? = null
)

