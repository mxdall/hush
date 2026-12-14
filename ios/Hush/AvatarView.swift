import SwiftUI

struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 46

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
    }
}
