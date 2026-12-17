import Foundation
import SwiftUI

/* Message actions on the iPhone: edit, delete, forward, pin, star, and the
   per-chat settings (mute, archive, disappearing messages).

   The tables are the same ones the web app writes: message_marks, chat_prefs,
   and the edited_at / deleted_at / expires_at / forwarded_from columns on
   messages. Nothing here needs a new migration. */

extension Session {

    static func hushStamp(_ d: Date) -> String {
        ISO8601DateFormatter().string(from: d)
    }

    func hushDate(_ raw: String) -> Date? {
        let a = ISO8601DateFormatter()
        a.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = a.date(from: raw) { return d }
        let b = ISO8601DateFormatter()
        b.formatOptions = [.withInternetDateTime]
        return b.date(from: raw)
    }

    // MARK: - marks

    func markKey(_ id: String, _ kind: String) -> String { kind + ":" + id }

    func isMarked(_ id: String, _ kind: String) -> Bool {
        marks.contains(markKey(id, kind))
    }

    func toggleMark(_ id: String, kind: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        let on = isMarked(id, kind)
        if on { marks.remove(markKey(id, kind)) } else { marks.insert(markKey(id, kind)) }
        do {
            let t = try await token()
            if on {
                try await API.shared.removeMark(messageId: id, uid: uid, kind: kind, token: t)
            } else {
                try await API.shared.addMark(messageId: id, uid: uid, kind: kind, token: t)
            }
        } catch {
            if on { marks.insert(markKey(id, kind)) } else { marks.remove(markKey(id, kind)) }
            self.error = "Could not save that."
        }
    }

    func pinnedInChat() -> [Message] {
        chatMessages.filter { isMarked($0.id, "pin") && $0.deleted_at == nil }
    }

    // MARK: - chat settings

    func prefFor(_ peer: String) -> ChatPref? { prefs[peer] }

    func isMuted(_ peer: String) -> Bool {
        guard let raw = prefFor(peer)?.muted_until, let d = hushDate(raw) else { return false }
        return d > Date()
    }

    func isArchived(_ peer: String) -> Bool {
        (prefFor(peer)?.archived_at ?? nil) != nil
    }

    func disappearSeconds(_ peer: String) -> Int {
        prefFor(peer)?.disappear_seconds ?? 0
    }

