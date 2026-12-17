import SwiftUI

/// The avatar is a real box: a fixed size, the picture clipped to it and
/// scaled to fill, and the letter drawn underneath so a broken or missing
/// picture still shows a person instead of an empty disc. The box is neutral;
/// colour on an avatar comes from the ring, which means something (an unseen
/// story), not from decoration.
struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 44
    var status: String? = nil
    var ring: String? = nil

    /// The web's six avatar tones, in its order. The disc is the person's
    /// colour and their initial, hashed from the account id exactly the way the
    /// web does it, so the same person is the same colour on both. It is never
    /// an emoji and never a stock face.
    static let tones: [(bg: UInt32, ink: UInt32)] = [
        (0x4CD6FF, 0x04161C),
        (0x8B5CF6, 0xFFFFFF),
        (0xFF6BA8, 0x2A0410),
        (0xFFB84D, 0x2A1A00),
        (0x2DD4BF, 0x00201C),
        (0x5B8CFF, 0x03102E)
    ]

    /// h = (h * 31 + charCode) >>> 0, then h % 6, which is the web's toneFor().
    static func toneIndex(_ key: String) -> Int {
        var h: UInt32 = 0
        for scalar in key.unicodeScalars {
            h = h &* 31 &+ UInt32(scalar.value)
        }
        return Int(h % UInt32(tones.count))
    }

    private var tone: (bg: Color, ink: Color) {
        let t = AvatarView.tones[AvatarView.toneIndex(profile.id)]
        return (Color(hex: t.bg), Color(hex: t.ink))
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(tone.bg)
            Text(initials)
                .font(.system(size: size * 0.32, weight: .medium))
                .foregroundColor(tone.ink)

            if let raw = profile.avatar_url, !raw.isEmpty, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if let ring {
                switch ring {
                case "glow":
                    Circle()
                        .stroke(HushColor.accent(profile.accent, alpha: 1), lineWidth: 2)
                        .shadow(color: HushColor.accent(profile.accent, alpha: 0.8), radius: 8)
                case "dash":
                    Circle()
                        .stroke(HushColor.accent(profile.accent, alpha: 1), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .padding(-3)
                case "thick":
                    Circle()
                        .stroke(HushColor.accent(profile.accent, alpha: 1), lineWidth: 4)
                case "double":
                    ZStack {
                        Circle().stroke(HushColor.accent(profile.accent, alpha: 1), lineWidth: 2)
                        Circle().stroke(Color.white.opacity(0.3), lineWidth: 2).padding(-4)
                    }
                default:
                    EmptyView()
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let status {
                Circle()
                    .fill(AvatarView.dotColor(status))
                    .frame(width: max(size * 0.26, 9), height: max(size * 0.26, 9))
                    .overlay(Circle().stroke(HushTheme.dotRing, lineWidth: 2))
            }
        }
    }

    private var initials: String {
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = name.first else { return "?" }
        return String(first).uppercased()
    }

    static func dotColor(_ status: String) -> Color {
        switch status {
        case "online": return HushTheme.online
        case "away": return HushTheme.accent
        case "dnd": return Color(hex: 0xFF5C5C)
        default: return HushTheme.offline
        }
    }
}
