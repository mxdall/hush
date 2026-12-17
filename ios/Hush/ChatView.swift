import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject var session: Session
    let peer: Friend

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var typing: Bool

    @State private var pickerFor: String?
    @State private var pickerOpens = 0
    @State private var pickerFrame: CGRect = .zero
    @State private var fingerX: CGFloat = 0
    @State private var bubbleFrames: [String: CGRect] = [:]

    @State private var showPhotos = false
    @State private var pickingFile = false
    @State private var photoItem: PhotosPickerItem?
    @State private var working = false
    @State private var editingMessage: Message?
    @State private var showStickers = false
    @State private var showPeerProfile = false
    @State private var chatSearch = false
    @State private var chatSearchText = ""
    @State private var forwarding: Message?
    @State private var showAttach = false
    @State private var bgPicker = false
    @StateObject private var recorder = VoiceRecorder()

    static let reactionEmoji = ["❤️", "😂", "👍", "😮", "😢", "🔥"]

    private enum Row: Identifiable {
        case day(Int, String)
        case message(Message, Bool)
        case seen(String)

        var id: String {
            switch self {
            case .day(let index, _):
                return "day-\(index)"
            case .message(let message, _):
                return message.id
            case .seen(let key):
                return key
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            threadBar
            thread
            if let editing = editingMessage {
                editBar(editing)
                    .accessibilityIdentifier("editBar")
            }
            if let reply = session.replyTo {
                replyBar(reply)
                    .accessibilityIdentifier("replyBar")
            }
            composer
        }
        .overlay(alignment: .top) {
            if Session.gestureLog {
                Text("picker opens: \(pickerOpens) reply: \(session.replyTo == nil ? "none" : "set")")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(HushTheme.panel))
                    .padding(.top, 6)
                    .accessibilityIdentifier("gestureLog")
            }
        }
        .overlay {
            reactionPicker
        }
        .sheet(item: $forwarding) { message in
            forwardSheet(message)
        }
        .sheet(isPresented: $chatSearch) {
            chatSearchSheet
        }
        .sheet(isPresented: $showPeerProfile) {
            PeerProfileSheet(profile: peer.profile,
                             status: session.statusLabel(peer.id),
                             statusKey: session.statusOf(peer.id),
                             owner: session.isOwner(peer.id))
        }
        .sheet(isPresented: $showStickers) {
            StickerSheet(stickers: session.stickers) { url in
                Task { await session.sendSticker(url, to: peer.id) }
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: peer.id) {
            await session.openChat(peer.id)
            await session.loadChatThemes()
            await session.pollChat(peer.id)
        }
        .sheet(isPresented: $bgPicker) {
            ChatBackgroundSheet(peer: peer.id)
                .environmentObject(session)
        }
        .onDisappear {
            session.closeChat()
        }
        .onChange(of: draft) { _ in
            session.pingTyping()
        }
        .onChange(of: session.replyTo?.id) { _ in
            if session.replyTo != nil { typing = true }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            handlePhoto(item)
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            handleFile(result)
        }
    }

    // MARK: - thread

    private var thread: some View {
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
                            if message.deleted_at != nil {
                                Text("Message deleted")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(HushTheme.muted2)
                                    .frame(maxWidth: .infinity, alignment: message.sender == session.me?.id ? .trailing : .leading)
                                    .padding(.top, gap ? 9 : 0)
                                    .id(message.id)
                            } else {
                            Bubble(
                                message: message,
                                mine: message.sender == session.me?.id,
                                myId: session.me?.id,
                                accent: peer.profile.accent,
                                quoted: message.reply_to.flatMap { id in
                                    session.chatMessages.first(where: { $0.id == id })
                                },
                                reactions: session.reactionRows(for: message),
                                owner: message.sender.map { session.isOwner($0) } ?? false,
                                onSlideStart: { slideStart(message.id) },
                                onSlideMove: { point in fingerX = point.x },
                                onSlideEnd: { point in slideEnd(message.id, at: point) },
                                onSwipeReply: { session.replyTo = message },
                                pending: session.pendingIds.contains(message.id)
                            )
                            .modifier(BubbleEffect(effect: message.attachment_meta?.effect, id: message.id))
                            .padding(.top, gap ? 9 : 0)
                            .contextMenu { bubbleMenu(message) }
                            .id(message.id)
                            if session.failedIds.contains(message.id) {
                                Text("Failed · tap to retry")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(HushTheme.danger)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .padding(.trailing, 10)
                                    .onTapGesture {
                                        Task { await session.retrySend(message.id) }
                                    }
                            }
                            }
                        case .seen(let key):
                            Text("Seen")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(HushTheme.muted2)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.trailing, 10)
                                .padding(.top, 3)
                                .id(key)
                        }
                    }
                    if session.peerTyping {
                        typingBubble
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            .background(chatBackground)
            .scrollDisabled(pickerFor != nil)
            .onPreferenceChange(BubbleFrameKey.self) { frames in
                bubbleFrames = frames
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
            .accessibilityIdentifier("threadBack")

            Button {
                showPeerProfile = true
            } label: {
                HStack(spacing: 10) {
            AvatarView(profile: peer.profile, size: 38)

            VStack(alignment: .leading, spacing: 1) {
                Text(peer.profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if session.streak(with: peer.id) >= 2 {
                        Text("\u{1F525} " + String(session.streak(with: peer.id)))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(session.streakCountedToday(with: peer.id) ? HushTheme.accent : HushTheme.muted2)
                        Text("·")
                            .foregroundColor(HushTheme.muted2)
                    }
                    /* The web's sub line is presence, not the handle: "online",
                       "last seen 5m ago", or nothing when they hide it. The
                       handle had nowhere to sit and was being cut to "@mari…",
                       and a cut handle is worse than no line. */
                    Text(peerStatusLine)
                        .foregroundColor(HushTheme.muted2)
                }
                .font(.system(size: 12))
                .lineLimit(1)
            }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("peerProfileButton")

            Spacer(minLength: 0)

            Button {
                Task { await session.startCall(peer: peer, video: false) }
            } label: {
                Image(systemName: "phone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }

            Button {
                Task { await session.startCall(peer: peer, video: true) }
            } label: {
                Image(systemName: "video")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }

            Button {
                bgPicker = true
            } label: {
                Image(systemName: "paintpalette")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }

            chatMenu
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    // MARK: - reaction picker, anchored to the bubble

    private var pillWidth: CGFloat {
        CGFloat(Self.reactionEmoji.count + 1) * 40 + 12
    }

    private var pillOriginX: CGFloat {
        let screen = UIScreen.main.bounds.width
        return min(max(pickerFrame.midX - pillWidth / 2, 8), screen - pillWidth - 8)
    }

    private var selectedIndex: Int? {
        let local = fingerX - pillOriginX - 6
        guard local >= 0 else { return nil }
        let index = Int(local / 40)
        return (0...Self.reactionEmoji.count).contains(index) ? index : nil
    }

    @ViewBuilder private var reactionPicker: some View {
        if pickerFor != nil {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<Self.reactionEmoji.count, id: \.self) { index in
                        Text(Self.reactionEmoji[index])
                            .font(.system(size: 22))
                            .frame(width: 40, height: 40)
                            .background(
                                Circle().fill(selectedIndex == index ? Color.white.opacity(0.16) : Color.clear)
                            )
                            .scaleEffect(selectedIndex == index ? 1.25 : 1)
                    }
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 16))
                        .foregroundColor(selectedIndex == Self.reactionEmoji.count ? HushTheme.text : HushTheme.muted)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle().fill(selectedIndex == Self.reactionEmoji.count ? Color.white.opacity(0.16) : Color.clear)
                        )
                        .scaleEffect(selectedIndex == Self.reactionEmoji.count ? 1.15 : 1)
                }
                .padding(6)
                .background(Capsule().fill(HushTheme.panel2.opacity(0.98)))
                .overlay(Capsule().stroke(HushTheme.line2, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.6), radius: 18, x: 0, y: 10)
                .frame(width: pillWidth)
                .position(
                    x: pillOriginX + pillWidth / 2,
                    y: max(pickerFrame.minY - 34, 80)
                )
                .animation(.easeOut(duration: 0.12), value: selectedIndex)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityIdentifier("reactionPicker")
        }
    }

    private func slideStart(_ id: String) {
        guard let frame = bubbleFrames[id] else { return }
        pickerOpens += 1
        pickerFrame = frame
        fingerX = frame.midX
        withAnimation(.easeOut(duration: 0.12)) {
            pickerFor = id
        }
    }

    private func slideEnd(_ id: String, at point: CGPoint) {
        fingerX = point.x
        if let index = selectedIndex {
            if index < Self.reactionEmoji.count {
                session.toggleReaction(id, emoji: Self.reactionEmoji[index])
            } else {
                session.replyTo = session.chatMessages.first(where: { $0.id == id })
            }
        }
        withAnimation(.easeOut(duration: 0.1)) {
            pickerFor = nil
        }
    }

    // MARK: - reply bar

    private func replyBar(_ message: Message) -> some View {
        HStack(spacing: 9) {
            Rectangle()
                .fill(HushColor.accent(peer.profile.accent, alpha: 0.7))
                .frame(width: 3, height: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(message.sender == session.me?.id ? "You" : peer.profile.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(snippet(message))
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                session.replyTo = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(HushTheme.muted)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(HushTheme.panel2))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(HushTheme.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    // MARK: - composer

    @ViewBuilder private var composer: some View {
        if recorder.recording {
            recordingBar
        } else {
            composerRow
        }
    }

    private var recordingBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(HushTheme.danger)
                .frame(width: 10, height: 10)

            Text(String(format: "%.1fs", recorder.elapsed))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(HushTheme.text)

            Text("Recording")
                .font(.system(size: 13))
                .foregroundColor(HushTheme.muted)

            Spacer(minLength: 0)

            Button {
                recorder.cancel()
            } label: {
                Text("Cancel")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Capsule().fill(HushTheme.panel2))
            }

            Button {
                if let (data, seconds) = recorder.stop() {
                    Task { await session.sendVoice(data, duration: seconds) }
                }
            } label: {
                Text("Send")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(HushColor.mix(peer.profile.accent, into: HushColor.base17, 0.34)))
                    .overlay(Capsule().stroke(HushColor.accent(peer.profile.accent, alpha: 0.52), lineWidth: 1))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(HushTheme.chrome)
        .overlay(alignment: .top) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    private var composerRow: some View {
        HStack(alignment: .bottom, spacing: 9) {
            Button {
                if working { return }
                showAttach = true
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(working ? HushTheme.muted2 : HushTheme.muted)
                    .frame(width: 44, height: 44)
                    .overlay(Circle().stroke(HushTheme.line2, lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("attachButton")

            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .onChange(of: draft) { value in
                    if !value.isEmpty { session.setTyping(to: peer.id) }
                }
                .font(.system(size: 16))
                .foregroundColor(HushTheme.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .frame(minHeight: 42)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(HushTheme.fill))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(typing ? HushTheme.accentLine : Color.clear, lineWidth: 1)
                )

            /* One action at a time, the way the web's composer works: a mic
               while the field is empty, the send arrow once there is something
               to send. Two bright discs side by side told the eye nothing about
               which one was live. */
            Button {
                if canSend {
                    send()
                    return
                }
                Task {
                    if recorder.recording { return }
                    let ok = await recorder.start()
                    if !ok { session.error = "Microphone access is needed for voice notes." }
                }
            } label: {
                Image(systemName: canSend ? "arrow.up" : "mic.fill")
                    .font(.system(size: 17, weight: canSend ? .heavy : .semibold))
                    .foregroundColor(HushTheme.accentInk)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(HushTheme.accentButton))
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: HushTheme.accent.opacity(0.35), radius: 14, x: 0, y: 6)
            }
            .buttonStyle(PressableStyle(scale: 0.94))
            .accessibilityIdentifier(canSend ? "sendMessage" : "micButton")
            .accessibilityLabel(canSend ? "Send" : "Record a voice note")
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .top) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
        .confirmationDialog("Send", isPresented: $showAttach, titleVisibility: .hidden) {
            Button("Photo") { showPhotos = true }
            Button("File") { pickingFile = true }
            Button("Sticker") { showStickers = true }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft
        draft = ""
        if let editing = editingMessage {
            editingMessage = nil
            Task { await session.editMessage(editing, body: text) }
            return
        }
        Task { await session.send(text, to: peer.id) }
    }

    // MARK: - message actions

    @ViewBuilder private func bubbleMenu(_ message: Message) -> some View {
        if message.sender == session.me?.id, (message.body ?? "").isEmpty == false {
            Button {
                editingMessage = message
                draft = message.body ?? ""
                typing = true
            } label: {
                Label("Edit", systemImage: "pencil")
            }
        }
        Button {
            forwarding = message
        } label: {
            Label("Forward", systemImage: "arrowshape.turn.up.right")
        }
        Button {
            Task { await session.toggleMark(message.id, kind: "pin") }
        } label: {
            Label(session.isMarked(message.id, "pin") ? "Unpin" : "Pin", systemImage: "pin")
        }
        Button {
            Task { await session.toggleMark(message.id, kind: "star") }
        } label: {
            Label(session.isMarked(message.id, "star") ? "Unstar" : "Star", systemImage: "star")
        }
        if message.sender == session.me?.id {
            Button(role: .destructive) {
                Task { await session.deleteMessage(message) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var chatMenu: some View {
        Menu {
            Button {
                chatSearchText = ""
                chatSearch = true
            } label: {
                Label("Search in this chat", systemImage: "magnifyingglass")
            }
            Menu("Disappearing messages") {
                Button("Off") { Task { await session.setPref(peer.id, fields: ["disappear_seconds": 0]) } }
                Button("1 hour") { Task { await session.setPref(peer.id, fields: ["disappear_seconds": 3600]) } }
                Button("24 hours") { Task { await session.setPref(peer.id, fields: ["disappear_seconds": 86400]) } }
                Button("7 days") { Task { await session.setPref(peer.id, fields: ["disappear_seconds": 604800]) } }
            }
            Menu("Effect for the next message") {
                Button("None") { session.effect = nil }
                Button("Slam") { session.effect = "slam" }
                Button("Loud") { session.effect = "loud" }
                Button("Gentle") { session.effect = "gentle" }
                Button("Confetti") { session.effect = "confetti" }
                Button("Invisible") { session.effect = "invisible" }
            }
            Button(session.isMuted(peer.id) ? "Unmute" : "Mute for 8 hours") {
                let next: Any = session.isMuted(peer.id) ? NSNull() : ISO8601DateFormatter().string(from: Date().addingTimeInterval(8 * 3600))
                Task { await session.setPref(peer.id, fields: ["muted_until": next]) }
            }
            Button(session.isArchived(peer.id) ? "Unarchive" : "Archive") {
                let next: Any = session.isArchived(peer.id) ? NSNull() : ISO8601DateFormatter().string(from: Date())
                Task { await session.setPref(peer.id, fields: ["archived_at": next]) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(HushTheme.text)
                .frame(width: 34, height: 34)
                .background(Circle().fill(HushTheme.panel))
                .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
        }
        .accessibilityIdentifier("chatMenu")
    }

    private var chatSearchHits: [Message] {
        let needle = chatSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle.isEmpty { return [] }
        return session.chatMessages.filter { !$0.id.hasPrefix("tmp-") && ($0.body ?? "").lowercased().contains(needle) }
    }

    private var chatSearchSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Search in this chat", text: $chatSearchText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.glass))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
                    .padding(14)
                List(chatSearchHits) { hit in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(hit.sender == session.me?.id ? "You" : peer.profile.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(HushTheme.muted2)
                        Text(hit.text)
                            .font(.system(size: 14.5))
                            .foregroundColor(HushTheme.text)
                            .lineLimit(2)
                    }
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .background(HushTheme.bg)
            .navigationTitle("Search")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { chatSearch = false }
                }
            }
        }
    }

    @ViewBuilder private func editBar(_ message: Message) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(HushColor.accent(peer.profile.accent, alpha: 0.9))
            Text("Editing message")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Spacer(minLength: 0)
            Button {
                editingMessage = nil
                draft = ""
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(HushTheme.muted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(HushTheme.panel)
    }

    private func forwardSheet(_ message: Message) -> some View {
        NavigationStack {
            List(session.friends) { friend in
                Button {
                    forwarding = nil
                    Task { await session.forward(message, to: friend.id) }
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(profile: friend.profile, size: 32)
                        Text(friend.profile.name)
                            .foregroundColor(HushTheme.text)
                    }
                }
            }
            .navigationTitle("Forward to")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { forwarding = nil }
                }
            }
        }
    }

    // MARK: - attachments

    private func handlePhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        working = true
        Task { @MainActor in
            defer {
                working = false
                photoItem = nil
            }
            guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
            let (data, type) = MediaPrep.compress(raw)
            await session.sendPhoto(data, contentType: type)
        }
    }

    private func handleFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        guard let (data, type, name) = MediaPrep.read(url) else {
            Task { @MainActor in session.error = "Could not read that file." }
            return
        }
        guard data.count <= 12 * 1024 * 1024 else {
            Task { @MainActor in session.error = "That file is too big." }
            return
        }
        Task { @MainActor in
            working = true
            defer { working = false }
            await session.sendFile(data, contentType: type, name: name)
        }
    }

    // MARK: - rows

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

        if let last = session.chatMessages.last, last.sender == session.me?.id, last.seen_at != nil {
            out.append(.seen("seen-\(last.id)"))
        }
        return out
    }

    @ViewBuilder private var chatBackground: some View {
        if let theme = session.chatThemes[peer.id], !theme.isEmpty {
            if theme.hasPrefix("img:"), let url = URL(string: String(theme.dropFirst(4))) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            } else {
                ChatBackgroundView(name: theme)
            }
        } else {
            Color.clear
        }
    }

    /// The web's sub line, word for word: "online" while they are within the
    /// ninety seconds that count as being here, otherwise "last seen 5m ago",
    /// and nothing at all when there is no row or they hide it.
    private var peerStatusLine: String {
        if session.statusOf(peer.id) != "offline" { return "online" }
        return session.lastSeenLine(peer.id).lowercased()
    }

    private var typingBubble: some View {
        HStack {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(HushTheme.muted)
                        .frame(width: 6, height: 6)
                        .modifier(TypingDot(delay: Double(index) * 0.15))
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .background(BubbleShape(radius: 19, tail: .bottomLeft).fill(HushTheme.panel2))
            .overlay(BubbleShape(radius: 19, tail: .bottomLeft).stroke(HushTheme.line, lineWidth: 1))
            Spacer(minLength: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id("typing")
    }

    private func snippet(_ message: Message) -> String {
        switch message.attachment_type {
        case "image": return "Photo"
        case "video": return "Video"
        case "audio": return "Voice note"
        case "file": return "File"
        default:
            let body = (message.body ?? "").replacingOccurrences(of: "\n", with: " ")
            return String(body.prefix(70))
        }
    }
}

struct BubbleFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The effect the sender chose, played on the bubble itself when it arrives.
/// It rides on attachment_meta.effect, so the same row draws the same effect on
/// every platform. Invisible ink arrives blurred and clears when tapped.
struct BubbleEffect: ViewModifier {
    let effect: String?
    let id: String
    @State private var arrived = false
    @State private var revealed = false

    private var scale: CGFloat {
        guard !arrived else { return 1 }
        switch effect {
        case "slam": return 0.62
        case "loud": return 0.82
        case "confetti": return 0.72
        default: return 0.985
        }
    }

    private var rotation: Double {
        guard !arrived else { return 0 }
        return effect == "loud" ? -2 : 0
    }

    private var fade: Double {
        guard !arrived else { return 1 }
        switch effect {
        case "gentle", "slam": return 0.2
        case nil: return 0
        default: return 1
        }
    }

    private var offsetY: CGFloat {
        guard !arrived else { return 0 }
        switch effect {
        case "gentle": return 10
        case nil: return 6
        default: return 0
        }
    }

    private var animation: Animation {
        switch effect {
        case "slam": return .spring(response: 0.32, dampingFraction: 0.55)
        case "loud": return .easeInOut(duration: 0.6)
        case "gentle": return .easeOut(duration: 1.0)
        case "confetti": return .easeOut(duration: 0.7)
        default: return .easeOut(duration: 0.22)
        }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(rotation))
            .opacity(fade)
            .offset(y: offsetY)
            .blur(radius: effect == "invisible" && !revealed ? 7 : 0)
            .onTapGesture {
                guard effect == "invisible", !revealed else { return }
                withAnimation(.easeOut(duration: 0.18)) { revealed = true }
            }
            .onAppear {
                guard effect != "invisible" else { return }
                withAnimation(animation) { arrived = true }
            }
    }
}

struct Bubble: View {
    let message: Message
    let mine: Bool
    let myId: String?
    let accent: String?
    let quoted: Message?
    let reactions: [ReactionChip]
    var owner: Bool = false
    let onSlideStart: () -> Void
    let onSlideMove: (CGPoint) -> Void
    let onSlideEnd: (CGPoint) -> Void
    let onSwipeReply: () -> Void
    var pending: Bool = false

    @State private var holdTask: Task<Void, Never>?
    @State private var pressOrigin: CGPoint?
    @State private var pickerUp = false

    /// One recogniser for the press, the slide and the swipe.
    ///
    /// The old version used LongPressGesture with maximumDistance, which does
    /// not fail when the enclosing scroll view pans - scrolling opened the
    /// picker. This measures the distance from the first touch point itself and
    /// cancels the hold the moment the finger travels past 14pt, so a scroll or
    /// a swipe can never open it, and a still finger for 0.55s always does.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if pressOrigin == nil {
                    pressOrigin = value.startLocation
                    beginHold()
                }
                let moved = hypot(value.translation.width, value.translation.height)
                if pickerUp {
                    onSlideMove(value.location)
                } else if moved > 14 {
                    cancelHold()
                }
            }
            .onEnded { value in
                cancelHold()
                if pickerUp {
                    onSlideEnd(value.location)
                }
                pressOrigin = nil
                pickerUp = false
            }
    }

    /// The swipe keeps its own recogniser, exactly as it was when it worked.
    /// It only cancels the hold through the 14pt check above, and it never
    /// fires while the picker is up.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard !pickerUp else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if dx > 64, abs(dy) < abs(dx) * 0.6 {
                    onSwipeReply()
                }
            }
    }

    private func beginHold() {
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            pickerUp = true
            onSlideStart()
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
    }

    private var text: String {
        (message.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasMedia: Bool {
        message.attachment_type != nil
    }

    private var mediaURL: URL? {
        guard let raw = message.attachment_url, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    /* the chosen treatment: outline in, solid out. Mine is the page's text
       colour as a solid with an accent edge; theirs is the page itself inside
       a hairline. Colour stays on the edge, which is the only place it means
       anything here. */
    private var borderColor: Color {
        if owner { return Color(hex: 0xE01B24).opacity(0.6) }
        return mine ? HushTheme.accentLine : HushTheme.hair
    }

    private var bubbleFill: Color {
        mine ? HushTheme.text : Color.clear
    }

    private var bubbleInk: Color {
        mine ? HushTheme.inv : HushTheme.text
    }

    private var shape: BubbleShape {
        BubbleShape(radius: HushTheme.rBub, tail: mine ? .bottomRight : .bottomLeft)
    }

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 44) }

            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                content
                    .background(shape.fill(bubbleFill))
                    .overlay(shape.stroke(borderColor, lineWidth: 1))
                    .contentShape(shape)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: BubbleFrameKey.self,
                                value: [message.id: geo.frame(in: .global)]
                            )
                        }
                    )
                    .simultaneousGesture(pressGesture)
                    .simultaneousGesture(swipeGesture)

                if !reactions.isEmpty {
                    chipStrip
                }

                Text(HushDate.clock(message.created_at))
                    .font(.system(size: 10.5))
                    .foregroundColor(HushTheme.muted2)
                    .padding(.horizontal, 4)

                if pending {
                    Text("Waiting to send")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundColor(HushTheme.muted2)
                        .padding(.horizontal, 4)
                }
            }

            if !mine { Spacer(minLength: 44) }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private var bubbleText: Text {
        if owner {
            return Text("👑 ").font(.system(size: 11)) + Text(text).font(.system(size: 15))
        }
        return Text(text).font(.system(size: 15))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let quoted = quoted {
                quote(quoted)
            }
            if hasMedia {
                media
            }
            if !text.isEmpty {
                bubbleText
                    .lineSpacing(3)
                    .foregroundColor(bubbleInk)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, hasMedia ? 8 : 14)
                    .padding(.vertical, hasMedia ? 2 : 9)
            }
        }
        .padding(hasMedia ? 5 : 0)
    }

    @ViewBuilder private var media: some View {
        if message.attachment_type == "audio" {
            VoiceBubble(url: mediaURL, seconds: message.attachment_meta?.duration, tint: accent)
        } else if let url = mediaURL {
            if message.attachment_type == "image", message.attachment_meta?.sticker == true {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        placeholder("sticker")
                    }
                }
                .frame(width: 150, height: 150)
            } else if message.attachment_type == "image" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder("photo")
                    }
                }
                .frame(width: 230, height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            } else if message.attachment_type == "video" {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(HushTheme.accentDeep)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(HushTheme.accentButton))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Video")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                            Text("Tap to play")
                                .font(.system(size: 11.5))
                                .foregroundColor(HushTheme.muted)
                        }
                    }
                    .padding(6)
                }
            } else if message.attachment_type == "file" {
                Link(destination: url) {
                    HStack(spacing: 9) {
                        Text("📄").font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(message.attachment_meta?.name ?? "File")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HushTheme.text)
                                .lineLimit(1)
                            Text(fileSize(message.attachment_meta?.size))
                                .font(.system(size: 11.5))
                                .foregroundColor(HushTheme.muted)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                }
            } else {
                Link(destination: url) {
                    Text("🎥 Video")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                }
            }
        }
    }

    private func placeholder(_ icon: String) -> some View {
        ZStack {
            HushTheme.panel
            Image(systemName: icon)
                .font(.system(size: 26))
                .foregroundColor(HushTheme.muted2)
        }
    }

    private func quote(_ quoted: Message) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if quoted.sender == myId {
                Text("You")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HushTheme.text)
            }
            Text(quoteSnippet(quoted))
                .font(.system(size: 12))
                .foregroundColor(HushTheme.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(HushColor.accent(accent, alpha: 0.7))
                .frame(width: 3)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        }
        .padding(.horizontal, hasMedia ? 1 : 2)
        .padding(.top, hasMedia ? 1 : 2)
    }

    private func quoteSnippet(_ message: Message) -> String {
        switch message.attachment_type {
        case "image": return "Photo"
        case "video": return "Video"
        case "audio": return "Voice note"
        case "file": return "File"
        default:
            let body = (message.body ?? "").replacingOccurrences(of: "\n", with: " ")
            return String(body.prefix(70))
        }
    }

    private func fileSize(_ bytes: Int?) -> String {
        guard let bytes, bytes > 0 else { return "File" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", max(kb, 1)) }
        return String(format: "%.1f MB", kb / 1024)
    }

    private var chipStrip: some View {
        HStack(spacing: 5) {
            ForEach(reactions) { item in
                HStack(spacing: 4) {
                    Text(item.emoji)
                        .font(.system(size: 12.5))
                    if item.count > 1 {
                        Text("\(item.count)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(HushTheme.muted)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(item.mine ? HushColor.accent(accent, alpha: 0.26) : Color.white.opacity(0.07))
                )
                .overlay(
                    Capsule().stroke(item.mine ? HushColor.accent(accent, alpha: 0.58) : HushTheme.line2, lineWidth: 1)
                )
            }
        }
    }
}

private struct TypingDot: ViewModifier {
    let delay: Double
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .offset(y: up ? -3 : 0)
            .opacity(up ? 1 : 0.35)
            .animation(.easeInOut(duration: 0.6).repeatForever().delay(delay), value: up)
            .onAppear { up = true }
    }
}