    func setPref(_ peer: String, fields: [String: Any]) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        var next = prefFor(peer) ?? ChatPref(user_id: uid, peer: peer)
        if let v = fields["muted_until"] { next.muted_until = v as? String }
        if let v = fields["archived_at"] { next.archived_at = v as? String }
        if let v = fields["disappear_seconds"] { next.disappear_seconds = v as? Int }
        prefs[peer] = next
        do {
            let t = try await token()
            try await API.shared.setChatPref(uid: uid, peer: peer, fields: fields, token: t)
        } catch {
            self.error = "Could not save that."
        }
    }

    func loadExtras() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        guard let t = try? await token() else { return }
        if let rows = try? await API.shared.marks(uid: uid, token: t) {
            marks = Set(rows.map { markKey($0.message_id, $0.kind) })
        }
        if let rows = try? await API.shared.chatPrefs(uid: uid, token: t) {
            var next: [String: ChatPref] = [:]
            rows.forEach { next[$0.peer] = $0 }
            prefs = next
        }
        if let rows = try? await API.shared.stickers(owner: uid, token: t) {
            stickers = rows
        }
        if me?.role == "owner", let notice = try? await API.shared.activeNotice(token: t) {
            noticeId = notice
        }
        if let rows = try? await API.shared.streaks(token: t) {
            var next: [String: Int] = [:]
            var today: [String: Bool] = [:]
            rows.forEach { row in
                let peer = row.user_a == uid ? row.user_b : row.user_a
                next[peer] = row.count
                today[peer] = row.counted_today ?? false
            }
            streaks = next
            streaksToday = today
        }
        if let rows = try? await API.shared.calls(me: uid, token: t) { calls = rows }
        if let rows = try? await API.shared.stories(token: t) {
            stories = rows
            let mine = rows.filter { $0.owner == uid }.map { $0.id }
            if let views = try? await API.shared.storyViews(ids: mine, token: t) {
                var next: [String: [String]] = [:]
                views.forEach { next[$0.story_id, default: []].append($0.viewer) }
                storyViews = next
            }
            let others = rows.filter { $0.owner != uid }.map { $0.id }
            if let seen = try? await API.shared.storyViews(ids: others, token: t) {
                storySeen.formUnion(seen.filter { $0.viewer == uid }.map { $0.story_id })
            }
        }
    }

    // MARK: - stories

    func storiesBy(owner: String) -> [StoryRow] {
        stories.filter { $0.owner == owner }
    }

    func hasUnseenStory(_ owner: String) -> Bool {
        storiesBy(owner: owner).contains { !storySeen.contains($0.id) }
    }

    /// Everyone who has a live story, the user first.
    var storyOwners: [String] {
        var order: [String] = []
        stories.forEach { if !order.contains($0.owner) { order.append($0.owner) } }
        guard let uid = me?.id else { return order }
        return order.sorted { a, b in
            if a == uid { return true }
            if b == uid { return false }
            return a < b
        }
    }

    func postStory(_ data: Data, isVideo: Bool, audience: String) async -> Bool {
        guard let uid = me?.id, !Session.demoMode else { return false }
        do {
            let t = try await token()
            /* a story is drawn full screen at 1080 wide at most; a camera photo
               straight off the roll is several times that and slow to load */
            let payload = isVideo ? data : MediaPrep.compress(data, maxSide: 1080).0
            let ext = isVideo ? "mp4" : "jpg"
            let path = uid + "/story-" + String(Int(Date().timeIntervalSince1970 * 1000)) + "." + ext
            let url = try await API.shared.uploadMedia(path: path, data: payload,
                                                       contentType: isVideo ? "video/mp4" : "image/jpeg",
                                                       token: t)
            try await API.shared.insertStory(owner: uid, kind: isVideo ? "video" : "image",
                                             url: url, audience: audience, caption: nil, token: t)
            if let rows = try? await API.shared.stories(token: t) { stories = rows }
            return true
        } catch {
            self.error = "Could not post that story."
            return false
        }
    }

    func deleteStory(_ story: StoryRow) async {
        guard let uid = me?.id, story.owner == uid, !Session.demoMode else { return }
        let before = stories
        stories.removeAll { $0.id == story.id }
        do {
            let t = try await token()
            try await API.shared.deleteStory(id: story.id, token: t)
            if let raw = story.media_url, let name = raw.split(separator: "/").last {
                let path = uid + "/" + name
                try? await API.shared.deleteMedia(path: path, token: t)
            }
            if let rows = try? await API.shared.stories(token: t) { stories = rows }
        } catch {
            stories = before
            self.error = "Could not delete that story."
        }
    }

    func seenStory(_ story: StoryRow) async {
        guard let uid = me?.id, story.owner != uid, !storySeen.contains(story.id) else { return }
        storySeen.insert(story.id)
        guard !Session.demoMode else { return }
        if let t = try? await token() {
            try? await API.shared.markStorySeen(storyId: story.id, viewer: uid, token: t)
        }
    }

    func storyViewers(_ storyId: String) -> [String] {
        storyViews[storyId] ?? []
    }

    // MARK: - owner actions

    func sendWave() async {
        guard me?.role == "owner", !Session.demoMode else { return }
        do {
            let t = try await token()
            _ = try await API.shared.shout(kind: "wave", body: "THE OWNER IS HERE", token: t)
        } catch {
            self.error = "Could not send that."
        }
    }

    func postAnnouncement(_ text: String) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard me?.role == "owner", !body.isEmpty, !Session.demoMode else { return false }
        do {
            let t = try await token()
            noticeId = try await API.shared.shout(kind: "notice", body: String(body.prefix(120)), token: t)
            return true
        } catch {
            self.error = "Could not post that."
            return false
        }
    }

    func clearAnnouncement() async -> Bool {
        guard me?.role == "owner", let notice = noticeId, !Session.demoMode else { return false }
        do {
            let t = try await token()
            try await API.shared.clearShout(id: notice, token: t)
            noticeId = nil
            return true
        } catch {
            self.error = "Could not clear that."
            return false
        }
    }

    func ownerResetPassword(username: String, newPassword: String) async -> String? {
        guard me?.role == "owner", !Session.demoMode else { return "Only the owner can do that." }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        guard !user.isEmpty, newPassword.count >= 8 else { return "A username and a password of at least 8 characters." }
        do {
            let t = try await token()
            try await API.shared.ownerResetPassword(username: user, newPassword: newPassword, token: t)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - recovery code

    /// A one time way back in if the password is forgotten. Same alphabet and
    /// shape as the web, saved through the same function, shown once.
    func createRecoveryCode() async -> String? {
        guard !Session.demoMode else { return nil }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var raw = ""
        for _ in 0..<12 {
            raw.append(alphabet[Int.random(in: 0..<alphabet.count)])
        }
        let code = String(raw.prefix(4)) + "-" + String(raw.dropFirst(4).prefix(4)) + "-" + String(raw.dropFirst(8).prefix(4))
        do {
            let t = try await token()
            try await API.shared.rpc("set_recovery_code", ["code": code], token: t)
            return code
        } catch {
            self.error = "Could not save a recovery code."
            return nil
        }
    }

    // MARK: - stickers

    /// Sends one of the stickers the user made. Same row shape as the web:
    /// an image attachment with attachment_meta.sticker, so the thread draws it
    /// as a sticker rather than a photo card.
    func sendSticker(_ url: String, to peer: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let sent = try await API.shared.sendAttachment(
                me: uid,
                peer: peer,
                url: url,
                type: "image",
                caption: nil,
                meta: ["sticker": true],
                replyTo: nil,
                token: t
            )
            if !chatMessages.contains(where: { $0.id == sent.id }) {
                chatMessages.append(sent)
            }
        } catch {
            self.error = "Could not send that sticker."
        }
    }

    func sendSticker(_ url: String, toGroup id: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            if let row = try await API.shared.sendGroupSticker(groupId: id, sender: uid, url: url, token: t) {
                groupMessages.append(GroupMessage(
                    id: row.id,
                    group_id: row.group_id,
                    sender: row.sender,
                    body: row.body,
                    created_at: row.created_at,
                    attachment_url: row.attachment_url,
                    attachment_type: row.attachment_type,
                    reply_to: row.reply_to
                ))
            }
        } catch {
            self.error = "Could not send that sticker."
        }
    }

    // MARK: - edit, delete, forward

    func editMessage(_ message: Message, body: String) async {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let uid = me?.id, !Session.demoMode else { return }
        let stamp = Session.hushStamp(Date())
        if let i = chatMessages.firstIndex(where: { $0.id == message.id }) {
            chatMessages[i].body = text
            chatMessages[i].edited_at = stamp
        }
        do {
            let t = try await token()
            try await API.shared.editMessage(id: message.id, body: text, token: t)
        } catch {
            self.error = "Could not edit that message."
        }
        _ = uid
    }

    func deleteMessage(_ message: Message) async {
        guard me?.id != nil, !Session.demoMode else { return }
        let stamp = Session.hushStamp(Date())
        if let i = chatMessages.firstIndex(where: { $0.id == message.id }) {
            chatMessages[i].body = nil
            chatMessages[i].attachment_url = nil
            chatMessages[i].deleted_at = stamp
        }
        do {
            let t = try await token()
            try await API.shared.deleteMessage(id: message.id, token: t)
        } catch {
            self.error = "Could not delete that message."
        }
    }

    func forward(_ message: Message, to peer: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let sent = try await API.shared.forwardMessage(
                me: uid,
                peer: peer,
                body: message.body,
                from: message.sender,
                attachment: message,
                token: t
            )
            lastByPeer[peer] = sent
            if openPeer == peer, !chatMessages.contains(where: { $0.id == sent.id }) {
                chatMessages.append(sent)
            }
        } catch {
            self.error = "Could not forward that."
        }
    }

    // MARK: - streaks

    /// True when both people have written today, so the flame is lit rather
    /// than greyed. A grey flame still means the streak is alive.
    func streakCountedToday(with peer: String) -> Bool {
        streaksToday[peer] ?? false
    }

    /// Days in a row where both people wrote, read from the chat_streaks view
    /// so the iPhone shows the same number the web and Android show.
    func streak(with peer: String) -> Int {
        if let n = streaks[peer] { return n }
        guard let uid = me?.id else { return 0 }
        /* The view is the source of truth. This is only the number shown before
           it loads, so it has to follow the same rule or the flame changes the
           moment the view arrives: Cairo days, both people wrote, a run that
           ends today or yesterday. It used to count any day either of them
           wrote, in the device's own calendar. */
        var cairo = Calendar(identifier: .gregorian)
        cairo.timeZone = TimeZone(identifier: "Africa/Cairo") ?? TimeZone(identifier: "UTC")!
        var mine = Set<DateComponents>()
        var theirs = Set<DateComponents>()
        for m in allMessagesForStreak(peer: peer, uid: uid) {
            guard let raw = m.created_at, let d = hushDate(raw) else { continue }
            let c = cairo.dateComponents([.year, .month, .day], from: d)
            if m.sender == uid { mine.insert(c) } else { theirs.insert(c) }
        }
        let both = mine.intersection(theirs)
        if both.isEmpty { return 0 }
        var cursor = Date()
        var day = cairo.dateComponents([.year, .month, .day], from: cursor)
        if !both.contains(day) {
            cursor = cairo.date(byAdding: .day, value: -1, to: cursor) ?? cursor
            day = cairo.dateComponents([.year, .month, .day], from: cursor)
        }
        var count = 0
        while both.contains(day) {
            count += 1
            cursor = cairo.date(byAdding: .day, value: -1, to: cursor) ?? cursor
            day = cairo.dateComponents([.year, .month, .day], from: cursor)
        }
        return count
    }

    private func allMessagesForStreak(peer: String, uid: String) -> [Message] {
        /* only this pair: a message from me to someone else is not this streak */
        var out = chatMessages.filter {
            ($0.sender == peer && $0.recipient == uid) || ($0.sender == uid && $0.recipient == peer)
        }
        if let last = lastByPeer[peer], !out.contains(where: { $0.id == last.id }) {
            out.append(last)
        }
        return out
    }
}


