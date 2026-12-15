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
                .task { await UpdateCheck.shared.check() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @StateObject private var demoCall = CallController()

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
                    if Session.demoUpdates {
                        UpdateSheet()
                            .environmentObject(UpdateCheck.shared)
                    } else if Session.demoCall {
                        CallView(call: demoCall)
                    } else if Session.demoChat, let first = session.friends.first {
                        ChatView(peer: first)
                    } else {
                        ChatListView()
                    }
                }
            }
        }
        .task {
            await session.boot()
            if Session.demoCall {
                demoCall.kind = "audio"
                demoCall.peerName = "QA One"
                demoCall.peerEmoji = "🎧"
                demoCall.seconds = 42
                demoCall.state = .live
            }
        }
        .fullScreenCover(isPresented: $session.callPresented) {
            CallView(call: session.callController)
                .environmentObject(session)
        }
        .fullScreenCover(item: $session.activeGroupCall) { row in
            GroupCallView(call: row)
                .environmentObject(session)
        }
        .sheet(item: $session.incomingGroupCall) { row in
            IncomingGroupCallSheet(
                title: session.groupNameFor(row.group_id),
                who: session.profileFor(row.started_by).name,
                kind: row.kind ?? "audio",
                onJoin: { Task { await session.joinGroupCall(row) } },
                onDecline: { Task { await session.declineGroupCall(row) } }
            )
            .environmentObject(session)
            .presentationDetents([.height(360)])
        }
        .overlay(alignment: .bottom) {
            if session.callOpen, session.callMinimized, session.phase == .signedIn {
                MiniCallBar(call: session.callController) {
                    session.restoreCall()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 84)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $session.incomingCall) { row in
            IncomingCallSheet(
                call: session.callController,
                onAccept: { Task { await session.acceptIncomingCall() } },
                onDecline: { Task { await session.declineIncomingCall() } }
            )
            .environmentObject(session)
            .presentationDetents([.height(360)])
        }
        .onChange(of: session.incomingCall?.id) { _ in
            if let row = session.incomingCall {
                session.callController.kind = row.kind ?? "audio"
                session.callController.peerName = session.profileFor(row.caller).name
                session.callController.peerEmoji = session.profileFor(row.caller).emoji
            }
        }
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
