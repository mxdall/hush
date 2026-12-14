import SwiftUI

struct ChatView: View {
    @EnvironmentObject var session: Session
    let peer: Friend

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var typing: Bool

    private enum Row: Identifiable {
        case day(Int, String)
        case message(Message, Bool)

        var id: String {
            switch self {
            case .day(let index, _):
                return "day-\(index)"
            case .message(let message, _):
                return message.id
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            threadBar

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(rows) { row in
                            switch row {
                            case .day(_, let label):
                                Text(label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .tracking(0.7)
                                    .foregroundColor(HushTheme.muted2)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 14)
                                    .padding(.bottom, 8)
                            case .message(let message, let gap):
                                Bubble(
                                    message: message,
                                    mine: message.sender == session.me?.id,
                                    accent: peer.profile.accent
                                )
                                .padding(.top, gap ? 9 : 0)
                                .id(message.id)
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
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
        .background(HushTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: peer.id) {
            await session.openChat(peer.id)
            await session.pollChat(peer.id)
        }
        .onDisappear {
            session.closeChat()
        }
    }

    private var threadBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }

            AvatarView(profile: peer.profile, size: 38)

            VStack(alignment: .leading, spacing: 1) {
                Text(peer.profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                Text(peer.profile.handle)
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 9) {
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .font(.system(size: 16))
                .foregroundColor(HushTheme.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .frame(minHeight: 42)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(HushTheme.panel))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(typing ? Color.white.opacity(0.24) : HushTheme.line, lineWidth: 1)
                )

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(HushColor.mix(peer.profile.accent, into: HushColor.base17, 0.34)))
                    .overlay(Circle().stroke(HushColor.accent(peer.profile.accent, alpha: 0.52), lineWidth: 1))
            }
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .top) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft
        draft = ""
        Task { await session.send(text, to: peer.id) }
    }

    private var rows: [Row] {
        var out: [Row] = []
        var lastDay = ""
        var lastSender = ""
        var lastTime = Date(timeIntervalSince1970: 0)
        for message in session.chatMessages {
            let day = HushDate.dayLabel(message.created_at)
            if day != lastDay {
                out.append(.day(out.count, day))
                lastDay = day
                lastSender = ""
            }
            let time = HushDate.parse(message.created_at) ?? Date(timeIntervalSince1970: 0)
            let sender = message.sender ?? ""
            let gap = sender != lastSender || time.timeIntervalSince(lastTime) > 300
            out.append(.message(message, gap))
            lastSender = sender
            lastTime = time
        }
        return out
    }
}

struct Bubble: View {
    let message: Message
    let mine: Bool
    let accent: String?

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 44) }

            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                Text(message.text)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundColor(HushTheme.text)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        BubbleShape(radius: 19, tail: mine ? .bottomRight : .bottomLeft)
                            .fill(mine ? HushColor.mix(accent, into: HushColor.base17, 0.30) : HushTheme.panel2)
                    )
                    .overlay(
                        BubbleShape(radius: 19, tail: mine ? .bottomRight : .bottomLeft)
                            .stroke(mine ? HushColor.accent(accent, alpha: 0.44) : HushTheme.line, lineWidth: 1)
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
