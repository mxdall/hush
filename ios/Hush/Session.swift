import Foundation
import SwiftUI
import UIKit

struct Friend: Identifiable, Hashable {
    let id: String
    let profile: Profile
}

@MainActor
final class Session: ObservableObject {
    enum Phase {
        case booting
        case signedOut
        case signedIn
    }

    @Published var phase: Phase = .booting
    @Published var me: Profile?
    @Published var friends: [Friend] = []
    @Published var lastByPeer: [String: Message] = [:]
    @Published var chatMessages: [Message] = []
    @Published var error: String?
    @Published var busy = false

    private var accessToken: String?
    private var refreshToken: String?
    private var expiresAt = Date(timeIntervalSince1970: 0)
    private var didBoot = false
    private var openPeer: String?
    private let realtime = Realtime()
    private var refreshTask: Task<Void, Never>?

    /// Screenshot harness: launches with sample data so the UI can be captured
    /// without a network round trip.
    static let demoMode = ProcessInfo.processInfo.arguments.contains("-hushDemo") || ProcessInfo.processInfo.arguments.contains("-hushDemoChat")
    static let demoChat = ProcessInfo.processInfo.arguments.contains("-hushDemoChat")

    // MARK: - boot

    func boot() async {
        if didBoot { return }
        didBoot = true
        if Session.demoMode {
            seedDemo()
            return
        }
        guard let savedRefresh = Keychain.get("refresh"), Keychain.get("user") != nil else {
            phase = .signedOut
            return
        }
        do {
            let resp = try await API.shared.refresh(savedRefresh)
            try adopt(resp)
            let t = try await token()
            if let uid = me?.id, let p = try await API.shared.profile(id: uid, token: t) {
                me = p
            }
            await loadAll()
            phase = .signedIn
            startRealtime()
            BackgroundKeeper.shared.start()
            Notifier.shared.requestPermission()
        } catch {
            Keychain.remove("refresh")
            Keychain.remove("user")
            phase = .signedOut
        }
    }

    // MARK: - realtime

    private func startRealtime() {
        Task {
            do {
                let t = try await token()
                realtime.onInsert = { [weak self] change in
                    Task { @MainActor in
                        self?.handleInsert(change)
                    }
                }
                realtime.start(token: t)
            } catch {
                // the poll keeps the app correct without the socket
            }
        }
    }

    private func handleInsert(_ change: RealtimeChange) {
        scheduleRefresh()

        guard change.recipient == me?.id,
              let sender = change.sender,
              openPeer != sender else { return }

        // only worth a notification when Hush is not the app on screen
        if UIApplication.shared.applicationState == .active { return }

        let name = friends.first(where: { $0.id == sender })?.profile.name ?? "New message"
        let text = (change.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        Notifier.shared.post(title: name, body: text.isEmpty ? "New message" : text)
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            guard let self else { return }
            await self.loadAll()
            if let peer = self.openPeer {
                await self.loadChat(peer)
            }
        }
    }

    // MARK: - auth

