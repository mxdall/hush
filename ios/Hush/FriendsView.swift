import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var session: Session

    @State private var query = ""
    @State private var busyId: String?

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.top, 6)

                    if session.searchRan {
                        section("Results")
                        if session.searchHits.isEmpty {
                            empty("Nobody found with that username.")
                        } else {
                            ForEach(session.searchHits) { profile in
                                searchRow(profile)
                            }
                        }
                    }

                    if !session.incoming.isEmpty {
                        section("Requests")
                        ForEach(session.incoming) { friendship in
                            requestRow(friendship)
                        }
                    }

                    if !session.outgoing.isEmpty {
                        section("Sent")
                        ForEach(session.outgoing) { friendship in
                            sentRow(friendship)
                        }
                    }

                    section("Your friends")

                    if session.friends.isEmpty {
                        empty("No friends yet. Search a username above.")
                    } else {
                        ForEach(session.friends) { friend in
                            friendRow(friend)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            Text("friends")
                .font(HushFont.title(22, .medium))
                .tracking(-0.8)
                .foregroundColor(HushTheme.text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, HushTheme.padList)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(HushTheme.muted2)
            TextField("Find someone by username", text: $query)
                .font(.system(size: 16))
                .foregroundColor(HushTheme.text)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { runSearch() }
            if !query.isEmpty {
                Button {
                    query = ""
                    Task { await session.searchUsers("") }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(HushTheme.muted2)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
        .onChange(of: query) { value in
            Task { await session.searchUsers(value) }
        }
    }

    private func runSearch() {
        Task { await session.searchUsers(query) }
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 11.5, weight: .bold))
            .tracking(1.6)
            .foregroundColor(HushTheme.muted2)
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 8)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14.5))
            .foregroundColor(HushTheme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 26)
            .padding(.vertical, 34)
    }

    private func searchRow(_ profile: Profile) -> some View {
        HStack(spacing: 13) {
            AvatarView(profile: profile, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(profile.handle)
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            Spacer(minLength: 8)
            Button {
                busyId = profile.id
                Task {
                    await session.addFriend(profile)
                    busyId = nil
                }
            } label: {
                Text("Add")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(HushColor.mix(profile.accent, into: HushColor.base15, 0.22))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(HushColor.accent(profile.accent, alpha: 0.5), lineWidth: 1)
                    )
            }
            .disabled(busyId == profile.id)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 11)
    }

    private func requestRow(_ friendship: Friendship) -> some View {
        let profile = session.profileFor(friendship.requester)
        return HStack(spacing: 13) {
            AvatarView(profile: profile, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(profile.handle)
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            Spacer(minLength: 8)
            Button {
                Task { await session.accept(friendship) }
            } label: {
                Text("Accept")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(HushColor.mix(profile.accent, into: HushColor.base15, 0.22))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(HushColor.accent(profile.accent, alpha: 0.5), lineWidth: 1)
                    )
            }
            Button {
                Task { await session.decline(friendship) }
            } label: {
                Text("No")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HushTheme.panel2))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 11)
    }

    private func sentRow(_ friendship: Friendship) -> some View {
        let profile = session.profileFor(friendship.addressee)
        return HStack(spacing: 13) {
            AvatarView(profile: profile, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text("Waiting for them to accept")
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted2)
            }
            Spacer(minLength: 8)
            Button {
                Task { await session.decline(friendship) }
            } label: {
                Text("Cancel")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HushTheme.muted)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HushTheme.panel2))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 11)
    }

    private func friendRow(_ friend: Friend) -> some View {
        HStack(spacing: 13) {
            AvatarView(profile: friend.profile, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.profile.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(friend.profile.handle)
                    .font(.system(size: 13))
                    .foregroundColor(HushTheme.muted)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 11)
    }
}
