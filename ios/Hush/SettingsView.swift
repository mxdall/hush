import SwiftUI
import PhotosUI

struct SettingsSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var recoveryCode: String?
    @State private var recoveryOpen = false
    @State private var noticeOpen = false
    @State private var resetOpen = false
    @State private var panelOpen = false
    @State private var noticeText = ""
    @State private var resetUser = ""
    @State private var resetPass = ""
    @State private var ownerNote = ""
    @State private var myVideos: [VideoItem] = []

    static let statuses: [(String, String)] = [
        ("online", "Online"),
        ("away", "Away"),
        ("dnd", "Do not disturb"),
        ("offline", "Appear offline")
    ]

    private var visibleThemes: [(key: String, label: String, bg: UInt32, panel: UInt32, owner: Bool)] {
        /* testers get the owner-only themes too, by his call on 15 Dec */
        let role = session.me?.role
        let unlocked = role == "owner" || role == "tester"
        return Palette.themes.filter { !$0.owner || unlocked }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    statusBlock
                    themeBlock
                    notificationsBlock
                    privacyBlock
                    signInBlock
                    videosBlock
                    if session.me?.role == "owner" {
                        ownerBlock
                    }
                    accountBlock
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
        .presentationDetents([.large])
        .sheet(isPresented: $recoveryOpen) {
            recoverySheet
        }
        .sheet(isPresented: $noticeOpen) {
            noticeSheet
        }
        .sheet(isPresented: $resetOpen) {
            resetSheet
        }
        .sheet(isPresented: $panelOpen) {
            panelSheet
        }
    }

    private var recoverySheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recovery code")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Write this down somewhere safe. If you forget your password, this code is the only way back in. It works once, and a new one replaces it.")
                .font(.system(size: 13))
                .foregroundColor(HushTheme.muted)
                .lineSpacing(2)
            Text(recoveryCode ?? "")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .tracking(1.5)
                .foregroundColor(HushTheme.accent)
                .padding(.vertical, 10)
            Text("Anyone with this code can change your password, so keep it private.")
                .font(.system(size: 12))
                .foregroundColor(HushTheme.muted2)
            Spacer(minLength: 0)
            Button {
                recoveryOpen = false
            } label: {
                Text("Done")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.glass))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
            }
        }
        .padding(20)
        .background(HushTheme.bg.ignoresSafeArea())
        .presentationDetents([.height(320)])
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .tracking(1.4)
            .foregroundColor(HushTheme.muted2)
    }

    private var statusBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("STATUS")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Self.statuses, id: \.0) { key, title in
                    Button {
                        session.setMyStatus(key)
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(AvatarView.dotColor(key))
                                .frame(width: 9, height: 9)
                            Text(title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.panel))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(session.myStatus == key ? HushTheme.accent : HushTheme.line, lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private var themeBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("APP THEME")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(visibleThemes.indices, id: \.self) { index in
                    let theme = visibleThemes[index]
                    Button {
                        session.setAppTheme(theme.key)
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color(hex: theme.bg))
                                .frame(height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(session.appTheme == theme.key ? HushTheme.accent : HushTheme.line2, lineWidth: 1)
                                )
                                .overlay(alignment: .bottomLeading) {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color(hex: theme.panel))
                                        .frame(width: 24, height: 11)
                                        .padding(6)
                                }
                            Text(theme.label + (theme.owner ? " 👑" : ""))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(session.appTheme == theme.key ? HushTheme.accent : HushTheme.muted)
                        }
                    }
                }
            }
        }
    }

    private var notificationsBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("NOTIFICATIONS")
            row("Message notifications", value: session.notificationsOn ? "On" : "Off") {
                session.setNotifications(!session.notificationsOn)
            }
            Text("Local notifications only. They arrive while Hush is running or recently closed; a free Apple ID cannot receive push, so a message that lands after iOS has killed the app shows up when you next open it.")
                .font(.system(size: 11.5))
                .foregroundColor(HushTheme.muted2)
                .lineSpacing(2)
        }
    }

    private var privacyBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("PRIVACY")
            row("Show last seen", value: session.showLastSeen ? "On" : "Off") {
                session.setShowLastSeen(!session.showLastSeen)
            }
            row("Recovery code", value: recoveryCode == nil ? "Create" : "Saved") {
                Task { @MainActor in
                    if let code = await session.createRecoveryCode() {
                        recoveryCode = code
                        recoveryOpen = true
                    }
                }
            }
        }
    }

    private var signInBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("SIGN-IN")
            row("Connect Google", value: session.googleLinked ? "On" : "Link") {
                Task { await session.linkGoogle() }
            }
        }
    }

    private var videosBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("VIDEOS")
            row("Play videos with sound", value: session.videoSound ? "On" : "Off") {
                session.setVideoSound(!session.videoSound)
            }
        }
    }

    /// The owner block, gated on the same role check the web uses, so nobody
    /// else ever sees it.
    private var ownerBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("OWNER")
            row("Owner panel", value: "Open") {
                Task { @MainActor in
                    myVideos = (await session.loadVideos()).filter { $0.owner == session.me?.id }
                    panelOpen = true
                }
            }
            row("Send a wave", value: "Send") {
                Task { await session.sendWave() }
            }
            row("Announcement", value: "Post") {
                noticeText = ""
                noticeOpen = true
            }
            row("Clear announcement", value: session.noticeId == nil ? "None" : "Clear") {
                Task { @MainActor in
                    _ = await session.clearAnnouncement()
                }
            }
            row("Reset someone's password", value: "Open") {
                resetUser = ""
                resetPass = ""
                ownerNote = ""
                resetOpen = true
            }
        }
    }

    private var noticeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Announcement")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Shows at the top of everyone's Chats screen.")
                .font(.system(size: 12.5))
                .foregroundColor(HushTheme.muted)
            TextField("Say something…", text: $noticeText, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 15))
                .foregroundColor(HushTheme.text)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.glass))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
            Button {
                Task { @MainActor in
                    if await session.postAnnouncement(noticeText) { noticeOpen = false }
                }
            } label: {
                Text("Post")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.accentDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.accentButton))
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(HushTheme.bg.ignoresSafeArea())
        .presentationDetents([.height(300)])
    }

    private var resetSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reset a password")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Set a new password for someone who cannot get in. Tell them the password you set.")
                .font(.system(size: 12.5))
                .foregroundColor(HushTheme.muted)
                .lineSpacing(2)
            TextField("username", text: $resetUser)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.glass))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
            SecureField("new password, at least 8 characters", text: $resetPass)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.glass))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
            if !ownerNote.isEmpty {
                Text(ownerNote)
                    .font(.system(size: 12.5))
                    .foregroundColor(HushTheme.danger)
            }
            Button {
                Task { @MainActor in
                    if let failure = await session.ownerResetPassword(username: resetUser, newPassword: resetPass) {
                        ownerNote = failure
                    } else {
                        ownerNote = ""
                        resetOpen = false
                    }
                }
            } label: {
                Text("Set the new password")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.accentDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.accentButton))
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(HushTheme.bg.ignoresSafeArea())
        .presentationDetents([.height(360)])
    }

    private var panelSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Owner panel")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                if myVideos.isEmpty {
                    Text("No posts yet. Post a clip and the numbers show up here.")
                        .font(.system(size: 13))
                        .foregroundColor(HushTheme.muted)
                } else {
                    ForEach(myVideos) { video in
                        HStack(spacing: 10) {
                            Text(video.caption?.isEmpty == false ? video.caption! : "Untitled")
                                .font(.system(size: 13.5))
                                .foregroundColor(HushTheme.text)
                                .lineLimit(1)
                            Spacer()
                            Text("♥ \(video.likes)")
                            Text("⛁ \(video.saves)")
                        }
                        .font(.system(size: 11.5))
                        .foregroundColor(HushTheme.muted)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.glass))
                    }
                }
            }
            .padding(20)
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private var accountBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            label("ACCOUNT")
            Button {
                dismiss()
                session.signOut()
            } label: {
                HStack {
                    Text("Sign out")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(HushTheme.danger)
                    Spacer(minLength: 0)
                    Text(session.me?.handle ?? "")
                        .font(.system(size: 12.5))
                        .foregroundColor(HushTheme.muted2)
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
            }
        }
    }

    private func row(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(HushTheme.text)
                Spacer(minLength: 0)
                Text(value)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.panel))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
        }
    }
}

