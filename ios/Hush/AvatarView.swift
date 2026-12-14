import SwiftUI

struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 46
    var status: String? = nil

    var body: some View {
        ZStack {
            Circle()
                .fill(HushColor.mix(profile.accent, into: HushColor.base15, 0.26))
                .frame(width: size, height: size)
                .overlay(
                    Circle().stroke(HushColor.accent(profile.accent, alpha: 0.42), lineWidth: 1)
                )
            Text(profile.emoji)
                .font(.system(size: size * 0.48))
        }
        .frame(width: size, height: size)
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
