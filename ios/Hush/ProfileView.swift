import SwiftUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject var session: Session

    @State private var editing = false
    @State private var sharing = false

    static let emojis = ["🙂", "😎", "🔥", "🌙", "🎧", "👾", "🕊️", "🌊", "⚡", "🖤", "🍒", "🐍", "🎮", "💫", "🦴", "🥀", "🪐", "🌵"]
    static let swatches = ["#ffb86b", "#6f7cff", "#ff6b6b", "#7ee787", "#57d4ff", "#c084fc", "#ff8bd1", "#f4f4f6"]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("You")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.8)
                    .foregroundColor(HushTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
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
                        Text("Edit profile")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel2))
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line2, lineWidth: 1))
                    }
                    .padding(.horizontal, 16)

                    Button {
                        sharing = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Share your invite link")
                                .font(.system(size: 15.5, weight: .bold))
                        }
                        .foregroundColor(HushTheme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .fill(HushColor.mix(session.me?.accent, into: HushColor.base17, 0.30))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .stroke(HushColor.accent(session.me?.accent, alpha: 0.55), lineWidth: 1)
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 22)

                    Text("Anyone with your link can message you straight away.")
                        .font(.system(size: 12))
                        .foregroundColor(HushTheme.muted2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.top, 9)

                    Button {
                        session.signOut()
                    } label: {
                        Text("Sign out")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HushTheme.danger)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel))
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 30)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .sheet(isPresented: $editing) {
            EditProfileSheet()
                .environmentObject(session)
        }
        .sheet(isPresented: $sharing) {
            ShareSheet(items: session.inviteShareItems)
        }
    }

    private var profileCard: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [
                        HushColor.mix(session.me?.accent, into: HushColor.base15, 0.70),
                        HushColor.mix(session.me?.accent, into: HushColor.base15, 0.22)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(height: 118)

                AvatarView(profile: session.me ?? Profile(id: "me"), size: 82)
                    .overlay(Circle().stroke(HushTheme.panel, lineWidth: 4))
                    .offset(x: 18, y: 41)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(session.me?.name ?? "You")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(HushTheme.text)
                    if let role = session.me?.role, !role.isEmpty {
                        Text(role.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.6)
                            .foregroundColor(HushTheme.text)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(HushTheme.panel2))
                            .overlay(Capsule().stroke(HushTheme.line2, lineWidth: 1))
                    }
                }
                Text(session.me?.handle ?? "")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 50)
            .padding(.bottom, 20)
        }
        .background(HushTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
    }
}

struct EditProfileSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var emoji = "🙂"
    @State private var accent = "#ffb86b"
    @State private var saving = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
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
                            await session.saveProfile(displayName: name, emoji: emoji, accent: accent)
                            saving = false
                            dismiss()
                        }
                    }
                    .foregroundColor(HushTheme.accent)
                    .disabled(saving)
                }
            }
            .onAppear {
                if !loaded, let me = session.me {
                    name = me.display_name ?? me.username ?? ""
                    emoji = me.avatar_emoji ?? "🙂"
                    accent = me.accent ?? "#ffb86b"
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
