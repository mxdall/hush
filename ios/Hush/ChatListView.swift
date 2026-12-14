import SwiftUI

struct ChatListView: View {
    @EnvironmentObject var session: Session

    var body: some View {
        List {
            if session.friends.isEmpty {
                emptyState
                    .listRowBackground(HushTheme.bg)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(session.friends) { friend in
                    NavigationLink {
                        ChatView(peer: friend)
                    } label: {
                        FriendRow(friend: friend, last: session.lastByPeer[friend.id])
                    }
                    .listRowBackground(HushTheme.bg)
                    .listRowSeparatorTint(HushTheme.line)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(HushTheme.bg)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(HushTheme.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Hush")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(HushTheme.text)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    if let me = session.me {
                        Text(me.handle)
                    }
                    Button("Sign out", role: .destructive) {
                        session.signOut()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(HushTheme.muted)
                }
            }
        }
        .refreshable {
            await session.loadAll()
        }
        .task {
            await session.pollChatList()
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No chats yet")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(HushTheme.text)
            Text("When someone adds you on Hush, they show up here.")
                .font(.system(size: 14))
                .foregroundColor(HushTheme.muted)
        }
        .padding(.top, 40)
        .padding(.horizontal, 4)
    }
}

struct FriendRow: View {
    let friend: Friend
    let last: Message?

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: friend.profile, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(friend.profile.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(last.map { $0.text } ?? "Say something")
                    .font(.system(size: 13.5))
                    .foregroundColor(HushTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let last = last {
                Text(HushDate.short(last.created_at))
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)
            }
        }
        .padding(.vertical, 9)
    }
}
