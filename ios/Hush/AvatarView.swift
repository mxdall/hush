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

    var body: some View {
        ZStack {
            Circle()
                .fill(HushTheme.fill)
            Text(profile.emoji.isEmpty ? initials : profile.emoji)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundColor(HushTheme.muted)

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
