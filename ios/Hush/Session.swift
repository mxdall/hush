import Foundation
import SwiftUI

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

    // MARK: - boot

    func boot() async {
        if didBoot { return }
        didBoot = true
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
        } catch {
            Keychain.remove("refresh")
            Keychain.remove("user")
            phase = .signedOut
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
        } catch let e as APIError {
            busy = false
            error = e.isAlreadyRegistered ? "Wrong username or password." : e.message
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    func signOut() {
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

    private func adopt(_ resp: AuthResponse) throws {
        guard let at = resp.access_token, let rt = resp.refresh_token, let user = resp.user else {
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
        guard let uid = me?.id else { return }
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
            rows.sort { $0.profile.name.lowercased() < $1.profile.name.lowercased() }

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
        chatMessages = []
        await loadChat(peer)
    }

    func closeChat() {
        openPeer = nil
        chatMessages = []
    }

    func loadChat(_ peer: String) async {
        guard let uid = me?.id else { return }
        do {
            let t = try await token()
            let list = try await API.shared.thread(me: uid, peer: peer, token: t)
            if openPeer == peer { chatMessages = list }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func pollChat(_ peer: String) async {
        while !Task.isCancelled {
            await loadChat(peer)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func send(_ text: String, to peer: String) async {
        guard let uid = me?.id else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { return }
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
