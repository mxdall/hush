import Foundation

struct APIError: LocalizedError {
    let message: String
    /// The request never reached the server: worth keeping and retrying.
    var network: Bool = false
    /// The app cancelled the request itself, because the screen that asked for
    /// it went away. That is not the network failing and it is not news.
    var cancelled: Bool = false
    var errorDescription: String? { message }

    var isInvalidCredentials: Bool {
        let m = message.lowercased()
        return m.contains("invalid login credentials") || m.contains("invalid_grant")
    }

    var isAlreadyRegistered: Bool {
        let m = message.lowercased()
        return m.contains("already registered") || m.contains("already exists") || m.contains("user already")
    }
}

final class API {
    static let shared = API()

    /// Overridable at launch so a test can point the app at a host that
    /// refuses connections, which is what "no network" looks like from here.
    private let base: String = {
        if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-hushBase=") }) {
            return String(arg.dropFirst("-hushBase=".count))
        }
        return "https://qgdicbumwnqahjxunlma.supabase.co"
    }()
    private let anonKey = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        /* false, so a request with no network fails at once instead of waiting
           for connectivity - that wait is what held the app on the splash */
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
    }

    private func makeURL(_ path: String, _ query: String = "") -> URL {
        var s = base + "/" + path
        if !query.isEmpty { s += "?" + query }
        if let u = URL(string: s) { return u }
        return URL(string: base)!
    }

    private func call(_ path: String, _ query: String = "", method: String = "GET", token: String? = nil, body: Data? = nil, prefer: String? = nil) async throws -> Data {
        var req = URLRequest(url: makeURL(path, query))
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let body { req.httpBody = body }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let e as URLError {
            /* The message the person sees is still "You are offline.", but the
               cause has to reach the log or nobody can tell a slow runner from
               a real outage. A cancelled request is not an outage: it is the
               screen that asked going away, and calling that offline put the
               offline bar up for no reason every time a tab was switched. */
            if e.code == .cancelled {
                NSLog("[net] %@ %@ cancelled (the screen went away, not offline)", method, path)
                throw APIError(message: "Cancelled.", cancelled: true)
            }
            NSLog("[net] %@ %@ failed: URLError %d %@", method, path, e.errorCode, e.localizedDescription)
            throw APIError(message: "You are offline.", network: true)
        } catch {
            NSLog("[net] %@ %@ failed: %@", method, path, String(describing: error))
            throw APIError(message: "You are offline.", network: true)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) {
            NSLog("[net] %@ %@ -> %d", method, path, code)
            throw APIError(message: API.errorMessage(data, code))
        }
        return data
    }

    private static func errorMessage(_ data: Data, _ code: Int) -> String {
        if let raw = try? JSONSerialization.jsonObject(with: data), let obj = raw as? [String: Any] {
            for key in ["error_description", "msg", "message", "error"] {
                if let v = obj[key] as? String, !v.isEmpty { return v }
            }
        }
        if let s = String(data: data, encoding: .utf8), !s.isEmpty, s.count < 300 { return s }
        return "Something went wrong (\(code))."
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError(message: "The server sent something unexpected.")
        }
    }

    private func post(_ path: String, _ payload: [String: Any], token: String? = nil, prefer: String? = nil) async throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try await call(path, "", method: "POST", token: token, body: data, prefer: prefer)
    }

    /// For inserts of several rows at once, such as inviting a whole group.
    private func postMany(_ path: String, _ rows: [[String: Any]], token: String? = nil, prefer: String? = nil) async throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: rows)
        return try await call(path, "", method: "POST", token: token, body: data, prefer: prefer)
    }

    // MARK: - auth

    func signIn(username: String, password: String) async throws -> AuthResponse {
        let data = try await post("auth/v1/token?grant_type=password", ["email": username + "@hush.local", "password": password])
        return try decode(AuthResponse.self, data)
    }

    func signUp(username: String, password: String, display: String) async throws -> AuthResponse {
        let payload: [String: Any] = [
            "email": username + "@hush.local",
            "password": password,
            "data": ["username": username, "display_name": display.isEmpty ? username : display]
        ]
        let data = try await post("auth/v1/signup", payload)
        return try decode(AuthResponse.self, data)
    }

    func refresh(_ refreshToken: String) async throws -> AuthResponse {
        let data = try await post("auth/v1/token?grant_type=refresh_token", ["refresh_token": refreshToken])
        return try decode(AuthResponse.self, data)
    }

    // MARK: - data

    /// The signed-in user, straight from Supabase Auth. Used after an OAuth
    /// sign-in, where the tokens arrive without a user object.
    func authUser(token: String) async throws -> (id: String, email: String?) {
        let data = try await call("auth/v1/user", token: token)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? String else {
            throw APIError(message: "Google sign-in did not return an account.")
        }
        return (id, object["email"] as? String)
    }

    func profile(id: String, token: String) async throws -> Profile? {
        let data = try await call("rest/v1/profiles", "select=*&id=eq.\(id)&limit=1", token: token)
        let rows = try decode([Profile].self, data)
        return rows.first
    }

    func createProfile(id: String, username: String, token: String) async throws -> Profile? {
        let data = try await post("rest/v1/profiles", ["id": id, "username": username, "display_name": username], token: token, prefer: "return=representation")
        let rows = try decode([Profile].self, data)
        return rows.first
    }

    func profiles(ids: [String], token: String) async throws -> [Profile] {
        if ids.isEmpty { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/profiles", "select=*&id=in.(\(list))", token: token)
        return try decode([Profile].self, data)
    }

    func friendships(uid: String, token: String) async throws -> [Friendship] {
        let q = "select=*&or=(requester.eq.\(uid),addressee.eq.\(uid))&order=created_at.desc"
        let data = try await call("rest/v1/friendships", q, token: token)
        return try decode([Friendship].self, data)
    }

    func recentMessages(uid: String, token: String) async throws -> [Message] {
        let q = "select=*&or=(sender.eq.\(uid),recipient.eq.\(uid))&order=created_at.desc&limit=400"
        let data = try await call("rest/v1/messages", q, token: token)
        return try decode([Message].self, data)
    }

    func thread(me: String, peer: String, token: String) async throws -> [Message] {
        // newest first, then flipped: LIMIT runs after ORDER BY, so asking for
        // ascending order with a limit returns the OLDEST messages in the thread.
        let q = "select=*&or=(and(sender.eq.\(me),recipient.eq.\(peer)),and(sender.eq.\(peer),recipient.eq.\(me)))&order=created_at.desc&limit=80"
        let data = try await call("rest/v1/messages", q, token: token)
        let rows = try decode([Message].self, data)
        return Array(rows.reversed())
    }

    func sendMessage(me: String, peer: String, body: String, replyTo: String? = nil, token: String, expiresAt: String? = nil, effect: String? = nil) async throws -> Message {
        var payload: [String: Any] = ["sender": me, "recipient": peer, "body": body]
        if let replyTo { payload["reply_to"] = replyTo }
        if let expiresAt { payload["expires_at"] = expiresAt }
        if let effect { payload["attachment_meta"] = ["effect": effect] }
        let data = try await post("rest/v1/messages", payload, token: token, prefer: "return=representation")
        let rows = try decode([Message].self, data)
        guard let m = rows.first else { throw APIError(message: "Message did not send.") }
        return m
    }

    // MARK: - message actions

    func editMessage(id: String, body: String, token: String) async throws {
        let stamp = ISO8601DateFormatter().string(from: Date())
        _ = try await patch("rest/v1/messages", "id=eq.\(id)", ["body": body, "edited_at": stamp], token: token, prefer: "return=minimal")
    }

    func deleteMessage(id: String, token: String) async throws {
        let stamp = ISO8601DateFormatter().string(from: Date())
        _ = try await patch("rest/v1/messages", "id=eq.\(id)", ["body": NSNull(), "deleted_at": stamp], token: token, prefer: "return=minimal")
    }

    func forwardMessage(me: String, peer: String, body: String?, from: String?, attachment: Message?, token: String) async throws -> Message {
        var payload: [String: Any] = ["sender": me, "recipient": peer]
        if let body, !body.isEmpty { payload["body"] = body }
        if let from { payload["forwarded_from"] = from }
        if let attachment {
            if let url = attachment.attachment_url { payload["attachment_url"] = url }
            if let type = attachment.attachment_type { payload["attachment_type"] = type }
            if let meta = attachment.attachment_meta {
                var m: [String: Any] = [:]
                if let n = meta.name { m["name"] = n }
                if let s = meta.size { m["size"] = s }
                if let d = meta.duration { m["duration"] = d }
                if !m.isEmpty { payload["attachment_meta"] = m }
            }
        }
        let data = try await post("rest/v1/messages", payload, token: token, prefer: "return=representation")
        let rows = try decode([Message].self, data)
        guard let row = rows.first else { throw APIError(message: "Could not forward that.") }
        return row
    }

    func marks(uid: String, token: String) async throws -> [MessageMark] {
        let data = try await call("rest/v1/message_marks", "select=*&user_id=eq.\(uid)", token: token)
        return try decode([MessageMark].self, data)
    }

    func addMark(messageId: String, uid: String, kind: String, token: String) async throws {
        _ = try await post("rest/v1/message_marks", ["message_id": messageId, "user_id": uid, "kind": kind], token: token, prefer: "resolution=merge-duplicates,return=minimal")
    }

    func removeMark(messageId: String, uid: String, kind: String, token: String) async throws {
        _ = try await call("rest/v1/message_marks", "message_id=eq.\(messageId)&user_id=eq.\(uid)&kind=eq.\(kind)", method: "DELETE", token: token, prefer: "return=minimal")
    }

    // MARK: - stories

    func stories(token: String) async throws -> [StoryRow] {
        let now = ISO8601DateFormatter().string(from: Date())
        let data = try await call("rest/v1/stories", "select=*&expires_at=gt.\(now)&order=created_at.asc", token: token)
        return try decode([StoryRow].self, data)
    }

    func insertStory(owner: String, kind: String, url: String, audience: String, caption: String?, token: String) async throws {
        var payload: [String: Any] = ["owner": owner, "kind": kind, "media_url": url, "audience": audience]
        if let caption, !caption.isEmpty { payload["caption"] = caption }
        _ = try await post("rest/v1/stories", payload, token: token, prefer: "return=minimal")
    }

    func deleteStory(id: String, token: String) async throws {
        _ = try await call("rest/v1/stories", "id=eq.\(id)", method: "DELETE", token: token)
    }

    func storyViews(ids: [String], token: String) async throws -> [StoryViewRow] {
        guard !ids.isEmpty else { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/story_views", "select=story_id,viewer,seen_at&story_id=in.(\(list))", token: token)
        return try decode([StoryViewRow].self, data)
    }

    func markStorySeen(storyId: String, viewer: String, token: String) async throws {
        _ = try await post("rest/v1/story_views", ["story_id": storyId, "viewer": viewer], token: token, prefer: "return=minimal")
    }

    func deleteMedia(path: String, token: String) async throws {
        var req = URLRequest(url: URL(string: base + "/storage/v1/object/media/" + path)!)
        req.httpMethod = "DELETE"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer " + token, forHTTPHeaderField: "authorization")
        _ = try await session.data(for: req)
    }

    func streaks(token: String) async throws -> [StreakRow] {
        let data = try await call("rest/v1/chat_streaks", "select=user_a,user_b,count,counted_today", token: token)
        return try decode([StreakRow].self, data)
    }

    // MARK: - owner actions

    func shout(kind: String, body: String?, token: String) async throws -> String? {
        struct Row: Decodable { let id: String }
        var payload: [String: Any] = ["kind": kind]
        if let body, !body.isEmpty { payload["body"] = body }
        let data = try await post("rest/v1/owner_shouts", payload, token: token, prefer: "return=representation")
        return (try? decode([Row].self, data))?.first?.id
    }

    /// The announcement currently showing at the top of everyone's chat list.
    func activeNotice(token: String) async throws -> String? {
        struct Row: Decodable { let id: String }
        let data = try await call("rest/v1/owner_shouts", "select=id&kind=eq.notice&active=eq.true&order=created_at.desc&limit=1", token: token)
        return (try? decode([Row].self, data))?.first?.id
    }

    func clearShout(id: String, token: String) async throws {
        _ = try await patch("rest/v1/owner_shouts", "id=eq.\(id)", ["active": false], token: token, prefer: "return=minimal")
    }

    /// Sets someone else's password through the same edge function the web
    /// calls, with the owner's own token, so the function decides who may.
    func ownerResetPassword(username: String, newPassword: String, token: String) async throws {
        guard let url = URL(string: base + "/functions/v1/reset-password") else {
            throw APIError(message: "Could not reach the server.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer " + token, forHTTPHeaderField: "authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": username,
            "code": "",
            "new_password": newPassword,
            "owner_reset": true
        ])
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError(message: API.errorMessage(data, code))
        }
    }

    /// Calls a Postgres function the way the web does, for things like the
    /// recovery code that live in a function rather than a table.
    func rpc(_ name: String, _ params: [String: Any], token: String) async throws {
        _ = try await post("rest/v1/rpc/\(name)", params, token: token, prefer: "return=minimal")
    }

    /// Announcements, feature flags and platform minimums. Public: it answers
    /// with no token, which is how the web reads it before sign-in.
    func publicState(token: String?) async throws -> [String: Any] {
        let data = try await post("rest/v1/rpc/app_public_state", [:], token: token)
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// The owner's live announcements and waves. The web polls this table every
    /// twenty seconds; app_public_state.announcements is a different, empty list.
    func shouts(token: String) async throws -> [[String: Any]] {
        let data = try await call("rest/v1/owner_shouts", "select=*&active=eq.true&order=created_at.desc&limit=10", token: token)
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    /// Notices addressed to me: a wave, a warning, a nudge from the owner.
    func myNotices(token: String) async throws -> [[String: Any]] {
        let out = try await rpcJSON("my_notices", [:], token: token)
        return out as? [[String: Any]] ?? []
    }

    func noticesSeen(ids: [String], token: String) async throws {
        try await rpc("notices_seen", ["p_ids": ids], token: token)
    }

    /// The recovery question this account set, read from the account rather
    /// than from a device, so it follows him to another phone.
    func recoveryQuestion(username: String, token: String) async -> String? {
        let out = try? await rpcJSON("recovery_question_for", ["u": username], token: token)
        if let text = out as? String { return text.isEmpty ? nil : text }
        if let rows = out as? [[String: Any]], let first = rows.first,
           let text = first["recovery_question_for"] as? String, !text.isEmpty {
            return text
        }
        return nil
    }

    func hasRecoveryCode(token: String) async -> Bool {
        let out = try? await rpcJSON("has_recovery_code", [:], token: token)
        return (out as? Bool) ?? false
    }

    /// Same two calls the web makes, in the same order: the question and its
    /// hashed answer, falling back to the older code-only function when the
    /// database has not been changed yet.
    func setRecoveryQuestion(_ question: String, code: String, token: String) async throws {
        do {
            try await rpc("set_recovery_question", ["q": question, "a": code], token: token)
        } catch {
            try await rpc("set_recovery_code", ["code": code], token: token)
        }
    }

    /// PUT /auth/v1/user, which is how the web changes a password.
    func changePassword(_ password: String, token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["password": password])
        _ = try await call("auth/v1/user", "", method: "PUT", token: token, body: body)
    }

    /// Whether the database says this account is the owner.
    ///
    /// The function compares against a fixed id inside a SECURITY DEFINER
    /// function, so no client can make itself the owner by writing a row. The
    /// badge is drawn from this answer and from nothing else: reading
    /// profiles.role is what put a MEMBER badge on every single row.
    func isOwner(_ uid: String, token: String) async -> Bool {
        let out = try? await rpcJSON("is_owner", ["uid": uid], token: token)
        return (out as? Bool) ?? false
    }

    /// Public role badges for one account, highest rank first.
    func roles(uid: String, token: String) async throws -> [[String: Any]] {
        let out = try await rpcJSON("roles_for", ["p_user": uid], token: token)
        return out as? [[String: Any]] ?? []
    }

    /// Same call, but keeps the answer. The owner panel functions return jsonb,
    /// and the plain rpc above throws the body away.
    func rpcJSON(_ name: String, _ params: [String: Any], token: String) async throws -> Any {
        let data = try await post("rest/v1/rpc/\(name)", params, token: token)
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    func stickers(owner: String, token: String) async throws -> [Sticker] {
        let data = try await call("rest/v1/stickers", "select=*&owner=eq.\(owner)&order=created_at.desc", token: token)
        return try decode([Sticker].self, data)
    }

    func chatPrefs(uid: String, token: String) async throws -> [ChatPref] {
        let data = try await call("rest/v1/chat_prefs", "select=*&user_id=eq.\(uid)", token: token)
        return try decode([ChatPref].self, data)
    }

    func setChatPref(uid: String, peer: String, fields: [String: Any], token: String) async throws {
        var payload = fields
        payload["user_id"] = uid
        payload["peer"] = peer
        _ = try await post("rest/v1/chat_prefs", payload, token: token, prefer: "resolution=merge-duplicates,return=minimal")
    }

    // MARK: - friends

    private func patch(_ path: String, _ query: String, _ payload: [String: Any], token: String, prefer: String? = nil) async throws -> Data {
        let body = try JSONSerialization.data(withJSONObject: payload)
        return try await call(path, query, method: "PATCH", token: token, body: body, prefer: prefer)
    }

    func searchProfiles(_ text: String, token: String) async throws -> [Profile] {
        let q = "select=*&username=ilike.*\(text)*&limit=20"
        let data = try await call("rest/v1/profiles", q, token: token)
        return try decode([Profile].self, data)
    }

    func addFriendship(requester: String, addressee: String, token: String) async throws {
        _ = try await post("rest/v1/friendships", ["requester": requester, "addressee": addressee], token: token, prefer: "return=minimal")
    }

    func acceptFriendship(id: String, token: String) async throws {
        let stamp = ISO8601DateFormatter().string(from: Date())
        _ = try await patch("rest/v1/friendships", "id=eq.\(id)", ["status": "accepted", "responded_at": stamp], token: token, prefer: "return=minimal")
    }

    func deleteFriendship(id: String, token: String) async throws {
        _ = try await call("rest/v1/friendships", "id=eq.\(id)", method: "DELETE", token: token)
    }

    // MARK: - reactions, media, seen

    func reactions(ids: [String], token: String) async throws -> [Reaction] {
        if ids.isEmpty { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/message_reactions", "select=message_id,user_id,emoji&message_id=in.(\(list))", token: token)
        return try decode([Reaction].self, data)
    }

    func setReaction(messageId: String, userId: String, emoji: String, token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["message_id": messageId, "user_id": userId, "emoji": emoji])
        _ = try await call("rest/v1/message_reactions", "on_conflict=message_id,user_id", method: "POST", token: token, body: body, prefer: "resolution=merge-duplicates,return=minimal")
    }

    func clearReaction(messageId: String, userId: String, token: String) async throws {
        _ = try await call("rest/v1/message_reactions", "message_id=eq.\(messageId)&user_id=eq.\(userId)", method: "DELETE", token: token)
    }

    func markSeen(peer: String, token: String) async throws {
        _ = try await post("rest/v1/rpc/mark_messages_seen", ["peer": peer], token: token, prefer: "return=minimal")
    }

    func uploadMedia(path: String, data: Data, contentType: String, token: String) async throws -> String {
        guard let url = URL(string: base + "/storage/v1/object/media/" + path) else {
            throw APIError(message: "Could not build the upload URL.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "x-upsert")
        req.httpBody = data
        let (responseData, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) {
            throw APIError(message: API.errorMessage(responseData, code))
        }
        return base + "/storage/v1/object/public/media/" + path
    }

    func sendAttachment(me: String, peer: String, url: String, type: String, caption: String?, meta: [String: Any]?, replyTo: String?, token: String) async throws -> Message {
        var payload: [String: Any] = ["sender": me, "recipient": peer, "attachment_url": url, "attachment_type": type]
        if let caption, !caption.isEmpty { payload["body"] = caption }
        if let meta { payload["attachment_meta"] = meta }
        if let replyTo { payload["reply_to"] = replyTo }
        let data = try await post("rest/v1/messages", payload, token: token, prefer: "return=representation")
        let rows = try decode([Message].self, data)
        guard let m = rows.first else { throw APIError(message: "Message did not send.") }
        return m
    }

    // MARK: - calls

    func insertCall(id: String, caller: String, callee: String, kind: String, token: String) async throws {
        _ = try await post("rest/v1/calls", ["id": id, "caller": caller, "callee": callee, "kind": kind, "status": "ringing"], token: token, prefer: "return=minimal")
    }

    func updateCall(id: String, status: String, token: String) async throws {
        _ = try await patch("rest/v1/calls", "id=eq.\(id)", ["status": status], token: token, prefer: "return=minimal")
    }

    // MARK: - group calls

    func insertGroupCall(groupId: String, startedBy: String, kind: String, token: String) async throws -> GroupCallRow? {
        let payload: [String: Any] = ["group_id": groupId, "started_by": startedBy, "kind": kind, "status": "ringing"]
        let data = try await post("rest/v1/group_calls", payload, token: token, prefer: "return=representation")
        return try? decode([GroupCallRow].self, data).first
    }

    func inviteToGroupCall(callId: String, members: [String], token: String) async throws {
        guard !members.isEmpty else { return }
        let rows: [[String: Any]] = members.map { ["call_id": callId, "user_id": $0, "status": "invited"] }
        _ = try await postMany("rest/v1/group_call_members", rows, token: token, prefer: "return=minimal")
    }

    func groupCallMembers(callId: String, token: String) async throws -> [GroupCallMemberRow] {
        let data = try await call("rest/v1/group_call_members", "select=*&call_id=eq.\(callId)", token: token)
        return try decode([GroupCallMemberRow].self, data)
    }

    func setGroupCallMember(callId: String, userId: String, status: String, token: String) async throws {
        let payload: [String: Any] = ["status": status, "joined_at": status == "joined" ? ISO8601DateFormatter().string(from: Date()) : NSNull()]
        _ = try await patch("rest/v1/group_call_members", "call_id=eq.\(callId)&user_id=eq.\(userId)", payload, token: token, prefer: "return=minimal")
    }

    func setGroupCallStatus(callId: String, status: String, token: String) async throws {
        var payload: [String: Any] = ["status": status]
        if status == "ended" { payload["ended_at"] = ISO8601DateFormatter().string(from: Date()) }
        _ = try await patch("rest/v1/group_calls", "id=eq.\(callId)", payload, token: token, prefer: "return=minimal")
    }

    func ringingGroupCalls(me: String, token: String) async throws -> [GroupCallRow] {
        let data = try await call("rest/v1/group_call_members", "select=call_id&user_id=eq.\(me)&status=eq.invited", token: token)
        let ids = (try? decode([GroupCallMemberRow].self, data))?.map { $0.call_id } ?? []
        guard !ids.isEmpty else { return [] }
        let list = ids.joined(separator: ",")
        let calls = try await call("rest/v1/group_calls", "select=*&id=in.(\(list))&status=eq.ringing", token: token)
        return try decode([GroupCallRow].self, calls)
    }

    /// Every call this account was part of, newest first: the same rows the web
    /// call list reads, under the table's own participants policy.
    func calls(me: String, token: String) async throws -> [CallRow] {
        let data = try await call("rest/v1/calls", "select=*&or=(caller.eq.\(me),callee.eq.\(me))&order=created_at.desc&limit=60", token: token)
        return try decode([CallRow].self, data)
    }

    func ringingCalls(me: String, token: String) async throws -> [CallRow] {
        let data = try await call("rest/v1/calls", "select=*&callee=eq.\(me)&status=eq.ringing&order=created_at.desc&limit=1", token: token)
        return try decode([CallRow].self, data)
    }

    // MARK: - groups

    struct GroupRow: Codable {
        let id: String
        var name: String? = nil
        var emoji: String? = nil
        var created_by: String? = nil
        var created_at: String? = nil
    }

    struct GroupMemberRow: Codable {
        let group_id: String
        let user_id: String
    }

    struct GroupMessageRow: Codable {
        let id: String
        let group_id: String
        var sender: String? = nil
        var body: String? = nil
        var created_at: String? = nil
        var attachment_url: String? = nil
        var attachment_type: String? = nil
        var reply_to: String? = nil
    }

    func groups(token: String) async throws -> [GroupRow] {
        let data = try await call("rest/v1/groups", "select=*&order=created_at.asc", token: token)
        return try decode([GroupRow].self, data)
    }

    func groupMembers(token: String) async throws -> [GroupMemberRow] {
        let data = try await call("rest/v1/group_members", "select=group_id,user_id", token: token)
        return try decode([GroupMemberRow].self, data)
    }

    func createGroup(id: String, name: String, createdBy: String, members: [String], token: String) async throws {
        _ = try await post("rest/v1/groups", ["id": id, "name": name, "emoji": "👥", "created_by": createdBy], token: token, prefer: "return=minimal")
        var rows: [[String: Any]] = [["group_id": id, "user_id": createdBy]]
        for uid in members where uid != createdBy {
            rows.append(["group_id": id, "user_id": uid])
        }
        let body = try JSONSerialization.data(withJSONObject: rows)
        _ = try await call("rest/v1/group_members", "", method: "POST", token: token, body: body, prefer: "return=minimal")
    }

    func groupMessages(groupId: String, token: String) async throws -> [GroupMessageRow] {
        let data = try await call("rest/v1/group_messages", "select=*&group_id=eq.\(groupId)&order=created_at.desc&limit=80", token: token)
        return try decode([GroupMessageRow].self, data)
    }

    func sendGroupSticker(groupId: String, sender: String, url: String, token: String) async throws -> GroupMessageRow? {
        let payload: [String: Any] = [
            "group_id": groupId,
            "sender": sender,
            "attachment_url": url,
            "attachment_type": "image",
            "attachment_meta": ["sticker": true]
        ]
        let data = try await post("rest/v1/group_messages", payload, token: token, prefer: "return=representation")
        return try? decode([GroupMessageRow].self, data).first
    }

    func sendGroupMessage(groupId: String, sender: String, body: String, token: String) async throws -> GroupMessageRow? {
        let data = try await post("rest/v1/group_messages", ["group_id": groupId, "sender": sender, "body": body], token: token, prefer: "return=representation")
        let rows = try decode([GroupMessageRow].self, data)
        return rows.first
    }

    func leaveGroup(groupId: String, token: String) async throws {
        _ = try await post("rest/v1/rpc/leave_group", ["gid": groupId], token: token, prefer: "return=minimal")
    }

    // MARK: - videos

    struct VideoRow: Codable {
        let id: String
        var owner: String? = nil
        var video_url: String? = nil
        var caption: String? = nil
        var created_at: String? = nil
        var audience: String? = nil
    }

    struct PairRow: Codable {
        let video_id: String
        let user_id: String
    }

    func videos(token: String) async throws -> [VideoRow] {
        let data = try await call("rest/v1/videos", "select=*&order=created_at.desc&limit=60", token: token)
        return try decode([VideoRow].self, data)
    }

    func videoPairs(table: String, ids: [String], token: String) async throws -> [PairRow] {
        if ids.isEmpty { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/" + table, "select=video_id,user_id&video_id=in.(\(list))", token: token)
        return try decode([PairRow].self, data)
    }

    func addVideoPair(table: String, videoId: String, userId: String, token: String) async throws {
        _ = try await post("rest/v1/" + table, ["video_id": videoId, "user_id": userId], token: token, prefer: "return=minimal")
    }

    func removeVideoPair(table: String, videoId: String, userId: String, token: String) async throws {
        _ = try await call("rest/v1/" + table, "video_id=eq.\(videoId)&user_id=eq.\(userId)", method: "DELETE", token: token)
    }

    func postVideo(owner: String, url: String, caption: String?, audience: String, token: String) async throws {
        var payload: [String: Any] = ["owner": owner, "video_url": url, "audience": audience]
        if let caption, !caption.isEmpty { payload["caption"] = caption }
        _ = try await post("rest/v1/videos", payload, token: token, prefer: "return=minimal")
    }

    // MARK: - presence and typing

    func presences(ids: [String], token: String) async throws -> [Presence] {
        if ids.isEmpty { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/presence", "select=*&user_id=in.(\(list))", token: token)
        return try decode([Presence].self, data)
    }

    func beatPresence(userId: String, visible: Bool, token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "user_id": userId,
            "last_seen": ISO8601DateFormatter().string(from: Date()),
            "visible": visible
        ])
        _ = try await call("rest/v1/presence", "on_conflict=user_id", method: "POST", token: token, body: body, prefer: "resolution=merge-duplicates,return=minimal")
    }

    func pingTyping(userId: String, peerId: String, token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "user_id": userId,
            "peer_id": peerId,
            "updated_at": ISO8601DateFormatter().string(from: Date())
        ])
        _ = try await call("rest/v1/typing", "on_conflict=user_id,peer_id", method: "POST", token: token, body: body, prefer: "resolution=merge-duplicates,return=minimal")
    }

    func peerTyping(peerId: String, me: String, token: String) async throws -> String? {
        struct Row: Decodable { let updated_at: String? }
        let data = try await call("rest/v1/typing", "select=updated_at&user_id=eq.\(peerId)&peer_id=eq.\(me)&limit=1", token: token)
        let rows = try decode([Row].self, data)
        return rows.first?.updated_at
    }

    func updateProfile(id: String, fields: [String: Any], token: String) async throws -> Profile? {
        let data = try await patch("rest/v1/profiles", "id=eq.\(id)", fields, token: token, prefer: "return=representation")
        let rows = try decode([Profile].self, data)
        return rows.first
    }

    struct ChatThemeRow: Codable {
        let peer: String
        let theme: String
    }

    func chatThemes(owner: String, token: String) async throws -> [ChatThemeRow] {
        let data = try await call("rest/v1/chat_themes", "select=peer,theme&owner=eq.\(owner)", token: token)
        return try decode([ChatThemeRow].self, data)
    }

    func setChatTheme(owner: String, peer: String, theme: String, token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["owner": owner, "peer": peer, "theme": theme])
        _ = try await call("rest/v1/chat_themes", "on_conflict=owner,peer", method: "POST", token: token, body: body, prefer: "resolution=merge-duplicates,return=minimal")
    }

    func clearChatTheme(owner: String, peer: String, token: String) async throws {
        _ = try await call("rest/v1/chat_themes", "owner=eq.\(owner)&peer=eq.\(peer)", method: "DELETE", token: token)
    }

    func updateProfile(id: String, displayName: String, emoji: String, accent: String, avatarURL: String? = nil, token: String) async throws -> Profile? {
        var payload: [String: Any] = ["display_name": displayName, "avatar_emoji": emoji, "accent": accent]
        if let avatarURL {
            payload["avatar_url"] = avatarURL.isEmpty ? NSNull() : avatarURL
        }
        let data = try await patch(
            "rest/v1/profiles",
            "id=eq.\(id)",
            payload,
            token: token,
            prefer: "return=representation"
        )
        let rows = try decode([Profile].self, data)
        return rows.first
    }
}
