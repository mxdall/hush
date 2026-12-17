package com.mxdall.hush.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

/**
 * Supabase REST, storage and auth, the same project the web client and the iOS
 * app talk to: https://mxdall.github.io/hush/ and the iOS sources in the same
 * repo. Kept deliberately close to ios/Hush/API.swift so the three clients
 * behave the same way against the same rows.
 */
object Api {

    const val BASE = "https://qgdicbumwnqahjxunlma.supabase.co"
    const val ANON = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"

    private const val JSON = "application/json"

    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    class ApiError(val detail: String, val code: Int = 0) : Exception(detail) {
        val isInvalidCredentials: Boolean
            get() {
                val m = detail.lowercase(Locale.US)
                return m.contains("invalid login credentials") || m.contains("invalid_grant")
            }

        val isAlreadyRegistered: Boolean
            get() {
                val m = detail.lowercase(Locale.US)
                return m.contains("already registered") || m.contains("already exists") || m.contains("user already")
            }

        val isDeadSession: Boolean
            get() = code == 401 && !isInvalidCredentials
    }

    // ------------------------------------------------------------ plumbing

    private fun url(path: String, query: String = ""): String {
        val base = BASE + "/" + path
        return if (query.isEmpty()) base else "$base?$query"
    }

    /** Cheap counters for the You tab, so a slow build can be told apart from a busy one. */
    @Volatile var requestCount = 0L
        private set
    @Volatile var bytesIn = 0L
        private set

    private fun exec(
        path: String,
        query: String = "",
        method: String = "GET",
        token: String? = null,
        body: RequestBody? = null,
        prefer: String? = null
    ): String {
        val builder = Request.Builder()
            .url(url(path, query))
            .header("apikey", ANON)
            .header("Accept", JSON)
        if (token != null) builder.header("Authorization", "Bearer $token")
        if (prefer != null) builder.header("Prefer", prefer)
        builder.method(method, body ?: if (method == "GET" || method == "DELETE") null else "".toRequestBody(JSON.toMediaType()))

        client.newCall(builder.build()).execute().use { res ->
            val text = res.body?.string().orEmpty()
            requestCount += 1
            bytesIn += text.length.toLong()
            if (!res.isSuccessful) throw ApiError(errorMessage(text, res.code), res.code)
            return text
        }
    }

    private fun jsonBody(payload: JSONObject): RequestBody =
        payload.toString().toRequestBody(JSON.toMediaType())

    private fun errorMessage(raw: String, code: Int): String {
        if (raw.isNotBlank()) {
            runCatching {
                val o = JSONObject(raw)
                for (key in listOf("error_description", "msg", "message", "error")) {
                    val v = o.text(key)
                    if (!v.isNullOrBlank()) return v
                }
            }
        }
        if (raw.isNotBlank() && raw.length < 300) return raw
        return "Something went wrong ($code)."
    }

