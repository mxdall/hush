import SwiftUI

struct AvatarView: View {
    let profile: Profile
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hexString: profile.accent) ?? HushTheme.panel2)
                .frame(width: size, height: size)
                .overlay(
                    Circle().stroke(HushTheme.line2, lineWidth: 1)
                )
            Text(profile.emoji)
                .font(.system(size: size * 0.44))
        }
    }
}
