package com.mxdall.hush.core

import org.json.JSONArray
import org.json.JSONObject

internal fun JSONObject.text(key: String): String? =
    if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }

internal fun JSONObject.intOrNull(key: String): Int? =
    if (!has(key) || isNull(key)) null else optInt(key)

internal fun JSONObject.obj(key: String): JSONObject? =
    if (!has(key) || isNull(key)) null else optJSONObject(key)

// ---------------------------------------------------------------- profile

data class Profile(
    val id: String,
    val username: String? = null,
    val display_name: String? = null,
    val role: String? = null,
    val avatar_emoji: String? = null,
    val avatar_url: String? = null,
    val accent: String? = null,
    val ring: String? = null,
    val presence: String? = null,
    val bio: String? = null,
    val pronouns: String? = null,
    val link: String? = null,
    val banner_url: String? = null,
    val banner_style: String? = null,
    val app_theme: String? = null
) {
    val name: String
        get() = display_name?.takeIf { it.isNotBlank() }
            ?: username?.takeIf { it.isNotBlank() }
            ?: "Someone"

    val emoji: String
        get() = avatar_emoji?.takeIf { it.isNotBlank() } ?: "\uD83D\uDE42"

    val handle: String
        get() = username?.takeIf { it.isNotBlank() }?.let { "@$it" } ?: ""

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        username?.let { put("username", it) }
        display_name?.let { put("display_name", it) }
        role?.let { put("role", it) }
        avatar_emoji?.let { put("avatar_emoji", it) }
        avatar_url?.let { put("avatar_url", it) }
        accent?.let { put("accent", it) }
        ring?.let { put("ring", it) }
        presence?.let { put("presence", it) }
        bio?.let { put("bio", it) }
        pronouns?.let { put("pronouns", it) }
        link?.let { put("link", it) }
        banner_url?.let { put("banner_url", it) }
        banner_style?.let { put("banner_style", it) }
        app_theme?.let { put("app_theme", it) }
    }

    companion object {
        fun from(o: JSONObject) = Profile(
            id = o.optString("id"),
            username = o.text("username"),
            display_name = o.text("display_name"),
            role = o.text("role"),
            avatar_emoji = o.text("avatar_emoji"),
            avatar_url = o.text("avatar_url"),
            accent = o.text("accent"),
            ring = o.text("ring"),
            presence = o.text("presence"),
            bio = o.text("bio"),
            pronouns = o.text("pronouns"),
            link = o.text("link"),
            banner_url = o.text("banner_url"),
            banner_style = o.text("banner_style"),
            app_theme = o.text("app_theme")
        )
    }
}

// ---------------------------------------------------------------- friend

data class Friendship(
    val id: String,
    val requester: String? = null,
    val addressee: String? = null,
    val status: String? = null,
    val created_at: String? = null
) {
    fun other(than: String?): String? {
        if (requester == than) return addressee
        if (addressee == than) return requester
        return null
    }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        requester?.let { put("requester", it) }
        addressee?.let { put("addressee", it) }
        status?.let { put("status", it) }
        created_at?.let { put("created_at", it) }
    }

    companion object {
        fun from(o: JSONObject) = Friendship(
            id = o.optString("id"),
            requester = o.text("requester"),
            addressee = o.text("addressee"),
            status = o.text("status"),
            created_at = o.text("created_at")
        )
    }
}

data class Friend(val id: String, val profile: Profile)

// ---------------------------------------------------------------- message

