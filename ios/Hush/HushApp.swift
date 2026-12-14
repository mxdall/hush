import SwiftUI

@main
struct HushApp: App {
    @StateObject private var session = Session()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
                .tint(HushTheme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            switch session.phase {
            case .booting:
                SplashView()
            case .signedOut:
                SignInView()
            case .signedIn:
                NavigationStack {
                    if Session.demoChat, let first = session.friends.first {
                        ChatView(peer: first)
                    } else {
                        ChatListView()
                    }
                }
            }
        }
        .task { await session.boot() }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: 0) {
            Text("HUSH")
                .font(.system(size: 14, weight: .semibold))
                .tracking(7)
                .foregroundColor(HushTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HushTheme.bg)
    }
}