    func signIn(username rawUsername: String, password: String) async {
        var u = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if u.hasPrefix("@") { u.removeFirst() }
        guard u.count >= 3 else {
            error = "Usernames are at least 3 characters."
            return
        }
        guard password.count >= 8 else {
            error = "Password needs at least 8 characters."
            return
        }
        busy = true
        error = nil
        do {
            var resp: AuthResponse
            do {
                resp = try await API.shared.signIn(username: u, password: password)
            } catch let e as APIError where e.isInvalidCredentials {
                resp = try await API.shared.signUp(username: u, password: password, display: u)
            }
            try adopt(resp)
            let t = try await token()
            guard let uid = me?.id else { throw APIError(message: "Sign-in did not work.") }
            if let p = try await API.shared.profile(id: uid, token: t) {
                me = p
            } else if let p = try await API.shared.createProfile(id: uid, username: u, token: t) {
                me = p
            }
            await loadAll()
            busy = false
            phase = .signedIn
            startRealtime()
            BackgroundKeeper.shared.start()
            Notifier.shared.requestPermission()
        } catch let e as APIError {
            busy = false
            error = e.isAlreadyRegistered ? "Wrong username or password." : e.message
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    func signOut() {
        refreshTask?.cancel()
        realtime.stop()
        BackgroundKeeper.shared.stop()
        Keychain.remove("refresh")
        Keychain.remove("user")
        accessToken = nil
        refreshToken = nil
        expiresAt = Date(timeIntervalSince1970: 0)
        me = nil
        friends = []
        lastByPeer = [:]
        chatMessages = []
        openPeer = nil
        error = nil
        phase = .signedOut
    }

    private func seedDemo() {
        let meProfile = Profile(id: "demo-me", username: "mxdal", display_name: "Omaar", avatar_emoji: "🌙", accent: "#ffb86b")
        let qa = Profile(id: "demo-qa", username: "qaone", display_name: "QA One", avatar_emoji: "🎧", accent: "#6f7cff")
        let sam = Profile(id: "demo-sam", username: "sam.r", display_name: "Sam", avatar_emoji: "🕊️", accent: "#7ee787")
        let lee = Profile(id: "demo-lee", username: "lee.x", display_name: "Lee", avatar_emoji: "🪐", accent: "#c084fc")

        me = meProfile
        friends = [
            Friend(id: qa.id, profile: qa),
            Friend(id: sam.id, profile: sam),
            Friend(id: lee.id, profile: lee)
        ]

        let thread = [
            demoMessage("a1", from: qa.id, to: meProfile.id, body: "you around?", minutes: 26),
            demoMessage("a2", from: meProfile.id, to: qa.id, body: "yeah, just got in", minutes: 24),
            demoMessage("a3", from: qa.id, to: meProfile.id, body: "call me when you can, the mic thing is fixed in the new build", minutes: 21),
            demoMessage("a4", from: meProfile.id, to: qa.id, body: "testing it now", minutes: 12)
        ]
        chatMessages = thread

        var last: [String: Message] = [:]
        last[qa.id] = thread[thread.count - 1]
        last[sam.id] = demoMessage("b1", from: sam.id, to: meProfile.id, body: "sent you the file", minutes: 55)
        last[lee.id] = demoMessage("c1", from: meProfile.id, to: lee.id, body: "tomorrow works", minutes: 180)
        lastByPeer = last

        phase = .signedIn
    }

    private func demoMessage(_ id: String, from: String, to: String, body: String, minutes: Int) -> Message {
        let date = Date().addingTimeInterval(-Double(minutes) * 60)
        return Message(id: id, sender: from, recipient: to, body: body, created_at: ISO8601DateFormatter().string(from: date))
    }

    private func adopt(_ resp: AuthResponse) throws {        guard let at = resp.access_token, let rt = resp.refresh_token, let user = resp.user else {
            throw APIError(message: "Sign-in did not return a session.")
        }
        accessToken = at
        refreshToken = rt
        expiresAt = Date().addingTimeInterval(resp.expires_in ?? 3600)
        Keychain.set(rt, for: "refresh")
        Keychain.set(user.id, for: "user")
        if me?.id != user.id {
            me = Profile(id: user.id)
        }
    }

    private func token() async throws -> String {
        if let t = accessToken, Date().addingTimeInterval(60) < expiresAt { return t }
        guard let r = refreshToken else { throw APIError(message: "You are signed out.") }
        let resp = try await API.shared.refresh(r)
        try adopt(resp)
        guard let t = accessToken else { throw APIError(message: "You are signed out.") }
        return t
    }

    // MARK: - chats

    func loadAll() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let friendships = try await API.shared.friendships(uid: uid, token: t)
            let messages = try await API.shared.recentMessages(uid: uid, token: t)

            var ids: [String] = []
            for f in friendships where f.status == "accepted" {
                if let other = f.other(than: uid), !ids.contains(other) { ids.append(other) }
            }

            var byId: [String: Profile] = [:]
            if !ids.isEmpty {
                let list = try await API.shared.profiles(ids: ids, token: t)
                for p in list { byId[p.id] = p }
            }

            var last: [String: Message] = [:]
            for m in messages {
                guard let s = m.sender, let r = m.recipient else { continue }
                let peer = (s == uid) ? r : s
                if last[peer] == nil { last[peer] = m }
            }

            var rows: [Friend] = []
            for id in ids {
                if let p = byId[id] { rows.append(Friend(id: id, profile: p)) }
            }
            rows.sort { first, second in
                let a = last[first.id]?.created_at ?? ""
                let b = last[second.id]?.created_at ?? ""
                if a != b { return a > b }
                return first.profile.name.lowercased() < second.profile.name.lowercased()
            }

            friends = rows
            lastByPeer = last
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func pollChatList() async {
        while !Task.isCancelled {
            await loadAll()
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
    }

    func openChat(_ peer: String) async {
        openPeer = peer
        if Session.demoMode { return }
        chatMessages = []
        await loadChat(peer)
    }

    func closeChat() {
        openPeer = nil
        chatMessages = []
    }

    func loadChat(_ peer: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let list = try await API.shared.thread(me: uid, peer: peer, token: t)
            if openPeer == peer, changed(list) {
                chatMessages = list
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Only reassign when the newest message or the count actually moved, so a
    /// poll that returns the same thread does not re-render the whole list.
    private func changed(_ list: [Message]) -> Bool {
        if list.count != chatMessages.count { return true }
        if list.last?.id != chatMessages.last?.id { return true }
        if list.first?.id != chatMessages.first?.id { return true }
        return false
    }

    func pollChat(_ peer: String) async {
        while !Task.isCancelled {
            await loadChat(peer)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func send(_ text: String, to peer: String) async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { return }
        if Session.demoMode {
            let sample = Message(id: UUID().uuidString, sender: me?.id, recipient: peer, body: body, created_at: ISO8601DateFormatter().string(from: Date()))
            chatMessages.append(sample)
            return
        }
        guard let uid = me?.id else { return }
        do {
            let t = try await token()
            let m = try await API.shared.sendMessage(me: uid, peer: peer, body: body, token: t)
            if openPeer == peer, !chatMessages.contains(where: { $0.id == m.id }) {
                chatMessages.append(m)
            }
            if lastByPeer[peer] == nil { lastByPeer[peer] = m }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