data class Message(
    val id: String,
    val sender: String? = null,
    val recipient: String? = null,
    val body: String? = null,
    val created_at: String? = null,
    val attachment_url: String? = null,
    val attachment_type: String? = null,
    val attachment_name: String? = null,
    val attachment_size: Int? = null,
    val attachment_duration: Int? = null,
    val reply_to: String? = null,
    val seen_at: String? = null,
    /** Still queued in the outbox: written locally, not yet on the server. */
    val pending: Boolean = false,
    /** The server refused it. The user can tap to retry. */
    val failed: Boolean = false,
    /** attachment_meta.effect: slam, loud, gentle or confetti. Null for an ordinary message. */
    val effect: String? = null,
    /** attachment_meta.sticker: an image sent from the sticker sheet, drawn without bubble chrome. */
    val sticker: Boolean = false,
    /** Set when the chat has disappearing messages on; the row is hidden once it passes. */
    val expires_at: String? = null,
    /** Why a send failed, kept on the bubble so it can be shown and retried. */
    val failReason: String? = null
) {
    val text: String
        get() {
            val b = body
            if (!b.isNullOrEmpty()) return b
            return when (attachment_type) {
                "image" -> "Photo"
                "video" -> "Video"
                "audio" -> "Voice note"
                "file" -> attachment_name ?: "File"
                null -> ""
                else -> "Attachment"
            }
        }

    val hasAttachment: Boolean get() = attachment_type != null

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        sender?.let { put("sender", it) }
        recipient?.let { put("recipient", it) }
        body?.let { put("body", it) }
        created_at?.let { put("created_at", it) }
        attachment_url?.let { put("attachment_url", it) }
        attachment_type?.let { put("attachment_type", it) }
        attachment_name?.let { put("attachment_name", it) }
        attachment_size?.let { put("attachment_size", it) }
        attachment_duration?.let { put("attachment_duration", it) }
        reply_to?.let { put("reply_to", it) }
        seen_at?.let { put("seen_at", it) }
        expires_at?.let { put("expires_at", it) }
        failReason?.let { put("fail_reason", it) }
        if (effect != null || sticker) {
            put("attachment_meta", org.json.JSONObject().apply {
                effect?.let { put("effect", it) }
                if (sticker) put("sticker", true)
            })
        }
        if (pending) put("pending", true)
        if (failed) put("failed", true)
    }

    companion object {
        fun from(o: JSONObject): Message {
            val meta = o.obj("attachment_meta")
            return Message(
                id = o.optString("id"),
                sender = o.text("sender"),
                recipient = o.text("recipient"),
                body = o.text("body"),
                created_at = o.text("created_at"),
                attachment_url = o.text("attachment_url"),
                attachment_type = o.text("attachment_type"),
                attachment_name = meta?.text("name"),
                attachment_size = meta?.intOrNull("size"),
                attachment_duration = meta?.intOrNull("duration"),
                reply_to = o.text("reply_to"),
                seen_at = o.text("seen_at"),
                pending = o.optBoolean("pending", false),
                failed = o.optBoolean("failed", false),
                effect = meta?.text("effect"),
                sticker = meta?.optBoolean("sticker", false) == true,
                expires_at = o.text("expires_at"),
                failReason = o.text("fail_reason")
            )
        }
    }
}

// ---------------------------------------------------------------- videos

data class VideoItem(
    val id: String,
    val owner: String,
    val url: String,
    val caption: String?,
    val created_at: String?,
    val likes: Int = 0,
    val saves: Int = 0,
    val liked: Boolean = false,
    val saved: Boolean = false,
    val audience: String = "everyone",
    val pinned: Boolean = false,
    val featured: Boolean = false
)

// ---------------------------------------------------------------- streaks

/**
 * A live streak from the chat_streaks view. [countedToday] is false when the
 * most recent counted day is yesterday, which the UI draws as a grey flame:
 * the streak is alive but today has not been earned yet.
 */
data class Streak(val count: Int, val countedToday: Boolean)

/**
 * The last streak this device saw for a conversation. The view drops the row when a whole day is
 * skipped, so this is what lets the app say a streak broke instead of showing nothing.
 */
data class StreakMemory(val count: Int, val at: Long)

// ---------------------------------------------------------------- presence

data class Presence(
    val user_id: String,
    val last_seen: String? = null,
    val visible: Boolean? = null
) {
    companion object {
        fun from(o: JSONObject) = Presence(
            user_id = o.optString("user_id"),
            last_seen = o.text("last_seen"),
            visible = if (!o.has("visible") || o.isNull("visible")) null else o.optBoolean("visible")
        )
    }
}

// ---------------------------------------------------------------- reactions

data class Reaction(
    val message_id: String,
    val user_id: String,
    val emoji: String
) {
    companion object {
        fun from(o: JSONObject) = Reaction(
            message_id = o.optString("message_id"),
            user_id = o.optString("user_id"),
            emoji = o.optString("emoji")
        )
    }
}

data class ReactionChip(val emoji: String, val count: Int, val mine: Boolean)

// ---------------------------------------------------------------- groups

data class Group(
    val id: String,
    val name: String,
    val emoji: String,
    val created_by: String? = null
)

// ---------------------------------------------------------------- calls

data class CallRow(
    val id: String,
    val caller: String? = null,
    val callee: String? = null,
    val kind: String? = null,
    val status: String? = null,
    val created_at: String? = null
) {
    companion object {
        fun from(o: JSONObject) = CallRow(
            id = o.optString("id"),
            caller = o.text("caller"),
            callee = o.text("callee"),
            kind = o.text("kind"),
            status = o.text("status"),
            created_at = o.text("created_at")
        )
    }
}

// ---------------------------------------------------------------- auth