    private fun arrayOf(raw: String): List<JSONObject> {
        if (raw.isBlank()) return emptyList()
        return runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    private fun objectOf(raw: String): JSONObject? =
        runCatching { JSONObject(raw) }.getOrNull()

    // ------------------------------------------------------------ auth

    suspend fun signIn(username: String, password: String): AuthTokens = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().apply {
            put("email", username + "@hush.local")
            put("password", password)
        })
        tokens(exec("auth/v1/token", "grant_type=password", "POST", body = body))
    }

    suspend fun signUp(username: String, password: String, display: String): AuthTokens = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().apply {
            put("email", username + "@hush.local")
            put("password", password)
            put("data", JSONObject().apply {
                put("username", username)
                put("display_name", display.ifBlank { username })
            })
        })
        tokens(exec("auth/v1/signup", "", "POST", body = body))
    }

    suspend fun refresh(refreshToken: String): AuthTokens = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().put("refresh_token", refreshToken))
        tokens(exec("auth/v1/token", "grant_type=refresh_token", "POST", body = body))
    }

    private fun tokens(raw: String): AuthTokens {
        val o = objectOf(raw) ?: throw ApiError("Sign-in did not return a session.")
        val access = o.text("access_token") ?: throw ApiError("Sign-in did not return a session.")
        val refresh = o.text("refresh_token") ?: throw ApiError("Sign-in did not return a session.")
        val user = o.obj("user")?.text("id")
        return AuthTokens(access, refresh, o.optLong("expires_in", 3600L), user)
    }

    /** The signed-in user straight from GoTrue. Used after an OAuth sign-in. */
    suspend fun authUser(token: String): Pair<String, String?> = withContext(Dispatchers.IO) {
        val o = objectOf(exec("auth/v1/user", token = token))
            ?: throw ApiError("Google sign-in did not return an account.")
        val id = o.text("id") ?: throw ApiError("Google sign-in did not return an account.")
        id to o.text("email")
    }

    // ------------------------------------------------------------ profiles

    suspend fun profile(id: String, token: String): Profile? = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/profiles", "select=*&id=eq.$id&limit=1", token = token))
            .firstOrNull()?.let { Profile.from(it) }
    }

    suspend fun profiles(ids: List<String>, token: String): List<Profile> {
        if (ids.isEmpty()) return emptyList()
        return withContext(Dispatchers.IO) {
            val list = ids.joinToString(",")
            arrayOf(exec("rest/v1/profiles", "select=*&id=in.($list)", token = token))
                .map { Profile.from(it) }
        }
    }

    suspend fun createProfile(id: String, username: String, token: String): Profile? =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("id", id)
                put("username", username)
                put("display_name", username)
            })
            arrayOf(exec("rest/v1/profiles", "", "POST", token = token, body = body, prefer = "return=representation"))
                .firstOrNull()?.let { Profile.from(it) }
        }

    suspend fun updateProfile(id: String, fields: JSONObject, token: String): Profile? =
        withContext(Dispatchers.IO) {
            arrayOf(
                exec(
                    "rest/v1/profiles", "id=eq.$id", "PATCH",
                    token = token, body = jsonBody(fields), prefer = "return=representation"
                )
            ).firstOrNull()?.let { Profile.from(it) }
        }

    suspend fun searchProfiles(needle: String, token: String): List<Profile> =
        withContext(Dispatchers.IO) {
            arrayOf(exec("rest/v1/profiles", "select=*&username=ilike.*$needle*&limit=20", token = token))
                .map { Profile.from(it) }
        }

    // ------------------------------------------------------------ friends

    suspend fun friendships(uid: String, token: String): List<Friendship> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/friendships",
                "select=*&or=(requester.eq.$uid,addressee.eq.$uid)&order=created_at.desc",
                token = token
            )
        ).map { Friendship.from(it) }
    }

    suspend fun addFriendship(requester: String, addressee: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("requester", requester)
                put("addressee", addressee)
            })
            exec("rest/v1/friendships", "", "POST", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun acceptFriendship(id: String, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().apply {
            put("status", "accepted")
            put("responded_at", isoNow())
        })
        exec("rest/v1/friendships", "id=eq.$id", "PATCH", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    suspend fun deleteFriendship(id: String, token: String) = withContext(Dispatchers.IO) {
        exec("rest/v1/friendships", "id=eq.$id", "DELETE", token = token)
        Unit
    }

    // ------------------------------------------------------------ messages

    suspend fun recentMessages(uid: String, token: String): List<Message> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/messages",
                "select=*&or=(sender.eq.$uid,recipient.eq.$uid)&order=created_at.desc&limit=400",
                token = token
            )
        ).map { Message.from(it) }
    }

    /**
     * Only what arrived since a timestamp, for the five second poll. The full 400 row sweep is the
     * biggest thing the app fetched, and in a quiet minute it returns the same rows every time.
     */
    suspend fun messagesSince(uid: String, since: String, token: String): List<Message> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/messages",
                // the + in "+00:00" has to be encoded or the server reads it as a space
                "select=*&or=(sender.eq.$uid,recipient.eq.$uid)&created_at=gte." +
                    since.replace("+", "%2B") +
                    "&order=created_at.desc&limit=400",
                token = token
            )
        ).map { Message.from(it) }
    }

    /**
     * Newest first with a limit, then flipped: LIMIT runs after ORDER BY, so an
     * ascending request would return the OLDEST messages in the thread.
     */
    suspend fun thread(me: String, peer: String, token: String): List<Message> = withContext(Dispatchers.IO) {
        val q = "select=*&or=(and(sender.eq.$me,recipient.eq.$peer),and(sender.eq.$peer,recipient.eq.$me))" +
            "&order=created_at.desc&limit=80"
        arrayOf(exec("rest/v1/messages", q, token = token)).map { Message.from(it) }.reversed()
    }

    suspend fun sendMessage(
        me: String,
        peer: String,
        body: String,
        replyTo: String?,
        token: String,
        effect: String? = null,
        expiresAt: String? = null
    ): Message =
        withContext(Dispatchers.IO) {
            val payload = JSONObject().apply {
                put("sender", me)
                put("recipient", peer)
                put("body", body)
                if (replyTo != null) put("reply_to", replyTo)
                if (effect != null) put("attachment_meta", JSONObject().put("effect", effect))
                if (expiresAt != null) put("expires_at", expiresAt)
            }
            arrayOf(
                exec("rest/v1/messages", "", "POST", token = token, body = jsonBody(payload), prefer = "return=representation")
            ).firstOrNull()?.let { row ->
                val parsed = Message.from(row)
                // PostgREST answers a row level security refusal with an empty body, and parsing
                // that produced a message with no id: it looked sent, then vanished on the next
                // poll because the server never had it.
                if (parsed.id.isBlank()) {
                    throw ApiError("The server did not store the message (empty row returned).", 200)
                }
                parsed
            } ?: throw ApiError("Message did not send.", 0)
        }

    suspend fun sendAttachment(
        me: String,
        peer: String,
        url: String,
        type: String,
        caption: String?,
        meta: JSONObject?,
        replyTo: String?,
        token: String
    ): Message = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("sender", me)
            put("recipient", peer)
            put("attachment_url", url)
            put("attachment_type", type)
            if (!caption.isNullOrBlank()) put("body", caption)
            if (meta != null) put("attachment_meta", meta)
            if (replyTo != null) put("reply_to", replyTo)
        }
        arrayOf(
            exec("rest/v1/messages", "", "POST", token = token, body = jsonBody(payload), prefer = "return=representation")
        ).firstOrNull()?.let { Message.from(it) } ?: throw ApiError("Message did not send.")
    }

    suspend fun markSeen(peer: String, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().put("peer", peer))
        exec("rest/v1/rpc/mark_messages_seen", "", "POST", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    // ------------------------------------------------------------ storage

    /** Reports 0..1 as the bytes go out, so a slow upload can show real progress. */
    private class ProgressBody(
        private val bytes: ByteArray,
        private val type: okhttp3.MediaType?,
        private val onProgress: (Float) -> Unit
    ) : RequestBody() {
        override fun contentType() = type
        override fun contentLength() = bytes.size.toLong()
        override fun writeTo(sink: okio.BufferedSink) {
            val chunk = 32 * 1024
            var sent = 0
            while (sent < bytes.size) {
                val n = minOf(chunk, bytes.size - sent)
                sink.write(bytes, sent, n)
                sent += n
                onProgress(sent.toFloat() / bytes.size.toFloat())
            }
            sink.flush()
        }
    }

    suspend fun uploadMedia(
        path: String,
        bytes: ByteArray,
        contentType: String,
        token: String,
        onProgress: ((Float) -> Unit)? = null
    ): String =
        withContext(Dispatchers.IO) {
            val req = Request.Builder()
                .url("$BASE/storage/v1/object/media/$path")
                .header("apikey", ANON)
                .header("Authorization", "Bearer $token")
                .header("Content-Type", contentType)
                .header("x-upsert", "true")
                .post(
                    if (onProgress != null) ProgressBody(bytes, contentType.toMediaType(), onProgress)
                    else bytes.toRequestBody(contentType.toMediaType())
                )
                .build()
            client.newCall(req).execute().use { res ->
                val text = res.body?.string().orEmpty()
                if (!res.isSuccessful) throw ApiError(errorMessage(text, res.code), res.code)
            }
            "$BASE/storage/v1/object/public/media/$path"
        }

    // ------------------------------------------------------------ reactions

    suspend fun reactions(ids: List<String>, token: String): List<Reaction> {
        if (ids.isEmpty()) return emptyList()
        return withContext(Dispatchers.IO) {
            val list = ids.joinToString(",")
            arrayOf(
                exec("rest/v1/message_reactions", "select=message_id,user_id,emoji&message_id=in.($list)", token = token)
            ).map { Reaction.from(it) }
        }
    }

    suspend fun setReaction(messageId: String, userId: String, emoji: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("message_id", messageId)
                put("user_id", userId)
                put("emoji", emoji)
            })
            exec(
                "rest/v1/message_reactions", "on_conflict=message_id,user_id", "POST",
                token = token, body = body, prefer = "resolution=merge-duplicates,return=minimal"
            )
            Unit
        }

    suspend fun clearReaction(messageId: String, userId: String, token: String) =
        withContext(Dispatchers.IO) {
            exec("rest/v1/message_reactions", "message_id=eq.$messageId&user_id=eq.$userId", "DELETE", token = token)
            Unit
        }

    // ------------------------------------------------------------ marks (pin, star)

    suspend fun marks(me: String, token: String): Map<String, Set<String>> = withContext(Dispatchers.IO) {
        val out = HashMap<String, MutableSet<String>>()
        arrayOf(
            exec("rest/v1/message_marks", "select=message_id,kind&user_id=eq.$me", token = token)
        ).forEach { o ->
            val id = o.text("message_id") ?: return@forEach
            val kind = o.text("kind") ?: return@forEach
            out.getOrPut(id) { HashSet() }.add(kind)
        }
        out
    }

    suspend fun addMark(messageId: String, userId: String, kind: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("message_id", messageId)
                put("user_id", userId)
                put("kind", kind)
            })
            exec(
                "rest/v1/message_marks", "on_conflict=message_id,user_id,kind", "POST",
                token = token, body = body, prefer = "resolution=merge-duplicates,return=minimal"
            )
            Unit
        }

    suspend fun removeMark(messageId: String, userId: String, kind: String, token: String) =
        withContext(Dispatchers.IO) {
            exec(
                "rest/v1/message_marks",
                "message_id=eq.$messageId&user_id=eq.$userId&kind=eq.$kind",
                "DELETE", token = token
            )
            Unit
        }

    // ------------------------------------------------------------ presence + typing

    suspend fun presences(ids: List<String>, token: String): List<Presence> {
        if (ids.isEmpty()) return emptyList()
        return withContext(Dispatchers.IO) {
            val list = ids.joinToString(",")
            arrayOf(exec("rest/v1/presence", "select=*&user_id=in.($list)", token = token))
                .map { Presence.from(it) }
        }
    }

    suspend fun beatPresence(userId: String, visible: Boolean, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().apply {
            put("user_id", userId)
            put("last_seen", isoNow())
            put("visible", visible)
        })
        exec(
            "rest/v1/presence", "on_conflict=user_id", "POST",
            token = token, body = body, prefer = "resolution=merge-duplicates,return=minimal"
        )
        Unit
    }

    suspend fun pingTyping(userId: String, peerId: String, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().apply {
            put("user_id", userId)
            put("peer_id", peerId)
            put("updated_at", isoNow())
        })
        exec(
            "rest/v1/typing", "on_conflict=user_id,peer_id", "POST",
            token = token, body = body, prefer = "resolution=merge-duplicates,return=minimal"
        )
        Unit
    }

    suspend fun peerTyping(peerId: String, me: String, token: String): String? = withContext(Dispatchers.IO) {
        arrayOf(
            exec("rest/v1/typing", "select=updated_at&user_id=eq.$peerId&peer_id=eq.$me&limit=1", token = token)
        ).firstOrNull()?.text("updated_at")
    }

    // ------------------------------------------------------------ chat themes

    suspend fun chatThemes(owner: String, token: String): Map<String, String> = withContext(Dispatchers.IO) {
        val out = HashMap<String, String>()
        arrayOf(exec("rest/v1/chat_themes", "select=peer,theme&owner=eq.$owner", token = token)).forEach {
            val peer = it.text("peer")
            val theme = it.text("theme")
            if (peer != null && theme != null) out[peer] = theme
        }
        out
    }

    suspend fun setChatTheme(owner: String, peer: String, theme: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("owner", owner)
                put("peer", peer)
                put("theme", theme)
            })
            exec(
                "rest/v1/chat_themes", "on_conflict=owner,peer", "POST",
                token = token, body = body, prefer = "resolution=merge-duplicates,return=minimal"
            )
            Unit
        }

    suspend fun clearChatTheme(owner: String, peer: String, token: String) = withContext(Dispatchers.IO) {
        exec("rest/v1/chat_themes", "owner=eq.$owner&peer=eq.$peer", "DELETE", token = token)
        Unit
    }

    // ------------------------------------------------------------ groups

    data class GroupRow(val id: String, val name: String, val emoji: String, val created_by: String?)

    suspend fun groups(token: String): List<GroupRow> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/groups", "select=*&order=created_at.asc", token = token)).mapNotNull { o ->
            val id = o.text("id") ?: return@mapNotNull null
            GroupRow(id, o.text("name") ?: "Group", o.text("emoji") ?: "\uD83D\uDC65", o.text("created_by"))
        }
    }

    suspend fun groupMembers(token: String): List<Pair<String, String>> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/group_members", "select=group_id,user_id", token = token)).mapNotNull { o ->
            val g = o.text("group_id") ?: return@mapNotNull null
            val u = o.text("user_id") ?: return@mapNotNull null
            g to u
        }
    }

    suspend fun createGroup(id: String, name: String, createdBy: String, members: List<String>, token: String) =
        withContext(Dispatchers.IO) {
            val group = jsonBody(JSONObject().apply {
                put("id", id)
                put("name", name)
                put("emoji", "\uD83D\uDC65")
                put("created_by", createdBy)
            })
            exec("rest/v1/groups", "", "POST", token = token, body = group, prefer = "return=minimal")
            val rows = JSONArray().apply {
                put(JSONObject().apply { put("group_id", id); put("user_id", createdBy) })
                members.filter { it != createdBy }.forEach { uid ->
                    put(JSONObject().apply { put("group_id", id); put("user_id", uid) })
                }
            }
            exec(
                "rest/v1/group_members", "", "POST", token = token,
                body = rows.toString().toRequestBody("application/json".toMediaType()), prefer = "return=minimal"
            )
            Unit
        }

    suspend fun groupMessages(groupId: String, token: String): List<Message> = withContext(Dispatchers.IO) {
        arrayOf(
            exec("rest/v1/group_messages", "select=*&group_id=eq.$groupId&order=created_at.desc&limit=80", token = token)
        ).map { Message.from(it) }.reversed()
    }

    suspend fun sendGroupMessage(groupId: String, sender: String, body: String, token: String): Message? =
        withContext(Dispatchers.IO) {
            val payload = JSONObject().apply {
                put("group_id", groupId)
                put("sender", sender)
                put("body", body)
            }
            arrayOf(
                exec("rest/v1/group_messages", "", "POST", token = token, body = jsonBody(payload), prefer = "return=representation")
            ).firstOrNull()?.let { Message.from(it) }
        }

    suspend fun leaveGroup(groupId: String, token: String) = withContext(Dispatchers.IO) {
        exec("rest/v1/rpc/leave_group", "", "POST", token = token, body = jsonBody(JSONObject().put("gid", groupId)))
        Unit
    }

    // ------------------------------------------------------------ calls

    suspend fun insertCall(id: String, caller: String, callee: String, kind: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("id", id)
                put("caller", caller)
                put("callee", callee)
                put("kind", kind)
                put("status", "ringing")
            })
            exec("rest/v1/calls", "", "POST", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun updateCall(id: String, status: String, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().put("status", status))
        exec("rest/v1/calls", "id=eq.$id", "PATCH", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    suspend fun calls(me: String, token: String): List<CallRow> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/calls",
                "select=*&or=(caller.eq.$me,callee.eq.$me)&order=created_at.desc&limit=50",
                token = token
            )
        ).map { CallRow.from(it) }
    }

    /** Every call between me and one peer, oldest first, for the entries shown in the chat. */
    suspend fun callsWith(me: String, peer: String, token: String): List<CallRow> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/calls",
                "select=*&or=(and(caller.eq.$me,callee.eq.$peer),and(caller.eq.$peer,callee.eq.$me))&order=created_at.asc&limit=40",
                token = token
            )
        ).map { CallRow.from(it) }
    }

    suspend fun ringingCalls(me: String, token: String): List<CallRow> = withContext(Dispatchers.IO) {
        arrayOf(
            exec("rest/v1/calls", "select=*&callee=eq.$me&status=eq.ringing&order=created_at.desc&limit=1", token = token)
        ).map { CallRow.from(it) }
    }

    // ------------------------------------------------------------ streaks

    /**
     * The streak source of truth: the public.chat_streaks view, one unordered
     * row per conversation (user_a is the lower id, user_b the higher), counting
     * consecutive UTC days where both people wrote. A missing row means the
     * streak is broken, not zero. Returns null if the view is not there yet.
     */
    suspend fun recordVideoShare(videoId: String, me: String, token: String) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("video_id", videoId)
            put("user_id", me)
        }
        exec("rest/v1/video_shares", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    // ------------------------------------------------------------ group calls

    suspend fun insertGroupCall(
        id: String,
        groupId: String,
        startedBy: String,
        kind: String,
        token: String
    ) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("id", id)
            put("group_id", groupId)
            put("started_by", startedBy)
            put("kind", kind)
            put("status", "ringing")
        }
        exec("rest/v1/group_calls", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    suspend fun addGroupCallMember(callId: String, userId: String, status: String, token: String) =
        withContext(Dispatchers.IO) {
            val payload = JSONObject().apply {
                put("call_id", callId)
                put("user_id", userId)
                put("status", status)
                if (status == "joined") put("joined_at", java.time.Instant.now().toString())
            }
            exec(
                "rest/v1/group_call_members",
                "on_conflict=call_id,user_id",
                "POST",
                token = token,
                body = jsonBody(payload),
                prefer = "return=minimal,resolution=merge-duplicates"
            )
            Unit
        }

    suspend fun groupCallMembers(callId: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/group_call_members", "select=*&call_id=eq.$callId", token = token))
    }

    suspend fun groupCallsFor(me: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/group_calls",
                "select=*&status=eq.ringing&order=created_at.desc&limit=5",
                token = token
            )
        )
    }

    suspend fun updateGroupCall(id: String, status: String, token: String) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("status", status)
            if (status == "ended") put("ended_at", java.time.Instant.now().toString())
        }
        exec("rest/v1/group_calls", "id=eq.$id", "PATCH", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    // ------------------------------------------------------------ app state and notices

    /** Public state anyone can read: announcements, per-platform maintenance, feature flags. */
    suspend fun appPublicState(token: String?): JSONObject = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/app_public_state", "", "POST",
            token = token, body = jsonBody(JSONObject())
        )
        runCatching { JSONObject(raw) }.getOrElse { JSONObject() }
    }

    /** Notices aimed at me, which need my token. */
    suspend fun myNotices(token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/my_notices", "", "POST",
            token = token, body = jsonBody(JSONObject())
        )
        runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    suspend fun noticesSeen(ids: List<String>, token: String) = withContext(Dispatchers.IO) {
        val payload = JSONObject().put("p_ids", JSONArray(ids))
        exec("rest/v1/rpc/notices_seen", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    // ------------------------------------------------------------ roles

    /**
     * public.roles_all(): a map of user id to that user's live roles, already ordered highest
     * rank first by the server. Returns the raw JSON so the caller can keep the order.
     */
    suspend fun rolesAll(token: String): org.json.JSONObject = withContext(Dispatchers.IO) {
        val raw = exec("rest/v1/rpc/roles_all", "", "POST", token = token, body = jsonBody(JSONObject()))
        runCatching { JSONObject(raw) }.getOrElse { JSONObject() }
    }

    // ------------------------------------------------------------ group channels

    suspend fun groupChannels(groupId: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/group_channels_for", "", "POST",
            token = token, body = jsonBody(JSONObject().put("p_group", groupId))
        )
        runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    /** Messages pinned in one channel, newest pin first, as the server orders them. */
    suspend fun channelPins(channelId: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/channel_pins", "", "POST",
            token = token, body = jsonBody(JSONObject().put("p_channel", channelId))
        )
        runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    suspend fun messagePin(messageId: String, pinned: Boolean, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().put("p_message", messageId).put("p_pinned", pinned))
        exec("rest/v1/rpc/message_pin", "", "POST", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    suspend fun channelPerms(channelId: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/channel_perms", "", "POST",
            token = token, body = jsonBody(JSONObject().put("p_channel", channelId))
        )
        runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    suspend fun channelPermSet(
        channelId: String,
        role: String,
        canRead: Boolean,
        canPost: Boolean,
        token: String
    ) = withContext(Dispatchers.IO) {
        val body = jsonBody(
            JSONObject()
                .put("p_channel", channelId)
                .put("p_role", role)
                .put("p_can_read", canRead)
                .put("p_can_post", canPost)
        )
        exec("rest/v1/rpc/channel_perm_set", "", "POST", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    suspend fun channelPermClear(channelId: String, role: String, token: String) = withContext(Dispatchers.IO) {
        val body = jsonBody(JSONObject().put("p_channel", channelId).put("p_role", role))
        exec("rest/v1/rpc/channel_perm_clear", "", "POST", token = token, body = body, prefer = "return=minimal")
        Unit
    }

    /** The owner's active shouts: the announcement bar row and the wave row, newest first. */
    suspend fun ownerShouts(token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/owner_shouts",
                "select=*&active=eq.true&order=created_at.desc&limit=10",
                token = token
            )
        )
    }

    /** Every role the server knows, for the channel permission picker. */
    suspend fun rolesCatalog(token: String?): List<JSONObject> = withContext(Dispatchers.IO) {
        val raw = exec("rest/v1/rpc/roles_catalog", "", "POST", token = token, body = jsonBody(JSONObject()))
        runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
    }

    suspend fun channelCreate(groupId: String, name: String, kind: String, token: String): String? =
        withContext(Dispatchers.IO) {
            val raw = exec(
                "rest/v1/rpc/channel_create", "", "POST",
                token = token,
                body = jsonBody(JSONObject().put("p_group", groupId).put("p_name", name).put("p_kind", kind))
            )
            raw.trim().trim('"').takeIf { it.isNotBlank() }
        }

    suspend fun channelRename(channelId: String, name: String, token: String): Boolean =
        withContext(Dispatchers.IO) {
            val raw = exec(
                "rest/v1/rpc/channel_rename", "", "POST",
                token = token,
                body = jsonBody(JSONObject().put("p_channel", channelId).put("p_name", name))
            )
            raw.trim().equals("true", ignoreCase = true)
        }

    suspend fun channelDelete(channelId: String, token: String): Boolean = withContext(Dispatchers.IO) {
        val raw = exec(
            "rest/v1/rpc/channel_delete", "", "POST",
            token = token, body = jsonBody(JSONObject().put("p_channel", channelId))
        )
        raw.trim().equals("true", ignoreCase = true)
    }

    suspend fun channelMessages(channelId: String, limit: Int, token: String): List<JSONObject> =
        withContext(Dispatchers.IO) {
            val raw = exec(
                "rest/v1/rpc/channel_messages", "", "POST",
                token = token,
                body = jsonBody(JSONObject().put("p_channel", channelId).put("p_limit", limit))
            )
            runCatching { JSONArray(raw).toObjectList() }.getOrElse { emptyList() }
        }

    /** A channel message is a plain insert into group_messages; the trigger fills channel_id. */
    suspend fun sendChannelMessage(
        groupId: String,
        sender: String,
        body: String,
        channelId: String,
        replyTo: String?,
        token: String
    ) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("group_id", groupId)
            put("sender", sender)
            put("body", body)
            put("channel_id", channelId)
            if (replyTo != null) put("reply_to", replyTo)
        }
        exec("rest/v1/group_messages", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    // ------------------------------------------------------------ stories

    /** RLS already hides expired stories and applies the audience rule, so no client-side filtering. */
    suspend fun stories(token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/stories", "select=*&order=created_at.desc&limit=60", token = token))
    }

    suspend fun addStory(
        owner: String,
        kind: String,
        mediaUrl: String,
        caption: String?,
        audience: String,
        token: String
    ) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("owner", owner)
            put("kind", kind)
            put("media_url", mediaUrl)
            if (!caption.isNullOrBlank()) put("caption", caption)
            put("audience", audience)
        }
        exec("rest/v1/stories", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    /** One row per viewer per story; a repeat insert for the same pair does nothing. */
    suspend fun markStorySeen(storyId: String, viewer: String, token: String) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("story_id", storyId)
            put("viewer", viewer)
        }
        exec(
            "rest/v1/story_views",
            "on_conflict=story_id,viewer",
            "POST",
            token = token,
            body = jsonBody(payload),
            prefer = "return=minimal,resolution=ignore-duplicates"
        )
        Unit
    }

    suspend fun deleteStory(storyId: String, token: String) = withContext(Dispatchers.IO) {
        exec("rest/v1/stories", "id=eq.$storyId", "DELETE", token = token, prefer = "return=minimal")
        Unit
    }

    /** Everyone who watched one of my stories; the owner can read all views of their own rows. */
    suspend fun storyViewers(storyId: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(
            exec(
                "rest/v1/story_views",
                "select=*&story_id=eq.$storyId&order=seen_at.desc",
                token = token
            )
        )
    }

    suspend fun storyViews(token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/story_views", "select=*", token = token))
    }

    // ------------------------------------------------------------ chat preferences

    suspend fun chatPrefs(me: String, token: String): List<JSONObject> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/chat_prefs", "select=*&user_id=eq.$me", token = token))
    }

    /**
     * One row per (user_id, peer). A null field is written as an explicit null so clearing a
     * mute or un-archiving actually clears it; merge-duplicates makes it an upsert.
     */
    suspend fun setChatPref(
        me: String,
        peer: String,
        mutedUntil: String?,
        archivedAt: String?,
        disappearSeconds: Int?,
        token: String
    ) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("user_id", me)
            put("peer", peer)
            put("muted_until", mutedUntil ?: JSONObject.NULL)
            put("archived_at", archivedAt ?: JSONObject.NULL)
            put("disappear_seconds", disappearSeconds ?: JSONObject.NULL)
        }
        exec(
            "rest/v1/chat_prefs",
            "on_conflict=user_id,peer",
            "POST",
            token = token,
            body = jsonBody(payload),
            prefer = "return=minimal,resolution=merge-duplicates"
        )
        Unit
    }

    // ------------------------------------------------------------ stickers

    suspend fun stickers(me: String, token: String): List<String> = withContext(Dispatchers.IO) {
        arrayOf(
            exec("rest/v1/stickers", "select=*&owner=eq.$me&order=created_at.desc", token = token)
        ).mapNotNull { it.text("url") }
    }

    suspend fun addSticker(owner: String, url: String, token: String) = withContext(Dispatchers.IO) {
        val payload = JSONObject().apply {
            put("owner", owner)
            put("url", url)
        }
        exec("rest/v1/stickers", "", "POST", token = token, body = jsonBody(payload), prefer = "return=minimal")
        Unit
    }

    suspend fun chatStreaks(me: String, token: String): Map<String, Streak>? =
        withContext(Dispatchers.IO) {
            try {
                val out = HashMap<String, Streak>()
                arrayOf(
                    exec(
                        "rest/v1/chat_streaks",
                        "select=user_a,user_b,count,counted_today",
                        token = token
                    )
                ).forEach { o ->
                    val a = o.text("user_a") ?: return@forEach
                    val b = o.text("user_b") ?: return@forEach
                    val peer = if (a == me) b else a
                    // the view decides this, in UTC, so every platform agrees
                    out[peer] = Streak(o.optInt("count", 0), o.optBoolean("counted_today", false))
                }
                out
            } catch (e: ApiError) {
                if (e.code == 404) null else throw e
            }
        }

    // ------------------------------------------------------------ videos

    data class VideoRow(
        val id: String,
        val owner: String?,
        val video_url: String?,
        val caption: String?,
        val created_at: String?,
        val audience: String?,
        val pinned: Boolean,
        val featured: Boolean
    )

    suspend fun videos(token: String): List<VideoRow> = withContext(Dispatchers.IO) {
        arrayOf(exec("rest/v1/videos", "select=*&order=created_at.desc&limit=60", token = token)).mapNotNull { o ->
            val id = o.text("id") ?: return@mapNotNull null
            VideoRow(
                id,
                o.text("owner"),
                o.text("video_url"),
                o.text("caption"),
                o.text("created_at"),
                o.text("audience") ?: "everyone",
                o.optBoolean("pinned", false),
                o.optBoolean("featured", false)
            )
        }
    }

    suspend fun videoPairs(table: String, ids: List<String>, token: String): List<Pair<String, String>> {
        if (ids.isEmpty()) return emptyList()
        return withContext(Dispatchers.IO) {
            val list = ids.joinToString(",")
            arrayOf(exec("rest/v1/$table", "select=video_id,user_id&video_id=in.($list)", token = token))
                .mapNotNull { o ->
                    val v = o.text("video_id") ?: return@mapNotNull null
                    val u = o.text("user_id") ?: return@mapNotNull null
                    v to u
                }
        }
    }

    suspend fun addVideoPair(table: String, videoId: String, userId: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("video_id", videoId)
                put("user_id", userId)
            })
            exec("rest/v1/$table", "", "POST", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun removeVideoPair(table: String, videoId: String, userId: String, token: String) =
        withContext(Dispatchers.IO) {
            exec("rest/v1/$table", "video_id=eq.$videoId&user_id=eq.$userId", "DELETE", token = token)
            Unit
        }

    suspend fun postVideo(owner: String, url: String, caption: String?, audience: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("owner", owner)
                put("video_url", url)
                put("audience", audience)
                if (!caption.isNullOrBlank()) put("caption", caption)
            })
            exec("rest/v1/videos", "", "POST", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun setVideoAudience(id: String, audience: String, owner: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().put("audience", audience))
            exec("rest/v1/videos", "id=eq.$id&owner=eq.$owner", "PATCH", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun setVideoPinned(id: String, pinned: Boolean, owner: String, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().put("pinned", pinned))
            exec("rest/v1/videos", "id=eq.$id&owner=eq.$owner", "PATCH", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    /** The owner's own video on their profile: owner_set_featured(vid, on_). */
    suspend fun ownerSetFeatured(id: String, on: Boolean, token: String) =
        withContext(Dispatchers.IO) {
            val body = jsonBody(JSONObject().apply {
                put("vid", id)
                put("on_", on)
            })
            exec("rest/v1/rpc/owner_set_featured", "", "POST", token = token, body = body, prefer = "return=minimal")
            Unit
        }

    suspend fun deleteVideo(id: String, owner: String, token: String) =
        withContext(Dispatchers.IO) {
            exec("rest/v1/videos", "id=eq.$id&owner=eq.$owner", "DELETE", token = token)
            Unit
        }

    // ------------------------------------------------------------ helpers

    fun isoNow(): String {
        val f = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        f.timeZone = TimeZone.getTimeZone("UTC")
        return f.format(Date())
    }
}
