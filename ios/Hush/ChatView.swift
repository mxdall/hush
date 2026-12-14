import SwiftUI

struct ChatView: View {
    @EnvironmentObject var session: Session
    let peer: Friend

    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(session.chatMessages) { message in
                            Bubble(message: message, mine: message.sender == session.me?.id)
                                .id(message.id)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .onAppear {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: session.chatMessages.count) { _ in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }

            composer
        }
        .background(HushTheme.bg)
        .navigationTitle(peer.profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(HushTheme.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: peer.id) {
            await session.openChat(peer.id)
            await session.pollChat(peer.id)
        }
        .onDisappear {
            session.closeChat()
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .font(.system(size: 15.5))
                .foregroundColor(HushTheme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(HushTheme.panel2))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

            Button {
                let text = draft
                draft = ""
                Task { await session.send(text, to: peer.id) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(HushTheme.bg)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(canSend ? HushTheme.accent : HushTheme.panel2))
            }
            .disabled(!canSend)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(HushTheme.bg2)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(HushTheme.line)
                .frame(height: 1)
        }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct Bubble: View {
    let message: Message
    let mine: Bool

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 44) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                Text(message.text)
                    .font(.system(size: 15.5))
                    .foregroundColor(HushTheme.text)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(mine ? Color(hex: 0x3A2C1D) : HushTheme.panel2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(mine ? HushTheme.accent.opacity(0.35) : HushTheme.line, lineWidth: 1)
                    )
                Text(HushDate.clock(message.created_at))
                    .font(.system(size: 10.5))
                    .foregroundColor(HushTheme.muted2)
                    .padding(.horizontal, 4)
            }
            if !mine { Spacer(minLength: 44) }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}
