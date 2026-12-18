#if DEBUG
import SwiftUI

/// The owner badge, drawn on its own so the harness can photograph it without
/// going anywhere near the owner's account.
///
/// Debug builds only, by compile condition rather than by launch argument: a
/// Release build has no such screen compiled into it at all, so the IPA that
/// ships cannot be made to show one. The simulator shot build is Debug and the
/// device build is Release, which is exactly the split this needs.
///
/// Two locks, because the condition alone is a promise about a build setting:
/// the type only exists when DEBUG is defined, and even then `showing` is false
/// on a real device, so no launch argument can open it off the simulator.
///
/// Launched with -hushBadgeShot, and with -hushBadgeShotLight for the light
/// theme. Both are inert in normal use.
struct HarnessBadge: View {
    static var showing: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-hushBadgeShot")
        #else
        return false
        #endif
    }

    static var light: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-hushBadgeShotLight")
        #else
        return false
        #endif
    }

    init() {
        HushTheme.palette = Palette.named(HarnessBadge.light ? "daylight" : "void")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("the owner badge, drawn on its own")
                .font(HushFont.reading(9, .medium))
                .tracking(2.16)
                .foregroundColor(HushTheme.muted2)
                .accessibilityIdentifier("badgeScreen")

            /* in a chat row, at the row's name size, last in the line */
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("omaar")
                    .font(HushFont.reading(15, .medium))
                    .tracking(-0.075)
                    .foregroundColor(HushTheme.text)
                OwnerBadge()
                Spacer(minLength: 0)
            }

            /* and beside a name at the profile's size */
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("omaar")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.6)
                    .foregroundColor(HushTheme.text)
                OwnerBadge()
                Spacer(minLength: 0)
            }

            /* the same name with no badge, which is what a member draws */
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("mariam")
                    .font(HushFont.reading(15, .medium))
                    .tracking(-0.075)
                    .foregroundColor(HushTheme.text)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)
        }
        .padding(HushTheme.padList)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HushTheme.bg.ignoresSafeArea())
    }
}
#endif