/// The web's chat backgrounds, as gradients and patterns.
struct ChatBackgroundView: View {
    let name: String

    var body: some View {
        switch name {
        case "dusk":
            LinearGradient(colors: [Color(hex: 0x151228), Color(hex: 0x0D0B16)], startPoint: .top, endPoint: .bottom)
        case "mint":
            LinearGradient(colors: [Color(hex: 0x0C1A16), Color(hex: 0x0A1210)], startPoint: .top, endPoint: .bottom)
        case "sand":
            LinearGradient(colors: [Color(hex: 0x1C1811), Color(hex: 0x12100B)], startPoint: .top, endPoint: .bottom)
        case "rose":
            LinearGradient(colors: [Color(hex: 0x1D1017), Color(hex: 0x120B0F)], startPoint: .top, endPoint: .bottom)
        case "midnight":
            LinearGradient(colors: [Color(hex: 0x08080C), Color(hex: 0x000000)], startPoint: .top, endPoint: .bottom)
        case "aurora":
            LinearGradient(colors: [Color(hex: 0x3B2A6B), Color(hex: 0x1F6F8B), Color(hex: 0x2FA37F)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "sunset":
            LinearGradient(colors: [Color(hex: 0x7A2F3F), Color(hex: 0xB5643A), Color(hex: 0xD9A05B)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "ocean":
            LinearGradient(colors: [Color(hex: 0x0B2D4D), Color(hex: 0x1A6A86), Color(hex: 0x2F9E9A)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "forest":
            LinearGradient(colors: [Color(hex: 0x173B28), Color(hex: 0x2A6B45), Color(hex: 0x5F9C52)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "candy":
            LinearGradient(colors: [Color(hex: 0x5C2A52), Color(hex: 0xA04B8F), Color(hex: 0x6F6BD1)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "mono":
            LinearGradient(colors: [Color(hex: 0x1B1B21), Color(hex: 0x3A3A45), Color(hex: 0x15151A)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "stripes":
            ZStack {
                Color(hex: 0x1A1A22)
                Stripes()
            }
        case "dots":
            ZStack {
                Color(hex: 0x12121A)
                Dots()
            }
        case "grid":
            ZStack {
                Color(hex: 0x101017)
                GridPattern()
            }
        case "waves":
            ZStack {
                Color(hex: 0x14202A)
                Waves()
            }
        default:
            Color.clear
        }
    }
}

private struct Stripes: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var x: CGFloat = -geo.size.height
                while x < geo.size.width + geo.size.height {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x + geo.size.height, y: geo.size.height))
                    x += 20
                }
            }
            .stroke(Color(hex: 0x22222C), lineWidth: 10)
        }
    }
}

private struct Dots: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var y: CGFloat = 0
                while y < geo.size.height {
                    var x: CGFloat = 0
                    while x < geo.size.width {
                        path.addEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
                        x += 12
                    }
                    y += 12
                }
            }
            .fill(Color(hex: 0x2C2C38))
        }
    }
}

private struct GridPattern: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var x: CGFloat = 0
                while x < geo.size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: geo.size.height))
                    x += 16
                }
                var y: CGFloat = 0
                while y < geo.size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    y += 16
                }
            }
            .stroke(Color(hex: 0x22222C), lineWidth: 1)
        }
    }
}

