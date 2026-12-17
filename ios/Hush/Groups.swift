import SwiftUI

struct CreateGroupSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var picked: Set<String> = []
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("NAME")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)

                    TextField("Group name", text: $name)
                        .font(.system(size: 16))
                        .foregroundColor(HushTheme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                    Text("MEMBERS")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                        .padding(.top, 4)

                    if session.friends.isEmpty {
                        Text("Add a friend first, then you can put people in a group.")
                            .font(.system(size: 13))
                            .foregroundColor(HushTheme.muted2)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(session.friends) { friend in
                                Button {
                                    if picked.contains(friend.id) {
                                        picked.remove(friend.id)
                                    } else {
                                        picked.insert(friend.id)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        AvatarView(profile: friend.profile, size: 34)
                                        Text(friend.profile.name)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundColor(HushTheme.text)
                                        Spacer(minLength: 0)
                                        Image(systemName: picked.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 18))
                                            .foregroundColor(picked.contains(friend.id) ? HushTheme.accent : HushTheme.muted2)
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(HushTheme.muted)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "Creating…" : "Create") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !picked.isEmpty else { return }
                        working = true
                        Task { @MainActor in
                            _ = await session.createGroup(name: String(trimmed.prefix(32)), members: Array(picked))
                            working = false
                            dismiss()
                        }
                    }
                    .foregroundColor(HushTheme.accent)
                    .disabled(working || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || picked.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
    }
}

struct GroupChatView: View {
    @EnvironmentObject var session: Session
    let group: Group

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var infoOpen = false
    @State private var showStickers = false
    @FocusState private var typing: Bool

    private var members: [String] {
        session.groupMembers[group.id] ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(session.groupMessages) { message in
                            groupBubble(message)
                                .id(message.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: session.groupMessages.count) { _ in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }

            composer
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: group.id) {
            await session.openGroup(group.id)
            await session.pollGroup(group.id)
        }
        .sheet(isPresented: $infoOpen) {
            GroupInfoSheet(group: group)
                .environmentObject(session)
        }
    }

    private var header: some View {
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
            .accessibilityIdentifier("groupBack")

            Text(group.emoji)
                .font(.system(size: 20))
                .frame(width: 38, height: 38)
                .background(Circle().fill(HushTheme.panel2))
                .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 1) {
                Text(group.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                Text("\(members.count) member\(members.count == 1 ? "" : "s")")
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)
            }

            Spacer(minLength: 0)

            Button {
                Task { await session.startGroupCall(group, video: false) }
            } label: {
                Image(systemName: "phone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
            .accessibilityIdentifier("groupCallAudio")

            Button {
                Task { await session.startGroupCall(group, video: true) }
            } label: {
                Image(systemName: "video")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
            .accessibilityIdentifier("groupCallVideo")

            Button {
                infoOpen = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
    }

    private func groupBubble(_ message: GroupMessage) -> some View {
        let mine = message.sender == session.me?.id
        let sender = session.profileFor(message.sender)
        return HStack(spacing: 0) {
            if mine { Spacer(minLength: 44) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if !mine {
                    Text(sender.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(HushColor.accent(sender.accent, alpha: 1))
                        .padding(.horizontal, 6)
                }
                Text(message.text)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        BubbleShape(radius: 19, tail: mine ? .bottomRight : .bottomLeft)
                            .fill(mine ? HushColor.mix(sender.accent, into: HushColor.base17, 0.30) : HushTheme.panel2)
                    )
                    .overlay(
                        BubbleShape(radius: 19, tail: mine ? .bottomRight : .bottomLeft)
                            .stroke(mine ? HushColor.accent(sender.accent, alpha: 0.44) : HushTheme.line, lineWidth: 1)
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

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 9) {
            Button {
                showStickers = true
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(HushTheme.glass))
                    .overlay(Circle().stroke(HushTheme.glassStroke, lineWidth: 1))
            }
            .accessibilityIdentifier("groupStickerButton")

            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .font(.system(size: 16))
                .foregroundColor(HushTheme.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .frame(minHeight: 42)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(HushTheme.glass))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(typing ? Color.white.opacity(0.20) : HushTheme.glassStroke, lineWidth: 1)
                )

            Button {
                let text = draft
                draft = ""
                Task { await session.sendGroup(text, to: group.id) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(HushTheme.accentDeep)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(HushTheme.accentButton))
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(HushTheme.chrome)
        .overlay(alignment: .top) {
            Rectangle().fill(HushTheme.line).frame(height: 1)
        }
        .sheet(isPresented: $showStickers) {
            StickerSheet(stickers: session.stickers) { url in
                Task { await session.sendSticker(url, toGroup: group.id) }
            }
        }
    }
}

struct GroupInfoSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    let group: Group

    private var members: [String] {
        session.groupMembers[group.id] ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(group.emoji)
                        .font(.system(size: 34))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)

                    Text(group.name)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(HushTheme.text)
                        .frame(maxWidth: .infinity)

                    Text("\(members.count) member\(members.count == 1 ? "" : "s")")
                        .font(.system(size: 13))
                        .foregroundColor(HushTheme.muted)
                        .frame(maxWidth: .infinity)

                    VStack(spacing: 2) {
                        ForEach(members, id: \.self) { uid in
                            let profile = session.profileFor(uid)
                            HStack(spacing: 10) {
                                AvatarView(profile: profile, size: 34)
                                Text(profile.name)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(HushTheme.text)
                                if session.isOwner(uid) {
                                    Text("owner")
                                        .font(.system(size: 8.5, weight: .heavy))
                                        .tracking(0.6)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(Color(hex: 0xE01B24))
                                        )
                                }
                                Spacer(minLength: 0)
                                if uid == session.me?.id {
                                    Text("You")
                                        .font(.system(size: 12))
                                        .foregroundColor(HushTheme.muted2)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    .padding(.top, 8)

                    Button {
                        Task { @MainActor in
                            await session.leaveGroup(group.id)
                            dismiss()
                        }
                    } label: {
                        Text("Leave group")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HushTheme.danger)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.panel))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                    }
                    .padding(.top, 18)
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Group info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