/// The sticker picker: the same sheet the web shows, a grid of the stickers the
/// user made from their own photos. Making a new sticker needs a real photo
/// picker, which is the next piece of this.
struct StickerSheet: View {
    let stickers: [Sticker]
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 10)]

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Stickers")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                    Spacer()
                    Button("Close") { dismiss() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(HushTheme.accent)
                }
                if stickers.isEmpty {
                    Text("No stickers yet. Make one from a photo on the web and it shows up here.")
                        .font(.system(size: 14))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 8)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(stickers) { sticker in
                                Button {
                                    onPick(sticker.url)
                                    dismiss()
                                } label: {
                                    AsyncImage(url: URL(string: sticker.url)) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            HushTheme.panel
                                        }
                                    }
                                    .frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(HushTheme.glassStroke, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(18)
        }
        .presentationDetents([.medium, .large])
    }
}


/// A press that answers back: the small scale every button in the app uses, so
/// tapping feels the same everywhere instead of dead.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Someone else's profile, opened by tapping their name or picture anywhere in
/// the app. Read only: it shows what they chose to show and nothing they hid.
/// The banner across the top of a profile: an uploaded image if they set one,
/// otherwise one of the six presets, using the same colours the web uses.
struct ProfileBanner: View {
    let profile: Profile
    var height: CGFloat = 120

