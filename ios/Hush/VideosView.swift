import SwiftUI
import AVKit
import PhotosUI

struct VideosView: View {
    @EnvironmentObject var session: Session

    @State private var videos: [VideoItem] = []
    @State private var loading = false
    @State private var playing: VideoItem?
    @State private var pickerItem: PhotosPickerItem?
    @State private var uploading = false
    @State private var caption = ""
    @State private var audience = "friends"
    @State private var posting = false

    private let columns = [
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3)
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("feed")
                    .font(HushFont.title(22, .medium))
                    .tracking(-0.8)
                    .foregroundColor(HushTheme.text)
                Spacer(minLength: 0)
                PhotosPicker(selection: $pickerItem, matching: .videos) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(HushTheme.panel))
                        .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
                }
            }
            .padding(.horizontal, HushTheme.padList)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                if videos.isEmpty {
                    VStack(spacing: 8) {
                        Text(loading ? "Loading" : "No videos yet")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                        Text("Videos people post show up here.")
                            .font(.system(size: 13.5))
                            .foregroundColor(HushTheme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 3) {
                        ForEach(videos) { item in
                            Button {
                                playing = item
                            } label: {
                                tile(item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 3)
                }
            }
            .refreshable {
                await reload()
            }
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .task {
            await reload()
        }
        .sheet(item: $playing) { item in
            VideoPlayerSheet(item: item) { updated in
                if let index = videos.firstIndex(where: { $0.id == updated.id }) {
                    videos[index] = updated
                }
            }
            .environmentObject(session)
        }
        .sheet(isPresented: $posting) {
            postSheet
        }
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            uploading = true
            Task { @MainActor in
                defer {
                    uploading = false
                    pickerItem = nil
                }
                guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
                pendingVideo = raw
                posting = true
            }
        }
    }

    @State private var pendingVideo: Data?

    private var postSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("CAPTION")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(HushTheme.muted)

                TextField("Say something about it", text: $caption, axis: .vertical)
                    .lineLimit(2...5)
                    .font(.system(size: 16))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HushTheme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                Text("WHO CAN SEE IT")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(HushTheme.muted)

                HStack(spacing: 8) {
                    ForEach([("everyone", "Everyone"), ("friends", "Friends"), ("only_me", "Only me")], id: \.0) { option in
                        Button {
                            audience = option.0
                        } label: {
                            Text(option.1)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(audience == option.0 ? HushTheme.accentDeep : HushTheme.text)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule().fill(audience == option.0 ? AnyShapeStyle(HushTheme.accentButton) : AnyShapeStyle(HushTheme.glass))
                                )
                                .overlay(Capsule().stroke(HushTheme.glassStroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .accessibilityIdentifier("audiencePicker")

                Spacer(minLength: 0)
            }
            .padding(20)
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Post video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        pendingVideo = nil
                        posting = false
                    }
                    .foregroundColor(HushTheme.muted)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(uploading ? "Posting…" : "Post") {
                        guard let data = pendingVideo else { return }
                        uploading = true
                        Task { @MainActor in
                            let ok = await session.postVideo(data, caption: caption, audience: audience)
                            uploading = false
                            if ok {
                                caption = ""
                                pendingVideo = nil
                                posting = false
                                await reload()
                            }
                        }
                    }
                    .foregroundColor(HushTheme.accent)
                    .disabled(uploading)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func tile(_ item: VideoItem) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(HushTheme.panel)
                .aspectRatio(0.75, contentMode: .fit)

            Image(systemName: "play.fill")
                .font(.system(size: 18))
                .foregroundColor(.white.opacity(0.85))

            VStack {
                if item.owner == session.me?.id, let aud = item.audience, aud != "everyone" {
                    HStack {
                        Text(aud == "only_me" ? "Only me" : "Friends")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(HushTheme.accentDeep)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(HushTheme.accentButton))
                        Spacer()
                    }
                    .padding(6)
                }
                Spacer()
                HStack(spacing: 8) {
                    Label("\(item.likes)", systemImage: "heart.fill")
                    Label("\(item.saves)", systemImage: "bookmark.fill")
                }
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.9))
                .padding(.bottom, 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func reload() async {
        loading = true
        videos = await session.loadVideos()
        loading = false
    }
}

struct VideoPlayerSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    let item: VideoItem
    let onChange: (VideoItem) -> Void

    @State private var player: AVPlayer?
    @State private var shareOpen = false
    @State private var sharing = false
    @State private var current: VideoItem

    init(item: VideoItem, onChange: @escaping (VideoItem) -> Void) {
        self.item = item
        self.onChange = onChange
        _current = State(initialValue: item)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let url = URL(string: current.url) {
                    VideoPlayer(player: player)
                        .ignoresSafeArea()
                        .onAppear {
                            let p = AVPlayer(url: url)
                            player = p
                            p.isMuted = !session.videoSound
                            p.play()
                        }
                        .onDisappear {
                            player?.pause()
                        }
                }

                VStack {
                    Spacer()
                    HStack(spacing: 18) {
                        Button {
                            Task { @MainActor in
                                current = await session.toggleVideoLike(current)
                                onChange(current)
                            }
                        } label: {
                            Label("\(current.likes)", systemImage: current.liked ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(current.liked ? HushTheme.danger : .white)
                        }

                        Button {
                            Task { @MainActor in
                                current = await session.toggleVideoSave(current)
                                onChange(current)
                            }
                        } label: {
                            Label("\(current.saves)", systemImage: current.saved ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(current.saved ? HushTheme.accent : .white)
                        }

                        Button {
                            shareOpen = true
                        } label: {
                            Label("Share", systemImage: "paperplane")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .accessibilityIdentifier("shareVideo")

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
            .sheet(isPresented: $shareOpen) {
                shareSheet
            }
            .navigationTitle(current.caption ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
    }
    /// Send the video straight to a friend as a message, the same way the web
    /// share button does: the video arrives as an attachment in their thread.
    private var shareSheet: some View {
        NavigationStack {
            List(session.friends) { friend in
                Button {
                    guard !sharing else { return }
                    sharing = true
                    Task { @MainActor in
                        await session.shareVideo(current, to: friend.id)
                        sharing = false
                        shareOpen = false
                    }
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(profile: friend.profile, size: 34)
                        Text(friend.profile.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(HushTheme.text)
                        Spacer()
                        if sharing {
                            ProgressView()
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .background(HushTheme.bg)
            .navigationTitle("Send to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { shareOpen = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }


}
