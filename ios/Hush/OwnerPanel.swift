import SwiftUI
import LocalAuthentication
import UIKit

// The owner panel: two locks, then the controls.
//
// Lock one is Face ID on the phone itself. Lock two is the owner passphrase,
// checked by the server against a bcrypt hash. Passing Face ID alone opens
// nothing, and being signed in as the owner opens nothing: every call below
// needs a session id that only the passphrase produces, and that session dies
// after 30 minutes or when he taps Lock. Nothing about the passphrase is
// remembered between visits.

// MARK: - rows

struct OwnerStat: Identifiable {
    let id: String
    let value: Int
}

struct OwnerUser: Identifiable {
    let id: String
    let username: String
    let role: String
    let banned: Bool
    let sent: Int
}

struct OwnerFlag: Identifiable {
    let id: String
    let on: Bool
    let note: String
}

struct OwnerPlatform: Identifiable {
    let id: String
    let min: String
    let latest: String
    let maintenance: Bool
    let message: String
}

struct OwnerAudit: Identifiable {
    let id: String
    let at: String
    let who: String
    let action: String
    let target: String
}

// MARK: - panel

struct OwnerPanelView: View {
    @EnvironmentObject var session: Session

    private enum Stage { case face, phrase, panel }

    @State private var stage: Stage = .face
    @State private var faceNote = ""
    @State private var phrase = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var sid: String?
    @State private var expires: Date?

    @State private var stats: [OwnerStat] = []
    @State private var people: [OwnerUser] = []
    @State private var flags: [OwnerFlag] = []
    @State private var platforms: [OwnerPlatform] = []
    @State private var shoutRows: [HushShout] = []
    @State private var audit: [OwnerAudit] = []

    @State private var tab = 0
    @State private var search = ""
    @State private var shoutText = ""
    @State private var shoutKind = "info"
    @State private var confirmBan: OwnerUser?

    @State private var editPlatform = "ios"
    @State private var editMin = ""
    @State private var editLatest = ""
    @State private var editMaintenance = false
    @State private var editMessage = ""

