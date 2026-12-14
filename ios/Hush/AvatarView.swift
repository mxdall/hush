import SwiftUI

struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 46
    var status: String? = nil
    var ring: String? = nil

    var body: some View {
        ZStack {
            Circle()
                .fill(HushColor.mix(profile.accent, into: HushColor.base15, 0.26))
                .frame(width: size, height: size)
                .overlay(
                    Circle().stroke(HushColor.accent(profile.accent, alpha: 0.42), lineWidth: 1)
                )
            if let raw = profile.avatar_url, !raw.isEmpty, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Text(profile.emoji)
                            .font(.system(size: size * 0.48))
                    }
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
            } else {
                Text(profile.emoji)
                    .font(.system(size: size * 0.48))
            }
        }
        .frame(width: size, height: size)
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

    static func dotColor(_ status: String) -> Color {
        switch status {
        case "online": return HushTheme.online
        case "away": return HushTheme.accent
        case "dnd": return Color(hex: 0xFF5C5C)
        default: return HushTheme.offline
        }
    }
}
