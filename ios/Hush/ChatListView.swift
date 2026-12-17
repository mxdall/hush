import SwiftUI

struct ChatListView: View {
    @EnvironmentObject var session: Session

    @State private var tab: Tab = .chats
    @State private var searchOn = false
    @State private var query = ""
    @State private var showArchived = false
    @State private var profileOf: Friend? = nil
    @State private var groupsNotice = false
    @State private var settingsOpen = false
    @State private var newGroupOpen = false

    /// Screenshot harness: -hushTab=friends|you|videos opens straight on that tab.
    init() {
        let args = ProcessInfo.processInfo.arguments
        if let raw = args.first(where: { $0.hasPrefix("-hushTab=") })?.split(separator: "=").last {
            switch String(raw) {
            case "friends": _tab = State(initialValue: .friends)
            case "you": _tab = State(initialValue: .you)
            case "videos", "feed": _tab = State(initialValue: .videos)
            default: break
            }
        }
    }

    /// The owner's announcement and any notice addressed to me. Both were on
    /// the web only: the apps never read app_public_state or my_notices, so a
    /// wave reached nobody who had the app installed.
    @ViewBuilder private var broadcastBar: some View {
        let notice = session.ownerNotice
        if notice != nil || !session.notices.isEmpty {
            VStack(spacing: 6) {
                if let n = notice {
                    /* the owner's announcement, from owner_shouts: the same row
                       the web draws. It is not dismissible, because it is his
                       until he takes it down. */
                    broadcastRow(text: n.body, icon: "crown.fill", tint: HushTheme.accent, close: nil)
                        .accessibilityIdentifier("announcementBar")
                }
                ForEach(session.notices) { n in
                    broadcastRow(text: n.body, icon: "bell.badge.fill", tint: .orange) {
                        session.dismissNotice(n.id)
                    }
                    .accessibilityIdentifier("noticeBar")
                }
            }
            .padding(.top, 0)
            .padding(.bottom, 0)
        }
    }

