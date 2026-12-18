import SwiftUI

@main
struct HushApp: App {
    @StateObject private var session = Session()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .tint(HushTheme.accent)
                .task {
                    print("[fonts] " + HushFont.probe())
                    await UpdateCheck.shared.check()
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @StateObject private var demoCall = CallController()

    private var preferredScheme: ColorScheme {
        #if DEBUG
        if HarnessBadge.showing { return HarnessBadge.light ? .light : .dark }
        if HarnessCrop.showing { return HarnessCrop.light ? .light : .dark }
        #endif
        return Palette.isLight(session.appTheme) ? .light : .dark
    }

    @ViewBuilder private var phases: some View {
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
                } else if !session.firstRunDone {
                    FirstRunView()
                        .environmentObject(session)
                } else {
                    ChatListView()
                }
            }
        }
    }

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            #if DEBUG
            /* the badge photographed on its own: debug builds only, by compile
               condition, so nothing in a shipped IPA can reach it */
            if HarnessBadge.showing {
                HarnessBadge()
            } else if HarnessCrop.showing {
                HarnessCrop()
            } else {
                phases
            }
            #else
            phases
            #endif
        }
        .preferredColorScheme(preferredScheme)
        .overlay {
            if session.waveShowing {
                WaveBand()
                    .transition(.opacity)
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


/// The full-screen band the web shows for a few seconds when the owner waves.
/// Same words, drawn here rather than loaded from anywhere.
struct WaveBand: View {
    @State private var on = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            HStack(spacing: 10) {
                Text("\u{1F451}").font(.system(size: 22))
                Text("THE OWNER IS HERE")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(.white)
                    .kerning(1.2)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(HushTheme.accent.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.accent.opacity(0.7), lineWidth: 1))
            .scaleEffect(on ? 1 : 0.92)
            .opacity(on ? 1 : 0)
        }
        .accessibilityIdentifier("waveBand")
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { on = true }
        }
    }
}
