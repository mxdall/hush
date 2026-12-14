import SwiftUI

struct ChatListView: View {
    @EnvironmentObject var session: Session

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                LazyVStack(spacing: 4) {
                    if session.friends.isEmpty {
                        emptyState
                    } else {
                        ForEach(session.friends) { friend in
                            NavigationLink {
                                ChatView(peer: friend)
                            } label: {
                                FriendRow(friend: friend, last: session.lastByPeer[friend.id])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .refreshable {
                await session.loadAll()
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await session.pollChatList()
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Text("Hush")
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.8)
                .foregroundColor(HushTheme.text)
            Spacer(minLength: 0)
            Menu {
                if let me = session.me {
                    Text(me.handle)
                }
                Button("Sign out", role: .destructive) {
                    session.signOut()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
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
}

struct FriendRow: View {
    let friend: Friend
    let last: Message?

    var body: some View {
        HStack(spacing: 13) {
            AvatarView(profile: friend.profile, size: 46)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(friend.profile.name)
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundColor(HushTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let last = last {
                        Text(HushDate.short(last.created_at))
                            .font(.system(size: 11.5))
                            .foregroundColor(HushTheme.muted2)
                    }
                }
                Text(last.map { $0.text } ?? "Say something")
                    .font(.system(size: 13.5))
                    .italic(last == nil)
                    .foregroundColor(last == nil ? HushTheme.muted2 : HushTheme.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
