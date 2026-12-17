import Foundation

struct Profile: Codable, Identifiable, Hashable {
    let id: String
    var username: String? = nil
    var display_name: String? = nil
    var role: String? = nil
    var avatar_emoji: String? = nil
    var avatar_url: String? = nil
    var accent: String? = nil
    var ring: String? = nil
    var presence: String? = nil
    var bio: String? = nil
    var pronouns: String? = nil
    var link: String? = nil
    var banner_url: String? = nil
    var banner_style: String? = nil
    var app_theme: String? = nil
    var mood: String? = nil
    var created_at: String? = nil

    var name: String {
        if let d = display_name, !d.isEmpty { return d }
        if let u = username, !u.isEmpty { return u }
        return "Someone"
    }

    var emoji: String {
        if let e = avatar_emoji, !e.isEmpty { return e }
        return "\u{1F642}"
    }

    var handle: String {
        if let u = username, !u.isEmpty { return "@" + u }
        return ""
    }
}

struct Friendship: Codable, Identifiable, Hashable {
    let id: String
    var requester: String? = nil
    var addressee: String? = nil
    var status: String? = nil
    var created_at: String? = nil

    func other(than me: String) -> String? {
        if requester == me { return addressee }
        if addressee == me { return requester }
        return nil
    }
}

struct Message: Codable, Identifiable, Hashable {
    let id: String
    var sender: String? = nil
    var recipient: String? = nil
    var body: String? = nil
    var created_at: String? = nil
    var attachment_url: String? = nil
    var attachment_type: String? = nil
    var attachment_meta: AttachmentMeta? = nil
    var reply_to: String? = nil
    var seen_at: String? = nil
    var edited_at: String? = nil
    var deleted_at: String? = nil
    var expires_at: String? = nil
    var forwarded_from: String? = nil

    var text: String {
        if let b = body, !b.isEmpty { return b }
        if attachment_type == "image" { return "Photo" }
        if attachment_type == "video" { return "Video" }
        if attachment_type == "audio" { return "Voice note" }
        if attachment_type == "file" { return attachment_meta?.name ?? "File" }
        if attachment_type != nil { return "Attachment" }
        return ""
    }

    var sortKey: String { created_at ?? "" }
}

struct AttachmentMeta: Codable, Hashable {
    var name: String? = nil
    var size: Int? = nil
    var duration: Int? = nil
    var sticker: Bool? = nil
    var effect: String? = nil
}

struct MessageMark: Codable, Hashable {
    let message_id: String
    let user_id: String
    var kind: String
}

/// A story: a photo or a video that stops existing after 24 hours.
struct StoryRow: Codable, Identifiable, Hashable {
    let id: String
    let owner: String
    var kind: String? = nil
    var media_url: String? = nil
    var caption: String? = nil
    var audience: String? = nil
    var created_at: String? = nil
    var expires_at: String? = nil
}

struct StoryViewRow: Codable, Hashable {
    let story_id: String
    let viewer: String
    var seen_at: String? = nil
}

/// A group call: one row per call, plus one row per invited person, so joining,
/// leaving and a late joiner all have somewhere to live.
struct GroupCallRow: Codable, Identifiable, Hashable {
    let id: String
    let group_id: String
    var started_by: String? = nil
    var kind: String? = nil
    var status: String? = nil
    var created_at: String? = nil
}

struct GroupCallMemberRow: Codable, Hashable {
    let call_id: String
    let user_id: String
    var status: String? = nil
    var joined_at: String? = nil
}

/// One row of the chat_streaks view: days in a row where both people wrote.
struct StreakRow: Codable, Hashable {
    let user_a: String
    let user_b: String
    let count: Int
    /// True when both people have already written today, so the flame is lit.
    var counted_today: Bool? = nil
}

/// An announcement or wave from the owner, as the web reads it out of
/// app_public_state. The apps did not read that call at all, so a wave reached
/// nobody who had the app installed.
struct HushAnnouncement: Identifiable, Equatable {
    let id: String
    let kind: String
    let body: String
}

/// A notice addressed to me: a wave, a warning, a nudge.
struct HushNotice: Identifiable, Equatable {
    let id: String
    let body: String
}

/// One row of owner_shouts: an announcement (kind notice) or a wave.
struct HushShout: Identifiable, Equatable {
    let id: String
    let kind: String
    let body: String
    let active: Bool
    let createdAt: Date?

    var isWave: Bool { kind == "wave" }
}

struct Sticker: Codable, Identifiable, Hashable {
    let id: String
    let owner: String
    let url: String
}

struct ChatPref: Codable, Hashable {
    var user_id: String
    var peer: String
    var muted_until: String? = nil
    var archived_at: String? = nil
    var disappear_seconds: Int? = nil
}

struct Group: Identifiable, Hashable {
    let id: String
    var name: String
    var emoji: String
    var created_by: String?
    var created_at: String?
}

struct GroupMessage: Identifiable, Hashable {
    let id: String
    let group_id: String
    var sender: String?
    var body: String?
    var created_at: String?
    var attachment_url: String?
    var attachment_type: String?
    var reply_to: String?

    var text: String {
        if let body, !body.isEmpty { return body }
        if attachment_type == "image" { return "Photo" }
        if attachment_type == "video" { return "Video" }
        if attachment_type == "audio" { return "Voice note" }
        if attachment_type != nil { return "Attachment" }
        return ""
    }
}

struct VideoItem: Identifiable, Hashable {
    let id: String
    var owner: String
    var audience: String? = nil
    var url: String
    var caption: String?
    var created_at: String?
    var likes: Int = 0
    var saves: Int = 0
    var liked: Bool = false
    var saved: Bool = false
}

struct Presence: Codable, Hashable {
    let user_id: String
    var last_seen: String? = nil
    var visible: Bool? = nil
}

struct ReactionChip: Identifiable, Hashable {
    let emoji: String
    let count: Int
    let mine: Bool

    var id: String { emoji }
}

struct Reaction: Codable, Identifiable, Hashable {
    let message_id: String
    let user_id: String
    let emoji: String

    var id: String { message_id + "|" + user_id }
}

struct AuthResponse: Decodable {
    struct User: Decodable {
        let id: String
    }
    let access_token: String?
    let refresh_token: String?
    let expires_in: Double?
    let user: User?
}
