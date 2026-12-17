import Foundation
import CryptoKit
import SwiftUI
import UIKit

struct Friend: Identifiable, Hashable, Codable {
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
    /// Messages from that peer that are still unseen, the number the web puts
    /// in the disc on the right of a chat row.
    @Published var unreadByPeer: [String: Int] = [:]
    @Published var chatMessages: [Message] = []
    @Published var error: String?
    @Published var busy = false
    @Published var incoming: [Friendship] = []
    @Published var outgoing: [Friendship] = []
    @Published var searchHits: [Profile] = []
    @Published var searchRan = false
    @Published var reactions: [String: [String: String]] = [:]
    @Published var replyTo: Message?
    @Published var presence: [String: Presence] = [:]
    @Published var peerTyping = false
    private var lastTypingPing: Date? = nil
    @Published var myStatus = "online"
    @Published var showLastSeen = true
    @Published var appTheme = UserDefaults.standard.string(forKey: "hush.theme") ?? "void"
    /// False until this account has seen the first-run pages. Existing users
    /// have already seen them, so the default is true and boot lowers it.
    @Published var firstRunDone = true
    @Published var notificationsOn = UserDefaults.standard.bool(forKey: "hush.notifications")
    @Published var videoSound = UserDefaults.standard.bool(forKey: "hush.videoSound")
    @Published var chatThemes: [String: String] = [:]
    @Published var groups: [Group] = []
    @Published var groupMembers: [String: [String]] = [:]
    @Published var groupMessages: [GroupMessage] = []
    @Published var callController = CallController()
    /// The announcement the owner has up right now, and the notices addressed
    /// to me. Both come from calls the apps never made: a wave from the owner
    /// showed up on the web and nowhere else.
    @Published var announcement: HushAnnouncement?
    /// The owner's live announcement from owner_shouts, which is the table the
    /// web actually draws from. app_public_state.announcements is a different,
    /// empty list, so reading only that is why a wave never showed.
    @Published var ownerNotice: HushShout?
    @Published var recentShouts: [HushShout] = []
    /// Set when a fresh wave arrives; RootView shows the full-screen band.
    @Published var waveShowing = false
    @Published var notices: [HushNotice] = []
    @Published var dismissedAnnouncements: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "hush.announcements.dismissed") ?? [])
    @Published var callOpen = false
    /// A call can be minimised to a floating bar and keep running.
    @Published var callMinimized = false
    /// Whether the full call screen is on screen.
    @Published var callPresented = false
    @Published var googleNote = ""
    /// True when the app is running on what it has on disk.
    @Published var offline = false
    @Published var marks: Set<String> = []
    @Published var prefs: [String: ChatPref] = [:]
    @Published var stickers: [Sticker] = []
    @Published var streaks: [String: Int] = [:]
    /// Every call this account was in, newest first, for the call list.
    @Published var calls: [CallRow] = []
    /// Stories that have not expired yet, oldest first, everyone's.
    @Published var stories: [StoryRow] = []
    /// Story ids this account has already watched, so the ring can go quiet.
    @Published var storySeen: Set<String> = []
    /// For the user's own stories only: who watched each one.
    @Published var storyViews: [String: [String]] = [:]
    /// True once Google is linked from settings in this session. The web reads the
    /// account's identities; the phone has no identities call yet, so this only
    /// reflects a link made here rather than a link made elsewhere.
    @Published var googleLinked = false
    /// The announcement the owner has up, if any, so the settings row can clear it.
    @Published var noticeId: String? = nil
    @Published var streaksToday: [String: Bool] = [:]
    @Published var effect: String?
    /// Ids of messages waiting for a connection.
    @Published var pendingIds: Set<String> = []
    @Published var failedIds: Set<String> = []
    @Published var incomingCall: CallRow?
    @Published var incomingGroupCall: GroupCallRow?
    @Published var activeGroupCall: GroupCallRow?
    /// The call we last posted a notification for, so a five second poll does
    /// not put the same ringing call on the lock screen over and over.
    private var notifiedCallId: String? = nil

    private var extraProfiles: [String: Profile] = [:]

    private var accessToken: String?
    private var refreshToken: String?
    private var expiresAt = Date(timeIntervalSince1970: 0)
    private var didBoot = false
    var openPeer: String?
    private let realtime = Realtime()
    private var refreshTask: Task<Void, Never>?
    private var shoutPoll: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var typingSentAt = Date(timeIntervalSince1970: 0)
    private var currentCallId: String?

    /// Screenshot harness: launches with sample data so the UI can be captured
    /// without a network round trip.
    static let demoMode = ProcessInfo.processInfo.arguments.contains("-hushDemo")
        || ProcessInfo.processInfo.arguments.contains("-hushDemoChat")
        || ProcessInfo.processInfo.arguments.contains("-hushDemoCall")
        || ProcessInfo.processInfo.arguments.contains("-hushUpdates")
    static let demoChat = ProcessInfo.processInfo.arguments.contains("-hushDemoChat")
    static let demoCall = ProcessInfo.processInfo.arguments.contains("-hushDemoCall")
    /// Opens the updater sheet straight away, so a test can read the build number.
    static let demoUpdates = ProcessInfo.processInfo.arguments.contains("-hushUpdates")
    /// Counts reaction-picker opens on screen so the gesture tests can read it.
    static let gestureLog = ProcessInfo.processInfo.arguments.contains("-hushGestureLog")
    /// Shows call media state on the call screen so a live test can be read.
    static let callLog = ProcessInfo.processInfo.arguments.contains("-hushCallLog")
    /// Screenshot harness: show the sign-in screen signed out.
    static let demoAuth = ProcessInfo.processInfo.arguments.contains("-hushAuth")

    init() {
        // The screenshot harness must not depend on the boot task finishing:
        // seed the sample data before the first frame so no splash is captured.
        /* Screenshot harness: -hushMode=light|dark forces a mode before the
           first frame, so a shot never depends on what the account saved. */
        if let forced = ProcessInfo.processInfo.arguments.first(where: {
            $0.hasPrefix("-hushTheme=") || $0.hasPrefix("-hushMode=")
        }) {
            HushTheme.palette = Palette.named(String(forced.split(separator: "=").last ?? "void"))
        } else {
            HushTheme.palette = Palette.named(appTheme)
        }
        if Session.demoMode { seedDemo() }
    }

    // MARK: - boot

    func boot() async {
        if didBoot { return }
        didBoot = true
        if Session.demoAuth {
            phase = .signedOut
            return
        }
        if Session.demoMode {
            seedDemo()
            return
        }
        guard Keychain.get("refresh") != nil, Keychain.get("user") != nil else {
            phase = .signedOut
            return
        }

        /* Nothing above this line touches the network, and nothing below it is
           awaited before the first frame: a launch with no signal paints what
           is on disk and the refresh happens behind it. */
        if restoreOffline() {
            phase = .signedIn
            offline = true
        }
        Task { await self.refreshBoot() }

        /* The splash is dismissed on a timer, never on a network result. */
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if self.phase == .booting { self.phase = .signedOut }
        }
    }

    /// The launch refresh. Every step is time limited, so a dead network can
    /// never hold the app on the splash screen.
    private func refreshBoot() async {
        guard let savedRefresh = Keychain.get("refresh") else { return }
        do {
            let resp = try await withDeadline(6) { try await API.shared.refresh(savedRefresh) }
            try adopt(resp)
            let t = try await token()
            if let uid = me?.id, let p = try await API.shared.profile(id: uid, token: t) {
                me = p
                firstRunDone = FirstRun.done(uid)
            }
            await loadAll()
            await refreshBroadcasts()
            NSLog("[net] offline false (boot refresh came back)")
            offline = false
            if phase != .signedIn { phase = .signedIn }
            startRealtime()
            startPresence()
            startListPoll()
            startShoutPoll()
            BackgroundKeeper.shared.start()
            Notifier.shared.requestPermission()
        } catch let e as APIError where e.network {
            NSLog("[net] offline true (boot refresh failed: %@)", e.message)
            /* no signal is not a signed-out user: keep what is on disk */
            if restoreOffline() {
                offline = true
                scheduleOfflineRetry()
                if phase != .signedIn { phase = .signedIn }
            } else if phase != .signedIn {
                phase = .signedOut
            }
        } catch {
            if phase == .signedIn {
                /* already showing cached chats: leave them alone */
                offline = true
            } else {
                Keychain.remove("refresh")
                Keychain.remove("user")
                phase = .signedOut
            }
        }
    }

    /// Runs work with a hard ceiling; a request that hangs counts as a failure.
    private func withDeadline<T>(_ seconds: Double, _ work: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw APIError(message: "Timed out.", network: true)
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    // MARK: - recovery question and password

    /// The seven questions the web offers, in its order.
    static let recoveryQuestions = [
        "the name of your first pet",
        "the name of your first school",
        "the street you grew up on",
        "the nickname only your family used",
        "your favourite teacher",
        "the first song you ever loved",
        "the town your mother was born in"
    ]

    @Published var recoveryQuestion: String?
    @Published var recoveryText: String = "not set"

    /// Case, spacing and punctuation are not part of what someone remembers, so
    /// they are not part of what is hashed. Same normalisation as the web.
    static func normalize(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == " " {
                out.unicodeScalars.append(scalar)
            } else {
                out.append(" ")
            }
        }
        return out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// "hush|question|answer", SHA-256, lowercase hex: the code the backend
    /// stores and checks. The answer itself never leaves the device.
    static func recoveryCode(question: String, answer: String) -> String {
        let seed = "hush|" + normalize(question) + "|" + normalize(answer)
        let digest = SHA256.hash(data: Data(seed.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func loadRecovery() async {
        guard let me, !Session.demoMode else { return }
        guard let t = try? await token() else { return }
        let username = (me.username ?? "").lowercased()
        let question = await API.shared.recoveryQuestion(username: username, token: t)
        let code = await API.shared.hasRecoveryCode(token: t)
        recoveryQuestion = question
        recoveryText = question != nil ? "question set" : (code ? "code only" : "not set")
    }

    /// Saves the question and its hashed answer. Returns nil on success, or the
    /// words to show if it did not save.
    func saveRecovery(question: String, answer: String) async -> String? {
        guard !Session.demoMode else { return nil }
        guard question.trimmingCharacters(in: .whitespacesAndNewlines).count >= 6 else {
            return "pick a question, or write one with at least six characters"
        }
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "an answer is needed"
        }
        do {
            let t = try await token()
            let code = Session.recoveryCode(question: question, answer: answer)
            try await API.shared.setRecoveryQuestion(question, code: code, token: t)
            recoveryQuestion = question
            recoveryText = "question set"
            return nil
        } catch {
            return (error as? APIError)?.message ?? "could not save that"
        }
    }

    func changePassword(_ password: String) async -> String? {
        guard !Session.demoMode else { return nil }
        guard password.count >= 8 else { return "a password needs 8 characters or more" }
        do {
            let t = try await token()
            try await API.shared.changePassword(password, token: t)
            return nil
        } catch {
            return (error as? APIError)?.message ?? "could not change it"
        }
    }

    // MARK: - who the owner is

    /// The accounts the database says are the owner, asked once each and kept.
    /// Every owner badge on every screen reads this and nothing else.
    @Published var ownerIds: Set<String> = []
    private var ownerChecked: Set<String> = []

    func isOwner(_ uid: String) -> Bool { ownerIds.contains(uid) }

    private func refreshOwners(_ ids: Set<String>, token: String) async {
        let todo = ids.subtracting(ownerChecked)
        if todo.isEmpty { return }
        var found = ownerIds
        for id in todo {
            let owner = await API.shared.isOwner(id, token: token)
            ownerChecked.insert(id)
            if owner { found.insert(id) } else { found.remove(id) }
        }
        if found != ownerIds { ownerIds = found }
    }

    // MARK: - offline

    /// One failed load raises the bar, and the only thing that ever cleared it
    /// was another load: the chat list polls every five seconds, but only while
    /// that list is on screen, so anyone sitting on another tab kept the bar
    /// until they happened to come back or restarted the app. This tries again
    /// on its own, backing off, and stops the moment a load gets through.
    private var offlineRetry: Task<Void, Never>?

    private func scheduleOfflineRetry() {
        if offlineRetry != nil { return }
        offlineRetry = Task { [weak self] in
            var wait: UInt64 = 3
            for attempt in 1...8 {
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
                if Task.isCancelled { break }
                guard let self else { break }
                if !self.offline { break }
                NSLog("[net] offline retry %d", attempt)
                await self.loadAll()
                if !self.offline { break }
                wait = min(wait * 2, 60)
            }
            self?.offlineRetry = nil
        }
    }

    private func snapshot() -> OfflineSnapshot {
        OfflineSnapshot(
            me: me,
            friends: friends,
            profiles: Array(extraProfiles.values),
            messages: chatMessages,
            lastByPeer: lastByPeer,
            pending: pendingSends,
            savedAt: Date()
        )
    }

    func saveOffline() {
        guard !Session.demoMode else { return }
        OfflineStore.save(snapshot())
    }

    @discardableResult
    private func restoreOffline() -> Bool {
        guard let saved = OfflineStore.load(), saved.me != nil else { return false }
        me = saved.me
        friends = saved.friends
        extraProfiles = Dictionary(uniqueKeysWithValues: saved.profiles.map { ($0.id, $0) })
        lastByPeer = saved.lastByPeer
        pendingSends = saved.pending
        pendingIds = Set(saved.pending.map { $0.id })
        if chatMessages.isEmpty { chatMessages = saved.messages }
        return true
    }

    /// Sends whatever was typed while there was no connection.
    func flushPending() async {
        guard !pendingSends.isEmpty, let uid = me?.id else { return }
        var keep: [PendingSend] = []
        for item in pendingSends {
            do {
                let t = try await token()
                let m = try await API.shared.sendMessage(me: uid, peer: item.peer, body: item.body, replyTo: item.replyTo, token: t)
                pendingIds.remove(item.id)
                if openPeer == item.peer {
                    chatMessages.removeAll { $0.id == item.id }
                    if !chatMessages.contains(where: { $0.id == m.id }) { chatMessages.append(m) }
                }
                lastByPeer[item.peer] = m
            } catch let e as APIError where e.network {
                keep.append(item)
            } catch {
                /* the server refused it: drop it rather than keep retrying */
                pendingIds.remove(item.id)
            }
        }
        pendingSends = keep
        saveOffline()
    }

    private var pendingSends: [PendingSend] = []

    // MARK: - google

    /// Google sign-in. The provider is configured on the project; the redirect
    /// hush://auth-callback has to be allowed in Supabase for the sheet to
    /// come back here.
    func signInWithGoogle() async {
        guard !Session.demoMode else { return }
        busy = true
        error = nil
        do {
            let tokens = try await GoogleAuth.shared.signIn()
            try await adopt(tokens: tokens, createProfileIfMissing: true)
        } catch let failure as GoogleAuth.Failure {
            busy = false
            error = failure.errorDescription
        } catch let api as APIError {
            busy = false
            error = api.message
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    /// Attach Google to the account that is already signed in. Needs manual
    /// linking switched on for the project, or Supabase refuses it.
    func linkGoogle() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        busy = true
        error = nil
        do {
            let t = try await token()
            let tokens = try await GoogleAuth.shared.link(accessToken: t)
            try await adopt(tokens: tokens, createProfileIfMissing: false)
            if let p = try await API.shared.profile(id: uid, token: t) { me = p }
            busy = false
            googleLinked = true
            googleNote = "Google is connected."
        } catch let failure as GoogleAuth.Failure {
            busy = false
            error = failure.errorDescription
        } catch let api as APIError {
            busy = false
            error = api.message
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    private func adopt(tokens: GoogleAuth.Tokens, createProfileIfMissing: Bool) async throws {
        accessToken = tokens.access
        refreshToken = tokens.refresh
        expiresAt = Date().addingTimeInterval(TimeInterval(tokens.expiresIn))
        Keychain.set(tokens.refresh, for: "refresh")

        let user = try await API.shared.authUser(token: tokens.access)
        Keychain.set(user.id, for: "user")
        if me?.id != user.id { me = Profile(id: user.id) }
        let t = try await token()

        if let p = try await API.shared.profile(id: user.id, token: t) {
            me = p
        } else if createProfileIfMissing {
            let handle = Session.handle(from: user.email)
            if let p = try await API.shared.createProfile(id: user.id, username: handle, token: t) {
                me = p
            }
        }

        await loadAll()
        busy = false
        phase = .signedIn
        startRealtime()
        startPresence()
        startListPoll()
        BackgroundKeeper.shared.start()
        Notifier.shared.requestPermission()
    }

    /// A Google account has no Hush username, so the email's first half becomes
    /// one: lowercase letters, numbers, dots and underscores, 3-20 characters.
    static func handle(from email: String?) -> String {
        var base = (email ?? "").split(separator: "@").first.map(String.init) ?? ""
        base = base.lowercased()
        base = String(base.map { ch in
            if ch.isLetter || ch.isNumber || ch == "." || ch == "_" { return ch }
            return "."
        })
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        if base.count < 3 { base = "hush" + String(Int.random(in: 1000...9999)) }
        if base.count > 20 { base = String(base.prefix(20)) }
        return base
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

    /// Sign in to an account that already exists. Nothing is created here: a
    /// wrong password is a wrong password.
    func signIn(username rawUsername: String, password: String) async {
        let u = Session.clean(rawUsername)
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
            let resp = try await API.shared.signIn(username: u, password: password)
            try await finishAuth(resp, username: u)
        } catch let e as APIError {
            busy = false
            error = e.isInvalidCredentials ? "Wrong username or password." : Session.message(for: e)
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    /// Create an account. A taken username says so instead of quietly trying to
    /// sign in as somebody else.
    func signUp(username rawUsername: String, display: String, password: String) async {
        let u = Session.clean(rawUsername)
        let name = display.trimmingCharacters(in: .whitespacesAndNewlines)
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
            let resp = try await API.shared.signUp(username: u, password: password, display: name.isEmpty ? u : name)
            try await finishAuth(resp, username: u)
        } catch let e as APIError {
            busy = false
            error = e.isAlreadyRegistered ? "That username is taken. Try another." : Session.message(for: e)
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    private func finishAuth(_ resp: AuthResponse, username: String) async throws {
        try adopt(resp)
        let t = try await token()
        guard let uid = me?.id else { throw APIError(message: "Sign-in did not work.") }
        if let p = try await API.shared.profile(id: uid, token: t) {
            me = p
        } else if let p = try await API.shared.createProfile(id: uid, username: username, token: t) {
            me = p
        }
        await loadAll()
        busy = false
        phase = .signedIn
        startRealtime()
        startPresence()
        startListPoll()
        BackgroundKeeper.shared.start()
        Notifier.shared.requestPermission()
    }

    static func clean(_ raw: String) -> String {
        var u = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if u.hasPrefix("@") { u.removeFirst() }
        return u
    }

    static func message(for error: APIError) -> String {
        let m = error.message
        if m.range(of: "rate limit|too many", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Too many tries. Wait a minute and try again."
        }
        if m.range(of: "failed to fetch|network|offline", options: [.regularExpression, .caseInsensitive]) != nil {
            return "Could not reach the server. Check your connection."
        }
        return m
    }

    func signOut() {
        refreshTask?.cancel()
        heartbeat?.cancel()
        heartbeat = nil
        stopListPoll()
        offlineRetry?.cancel()
        offlineRetry = nil
        realtime.stop()
        presence = [:]
        peerTyping = false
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
        reactions = [:]
        replyTo = nil
        openPeer = nil
        error = nil
        offline = false
        pendingIds = []
        pendingSends = []
        OfflineStore.clear()
        phase = .signedOut
    }

    private func seedDemo() {
        let meProfile = Profile(id: "demo-me", username: "mxdal", display_name: "Omaar", avatar_emoji: "🌙", accent: "#ffb86b")
        let qa = Profile(id: "demo-qa", username: "qaone", display_name: "QA One", avatar_emoji: "🎧", accent: "#6f7cff")
        let sam = Profile(id: "demo-sam", username: "sam.r", display_name: "Sam", avatar_emoji: "🕊️", accent: "#7ee787")
        let lee = Profile(id: "demo-lee", username: "lee.x", display_name: "Lee", avatar_emoji: "🪐", accent: "#c084fc")

        me = meProfile
        /* one announcement and one notice, so the screenshot harness and the
           smoke suite can see the banner the apps used to miss */
        ownerNotice = HushShout(id: "demo-announcement", kind: "notice", body: "Welcome to Hush",
                                active: true, createdAt: Date())
        notices = [HushNotice(id: "demo-notice", body: "A wave from the owner")]
        friends = [
            Friend(id: qa.id, profile: qa),
            Friend(id: sam.id, profile: sam),
            Friend(id: lee.id, profile: lee)
        ]

        let nia = Profile(id: "demo-nia", username: "nia.k", display_name: "Nia", avatar_emoji: "🌊", accent: "#57d4ff")
        incoming = [Friendship(id: "demo-in-1", requester: nia.id, addressee: meProfile.id, status: "pending")]
        outgoing = [Friendship(id: "demo-out-1", requester: meProfile.id, addressee: "demo-tom", status: "pending")]
        let tom = Profile(id: "demo-tom", username: "tom.v", display_name: "Tom", avatar_emoji: "🎮", accent: "#ff8bd1")
        extraProfiles = [nia.id: nia, tom.id: tom]
        for p in [qa, sam, lee, nia, tom] { extraProfiles[p.id] = p }

        let thread = [
            demoMessage("a1", from: qa.id, to: meProfile.id, body: "you around?", minutes: 26),
            demoMessage("a2", from: meProfile.id, to: qa.id, body: "yeah, just got in", minutes: 24),
            demoMessage("a3", from: qa.id, to: meProfile.id, body: "call me when you can, the mic thing is fixed in the new build", minutes: 21),
            demoMessage("a4", from: meProfile.id, to: qa.id, body: "testing it now", minutes: 12, replyTo: "a3"),
            Message(
                id: "a5",
                sender: qa.id,
                recipient: meProfile.id,
                body: nil,
                created_at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-90)),
                attachment_url: nil,
                attachment_type: "audio",
                attachment_meta: AttachmentMeta(duration: 4)
            )
        ]
        reactions["a3"] = [meProfile.id: "🔥", qa.id: "😂"]
        chatMessages = thread

        var last: [String: Message] = [:]
        last[qa.id] = thread[thread.count - 1]
        last[sam.id] = demoMessage("b1", from: sam.id, to: meProfile.id, body: "sent you the file", minutes: 55)
        last[lee.id] = demoMessage("c1", from: meProfile.id, to: lee.id, body: "tomorrow works", minutes: 180)
        lastByPeer = last

        phase = .signedIn
    }

    private func demoMessage(_ id: String, from: String, to: String, body: String, minutes: Int, replyTo: String? = nil) -> Message {
        let date = Date().addingTimeInterval(-Double(minutes) * 60)
        return Message(
            id: id,
            sender: from,
            recipient: to,
            body: body,
            created_at: ISO8601DateFormatter().string(from: date),
            attachment_url: nil,
            attachment_type: nil,
            attachment_meta: nil,
            reply_to: replyTo
        )
    }

    static let demoProfiles: [Profile] = [
        Profile(id: "demo-ada", username: "ada.w", display_name: "Ada", avatar_emoji: "⚡", accent: "#6f7cff"),
        Profile(id: "demo-raf", username: "raf.q", display_name: "Raf", avatar_emoji: "🔥", accent: "#ff6b6b"),
        Profile(id: "demo-nia", username: "nia.k", display_name: "Nia", avatar_emoji: "🌊", accent: "#57d4ff")
    ]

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

    func token() async throws -> String {
        if let t = accessToken, Date().addingTimeInterval(60) < expiresAt { return t }
        guard let r = refreshToken else { throw APIError(message: "You are signed out.") }
        let resp = try await API.shared.refresh(r)
        try adopt(resp)
        guard let t = accessToken else { throw APIError(message: "You are signed out.") }
        return t
    }

    // MARK: - chats

    func loadAll() async {
        await loadExtras()
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let friendships = try await API.shared.friendships(uid: uid, token: t)
            let messages = try await API.shared.recentMessages(uid: uid, token: t)

            var ids: [String] = []
            for f in friendships {
                if let other = f.other(than: uid), !ids.contains(other) { ids.append(other) }
            }

            var byId: [String: Profile] = [:]
            if !ids.isEmpty {
                let list = try await API.shared.profiles(ids: ids, token: t)
                for p in list { byId[p.id] = p }
            }
            extraProfiles = byId

            incoming = friendships.filter { $0.addressee == uid && $0.status == "pending" }
            outgoing = friendships.filter { $0.requester == uid && $0.status == "pending" }

            var last: [String: Message] = [:]
            var unread: [String: Int] = [:]
            for m in messages {
                guard let s = m.sender, let r = m.recipient else { continue }
                let peer = (s == uid) ? r : s
                if last[peer] == nil { last[peer] = m }
                if r == uid, s != uid, m.seen_at == nil {
                    unread[s, default: 0] += 1
                }
            }
            unreadByPeer = unread

            var rows: [Friend] = []
            for f in friendships where f.status == "accepted" {
                guard let id = f.other(than: uid), let p = byId[id] else { continue }
                if rows.contains(where: { $0.id == id }) { continue }
                rows.append(Friend(id: id, profile: p))
            }
            rows.sort { first, second in
                let a = last[first.id]?.created_at ?? ""
                let b = last[second.id]?.created_at ?? ""
                if a != b { return a > b }
                return first.profile.name.lowercased() < second.profile.name.lowercased()
            }

            friends = rows
            lastByPeer = last

            var ownerTargets = Set(last.keys)
            ownerTargets.formUnion(rows.map { $0.id })
            ownerTargets.insert(uid)
            await refreshOwners(ownerTargets, token: t)

            await checkGroupCalls(uid: uid, token: t)
            if incomingCall == nil, !callOpen {
                let ringing = try await API.shared.ringingCalls(me: uid, token: t)
                if let row = ringing.first,
                   let created = HushDate.parse(row.created_at),
                   Date().timeIntervalSince(created) < 60 {
                    incomingCall = row
                    notifyIncomingCall(row)
                }
            }
            error = nil
            if offline { NSLog("[net] offline false (loadAll came back)") }
            offline = false
            saveOffline()
            await flushPending()
        } catch let e as APIError where e.network {
            /* keep the list that is already on screen and say why */
            NSLog("[net] offline true (loadAll failed: %@)", e.message)
            offline = true
            restoreOffline()
            scheduleOfflineRetry()
        } catch let e as APIError where e.cancelled {
            /* the screen that asked for this load went away mid-request: the
               next one will pick it up, and nobody needs to be told */
            _ = e
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Tells the person being called, when Hush is not the app on screen.
    /// This is a local notification raised by the app's own poll, so it only
    /// reaches them while the app is still running: there is no push on a free
    /// Apple ID, so a killed app cannot be woken by a call.
    private func notifyIncomingCall(_ row: CallRow) {
        guard notifiedCallId != row.id else { return }
        if UIApplication.shared.applicationState == .active {
            /* in the app, the phone rings instead of tapping them on the shoulder */
            notifiedCallId = row.id
            Ringback.shared.start()
            return
        }
        notifiedCallId = row.id
        let name = profileFor(row.caller ?? "").name
        let video = (row.kind ?? "audio") == "video"
        Notifier.shared.post(title: "\(name) is calling", body: video ? "Video call" : "Audio call")
    }

    func pollChatList() async {
        while !Task.isCancelled {
            await loadAll()
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
    }

    /// The poll used to live in the chats screen, so leaving that tab cancelled
    /// the request it had in the air, and a cancelled request was reported as
    /// being offline. It belongs to the session: one poll, started when someone
    /// signs in and stopped when they sign out.
    private var listPoll: Task<Void, Never>?

    func startListPoll() {
        if listPoll != nil { return }
        listPoll = Task { [weak self] in
            await self?.pollChatList()
        }
    }

    func stopListPoll() {
        listPoll?.cancel()
        listPoll = nil
    }

    func openChat(_ peer: String) async {
        openPeer = peer
        replyTo = nil
        if Session.demoMode { return }
        chatMessages = []
        await loadChat(peer)
        await loadExtras()
        if let t = try? await token() {
            try? await API.shared.markSeen(peer: peer, token: t)
        }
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
            await loadReactions(for: list)
            offline = false
            saveOffline()
        } catch let e as APIError where e.network {
            offline = true
            if chatMessages.isEmpty, let saved = OfflineStore.load(), let peer = openPeer {
                let mine = saved.messages.filter { m in
                    (m.sender == peer && m.recipient == saved.me?.id) || (m.sender == saved.me?.id && m.recipient == peer)
                }
                if !mine.isEmpty { chatMessages = mine }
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
            await checkPeerTyping()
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
        let reply = replyTo?.id
        do {
            let t = try await token()
            let wait = disappearSeconds(peer)
            let expiry = wait > 0 ? ISO8601DateFormatter().string(from: Date().addingTimeInterval(Double(wait))) : nil
            let fx = effect
            let m = try await API.shared.sendMessage(me: uid, peer: peer, body: body, replyTo: reply, token: t, expiresAt: expiry, effect: fx)
            effect = nil
            if openPeer == peer, !chatMessages.contains(where: { $0.id == m.id }) {
                chatMessages.append(m)
            }
            lastByPeer[peer] = m
            replyTo = nil
            offline = false
            saveOffline()
        } catch let e as APIError where e.network {
            /* keep it, mark it, send it when the connection comes back */
            let pending = PendingSend(
                id: "tmp-" + UUID().uuidString.lowercased(),
                peer: peer,
                body: body,
                replyTo: reply,
                createdAt: ISO8601DateFormatter().string(from: Date())
            )
            pendingSends.append(pending)
            pendingIds.insert(pending.id)
            if openPeer == peer {
                let local = Message(
                    id: pending.id,
                    sender: uid,
                    recipient: peer,
                    body: body,
                    created_at: pending.createdAt,
                    reply_to: reply
                )
                chatMessages.append(local)
                lastByPeer[peer] = local
            }
            replyTo = nil
            offline = true
            saveOffline()
        } catch {
            /* refused, not unreachable: keep his words on screen marked failed
               rather than losing the message, and let a tap retry it */
            let failed = PendingSend(
                id: "tmp-" + UUID().uuidString.lowercased(),
                peer: peer,
                body: body,
                replyTo: reply,
                createdAt: ISO8601DateFormatter().string(from: Date()),
                failed: true
            )
            pendingSends.append(failed)
            failedIds.insert(failed.id)
            if openPeer == peer {
                let local = Message(
                    id: failed.id,
                    sender: uid,
                    recipient: peer,
                    body: body,
                    created_at: failed.createdAt,
                    reply_to: reply
                )
                chatMessages.append(local)
            }
            replyTo = nil
            self.error = "Message did not send. Tap it to try again."
        }
    }

    /// Sends a failed message again, exactly as it was written.
    func retrySend(_ id: String) async {
        guard let index = pendingSends.firstIndex(where: { $0.id == id }), let uid = me?.id else { return }
        let item = pendingSends[index]
        failedIds.remove(id)
        do {
            let t = try await token()
            let m = try await API.shared.sendMessage(me: uid, peer: item.peer, body: item.body, replyTo: item.replyTo, token: t)
            pendingSends.remove(at: index)
            if openPeer == item.peer {
                chatMessages.removeAll { $0.id == id }
                if !chatMessages.contains(where: { $0.id == m.id }) { chatMessages.append(m) }
            }
            lastByPeer[item.peer] = m
            error = nil
        } catch {
            failedIds.insert(id)
            self.error = "Still could not send."
        }
    }

    // MARK: - reactions

    func reactionRows(for message: Message) -> [ReactionChip] {
        let map = reactions[message.id] ?? [:]
        var counts: [String: Int] = [:]
        for (_, emoji) in map { counts[emoji, default: 0] += 1 }
        let mineEmoji = map[me?.id ?? ""]
        return counts
            .sorted { first, second in
                if first.value != second.value { return first.value > second.value }
                return first.key < second.key
            }
            .map { ReactionChip(emoji: $0.key, count: $0.value, mine: mineEmoji == $0.key) }
    }

    func loadReactions(for messages: [Message]) async {
        let ids = messages.map { $0.id }.filter { !$0.isEmpty && !$0.hasPrefix("tmp-") }
        guard !ids.isEmpty, !Session.demoMode else { return }
        do {
            let t = try await token()
            let list = try await API.shared.reactions(ids: ids, token: t)
            var next: [String: [String: String]] = [:]
            for r in list { next[r.message_id, default: [:]][r.user_id] = r.emoji }
            reactions.merge(next) { _, new in new }
        } catch {
            // reactions are decoration; a miss must not break the thread
        }
    }

    func toggleReaction(_ messageId: String, emoji: String) {
        guard let uid = me?.id, !messageId.isEmpty else { return }
        let had = reactions[messageId]?[uid]
        let next: String? = had == emoji ? nil : emoji
        if let next {
            reactions[messageId, default: [:]][uid] = next
        } else {
            reactions[messageId]?[uid] = nil
        }
        if Session.demoMode { return }
        Task {
            do {
                let t = try await token()
                if let next {
                    try await API.shared.setReaction(messageId: messageId, userId: uid, emoji: next, token: t)
                } else {
                    try await API.shared.clearReaction(messageId: messageId, userId: uid, token: t)
                }
            } catch {
                if let had {
                    reactions[messageId, default: [:]][uid] = had
                } else {
                    reactions[messageId]?[uid] = nil
                }
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: - media

    func sendPhoto(_ data: Data, contentType: String) async {
        await sendMedia(data: data, contentType: contentType, type: "image", name: nil, size: nil)
    }

    func sendFile(_ data: Data, contentType: String, name: String) async {
        await sendMedia(data: data, contentType: contentType, type: "file", name: name, size: data.count)
    }

    private func sendMedia(data: Data, contentType: String, type: String, name: String?, size: Int?) async {
        guard let uid = me?.id, let peer = openPeer else { return }
        if Session.demoMode {
            let sample = Message(
                id: UUID().uuidString,
                sender: uid,
                recipient: peer,
                body: nil,
                created_at: ISO8601DateFormatter().string(from: Date()),
                attachment_url: nil,
                attachment_type: type
            )
            chatMessages.append(sample)
            return
        }
        do {
            let t = try await token()
            let ext: String
            if contentType == "image/png" { ext = "png" }
            else if contentType.hasPrefix("image/") { ext = "jpg" }
            else { ext = "bin" }
            let stamp = Int(Date().timeIntervalSince1970 * 1000)
            let path = "\(uid)/msg-\(stamp).\(ext)"
            let url = try await API.shared.uploadMedia(path: path, data: data, contentType: contentType, token: t)
            var meta: [String: Any]? = nil
            if type == "file" { meta = ["name": name ?? "File", "size": size ?? data.count] }
            let m = try await API.shared.sendAttachment(
                me: uid,
                peer: peer,
                url: url,
                type: type,
                caption: nil,
                meta: meta,
                replyTo: replyTo?.id,
                token: t
            )
            if openPeer == peer, !chatMessages.contains(where: { $0.id == m.id }) {
                chatMessages.append(m)
            }
            lastByPeer[peer] = m
            replyTo = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - presence

    func statusOf(_ uid: String?) -> String {
        guard let uid, !uid.isEmpty else { return "offline" }
        if uid == me?.id { return myStatus }
        let manual = profileFor(uid).presence ?? "online"
        if manual == "offline" { return "offline" }
        guard let row = presence[uid], let seen = HushDate.parse(row.last_seen) else { return "offline" }
        guard Date().timeIntervalSince(seen) < 90 else { return "offline" }
        if manual == "dnd" { return "dnd" }
        if manual == "away" { return "away" }
        return "online"
    }

    func statusLabel(_ uid: String?) -> String {
        switch statusOf(uid) {
        case "online": return "Online"
        case "away": return "Away"
        case "dnd": return "Do not disturb"
        default: return "Offline"
        }
    }

    func lastSeenLine(_ uid: String?) -> String {
        guard let uid, let row = presence[uid], let seen = HushDate.parse(row.last_seen) else { return "" }
        guard row.visible ?? true else { return "" }
        let minutes = Int(Date().timeIntervalSince(seen) / 60)
        if minutes < 1 { return "Last seen just now" }
        if minutes < 60 { return "Last seen \(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "Last seen \(hours)h ago" }
        let days = hours / 24
        return days == 1 ? "Last seen yesterday" : "Last seen \(days)d ago"
    }

    func loadPresence() async {
        guard me?.id != nil, !Session.demoMode else { return }
        var ids = friends.map { $0.id }
        if let peer = openPeer { ids.append(peer) }
        guard !ids.isEmpty else { return }
        do {
            let t = try await token()
            let rows = try await API.shared.presences(ids: ids, token: t)
            var next: [String: Presence] = [:]
            for row in rows { next[row.user_id] = row }
            presence = next
        } catch {
            // presence is decoration; never break a thread over it
        }
    }

    /// Announcements and my notices. Called on launch and on the presence beat,
    /// so a wave arrives within the minute without a push notification.
    func refreshBroadcasts() async {
        if Session.demoMode { return }
        var tok: String?
        if phase == .signedIn { tok = try? await token() }
        if let state = try? await API.shared.publicState(token: tok) {
            let rows = state["announcements"] as? [[String: Any]] ?? []
            if let first = rows.first, let body = first["body"] as? String, !body.isEmpty {
                announcement = HushAnnouncement(id: (first["id"] as? String) ?? body,
                                                kind: (first["kind"] as? String) ?? "announcement",
                                                body: body)
            } else {
                announcement = nil
            }
        }
        guard let t = tok else { return }
        if let rows = try? await API.shared.myNotices(token: t) {
            notices = rows.compactMap { r in
                guard let id = r["id"] as? String, let body = r["body"] as? String, !body.isEmpty else { return nil }
                return HushNotice(id: id, body: body)
            }
        }
    }

    func isAnnouncementDismissed(_ id: String) -> Bool { dismissedAnnouncements.contains(id) }

    /// Dismissed for good: kept on this device so it does not come back on the
    /// next launch, which is what the web does too.
    func dismissAnnouncement(_ id: String) {
        dismissedAnnouncements.insert(id)
        UserDefaults.standard.set(Array(dismissedAnnouncements), forKey: "hush.announcements.dismissed")
    }

    /// A notice is dismissed and marked seen on the server in one go.
    func dismissNotice(_ id: String) {
        notices.removeAll { $0.id == id }
        Task {
            if let t = try? await token() { try? await API.shared.noticesSeen(ids: [id], token: t) }
        }
    }

    /// owner_shouts, polled every twenty seconds like the web does.
    func refreshShouts() async {
        if Session.demoMode || phase != .signedIn { return }
        guard let t = try? await token() else { return }
        guard let rows = try? await API.shared.shouts(token: t) else { return }
        let parsed: [HushShout] = rows.compactMap { r in
            guard let id = r["id"] as? String, let kind = r["kind"] as? String else { return nil }
            return HushShout(id: id,
                             kind: kind,
                             body: (r["body"] as? String) ?? "",
                             active: (r["active"] as? Bool) ?? true,
                             createdAt: HushDate.parse((r["created_at"] as? String) ?? ""))
        }
        recentShouts = parsed
        ownerNotice = parsed.first { $0.kind == "notice" && !$0.body.isEmpty }
        if let wave = parsed.first(where: { $0.isWave }), let when = wave.createdAt {
            let key = "hush.lastWave"
            let last = UserDefaults.standard.double(forKey: key)
            let stamp = when.timeIntervalSince1970
            /* the web only shows a wave created in the last three minutes, and
               only once, so a relaunch does not replay an old one */
            if stamp > last, Date().timeIntervalSince(when) < 180 {
                UserDefaults.standard.set(stamp, forKey: key)
                await showWave()
            }
        }
    }

    @MainActor
    private func showWave() async {
        waveShowing = true
        try? await Task.sleep(nanoseconds: 4_300_000_000)
        waveShowing = false
    }

    func startShoutPoll() {
        shoutPoll?.cancel()
        shoutPoll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshShouts()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    func beatPresence() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            try await API.shared.beatPresence(userId: uid, visible: showLastSeen, token: t)
        } catch {
            // ignore
        }
    }

    func startPresence() {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                await self?.beatPresence()
                await self?.loadPresence()
                await self?.refreshBroadcasts()
                try? await Task.sleep(nanoseconds: 45_000_000_000)
            }
        }
    }

    func pingTyping() {
        guard let uid = me?.id, let peer = openPeer, !Session.demoMode else { return }
        let now = Date()
        guard now.timeIntervalSince(typingSentAt) > 2.5 else { return }
        typingSentAt = now
        Task {
            if let t = try? await token() {
                try? await API.shared.pingTyping(userId: uid, peerId: peer, token: t)
            }
        }
    }

    func checkPeerTyping() async {
        guard let uid = me?.id, let peer = openPeer, !Session.demoMode else { return }
        do {
            let t = try await token()
            let stamp = try await API.shared.peerTyping(peerId: peer, me: uid, token: t)
            if let stamp, let when = HushDate.parse(stamp) {
                peerTyping = Date().timeIntervalSince(when) < 6
            } else {
                peerTyping = false
            }
        } catch {
            peerTyping = false
        }
    }

    // MARK: - friends

    func profileFor(_ id: String?) -> Profile {
        guard let id, !id.isEmpty else { return Profile(id: "unknown") }
        if let me = me, me.id == id { return me }
        if let f = friends.first(where: { $0.id == id }) { return f.profile }
        if let p = extraProfiles[id] { return p }
        if let p = searchHits.first(where: { $0.id == id }) { return p }
        return Profile(id: id)
    }

    func searchUsers(_ text: String) async {
        // the web normalises the same way: lowercase, only [a-z0-9._]
        let needle = String(text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") })
        guard needle.count >= 2 else {
            searchRan = false
            searchHits = []
            return
        }
        if Session.demoMode {
            searchHits = Session.demoProfiles.filter {
                $0.id != me?.id && ($0.username ?? "").contains(needle)
            }
            searchRan = true
            return
        }
        do {
            let t = try await token()
            let list = try await API.shared.searchProfiles(needle, token: t)
            let known = Set(friends.map { $0.id })
                .union(incoming.compactMap { $0.requester })
                .union(outgoing.compactMap { $0.addressee })
            searchHits = list.filter { $0.id != me?.id && !known.contains($0.id) }
            for p in searchHits { extraProfiles[p.id] = p }
            searchRan = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    func addFriend(_ profile: Profile) async {
        guard let uid = me?.id else { return }
        if Session.demoMode {
            extraProfiles[profile.id] = profile
            outgoing.append(Friendship(id: "demo-out-\(profile.id)", requester: uid, addressee: profile.id, status: "pending"))
            searchHits.removeAll { $0.id == profile.id }
            return
        }
        do {
            let t = try await token()
            try await API.shared.addFriendship(requester: uid, addressee: profile.id, token: t)
            extraProfiles[profile.id] = profile
            searchHits.removeAll { $0.id == profile.id }
            await loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func accept(_ friendship: Friendship) async {
        let other = friendship.other(than: me?.id ?? "") ?? ""
        let profile = profileFor(other)
        if Session.demoMode {
            incoming.removeAll { $0.id == friendship.id }
            if !friends.contains(where: { $0.id == other }) {
                friends.insert(Friend(id: other, profile: profile), at: 0)
            }
            return
        }
        do {
            let t = try await token()
            try await API.shared.acceptFriendship(id: friendship.id, token: t)
            await loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func decline(_ friendship: Friendship) async {
        if Session.demoMode {
            incoming.removeAll { $0.id == friendship.id }
            outgoing.removeAll { $0.id == friendship.id }
            return
        }
        do {
            let t = try await token()
            try await API.shared.deleteFriendship(id: friendship.id, token: t)
            incoming.removeAll { $0.id == friendship.id }
            outgoing.removeAll { $0.id == friendship.id }
            await loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - profile

    var inviteLink: String {
        let base = "https://mxdall.github.io/hush/?invite="
        if let u = me?.username, !u.isEmpty {
            return base + (u.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? u)
        }
        return "https://mxdall.github.io/hush/"
    }

    var inviteShareItems: [Any] {
        var items: [Any] = ["Message me on Hush"]
        if let url = URL(string: inviteLink) { items.append(url) }
        return items
    }

    func uploadAvatar(_ data: Data) async -> String? {
        guard let uid = me?.id else { return nil }
        if Session.demoMode { return nil }
        do {
            let t = try await token()
            let (out, type) = MediaPrep.compress(data, maxSide: 512)
            let path = "\(uid)/avatar-\(Int(Date().timeIntervalSince1970)).jpg"
            return try await API.shared.uploadMedia(path: path, data: out, contentType: type, token: t)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func saveProfile(
        displayName: String,
        emoji: String,
        accent: String,
        avatarURL: String? = nil,
        username: String? = nil,
        bio: String? = nil,
        pronouns: String? = nil,
        link: String? = nil,
        ring: String? = nil,
        bannerStyle: String? = nil,
        bannerURL: String? = nil
    ) async {
        guard let uid = me?.id else { return }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        var fields: [String: Any] = ["display_name": trimmed, "avatar_emoji": emoji, "accent": accent]
        if let avatarURL { fields["avatar_url"] = avatarURL.isEmpty ? NSNull() : avatarURL }
        if let username, !username.isEmpty { fields["username"] = username.lowercased() }
        if let bio { fields["bio"] = bio }
        if let pronouns { fields["pronouns"] = pronouns }
        if let link { fields["link"] = link }
        if let ring { fields["ring"] = ring }
        if let bannerStyle { fields["banner_style"] = bannerStyle }
        if let bannerURL { fields["banner_url"] = bannerURL.isEmpty ? NSNull() : bannerURL }

        if Session.demoMode {
            me?.display_name = trimmed
            me?.avatar_emoji = emoji
            me?.accent = accent
            return
        }
        do {
            let t = try await token()
            if let updated = try await API.shared.updateProfile(id: uid, fields: fields, token: t) {
                me = updated
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - calls

    func startCall(peer: Friend, video: Bool) async {
        guard let uid = me?.id else { return }
        do {
            let t = try await token()
            let id = UUID().uuidString.lowercased()
            currentCallId = id
            let kind = video ? "video" : "audio"
            try? await API.shared.insertCall(id: id, caller: uid, callee: peer.id, kind: kind, token: t)
            callController.onStatus = { [weak self] status in
                Task { @MainActor in await self?.markCurrentCall(status) }
            }
            callController.onFinish = { [weak self] in
                self?.callOpen = false
                self?.callMinimized = false
                self?.callPresented = false
            }
            callOpen = true
            callMinimized = false
            callPresented = true
            callController.start(
                callId: id,
                token: t,
                me: uid,
                peer: peer.id,
                kind: kind,
                peerName: peer.profile.name,
                peerEmoji: peer.profile.emoji
            )
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - call list

    func loadCalls() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        guard let t = try? await token() else { return }
        if let rows = try? await API.shared.calls(me: uid, token: t) { calls = rows }
    }

    /// Which way a call went and whether it was answered, the same reading the
    /// web list uses: the callee writes 'missed' when it never accepted.
    func callWasMissed(_ call: CallRow) -> Bool {
        call.status == "missed" || call.status == "declined"
    }

    func callWasOutgoing(_ call: CallRow) -> Bool {
        call.caller == me?.id
    }

    func callPeerId(_ call: CallRow) -> String {
        callWasOutgoing(call) ? (call.callee ?? "") : (call.caller ?? "")
    }

    func callBack(_ peerId: String, video: Bool) async {
        guard !peerId.isEmpty else { return }
        await startCall(peer: Friend(id: peerId, profile: profileFor(peerId)), video: video)
    }

    // MARK: - group calls

    /// Starts a group call: one row for the call, one row per member so every
    /// phone knows it was invited, and the caller marked joined.
    func startGroupCall(_ group: Group, video: Bool) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            guard let call = try await API.shared.insertGroupCall(groupId: group.id, startedBy: uid, kind: video ? "video" : "audio", token: t) else { return }
            let invited = (groupMembers[group.id] ?? []).filter { $0 != uid }
            try? await API.shared.inviteToGroupCall(callId: call.id, members: invited, token: t)
            try? await API.shared.setGroupCallMember(callId: call.id, userId: uid, status: "joined", token: t)
            activeGroupCall = call
        } catch {
            self.error = "Could not start that group call."
        }
    }

    func joinGroupCall(_ call: GroupCallRow) async {
        guard let uid = me?.id else { return }
        if let t = try? await token() {
            try? await API.shared.setGroupCallMember(callId: call.id, userId: uid, status: "joined", token: t)
        }
        incomingGroupCall = nil
        activeGroupCall = call
        _ = uid
    }

    func declineGroupCall(_ call: GroupCallRow) async {
        guard let uid = me?.id else { return }
        incomingGroupCall = nil
        if let t = try? await token() {
            try? await API.shared.setGroupCallMember(callId: call.id, userId: uid, status: "declined", token: t)
        }
    }

    func leaveGroupCall() async {
        guard let uid = me?.id, let call = activeGroupCall else { return }
        activeGroupCall = nil
        if let t = try? await token() {
            try? await API.shared.setGroupCallMember(callId: call.id, userId: uid, status: "left", token: t)
        }
    }

    /// The iPhone could show the other person typing but never told them it was
    /// typing, so a phone user looked silent while writing. Throttled to one
    /// write every three seconds, which is what the web does.
    func setTyping(to peer: String) {
        guard let uid = me?.id, !Session.demoMode else { return }
        let now = Date()
        if let last = lastTypingPing, now.timeIntervalSince(last) < 3 { return }
        lastTypingPing = now
        Task { @MainActor in
            guard let t = try? await token() else { return }
            try? await API.shared.pingTyping(userId: uid, peerId: peer, token: t)
        }
    }

    private func checkGroupCalls(uid: String, token t: String) async {
        guard incomingGroupCall == nil, activeGroupCall == nil, !callOpen else { return }
        if let call = try? await API.shared.ringingGroupCalls(me: uid, token: t).first {
            incomingGroupCall = call
            if UIApplication.shared.applicationState != .active {
                let name = groupNameFor(call.group_id)
                Notifier.shared.post(title: "\(name) group call", body: "Tap to join")
            }
        }
    }

    func groupNameFor(_ id: String) -> String {
        groups.first(where: { $0.id == id })?.name ?? "Group"
    }

    func acceptIncomingCall() async {
        Ringback.shared.stop()
        guard let row = incomingCall, let uid = me?.id else { return }
        let peerId = row.caller ?? ""
        let profile = profileFor(peerId)
        do {
            let t = try await token()
            try? await API.shared.updateCall(id: row.id, status: "accepted", token: t)
            currentCallId = row.id
            callController.onStatus = { [weak self] status in
                Task { @MainActor in await self?.markCurrentCall(status) }
            }
            callController.onFinish = { [weak self] in
                self?.callOpen = false
                self?.callMinimized = false
                self?.callPresented = false
            }
            incomingCall = nil
            callOpen = true
            callMinimized = false
            callPresented = true
            callController.answer(
                callId: row.id,
                token: t,
                me: uid,
                peer: peerId,
                kind: row.kind ?? "audio",
                peerName: profile.name,
                peerEmoji: profile.emoji
            )
        } catch {
            self.error = error.localizedDescription
        }
    }

    func declineIncomingCall() async {
        Ringback.shared.stop()
        guard let row = incomingCall else { return }
        incomingCall = nil
        if let t = try? await token() {
            try? await API.shared.updateCall(id: row.id, status: "declined", token: t)
        }
    }

    /// Collapse the call to the floating bar without touching the media.
    func minimizeCall() {
        guard callOpen else { return }
        callMinimized = true
        callPresented = false
    }

    func restoreCall() {
        guard callOpen else { return }
        callMinimized = false
        callPresented = true
    }

    func markCurrentCall(_ status: String) async {
        guard let id = currentCallId else { return }
        if let t = try? await token() {
            try? await API.shared.updateCall(id: id, status: status, token: t)
        }
    }

    // MARK: - groups

    func loadGroups() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let rows = try await API.shared.groups(token: t)
            let members = try await API.shared.groupMembers(token: t)
            var map: [String: [String]] = [:]
            for row in members {
                map[row.group_id, default: []].append(row.user_id)
            }
            groupMembers = map
            groups = rows.compactMap { row in
                guard let name = row.name else { return nil }
                guard map[row.id]?.contains(uid) ?? false else { return nil }
                return Group(id: row.id, name: name, emoji: row.emoji ?? "👥", created_by: row.created_by, created_at: row.created_at)
            }
        } catch {
            // keep whatever we had
        }
    }

    func createGroup(name: String, members: [String]) async -> String? {
        guard let uid = me?.id, !Session.demoMode else { return nil }
        do {
            let t = try await token()
            let id = UUID().uuidString.lowercased()
            try await API.shared.createGroup(id: id, name: name, createdBy: uid, members: members, token: t)
            await loadGroups()
            return id
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func openGroup(_ id: String) async {
        guard !Session.demoMode else { return }
        groupMessages = []
        await loadGroupMessages(id)
    }

    func loadGroupMessages(_ id: String) async {
        guard !Session.demoMode else { return }
        do {
            let t = try await token()
            let rows = try await API.shared.groupMessages(groupId: id, token: t)
            groupMessages = rows.reversed().map { row in
                GroupMessage(
                    id: row.id,
                    group_id: row.group_id,
                    sender: row.sender,
                    body: row.body,
                    created_at: row.created_at,
                    attachment_url: row.attachment_url,
                    attachment_type: row.attachment_type,
                    reply_to: row.reply_to
                )
            }
        } catch {
            // keep what we have
        }
    }

    func pollGroup(_ id: String) async {
        while !Task.isCancelled {
            await loadGroupMessages(id)
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    func sendGroup(_ text: String, to id: String) async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            if let row = try await API.shared.sendGroupMessage(groupId: id, sender: uid, body: body, token: t) {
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
            self.error = error.localizedDescription
        }
    }

    func leaveGroup(_ id: String) async {
        guard !Session.demoMode else { return }
        do {
            let t = try await token()
            try await API.shared.leaveGroup(groupId: id, token: t)
            groups.removeAll { $0.id == id }
            await loadGroups()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func groupName(_ id: String) -> String {
        groups.first(where: { $0.id == id })?.name ?? "Group"
    }

    // MARK: - voice notes

    func sendVoice(_ data: Data, duration: Int) async {
        guard let uid = me?.id, let peer = openPeer else { return }
        if Session.demoMode { return }
        do {
            let t = try await token()
            let path = "\(uid)/voice-\(Int(Date().timeIntervalSince1970)).m4a"
            let url = try await API.shared.uploadMedia(path: path, data: data, contentType: "audio/mp4", token: t)
            let m = try await API.shared.sendAttachment(
                me: uid,
                peer: peer,
                url: url,
                type: "audio",
                caption: nil,
                meta: ["duration": duration],
                replyTo: replyTo?.id,
                token: t
            )
            if openPeer == peer, !chatMessages.contains(where: { $0.id == m.id }) {
                chatMessages.append(m)
            }
            lastByPeer[peer] = m
            replyTo = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - videos

    func loadVideos() async -> [VideoItem] {
        guard !Session.demoMode else { return [] }
        do {
            let t = try await token()
            let rows = try await API.shared.videos(token: t)
            let ids = rows.map { $0.id }
            let likes = try await API.shared.videoPairs(table: "video_likes", ids: ids, token: t)
            let saves = try await API.shared.videoPairs(table: "video_saves", ids: ids, token: t)
            let uid = me?.id ?? ""
            var items: [VideoItem] = []
            for row in rows {
                guard let owner = row.owner, let raw = row.video_url else { continue }
                var item = VideoItem(id: row.id, owner: owner, url: raw, caption: row.caption, created_at: row.created_at)
                item.audience = row.audience
                item.likes = likes.filter { $0.video_id == row.id }.count
                item.saves = saves.filter { $0.video_id == row.id }.count
                item.liked = likes.contains { $0.video_id == row.id && $0.user_id == uid }
                item.saved = saves.contains { $0.video_id == row.id && $0.user_id == uid }
                items.append(item)
            }
            return items
        } catch {
            return []
        }
    }

    func toggleVideoLike(_ item: VideoItem) async -> VideoItem {
        var next = item
        next.liked.toggle()
        next.likes = max(0, next.likes + (next.liked ? 1 : -1))
        guard let uid = me?.id, !Session.demoMode else { return next }
        do {
            let t = try await token()
            if next.liked {
                try await API.shared.addVideoPair(table: "video_likes", videoId: item.id, userId: uid, token: t)
            } else {
                try await API.shared.removeVideoPair(table: "video_likes", videoId: item.id, userId: uid, token: t)
            }
        } catch {
            self.error = error.localizedDescription
        }
        return next
    }

    /// Sends a video from the feed straight into someone's thread, the same row
    /// the web writes: attachment_type video with the shared id in the meta, plus
    /// a row in video_shares so the share count matches on every platform.
    func shareVideo(_ item: VideoItem, to peer: String) async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let from = profileFor(item.owner).handle
            let sent = try await API.shared.sendAttachment(
                me: uid,
                peer: peer,
                url: item.url,
                type: "video",
                caption: item.caption,
                meta: ["shared_video": item.id, "from": from],
                replyTo: nil,
                token: t
            )
            if openPeer == peer, !chatMessages.contains(where: { $0.id == sent.id }) {
                chatMessages.append(sent)
            }
            try? await API.shared.addVideoPair(table: "video_shares", videoId: item.id, userId: uid, token: t)
        } catch {
            self.error = "Could not send that video."
        }
    }

    func toggleVideoSave(_ item: VideoItem) async -> VideoItem {
        var next = item
        next.saved.toggle()
        next.saves = max(0, next.saves + (next.saved ? 1 : -1))
        guard let uid = me?.id, !Session.demoMode else { return next }
        do {
            let t = try await token()
            if next.saved {
                try await API.shared.addVideoPair(table: "video_saves", videoId: item.id, userId: uid, token: t)
            } else {
                try await API.shared.removeVideoPair(table: "video_saves", videoId: item.id, userId: uid, token: t)
            }
        } catch {
            self.error = error.localizedDescription
        }
        return next
    }

    func postVideo(_ data: Data, caption: String, audience: String = "friends") async -> Bool {
        guard let uid = me?.id, !Session.demoMode else { return false }
        do {
            let t = try await token()
            let path = "\(uid)/video-\(Int(Date().timeIntervalSince1970)).mp4"
            let url = try await API.shared.uploadMedia(path: path, data: data, contentType: "video/mp4", token: t)
            try await API.shared.postVideo(owner: uid, url: url, caption: caption, audience: audience, token: t)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    // MARK: - settings

    func setAppTheme(_ name: String) {
        appTheme = name
        HushTheme.palette = Palette.named(name)
        UserDefaults.standard.set(name, forKey: "hush.theme")
        guard let uid = me?.id, !Session.demoMode else { return }
        Task {
            if let t = try? await token() {
                _ = try? await API.shared.updateProfile(id: uid, fields: ["app_theme": name], token: t)
            }
        }
    }

    func setNotifications(_ on: Bool) {
        notificationsOn = on
        UserDefaults.standard.set(on, forKey: "hush.notifications")
        if on { Notifier.shared.requestPermission() }
    }

    func setVideoSound(_ on: Bool) {
        videoSound = on
        UserDefaults.standard.set(on, forKey: "hush.videoSound")
    }

    func setShowLastSeen(_ on: Bool) {
        showLastSeen = on
        Task { await beatPresence() }
    }

    func setMyStatus(_ status: String) {
        myStatus = status
        guard let uid = me?.id, !Session.demoMode else { return }
        Task {
            if let t = try? await token() {
                _ = try? await API.shared.updateProfile(id: uid, fields: ["presence": status], token: t)
            }
        }
    }

    func loadChatThemes() async {
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            let rows = try await API.shared.chatThemes(owner: uid, token: t)
            var next: [String: String] = [:]
            for row in rows { next[row.peer] = row.theme }
            chatThemes = next
        } catch {
            // decoration
        }
    }

    func setChatTheme(peer: String, theme: String) async {
        if theme.isEmpty {
            chatThemes[peer] = nil
        } else {
            chatThemes[peer] = theme
        }
        guard let uid = me?.id, !Session.demoMode else { return }
        do {
            let t = try await token()
            if theme.isEmpty {
                try await API.shared.clearChatTheme(owner: uid, peer: peer, token: t)
            } else {
                try await API.shared.setChatTheme(owner: uid, peer: peer, theme: theme, token: t)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A banner photo, squeezed the same way an avatar is: 512 on the long side
    /// is more than the card ever draws, and a camera-roll picture would
    /// otherwise go up at several megabytes.
    func uploadBanner(_ data: Data) async -> String? {
        guard let uid = me?.id, !Session.demoMode else { return nil }
        do {
            let t = try await token()
            let (out, type) = MediaPrep.compress(data, maxSide: 512)
            let path = "\(uid)/banner-\(Int(Date().timeIntervalSince1970)).jpg"
            return try await API.shared.uploadMedia(path: path, data: out, contentType: type, token: t)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func uploadChatPhoto(_ data: Data) async -> String? {
        guard let uid = me?.id, !Session.demoMode else { return nil }
        do {
            let t = try await token()
            let (out, type) = MediaPrep.compress(data, maxSide: 1600)
            let path = "\(uid)/bg-\(Int(Date().timeIntervalSince1970)).jpg"
            return try await API.shared.uploadMedia(path: path, data: out, contentType: type, token: t)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}