    private func broadcastRow(text: String, icon: String, tint: Color, close: (() -> Void)? = nil) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(HushTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(HushTheme.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, HushTheme.padList)
        .padding(.vertical, 11)
        .background(HushTheme.panel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.hair).frame(height: 1)
        }
    }

    enum Tab: String, CaseIterable, Identifiable {
        case chats = "Chats"
        case videos = "Feed"
        case friends = "Friends"
        case you = "You"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .chats: return "bubble.left"
            case .videos: return "play.rectangle"
            case .friends: return "person.2"
            case .you: return "person"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if tab == .chats {
                topBar
                if session.offline {
                    offlineBar
                }
                broadcastBar
                chatScroll
            } else if tab == .friends {
                FriendsView()
            } else if tab == .you {
                ProfileView()
            } else if tab == .videos {
                VideosView()
            } else {
                topBar
                placeholder
            }

            tabBar
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("Groups are not in this build yet", isPresented: $groupsNotice) {
            Button("OK", role: .cancel) {}
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsSheet()
                .environmentObject(session)
        }
        .sheet(isPresented: $newGroupOpen) {
            CreateGroupSheet()
                .environmentObject(session)
        }
        .sheet(item: $profileOf) { friend in
            PeerProfileSheet(profile: friend.profile,
                             status: session.statusLabel(friend.id),
                             statusKey: session.statusOf(friend.id),
                             owner: session.isOwner(friend.id))
        }
        .task {
            await session.loadChatThemes()
            await session.loadGroups()
        }
    }

    // MARK: - top bar

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("chats")
                    .font(HushFont.title(22, .medium))
                    .tracking(-0.4)
                    .foregroundColor(HushTheme.text)

                Spacer(minLength: 0)

                /* The web's header is three discs: new, search, and you. The
                   people and gear discs are gone from here: the web reaches
                   those from the friends tab and the you screen. */
                Button {
                    newGroupOpen = true
                } label: {
                    iconLabel("plus")
                }
                .accessibilityIdentifier("newDisc")

                Button {
                    withAnimation(.easeOut(duration: 0.16)) { searchOn.toggle() }
                } label: {
                    iconLabel("magnifyingglass")
                }
                .accessibilityIdentifier("searchDisc")

                Button {
                    tab = .you
                } label: {
                    AvatarView(profile: session.me ?? Profile(id: "me"), size: 32)
                }
            }

            if searchOn {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(HushTheme.muted2)
                    TextField("Search", text: $query)
                        .font(.system(size: 15))
                        .foregroundColor(HushTheme.text)
                        .autocorrectionDisabled(true)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.fill))
            }
        }
        .padding(.horizontal, HushTheme.padList)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.hair)
                .frame(height: 1)
                .padding(.horizontal, HushTheme.padList)
        }
    }

    private func iconLabel(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(HushTheme.muted)
            .frame(width: 34, height: 34)
            .overlay(Circle().stroke(HushTheme.line2, lineWidth: 1))
    }

    // MARK: - chats

    private var archivedFriends: [Friend] {
        session.friends.filter { session.isArchived($0.id) }
    }

    private var archivedGroups: [Group] {
        session.groups.filter { session.isArchived($0.id) }
    }

    private var archivedCount: Int { archivedFriends.count + archivedGroups.count }

    private var chatScroll: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if !session.stories.isEmpty || session.me != nil {
                    StoriesStrip()
                        .padding(.bottom, 2)
                }
                if !session.calls.isEmpty {
                    NavigationLink {
                        CallsView()
                    } label: {
                        CallsEntryRow()
                    }
                    .buttonStyle(.plain)
                }
                if archivedCount > 0 {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) { showArchived.toggle() }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "archivebox")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(HushTheme.muted)
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Archived")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(HushTheme.text)
                                Text("\(archivedCount) chat\(archivedCount == 1 ? "" : "s")\(showArchived ? " shown" : "")")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(HushTheme.muted2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: showArchived ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(HushTheme.muted2)
                        }
                        .padding(.vertical, 12)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(HushTheme.hair).frame(height: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("archivedRow")
                }

                ForEach(visibleGroups) { group in
                    NavigationLink {
                        GroupChatView(group: group)
                    } label: {
                        GroupRowView(group: group, members: session.groupMembers[group.id]?.count ?? 0)
                    }
                    .buttonStyle(.plain)
                }

                if visibleFriends.isEmpty && session.groups.isEmpty {
                    emptyState
                } else {
                    ForEach(Array(friendRows.enumerated()), id: \.element.1.id) { _, row in
                        let friend = row.1
                        if let caption = row.0 {
                            Text(caption)
                                .font(HushFont.reading(9, .medium))
                                .tracking(2.16)
                                .foregroundColor(HushTheme.muted2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                                .padding(.bottom, 8)
                        }
                        NavigationLink {
                            ChatView(peer: friend)
                        } label: {
                            FriendRow(
                                friend: friend,
                                last: session.lastByPeer[friend.id],
                                status: session.statusOf(friend.id),
                                owner: session.isOwner(friend.id),
                                muted: session.isMuted(friend.id),
                                streak: session.streak(with: friend.id),
                                streakCounted: session.streakCountedToday(with: friend.id),
                                unread: session.unreadByPeer[friend.id] ?? 0
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("chatRow")
                        .contextMenu {
                            Button {
                                profileOf = friend
                            } label: {
                                Label("View profile", systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, HushTheme.padList)
            .padding(.top, 2)
            .padding(.bottom, 12)
        }
        .refreshable {
            await session.loadAll()
        }
    }

    private var visibleGroups: [Group] {
        showArchived ? session.groups : session.groups.filter { !session.isArchived($0.id) }
    }

    /// The web sorts the list by the last message and drops a lowercase day
    /// caption above the first row of each day.
    private var friendRows: [(String?, Friend)] {
        let list = (showArchived ? session.friends : visibleFriends)
            .sorted { (session.lastByPeer[$0.id]?.created_at ?? "") > (session.lastByPeer[$1.id]?.created_at ?? "") }
        var out: [(String?, Friend)] = []
        var current = "\u{0}"
        for friend in list {
            let label = HushDate.dayCaption(session.lastByPeer[friend.id]?.created_at)
            if label != current {
                out.append((label, friend))
                current = label
            } else {
                out.append((nil, friend))
            }
        }
        return out
    }

    private var visibleFriends: [Friend] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = session.friends.filter { !session.isArchived($0.id) }
        if needle.isEmpty { return base }
        return base.filter {
            $0.profile.name.lowercased().contains(needle) || $0.profile.handle.lowercased().contains(needle)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No chats yet")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("When someone adds you on Hush, they show up here.")
                .font(.system(size: 13.5))
                .foregroundColor(HushTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.top, 36)
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Text(tab.rawValue)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("Not in this build yet.")
                .font(.system(size: 13.5))
                .foregroundColor(HushTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    // MARK: - tab bar

    private var offlineBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 11, weight: .bold))
            Text(session.pendingIds.isEmpty
                 ? "Offline · showing what you had"
                 : "Offline · \(session.pendingIds.count) waiting to send")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(HushTheme.muted)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(HushTheme.panel)
        .overlay(Rectangle().fill(HushTheme.line).frame(height: 1), alignment: .bottom)
        .accessibilityIdentifier("offlineBar")
    }

    private var tabBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(HushTheme.hair).frame(height: 1)
            GeometryReader { geo in
                let count = CGFloat(Tab.allCases.count)
                let cell = geo.size.width / max(count, 1)
                let index = CGFloat(Tab.allCases.firstIndex(of: tab) ?? 0)
                ZStack(alignment: .leading) {
                    /* the pill: 52 tall, radius 24, a soft accent wash inside a
                       hairline of the accent. Only its offset animates, so it
                       travels instead of snapping, and a second tap mid-flight
                       retargets it from where it actually is. */
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(HushTheme.accentSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(HushTheme.accentLine, lineWidth: 1)
                        )
                        .frame(width: max(cell - 26, 0), height: 52)
                        .offset(x: index * cell + 13)

                    HStack(spacing: 0) {
                        ForEach(Tab.allCases) { item in
                            Button {
                                withAnimation(HushTheme.move) { tab = item }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: item.icon)
                                        .font(.system(size: 20, weight: .regular))
                                    Text(item.rawValue.lowercased())
                                        .font(HushFont.reading(9, .regular))
                                        .tracking(0.9)
                                }
                                .foregroundColor(tab == item ? HushTheme.accent : HushTheme.muted2)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("tab-\(item.rawValue.lowercased())")
                        }
                    }
                }
            }
            .frame(height: 52)
            .padding(.top, 8)
        }
        .background(HushTheme.bg)
        .padding(.bottom, 4)
    }
}