    private var preset: [Color] {
        switch profile.banner_style ?? "aurora" {
        case "sunset": return [Color(hex: 0xFF7A59), Color(hex: 0xFFB86B), Color(hex: 0xC04F8A)]
        case "ocean": return [Color(hex: 0x0B3B63), Color(hex: 0x1F7FA8), Color(hex: 0x46D3C2)]
        case "forest": return [Color(hex: 0x1D4D33), Color(hex: 0x2F8F5B), Color(hex: 0xA8D36B)]
        case "candy": return [Color(hex: 0xFF5FA2), Color(hex: 0xC86BFF), Color(hex: 0x6B9BFF)]
        case "mono": return [Color(hex: 0x2A2A33), Color(hex: 0x4A4A58), Color(hex: 0x1A1A20)]
        default: return [Color(hex: 0x5B3FA8), Color(hex: 0x2B7BD6), Color(hex: 0x31C7A8)]
        }
    }

    var body: some View {
        SwiftUI.Group {
            if let raw = profile.banner_url, !raw.isEmpty, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        LinearGradient(colors: preset, startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            } else {
                LinearGradient(colors: preset, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

struct PeerProfileSheet: View {
    let profile: Profile
    let status: String
    /// The presence key for the dot, kept apart from the label above: the dot
    /// reads "online" / "away" / "dnd", while the row under it reads "Offline".
    var statusKey: String = "offline"
    /// From the database's own answer, not from profiles.role.
    var owner: Bool = false
    @Environment(\.dismiss) private var dismiss

    private var mood: String? {
        guard let m = profile.mood, !m.isEmpty else { return nil }
        return m
    }

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    ProfileBanner(profile: profile, height: 132)

                    AvatarView(profile: profile, size: 96, status: statusKey)
                        .overlay(Circle().stroke(HushTheme.bg, lineWidth: 3))
                        .padding(.top, -34)

                    HStack(spacing: 8) {
                        Text(profile.name)
                            .font(.system(size: 22, weight: .bold))
                            .tracking(-0.6)
                            .foregroundColor(HushTheme.text)
                        if owner {
                            Text("owner")
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(0.6)
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color(hex: 0xE01B24))
                                )
                        }
                    }
                    .padding(.top, 14)

                    Text(profile.handle)
                        .font(.system(size: 13))
                        .foregroundColor(HushTheme.muted2)
                        .padding(.top, 4)

                    if let mood {
                        Text(mood)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(HushTheme.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(HushTheme.glass))
                            .overlay(Capsule().stroke(HushTheme.glassStroke, lineWidth: 1))
                            .padding(.top, 14)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        if let pronouns = profile.pronouns, !pronouns.isEmpty {
                            row("Pronouns", pronouns)
                        }
                        if let bio = profile.bio, !bio.isEmpty {
                            row("About", bio)
                        }
                        if let link = profile.link, !link.isEmpty {
                            row("Link", link)
                        }
                        row("Status", status)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(HushTheme.glass))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
                    .padding(.top, 20)

                    Button {
                        dismiss()
                    } label: {
                        Text("Close")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.glass))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
                    }
                    .accessibilityIdentifier("peerClose")
                    .padding(.top, 18)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.5)
                .foregroundColor(HushTheme.muted2)
            Text(value)
                .font(.system(size: 14.5))
                .foregroundColor(HushTheme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