private struct Waves: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var radius: CGFloat = 18
                while radius < max(geo.size.width, geo.size.height) * 1.4 {
                    path.addEllipse(in: CGRect(
                        x: geo.size.width / 2 - radius,
                        y: geo.size.height - radius,
                        width: radius * 2,
                        height: radius * 2
                    ))
                    radius += 18
                }
            }
            .stroke(Color(hex: 0x1A2A33), lineWidth: 9)
        }
    }
}

struct ChatBackgroundSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    let peer: String

    @State private var photoItem: PhotosPickerItem?
    @State private var uploading = false

    static let options: [(String, String)] = [
        ("", "None"),
        ("dusk", "Dusk"),
        ("mint", "Mint"),
        ("sand", "Sand"),
        ("rose", "Rose"),
        ("midnight", "Midnight"),
        ("aurora", "Aurora"),
        ("sunset", "Sunset"),
        ("ocean", "Ocean"),
        ("forest", "Forest"),
        ("candy", "Candy"),
        ("mono", "Mono"),
        ("stripes", "Stripes"),
        ("dots", "Dots"),
        ("grid", "Grid"),
        ("waves", "Waves")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        ForEach(Self.options.indices, id: \.self) { index in
                            let option = Self.options[index]
                            Button {
                                Task {
                                    await session.setChatTheme(peer: peer, theme: option.0)
                                    dismiss()
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(Color(hex: 0x121218))
                                        .frame(height: 46)
                                        .overlay(
                                            ChatBackgroundView(name: option.0)
                                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .stroke(session.chatThemes[peer] == option.0 ? HushTheme.accent : HushTheme.line2, lineWidth: 1)
                                        )
                                    Text(option.1)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(HushTheme.muted)
                                }
                            }
                        }
                    }

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Text(uploading ? "Uploading…" : "Choose a photo")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.panel2))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.line2, lineWidth: 1))
                    }
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Chat background")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundColor(HushTheme.muted)
                }
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                uploading = true
                Task { @MainActor in
                    defer {
                        uploading = false
                        photoItem = nil
                    }
                    guard let raw = try? await item.loadTransferable(type: Data.self),
                          let url = await session.uploadChatPhoto(raw) else { return }
                    await session.setChatTheme(peer: peer, theme: "img:" + url)
                    dismiss()
                }
            }
        }
        .presentationDetents([.large])
    }
}