struct FriendRow: View {
    let friend: Friend
    let last: Message?
    var status: String? = nil
    /// The database says this account is the owner. Nothing else earns a badge:
    /// there is no MEMBER badge, because everyone would have one.
    var owner: Bool = false
    var muted: Bool = false
    var streak: Int = 0
    var streakCounted: Bool = false
    var unread: Int = 0

    var body: some View {
        HStack(spacing: 14) {
            AvatarView(profile: friend.profile, size: 44, status: status)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(friend.profile.name)
                        .font(HushFont.reading(15, .medium))
                        .tracking(-0.075)
                        .foregroundColor(HushTheme.text)
                        .lineLimit(1)
                    if owner {
                        Text("owner")
                            .font(HushFont.reading(8.5, .bold))
                            .tracking(0.6)
                            .foregroundColor(HushTheme.inv)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color(hex: 0xE01B24))
                            )
                    }
                    if streak >= 2 {
                        Text(String(streak))
                            .font(HushFont.numerals(10))
                            .foregroundColor(streakCounted ? HushTheme.accent : HushTheme.muted2)
                    }
                    if muted {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(HushTheme.muted2)
                    }
                    Spacer(minLength: 0)
                }
                Text(last.map { $0.text } ?? "say something")
                    .font(HushFont.reading(13, .regular))
                    .foregroundColor(HushTheme.muted)
                    .lineLimit(1)
            }

            /* the right column: the time, and the unread disc under it */
            VStack(alignment: .trailing, spacing: 6) {
                Text(HushDate.short(last?.created_at))
                    .font(HushFont.reading(10, .regular))
                    .tracking(0.4)
                    .foregroundColor(HushTheme.muted2)
                if unread > 0 {
                    Text(String(unread))
                        .font(HushFont.numerals(10.5))
                        .foregroundColor(HushTheme.accentInk)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(HushTheme.accent))
                }
            }
            .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.hair).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

struct GroupRowView: View {
    let group: Group
    let members: Int

    var body: some View {
        HStack(spacing: 13) {
            Text(group.emoji)
                .font(.system(size: 21))
                .frame(width: 46, height: 46)
                .background(Circle().fill(HushTheme.panel2))
                .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                Text("\(members) member\(members == 1 ? "" : "s")")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted2)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(HushTheme.hair).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}
