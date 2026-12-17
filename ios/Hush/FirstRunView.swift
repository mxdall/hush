import SwiftUI

/// First run, for a new install only, exactly as the web client runs it: pick
/// light or dark, then three short pages, then the app. Existing users never
/// see it. The copy is the web's, word for word.
enum FirstRun {
    private static let key = "hush.firstrun"

    static func done(_ userId: String) -> Bool {
        let seen = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return seen[userId] != nil
    }

    static func markDone(_ userId: String) {
        var seen = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        seen[userId] = Date().timeIntervalSince1970
        UserDefaults.standard.set(seen, forKey: key)
    }
}

struct FirstRunView: View {
    @EnvironmentObject var session: Session

    @State private var step: Int = -1          // -1 is the light-or-dark choice
    @State private var slide = 0

    private static let slides: [(String, String)] = [
        ("no numbers", "no follower counts, no streaks you have to keep. just the people you actually talk to."),
        ("quiet by default", "no read receipts you did not ask for, no last seen games. what you send is yours."),
        ("everything stays", "your chats live on your phone, so they open with no connection and send when it comes back.")
    ]

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "paperplane")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(HushTheme.muted)
                    Text(step < 0 ? "light or dark" : "hush")
                        .font(HushFont.reading(19, .medium))
                        .foregroundColor(HushTheme.text)
                }
                .padding(.top, 56)

                if step < 0 {
                    Text("you can change this whenever you want.")
                        .font(HushFont.reading(9, .medium))
                        .tracking(2.16)
                        .foregroundColor(HushTheme.muted2)
                        .padding(.top, 8)

                    HStack(spacing: 12) {
                        modeTile("dark", mode: "void")
                        modeTile("light", mode: "daylight")
                    }
                    .padding(.top, 22)
                } else {
                    Text(Self.slides[slide].0)
                        .font(HushFont.reading(9, .medium))
                        .tracking(2.16)
                        .foregroundColor(HushTheme.muted2)
                        .padding(.top, 8)

                    Text(Self.slides[slide].1)
                        .font(HushFont.reading(14.5, .regular))
                        .foregroundColor(HushTheme.text)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }

                Spacer(minLength: 0)

                if step >= 0 {
                    HStack(spacing: 6) {
                        ForEach(0..<Self.slides.count, id: \.self) { i in
                            Circle()
                                .fill(i == slide ? HushTheme.text : HushTheme.line2)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.bottom, 18)

                    Button {
                        advance()
                    } label: {
                        Text(slide == Self.slides.count - 1 ? "start" : "next")
                            .font(HushFont.reading(15, .medium))
                            .foregroundColor(HushTheme.inv)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Capsule().fill(HushTheme.text))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("firstRunNext")
                }
            }
            .padding(.horizontal, HushTheme.padList)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("firstRun")
    }

    private func modeTile(_ label: String, mode: String) -> some View {
        Button {
            session.setAppTheme(mode)
            step = 0
            slide = 0
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Palette.palette(for: mode).bg)
                    .frame(height: 74)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(HushTheme.hair, lineWidth: 1)
                    )
                Text(label)
                    .font(HushFont.reading(12, .regular))
                    .foregroundColor(HushTheme.muted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("firstRun-" + label)
    }

    private func advance() {
        if slide < Self.slides.count - 1 {
            slide += 1
        } else if let id = session.me?.id {
            FirstRun.markDone(id)
            session.firstRunDone = true
        }
    }
}
