import SwiftUI
import PhotosUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject var session: Session

    @State private var editing = false
    @State private var sharing = false
    @State private var badges: [(String, String, Color)] = []
    @State private var settingsOpen = false

    static let emojis = ["🙂", "😎", "🔥", "🌙", "🎧", "👾", "🕊️", "🌊", "⚡", "🖤", "🍒", "🐍", "🎮", "💫", "🦴", "🥀", "🪐", "🌵"]
    static let swatches = ["#ffb86b", "#6f7cff", "#ff6b6b", "#7ee787", "#57d4ff", "#c084fc", "#ff8bd1", "#f4f4f6"]
    static let rings: [(String, String)] = [
        ("none", "None"), ("glow", "Glow"), ("dash", "Dashed"), ("thick", "Bold"), ("double", "Double")
    ]
    static let banners = ["aurora", "sunset", "ocean", "forest", "candy", "mono"]

    private var isOwner: Bool { session.me?.role == "owner" }
    private var isTester: Bool { session.me?.role == "tester" }

    private var roleFill: Color {
        if isOwner { return Color(hex: 0xE01B24) }
        if isTester { return Color(hex: 0xFFD76A) }
        return HushTheme.panel2
    }

    private var roleInk: Color {
        isTester ? Color(hex: 0x1C1400) : .white
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("You")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.8)
                    .foregroundColor(HushTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, HushTheme.padList)
            .padding(.top, 14)
            .padding(.bottom, 6)

            ScrollView {
                VStack(spacing: 0) {
                    profileCard
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 18)

                    Button {
                        editing = true
                    } label: {
                        HStack {
                            Text("edit profile")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(HushTheme.text)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(HushTheme.muted2)
                        }
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(HushTheme.hair).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, HushTheme.padList)

                    Button {
                        sharing = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "link")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(HushTheme.muted)
                            Text("share your invite link")
                                .font(.system(size: 15, weight: .medium))
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(HushTheme.muted2)
                        }
                        .foregroundColor(HushTheme.text)
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(HushTheme.hair).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, HushTheme.padList)
                    .padding(.top, 10)

                    Text("Anyone with your link can message you straight away.")
                        .font(.system(size: 12))
                        .foregroundColor(HushTheme.muted2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, HushTheme.padList)
                        .padding(.top, 9)

                    Button {
                        Task { await session.linkGoogle() }
                    } label: {
                        HStack(spacing: 9) {
                            GoogleGlyph()
                                .frame(width: 18, height: 18)
                            Text(session.googleNote.isEmpty ? "Connect Google" : session.googleNote)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(HushTheme.hair).frame(height: 1)
                        }
                    }
                    .disabled(session.busy)
                    .padding(.horizontal, HushTheme.padList)
                    .padding(.top, 6)
                    .accessibilityIdentifier("connectGoogle")

                    Button {
                        settingsOpen = true
                    } label: {
                        HStack(spacing: 10) {
                            Text("theme")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(HushTheme.text)
                            Spacer(minLength: 0)
                            Text(HushTheme.themeName)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(HushTheme.accent)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(HushTheme.muted2)
                        }
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(HushTheme.hair).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, HushTheme.padList)
                    .padding(.top, 6)
                    .accessibilityIdentifier("themeRow")

                    Button {
                        session.signOut()
                    } label: {
                        Text("sign out")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(HushTheme.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 14)
                    }
                    .padding(.horizontal, HushTheme.padList)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .task { await loadBadges() }
        .sheet(isPresented: $editing) {
            EditProfileSheet()
                .environmentObject(session)
        }
        .sheet(isPresented: $sharing) {
            ShareSheet(items: session.inviteShareItems)
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsSheet()
                .environmentObject(session)
        }
    }

    /// Public role badges: emoji, label, colour, highest rank first. A plain
    /// member gets nothing, which is why an empty list draws no row at all.
    private func loadBadges() async {
        guard let uid = session.me?.id else { return }
        do {
            let t = try await session.token()
            let rows = try await API.shared.roles(uid: uid, token: t)
            var out: [(String, String, Color)] = []
            for r in rows {
                let hex = (r["color"] as? String) ?? "#8b8b93"
                let emoji = (r["emoji"] as? String) ?? ""
                let label = (r["label"] as? String) ?? (r["key"] as? String) ?? ""
                out.append((label, emoji, Self.color(from: hex)))
            }
            badges = out
        } catch { /* badges are decoration: never break the profile over them */ }
    }

    private static func color(from hex: String) -> Color {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        guard let v = UInt32(h, radix: 16) else { return HushTheme.muted }
        return Color(hex: v)
    }

    private var profileCard: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                bannerStrip

                AvatarView(profile: session.me ?? Profile(id: "me"), size: 82, ring: session.me?.ring)
                    .overlay(Circle().stroke(HushTheme.bg, lineWidth: 4))
                    .offset(x: 18, y: 41)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(session.me?.name ?? "You")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(HushTheme.text)
                    if let role = session.me?.role, !role.isEmpty {
                        Text(role.uppercased())
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.7)
                            .foregroundColor(roleInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(roleFill))
                    }
                }
                Text(session.me?.handle ?? "")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)

                if !badges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(badges, id: \.0) { b in
                            Text("\(b.1) \(b.0)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(b.2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(b.2.opacity(0.14)))
                                .overlay(Capsule().stroke(b.2.opacity(0.5), lineWidth: 1))
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HushTheme.padList)
            .padding(.top, 50)
            .padding(.bottom, 20)
        }
        .background(HushTheme.bg)
    }

    /// A fixed strip, clipped to its own box, with a square bottom edge: rounded
    /// corners read as a stray outline against the page, and the fade already
    /// ends the strip. A tall, wide or tiny upload cannot change the layout.
    private var bannerStrip: some View {
        banner
            .frame(height: 148)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay(
                LinearGradient(colors: [Color.black.opacity(0.35), HushTheme.bg],
                               startPoint: .top, endPoint: .bottom)
            )
            .overlay(alignment: .bottom) {
                Rectangle().fill(HushTheme.hair).frame(height: 1)
            }
    }

    @ViewBuilder private var banner: some View {
        if isOwner {
            LinearGradient(
                colors: [Color(hex: 0xE01B24).opacity(0.55), Color(hex: 0x5A000A).opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if isTester {
            LinearGradient(
                colors: [Color(hex: 0xFFD76A).opacity(0.45), Color(hex: 0x785000).opacity(0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if let style = session.me?.banner_style, !style.isEmpty {
            BannerSwatch.gradient(style)
        } else {
            LinearGradient(
                colors: [
                    HushColor.mix(session.me?.accent, into: HushColor.base15, 0.70),
                    HushColor.mix(session.me?.accent, into: HushColor.base15, 0.22)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

struct EditProfileSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var emoji = "🙂"
    @State private var accent = "#ffb86b"
    @State private var avatarURL: String?
    @State private var username = ""
    @State private var bio = ""
    @State private var pronouns = ""
    @State private var link = ""
    @State private var ring = "none"
    @State private var bannerStyle = "aurora"
    @State private var bannerURL: String?
    @State private var bannerItem: PhotosPickerItem?
    @State private var photoItem: PhotosPickerItem?
    @State private var saving = false
    @State private var uploading = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("PHOTO")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)

                    HStack(spacing: 12) {
                        AvatarView(
                            profile: Profile(
                                id: session.me?.id ?? "me",
                                username: session.me?.username,
                                display_name: name,
                                role: session.me?.role,
                                avatar_emoji: emoji,
                                avatar_url: avatarURL,
                                accent: accent
                            ),
                            size: 56
                        )

                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Text(uploading ? "Uploading…" : "Choose photo")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(HushTheme.panel2))
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                        }

                        if avatarURL?.isEmpty == false {
                            Button {
                                avatarURL = ""
                            } label: {
                                Text("Remove")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(HushTheme.muted)
                                    .padding(.horizontal, 12)
                                    .frame(height: 38)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(HushTheme.panel))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                            }
                        }

                        Spacer(minLength: 0)
                    }

                    Text("DISPLAY NAME")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)

                    TextField("Your name", text: $name)
                        .font(.system(size: 16))
                        .foregroundColor(HushTheme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                    Text("AVATAR")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ProfileView.emojis, id: \.self) { item in
                                Button {
                                    emoji = item
                                    avatarURL = ""
                                } label: {
                                    Text(item)
                                        .font(.system(size: 20))
                                        .frame(width: 42, height: 42)
                                        .background(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .fill(emoji == item ? HushColor.mix(accent, into: HushColor.base15, 0.20) : HushTheme.panel2)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .stroke(emoji == item ? HushColor.accent(accent, alpha: 1) : HushTheme.line, lineWidth: 1)
                                        )
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Text("COLOUR")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    HStack(spacing: 9) {
                        ForEach(ProfileView.swatches, id: \.self) { hex in
                            Button {
                                accent = hex
                            } label: {
                                Circle()
                                    .fill(Color(hexString: hex) ?? HushTheme.panel2)
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle().stroke(Color.white, lineWidth: accent == hex ? 2 : 0)
                                    )
                            }
                        }
                    }

                    Text("USERNAME")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .font(.system(size: 16))
                        .foregroundColor(HushTheme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                    Text("BIO")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    TextField("A line about you", text: $bio, axis: .vertical)
                        .lineLimit(2...5)
                        .font(.system(size: 16))
                        .foregroundColor(HushTheme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("PRONOUNS")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(HushTheme.muted)
                            TextField("they/them", text: $pronouns)
                                .font(.system(size: 15))
                                .foregroundColor(HushTheme.text)
                                .padding(.horizontal, 14)
                                .frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                        }
                        VStack(alignment: .leading, spacing: 7) {
                            Text("LINK")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(HushTheme.muted)
                            TextField("https://", text: $link)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .keyboardType(.URL)
                                .font(.system(size: 15))
                                .foregroundColor(HushTheme.text)
                                .padding(.horizontal, 14)
                                .frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                        }
                    }
                    .padding(.top, 4)

                    Text("RING")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    HStack(spacing: 8) {
                        ForEach(ProfileView.rings.indices, id: \.self) { index in
                            let key = ProfileView.rings[index].0
                            let title = ProfileView.rings[index].1
                            Button {
                                ring = key
                            } label: {
                                VStack(spacing: 6) {
                                    AvatarView(
                                        profile: Profile(id: "ring", avatar_emoji: emoji, accent: accent),
                                        size: 34,
                                        ring: key
                                    )
                                    Text(title)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(ring == key ? HushTheme.text : HushTheme.muted2)
                                }
                                .frame(width: 58)
                            }
                        }
                    }

                    Text("BANNER")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    HStack(spacing: 8) {
                        ForEach(ProfileView.banners, id: \.self) { key in
                            Button {
                                bannerStyle = key
                            } label: {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(BannerSwatch.gradient(key))
                                    .frame(width: 46, height: 30)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(bannerStyle == key ? HushTheme.accent : HushTheme.line, lineWidth: bannerStyle == key ? 2 : 1)
                                    )
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        PhotosPicker(selection: $bannerItem, matching: .images) {
                            Text(uploading ? "Uploading…" : (bannerURL == nil ? "Choose a banner photo" : "Change banner photo"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.panel2))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.line2, lineWidth: 1))
                        }
                        if bannerURL != nil {
                            Button {
                                bannerURL = ""
                            } label: {
                                Text("Remove")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(HushTheme.danger)
                                    .frame(width: 84, height: 42)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.panel2))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.line2, lineWidth: 1))
                            }
                        }
                    }
                    .padding(.top, 4)

                    Spacer(minLength: 10)
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(HushTheme.muted)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving" : "Save") {
                        saving = true
                        Task {
                            await session.saveProfile(
                                displayName: name,
                                emoji: emoji,
                                accent: accent,
                                avatarURL: avatarURL,
                                username: username,
                                bio: bio,
                                pronouns: pronouns,
                                link: link,
                                ring: ring,
                                bannerStyle: bannerStyle,
                                bannerURL: bannerURL
                            )
                            saving = false
                            dismiss()
                        }
                    }
                    .foregroundColor(HushTheme.accent)
                    .disabled(saving)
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
                    guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
                    if let url = await session.uploadAvatar(raw) {
                        avatarURL = url
                    }
                }
            }
            .onChange(of: bannerItem) { item in
                guard let item else { return }
                uploading = true
                Task { @MainActor in
                    defer {
                        uploading = false
                        bannerItem = nil
                    }
                    guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
                    if let url = await session.uploadBanner(raw) {
                        bannerURL = url
                    }
                }
            }
            .onAppear {
                if !loaded, let me = session.me {
                    name = me.display_name ?? me.username ?? ""
                    emoji = me.avatar_emoji ?? "🙂"
                    accent = me.accent ?? "#ffb86b"
                    avatarURL = me.avatar_url
                    username = me.username ?? ""
                    bio = me.bio ?? ""
                    pronouns = me.pronouns ?? ""
                    link = me.link ?? ""
                    ring = me.ring ?? "none"
                    bannerStyle = me.banner_style ?? "aurora"
                    bannerURL = me.banner_url
                    loaded = true
                }
            }
        }
        .presentationDetents([.large])
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension Color {
    init?(hexString: String?) {
        guard var s = hexString?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            var expanded = ""
            for ch in s { expanded.append(ch); expanded.append(ch) }
            s = expanded
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

enum BannerSwatch {
    static func gradient(_ key: String) -> LinearGradient {
        switch key {
        case "sunset":
            return LinearGradient(colors: [Color(hex: 0xFF7A59), Color(hex: 0xFFB86B), Color(hex: 0xC04F8A)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "ocean":
            return LinearGradient(colors: [Color(hex: 0x0B3B63), Color(hex: 0x1F7FA8), Color(hex: 0x46D3C2)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "forest":
            return LinearGradient(colors: [Color(hex: 0x1D4D33), Color(hex: 0x2F8F5B), Color(hex: 0xA8D36B)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "candy":
            return LinearGradient(colors: [Color(hex: 0xFF5FA2), Color(hex: 0xC86BFF), Color(hex: 0x6B9BFF)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "mono":
            return LinearGradient(colors: [Color(hex: 0x2A2A33), Color(hex: 0x4A4A58), Color(hex: 0x1A1A20)], startPoint: .topLeading, endPoint: .bottomTrailing)
        default:
            return LinearGradient(colors: [Color(hex: 0x5B3FA8), Color(hex: 0x2B7BD6), Color(hex: 0x31C7A8)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