    private static let statLabels: [(String, String)] = [
        ("users", "Accounts"),
        ("online", "Online now"),
        ("new_7d", "New this week"),
        ("messages", "Messages"),
        ("messages_24h", "Messages 24h"),
        ("groups", "Groups"),
        ("stories_live", "Stories live"),
        ("calls_24h", "Calls 24h"),
        ("group_calls_24h", "Group calls 24h"),
        ("friendships", "Friends"),
        ("videos", "Clips"),
        ("reports", "Reports"),
        ("banned", "Banned"),
        ("owners", "Owners"),
        ("testers", "Testers")
    ]

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            switch stage {
            case .face: faceStage
            case .phrase: phraseStage
            case .panel: panelStage
            }
        }
        .onAppear {
            if stage == .face { Task { await askFace() } }
        }
        .onChange(of: stage) { s in
            if s == .face { Task { await askFace() } }
        }
        .alert("Ban this account?", isPresented: Binding(
            get: { confirmBan != nil },
            set: { if !$0 { confirmBan = nil } }
        )) {
            Button("Cancel", role: .cancel) { confirmBan = nil }
            Button("Ban", role: .destructive) {
                if let u = confirmBan {
                    confirmBan = nil
                    Task { await setBan(u, true) }
                }
            }
        } message: {
            Text(confirmBan?.username ?? "")
        }
    }

    // MARK: lock one

    private var faceStage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "faceid")
                .font(.system(size: 44))
                .foregroundColor(HushTheme.accent)
            Text("Owner panel")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Lock one of two. Face ID first, then the passphrase.")
                .font(.system(size: 13))
                .foregroundColor(HushTheme.muted)
                .multilineTextAlignment(.center)
            if !faceNote.isEmpty {
                Text(faceNote)
                    .font(.system(size: 12.5))
                    .foregroundColor(HushTheme.danger)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Button {
                Task { await askFace() }
            } label: {
                Text("Use Face ID")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(HushTheme.accent)
                    .foregroundColor(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Button {
                stage = .phrase
            } label: {
                Text("Use the passphrase instead")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
        }
        .padding(24)
    }

    private func askFace() async {
        faceNote = ""
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            faceNote = "No Face ID or Touch ID is set up on this iPhone. The passphrase is the only lock here."
            stage = .phrase
            return
        }
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                  localizedReason: "Unlock the Hush owner panel")
            if ok {
                stage = .phrase
            } else {
                faceNote = "Face ID did not match."
            }
        } catch {
            faceNote = "Face ID did not match. Use the passphrase."
        }
    }

    // MARK: lock two

    private var phraseStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Image(systemName: "key.horizontal")
                .font(.system(size: 34))
                .foregroundColor(HushTheme.accent)
            Text("Passphrase")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Lock two of two. This is the one only you and I have. It is checked on the server, never kept on the phone.")
                .font(.system(size: 13))
                .foregroundColor(HushTheme.muted)
            SecureField("Passphrase", text: $phrase)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.system(size: 15))
                .padding(13)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .foregroundColor(HushTheme.text)
            if let e = errorText {
                Text(e)
                    .font(.system(size: 12.5))
                    .foregroundColor(HushTheme.danger)
            }
            Button {
                Task { await elevate() }
            } label: {
                Text(busy ? "Checking..." : "Unlock")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(phrase.isEmpty ? HushTheme.panel2 : HushTheme.accent)
                    .foregroundColor(phrase.isEmpty ? HushTheme.muted : Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(phrase.isEmpty || busy)
            Spacer()
        }
        .padding(24)
    }

    private func elevate() async {
        busy = true
        errorText = nil
        do {
            let t = try await session.token()
            let out = try await API.shared.rpcJSON("owner_elevate",
                                                   ["p_pass": phrase.trimmingCharacters(in: .whitespacesAndNewlines),
                                                    "p_device": "iOS \(UIDevice.current.name)"],
                                                   token: t)
            let d = OwnerPanelView.dict(out)
            guard let s = d["session"] as? String else {
                throw APIError(message: "The server did not return a session.")
            }
            sid = s
            expires = OwnerPanelView.date(d["expires_at"] ?? "")
            phrase = ""
            stage = .panel
            await loadAll()
        } catch {
            errorText = OwnerPanelView.friendly(error)
        }
        busy = false
    }

    // MARK: the panel

    private var panelStage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Owner panel")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Spacer()
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(remaining())
                        .font(.system(size: 11.5))
                        .foregroundColor(HushTheme.muted)
                }
                Button {
                    Task { await lock() }
                } label: {
                    Text("Lock")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.danger)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Picker("", selection: $tab) {
                Text("Numbers").tag(0)
                Text("People").tag(1)
                Text("Broadcast").tag(2)
                Text("Switches").tag(3)
                Text("Platforms").tag(4)
                Text("Audit").tag(5)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .onChange(of: tab) { _ in reloadSoon() }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let e = errorText {
                        Text(e)
                            .font(.system(size: 12.5))
                            .foregroundColor(HushTheme.danger)
                    }
                    switch tab {
                    case 0: numbersTab
                    case 1: peopleTab
                    case 2: broadcastTab
                    case 3: switchesTab
                    case 4: platformsTab
                    default: auditTab
                    }
                }
                .padding(18)
            }
        }
    }

    private func flagBinding(_ f: OwnerFlag) -> Binding<Bool> {
        Binding(get: { f.on }, set: { v in setFlagSoon(f.id, v) })
    }

    private func setFlagSoon(_ key: String, _ on: Bool) {
        Task { await setFlag(key, on) }
    }

    private func reloadSoon() {
        Task { await loadAll() }
    }

    private func remaining() -> String {
        guard let e = expires else { return "" }
        let left = Int(e.timeIntervalSinceNow / 60)
        if left <= 0 { return "expired" }
        return "locks in \(left) min"
    }

    private var numbersTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(stats) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(item.value)")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                        Text(item.id)
                            .font(.system(size: 11.5))
                            .foregroundColor(HushTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(HushTheme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            if stats.isEmpty {
                Text("Nothing came back. Pull to refresh by switching tabs.")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
        }
    }

    private var peopleTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Search username", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .font(.system(size: 14))
                    .padding(10)
                    .background(HushTheme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .foregroundColor(HushTheme.text)
                Button {
                    Task { await loadAll() }
                } label: {
                    Text("Find")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(HushTheme.panel2)
                        .foregroundColor(HushTheme.text)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            ForEach(people) { u in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(u.username.isEmpty ? u.id : "@" + u.username)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                            .lineLimit(1)
                        Text(u.role)
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(HushTheme.panel2)
                            .foregroundColor(u.role == "owner" ? HushTheme.accent : HushTheme.muted)
                            .clipShape(Capsule())
                        if u.banned {
                            Text("BANNED")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(HushTheme.danger)
                        }
                        Spacer()
                        Text("\(u.sent) sent")
                            .font(.system(size: 11))
                            .foregroundColor(HushTheme.muted)
                    }
                    HStack(spacing: 8) {
                        if u.role != "member" {
                            pill("Make member") { Task { await setRole(u, "member") } }
                        }
                        if u.role != "tester" {
                            pill("Make tester") { Task { await setRole(u, "tester") } }
                        }
                        if u.role != "owner" {
                            pill("Make owner") { Task { await setRole(u, "owner") } }
                        }
                        if u.banned {
                            pill("Unban") { Task { await setBan(u, false) } }
                        } else {
                            pill("Ban", danger: true) { confirmBan = u }
                        }
                    }
                }
                .padding(12)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func pill(_ label: String, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(HushTheme.panel2)
                .foregroundColor(danger ? HushTheme.danger : HushTheme.text)
                .clipShape(Capsule())
        }
    }

    private var broadcastTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sends a banner to every signed-in client on iOS, the web and Android.")
                .font(.system(size: 12.5))
                .foregroundColor(HushTheme.muted)
            Picker("", selection: $shoutKind) {
                Text("Announcement").tag("notice")
                Text("Wave").tag("wave")
            }
            .pickerStyle(.segmented)
            TextEditor(text: $shoutText)
                .font(.system(size: 14))
                .frame(height: 110)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .foregroundColor(HushTheme.text)
            Button {
                Task { await postShout() }
            } label: {
                Text("Send to everyone")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(shoutText.isEmpty ? HushTheme.panel2 : HushTheme.accent)
                    .foregroundColor(shoutText.isEmpty ? HushTheme.muted : Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            .disabled(shoutText.isEmpty || busy)
            if !shoutRows.isEmpty {
                Text("Recent")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
                    .padding(.top, 6)
                ForEach(shoutRows) { row in
                    HStack(spacing: 10) {
                        Image(systemName: row.isWave ? "hand.wave.fill" : "megaphone.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(row.active ? HushTheme.accent : HushTheme.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.body.isEmpty ? (row.isWave ? "Wave" : "(no text)") : row.body)
                                .font(.system(size: 13))
                                .foregroundColor(row.active ? HushTheme.text : HushTheme.muted)
                                .lineLimit(2)
                            Text(row.active ? "live" : "taken down")
                                .font(.system(size: 10.5))
                                .foregroundColor(row.active ? HushTheme.online : HushTheme.muted)
                        }
                        Spacer(minLength: 6)
                        if row.active {
                            Button("Take down") { Task { await takeDownShout(row.id) } }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(HushTheme.danger)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(HushTheme.panel))
                }
            }
        }
    }

    private func takeDownShout(_ id: String) async {
        do {
            _ = try await call("owner_shout_off", ["p_id": id])
            await loadAll()
        } catch { fail(error) }
    }

    private var switchesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            if flags.isEmpty {
                Text("No switches yet. They appear here once they exist in the database.")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            ForEach(flags) { f in
                Toggle(isOn: flagBinding(f)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.id)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                        if !f.note.isEmpty {
                            Text(f.note)
                                .font(.system(size: 11.5))
                                .foregroundColor(HushTheme.muted)
                        }
                    }
                }
                .tint(HushTheme.accent)
                .padding(12)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var platformsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(platforms) { p in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(p.id)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                        Spacer()
                        Text(p.maintenance ? "maintenance" : "live")
                            .font(.system(size: 11))
                            .foregroundColor(p.maintenance ? HushTheme.danger : HushTheme.online)
                    }
                    Text("min \(p.min.isEmpty ? "-" : p.min)  latest \(p.latest.isEmpty ? "-" : p.latest)")
                        .font(.system(size: 11.5))
                        .foregroundColor(HushTheme.muted)
                    if !p.message.isEmpty {
                        Text(p.message)
                            .font(.system(size: 11.5))
                            .foregroundColor(HushTheme.muted)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .onTapGesture {
                    editPlatform = p.id
                    editMin = p.min
                    editLatest = p.latest
                    editMaintenance = p.maintenance
                    editMessage = p.message
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("Edit \(editPlatform)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                field("Minimum version", $editMin)
                field("Latest version", $editLatest)
                field("Message shown when held back", $editMessage)
                Toggle("Maintenance mode", isOn: $editMaintenance)
                    .tint(HushTheme.accent)
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.text)
                Button {
                    Task { await savePlatform() }
                } label: {
                    Text("Save")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(HushTheme.accent)
                        .foregroundColor(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                }
            }
            .padding(12)
            .background(HushTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(HushTheme.muted)
            TextField("", text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.system(size: 13.5))
                .padding(9)
                .background(HushTheme.panel2)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .foregroundColor(HushTheme.text)
        }
    }

    private var auditTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            if audit.isEmpty {
                Text("Nothing logged yet.")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            ForEach(audit) { a in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(a.action)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(a.action.contains("fail") ? HushTheme.danger : HushTheme.text)
                        Spacer()
                        Text(a.at)
                            .font(.system(size: 10.5))
                            .foregroundColor(HushTheme.muted)
                    }
                    Text("\(a.who)  \(a.target)")
                        .font(.system(size: 11.5))
                        .foregroundColor(HushTheme.muted)
                        .lineLimit(2)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HushTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: calls

    private func call(_ name: String, _ params: [String: Any] = [:]) async throws -> Any {
        guard let s = sid else { throw APIError(message: "The panel is locked.") }
        var p = params
        p["p_session"] = s
        let t = try await session.token()
        return try await API.shared.rpcJSON(name, p, token: t)
    }

    private func loadAll() async {
        guard sid != nil else { return }
        busy = true
        errorText = nil
        do {
            let raw = OwnerPanelView.dict(try await call("owner_stats"))
            stats = OwnerPanelView.statLabels.compactMap { pair -> OwnerStat? in
                guard let n = raw[pair.0] as? NSNumber else { return nil }
                return OwnerStat(id: pair.1, value: n.intValue)
            }
            people = OwnerPanelView.usersFrom(try await call("owner_users", ["p_query": search, "p_limit": 100]))
            flags = OwnerPanelView.flagsFrom(try await call("owner_flags"))
            platforms = OwnerPanelView.platformsFrom(try await call("owner_app_config"))
            audit = OwnerPanelView.auditFrom(try await call("owner_audit_list", ["p_limit": 100]))
            let shoutRaw = (try? await call("owner_shouts", ["p_limit": 20])) as? [[String: Any]] ?? []
            shoutRows = shoutRaw.compactMap { r in
                guard let id = r["id"] as? String, let kind = r["kind"] as? String else { return nil }
                return HushShout(id: id,
                                 kind: kind,
                                 body: (r["body"] as? String) ?? "",
                                 active: (r["active"] as? Bool) ?? false,
                                 createdAt: HushDate.parse((r["created_at"] as? String) ?? ""))
            }
            if platforms.count > 0, !platforms.contains(where: { $0.id == editPlatform }) {
                editPlatform = platforms[0].id
            }
            if let p = platforms.first(where: { $0.id == editPlatform }) {
                editMin = p.min
                editLatest = p.latest
                editMaintenance = p.maintenance
                editMessage = p.message
            }
        } catch {
            fail(error)
        }
        busy = false
    }

    private func setRole(_ u: OwnerUser, _ role: String) async {
        do {
            _ = try await call("owner_set_role", ["p_user": u.id, "p_role": role])
            await loadAll()
        } catch { fail(error) }
    }

    private func setBan(_ u: OwnerUser, _ banned: Bool) async {
        do {
            _ = try await call("owner_set_ban", ["p_user": u.id, "p_banned": banned])
            await loadAll()
        } catch { fail(error) }
    }

    private func postShout() async {
        do {
            _ = try await call("owner_shout", ["p_body": shoutText, "p_kind": shoutKind])
            shoutText = ""
            await loadAll()
        } catch { fail(error) }
    }

    private func setFlag(_ key: String, _ on: Bool) async {
        do {
            _ = try await call("owner_set_flag", ["p_key": key, "p_enabled": on])
            flags = OwnerPanelView.flagsFrom(try await call("owner_flags"))
        } catch { fail(error) }
    }

    private func savePlatform() async {
        do {
            _ = try await call("owner_set_app_config", [
                "p_platform": editPlatform,
                "p_min": editMin,
                "p_latest": editLatest,
                "p_maintenance": editMaintenance,
                "p_message": editMessage
            ])
            await loadAll()
        } catch { fail(error) }
    }

    private func lock() async {
        if sid != nil { _ = try? await call("owner_lock") }
        sid = nil
        expires = nil
        stats = []
        people = []
        flags = []
        platforms = []
        audit = []
        phrase = ""
        faceNote = ""
        stage = .face
    }

    private func fail(_ e: Error) {
        let msg = OwnerPanelView.friendly(e)
        errorText = msg
        let low = msg.lowercased()
        if low.contains("owner only") || low.contains("expired") || low.contains("locked") || low.contains("revoked") {
            sid = nil
            stage = .phrase
        }
    }

    // MARK: parsing

    static func friendly(_ e: Error) -> String {
        if let a = e as? APIError { return a.message }
        return e.localizedDescription
    }

    static func dict(_ v: Any) -> [String: Any] {
        v as? [String: Any] ?? [:]
    }

    static func list(_ v: Any) -> [[String: Any]] {
        v as? [[String: Any]] ?? []
    }

    static func str(_ d: [String: Any], _ k: String) -> String {
        if let s = d[k] as? String { return s }
        return ""
    }

    static func num(_ d: [String: Any], _ k: String) -> Int {
        (d[k] as? NSNumber)?.intValue ?? 0
    }

    static func flag(_ d: [String: Any], _ k: String) -> Bool {
        (d[k] as? NSNumber)?.boolValue ?? (d[k] as? Bool) ?? false
    }

    static func date(_ v: Any) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func usersFrom(_ v: Any) -> [OwnerUser] {
        list(v).map { d in
            OwnerUser(id: str(d, "id"),
                      username: str(d, "username"),
                      role: str(d, "role"),
                      banned: flag(d, "banned"),
                      sent: num(d, "sent"))
        }
    }

    static func flagsFrom(_ v: Any) -> [OwnerFlag] {
        list(v).map { d in
            OwnerFlag(id: str(d, "key"), on: flag(d, "enabled"), note: str(d, "note"))
        }
    }

    static func platformsFrom(_ v: Any) -> [OwnerPlatform] {
        list(v).map { d in
            OwnerPlatform(id: str(d, "platform"),
                          min: str(d, "min_version"),
                          latest: str(d, "latest_version"),
                          maintenance: flag(d, "maintenance"),
                          message: str(d, "message"))
        }
    }

    static func auditFrom(_ v: Any) -> [OwnerAudit] {
        list(v).map { d in
            let who = str(d, "actor_name").isEmpty ? str(d, "actor") : str(d, "actor_name")
            let at = str(d, "at")
            return OwnerAudit(id: str(d, "id"),
                              at: at.count >= 16 ? String(at.prefix(16)).replacingOccurrences(of: "T", with: " ") : at,
                              who: who,
                              action: str(d, "action"),
                              target: str(d, "target"))
        }
    }
}