data class AuthTokens(
    val access: String,
    val refresh: String,
    val expiresIn: Long,
    val userId: String?
)

internal fun JSONArray.toObjectList(): List<JSONObject> {
    val out = ArrayList<JSONObject>(length())
    for (i in 0 until length()) optJSONObject(i)?.let { out.add(it) }
    return out
}

/** One row of public.chat_prefs for a single chat. */
data class ChatPref(
    val mutedUntil: String? = null,
    val archivedAt: String? = null,
    val disappear: Int = 0
)

/** One row of public.stories. Expiry and audience are enforced by RLS, not here. */
data class Story(
    val id: String,
    val owner: String,
    val kind: String = "image",
    val mediaUrl: String = "",
    val caption: String? = null,
    val audience: String = "friends",
    val created_at: String? = null,
    val expires_at: String? = null
) {
    companion object {
        fun from(o: org.json.JSONObject) = Story(
            id = o.optString("id"),
            owner = o.optString("owner"),
            kind = o.text("kind") ?: "image",
            mediaUrl = o.text("media_url") ?: "",
            caption = o.text("caption"),
            audience = o.text("audience") ?: "friends",
            created_at = o.text("created_at"),
            expires_at = o.text("expires_at")
        )
    }
}

/** One row of public.group_calls. */
data class GroupCall(
    val id: String,
    val groupId: String,
    val startedBy: String?,
    val kind: String = "audio",
    val status: String = "ringing",
    val created_at: String? = null
) {
    companion object {
        fun from(o: org.json.JSONObject) = GroupCall(
            id = o.optString("id"),
            groupId = o.text("group_id") ?: "",
            startedBy = o.text("started_by"),
            kind = o.text("kind") ?: "audio",
            status = o.text("status") ?: "ringing",
            created_at = o.text("created_at")
        )
    }
}

/** One live role, as roles_all() returns it: already ordered highest rank first. */
data class RoleBadge(
    val key: String,
    val label: String,
    val emoji: String,
    val color: String? = null
)

/** One row of public.group_channels, as group_channels_for() returns it. */
data class Channel(
    val id: String,
    val name: String,
    val kind: String = "text",
    val position: Int = 0,
    val messages: Int = 0,
    /** True when the channel names roles and mine is not one of them. */
    val locked: Boolean = false,
    /** True when I can read the channel but not post in it. */
    val readonly: Boolean = false,
    /** How many messages are pinned in it, as the server counts them. */
    val pins: Int = 0
)

/** One message pinned in a channel, as channel_pins() returns it. */
data class PinnedMsg(
    val id: String,
    val body: String?,
    val at: String?
) {
    companion object {
        fun from(o: org.json.JSONObject) = PinnedMsg(
            id = o.optString("id").ifEmpty { o.optString("message_id") },
            body = o.text("body"),
            at = o.text("created_at")
        )
    }
}

/** One row of channel_perms(): a role and what it may do in the channel. */
data class ChannelPerm(
    val role: String,
    val canRead: Boolean,
    val canPost: Boolean
) {
    companion object {
        fun from(o: org.json.JSONObject) = ChannelPerm(
            role = o.text("role") ?: "",
            canRead = o.optBoolean("can_read", false),
            canPost = o.optBoolean("can_post", false)
        )
    }
}

/** One entry of roles_catalog(), for the who-can-use-this-channel picker. */
data class RoleOption(
    val key: String,
    val label: String,
    val emoji: String?
)

/** A message inside a channel, as channel_messages() returns it. */
data class ChannelMessage(
    val id: String,
    val sender: String,
    val body: String?,
    val at: String?,
    val attachmentUrl: String?,
    val attachmentType: String?,
    val replyTo: String?,
    val username: String?,
    val displayName: String?
) {
    companion object {
        fun from(o: org.json.JSONObject) = ChannelMessage(
            id = o.optString("id"),
            sender = o.text("sender") ?: "",
            body = o.text("body"),
            at = o.text("at"),
            attachmentUrl = o.text("attachment_url"),
            attachmentType = o.text("attachment_type"),
            replyTo = o.text("reply_to"),
            username = o.text("username"),
            displayName = o.text("display_name")
        )
    }
}

/** An announcement or a notice: an id and the words. Kind is optional and only used for an icon. */
data class Notice(
    val id: String,
    val body: String,
    val kind: String? = null
) {
    companion object {
        fun from(o: org.json.JSONObject) = Notice(
            id = o.text("id") ?: o.optString("id"),
            body = o.text("body") ?: o.text("message") ?: "",
            kind = o.text("kind")
        )
    }
}
