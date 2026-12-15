import SwiftUI
import PhotosUI
import AVKit
import CoreTransferable
import UniformTypeIdentifiers

/* Stories on the phone, on the same table the web writes: a row in `stories`
   with owner, kind, media_url, audience and an expires_at 24 hours out. Seen
   marks are rows in `story_views`, one per viewer per story, which is also how
   the owner sees who watched. The audience strings are the web's:
   everyone / friends / only_me. */

enum StoryAudience: String, CaseIterable, Identifiable {
    case everyone, friends, only_me
    var id: String { rawValue }
    var label: String {
        switch self {
        case .everyone: return "Everyone"
        case .friends: return "Friends"
        case .only_me: return "Only me"
        }
    }
}

// MARK: - the row at the top of the chat list

struct StoriesStrip: View {
    @EnvironmentObject var session: Session
    @State private var openOwner: String? = nil
    @State private var composerOpen = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                mineBubble
                ForEach(otherOwners, id: \.self) { owner in
                    bubble(owner: owner)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $composerOpen) {
            StoryComposer(isOpen: $composerOpen)
                .environmentObject(session)
        }
        .sheet(item: Binding(
            get: { openOwner.map { StoryOwnerBox(id: $0) } },
            set: { openOwner = $0?.id }
        )) { box in
            StoryViewer(ownerId: box.id, isOpen: Binding(
                get: { openOwner != nil },
                set: { if !$0 { openOwner = nil } }
            ))
            .environmentObject(session)
        }
    }

    private struct StoryOwnerBox: Identifiable { let id: String }

    private var me: Profile { session.me ?? Profile(id: "") }

    private var otherOwners: [String] {
        session.storyOwners.filter { $0 != session.me?.id }
    }

    private var myStories: [StoryRow] { session.storiesBy(owner: session.me?.id ?? "") }

    private var mineBubble: some View {
        Button {
            if myStories.isEmpty { composerOpen = true } else { openOwner = session.me?.id }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    ring(unseen: myStories.contains { !session.storySeen.contains($0.id) }, empty: myStories.isEmpty) {
                        AvatarView(profile: me, size: 54)
                    }
                    if myStories.isEmpty {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(HushTheme.accentDeep)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(HushTheme.accent))
                            .overlay(Circle().stroke(HushTheme.bg, lineWidth: 2))
                            .offset(x: 2, y: 2)
                    }
                }
                Text("Your story")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(HushTheme.muted)
                    .lineLimit(1)
                    .frame(width: 68)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("yourStory")
    }

    private func bubble(owner: String) -> some View {
        let profile = session.profileFor(owner)
        let unseen = session.hasUnseenStory(owner)
        return Button {
            openOwner = owner
        } label: {
            VStack(spacing: 6) {
                ring(unseen: unseen, empty: false) {
                    AvatarView(profile: profile, size: 54)
                }
                Text(profile.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(unseen ? HushTheme.text : HushTheme.muted2)
                    .lineLimit(1)
                    .frame(width: 68)
            }
        }
        .buttonStyle(.plain)
    }

    private func ring<Content: View>(unseen: Bool, empty: Bool, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(3)
            .overlay(
                Circle().strokeBorder(
                    unseen
                        ? AnyShapeStyle(LinearGradient(colors: [HushTheme.accent, Color(hex: 0xFF8A3D)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(HushTheme.line2),
                    lineWidth: unseen ? 2.2 : 1.6
                )
            )
            .frame(width: 66, height: 66)
    }
}

// MARK: - posting

struct StoryComposer: View {
    @EnvironmentObject var session: Session
    @Binding var isOpen: Bool
    @State private var imageItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var picked: Data? = nil
    @State private var isVideo = false
    @State private var audience: StoryAudience = .everyone
    @State private var busy = false
    @State private var note = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(HushTheme.panel)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
                    if let picked {
                        if isVideo {
                            Image(systemName: "video.fill")
                                .font(.system(size: 40))
                                .foregroundColor(HushTheme.accent)
                        } else if let ui = UIImage(data: picked) {
                            Image(uiImage: ui)
                                .resizable()
                                .scaledToFill()
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 30))
                                .foregroundColor(HushTheme.muted2)
                            Text("Pick a photo or a video")
                                .font(.system(size: 13))
                                .foregroundColor(HushTheme.muted2)
                        }
                    }
                }
                .frame(height: 300)
                .clipped()

                HStack(spacing: 10) {
                    PhotosPicker(selection: $imageItem, matching: .images) {
                        pickLabel("Photo", "photo")
                    }
                    PhotosPicker(selection: $videoItem, matching: .videos) {
                        pickLabel("Video", "video")
                    }
                }

                Picker("", selection: $audience) {
                    ForEach(StoryAudience.allCases) { a in
                        Text(a.label).tag(a)
                    }
                }
                .pickerStyle(.segmented)

                Text("A story disappears after 24 hours.")
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)

                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundColor(HushTheme.danger)
                }

                Spacer(minLength: 0)

                Button {
                    Task { await post() }
                } label: {
                    HStack {
                        if busy { ProgressView().tint(HushTheme.accentDeep) }
                        Text(busy ? "Posting…" : "Post story")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HushTheme.accentDeep)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HushTheme.accentButton))
                    .opacity(picked == nil || busy ? 0.45 : 1)
                }
                .disabled(picked == nil || busy)
            }
            .padding(18)
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("New story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isOpen = false }
                        .foregroundColor(HushTheme.muted)
                }
            }
        }
        .presentationDetents([.large])
        .onChange(of: imageItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    picked = data
                    isVideo = false
                    videoItem = nil
                    note = ""
                }
            }
        }
        .onChange(of: videoItem) { item in
            guard let item else { return }
            Task {
                if let movie = try? await item.loadTransferable(type: MovieTransfer.self) {
                    picked = movie.data
                    isVideo = true
                    imageItem = nil
                    note = ""
                } else {
                    note = "Could not read that video."
                }
            }
        }
    }

    private func pickLabel(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 14, weight: .medium))
        }
        .foregroundColor(HushTheme.text)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HushTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
    }

    private func post() async {
        guard let data = picked else { return }
        busy = true
        note = ""
        let ok = await session.postStory(data, isVideo: isVideo, audience: audience.rawValue)
        busy = false
        if ok {
            isOpen = false
        } else {
            note = session.error ?? "Could not post that story."
        }
    }
}

/// PhotosPicker hands back a file URL for video; read the bytes out of it.
struct MovieTransfer: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let data = (try? Data(contentsOf: received.file)) ?? Data()
            return MovieTransfer(data: data)
        }
    }
}

// MARK: - watching

struct StoryViewer: View {
    @EnvironmentObject var session: Session
    let ownerId: String
    @Binding var isOpen: Bool

    @State private var index = 0
    @State private var progress: CGFloat = 0
    @State private var paused = false
    @State private var confirmDelete = false
    @State private var seenOpen = false

    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    private var list: [StoryRow] { session.storiesBy(owner: ownerId) }
    private var current: StoryRow? {
        guard index >= 0, index < list.count else { return nil }
        return list[index]
    }
    private var mine: Bool { ownerId == session.me?.id }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let story = current {
                media(story)
                    .ignoresSafeArea()
                LinearGradient(colors: [Color.black.opacity(0.55), .clear, .clear, Color.black.opacity(0.6)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                tapZones
                VStack(spacing: 0) {
                    bars
                    header(story)
                    Spacer(minLength: 0)
                    if mine { footer(story) }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            } else {
                Text("This story is gone.")
                    .font(.system(size: 15))
                    .foregroundColor(HushTheme.muted)
                Button("Close") { isOpen = false }
                    .foregroundColor(HushTheme.accent)
                    .padding(.top, 40)
            }
        }
        .onAppear { start() }
        .onChange(of: index) { _ in
            progress = 0
            markSeen()
        }
        .onReceive(tick) { _ in
            guard !paused, current != nil else { return }
            let seconds: CGFloat = current?.kind == "video" ? 15 : 5
            progress += 0.05 / seconds
            if progress >= 1 { advance() }
        }
        .confirmationDialog("Delete this story?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let story = current else { return }
                Task {
                    await session.deleteStory(story)
                    if list.isEmpty { isOpen = false } else { index = min(index, list.count - 1) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $seenOpen) {
            StorySeenSheet(storyId: current?.id ?? "", isOpen: $seenOpen)
                .environmentObject(session)
        }
    }

    private func start() {
        let all = list
        if let firstUnseen = all.firstIndex(where: { !session.storySeen.contains($0.id) }), !mine {
            index = firstUnseen
        }
        markSeen()
    }

    private func markSeen() {
        guard let story = current else { return }
        Task { await session.seenStory(story) }
    }

    private func advance() {
        if index + 1 < list.count {
            index += 1
        } else {
            isOpen = false
        }
    }

    private var bars: some View {
        HStack(spacing: 4) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, _ in
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.28))
                        Capsule()
                            .fill(Color.white)
                            .frame(width: geo.size.width * fill(i))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.top, 4)
    }

    private func fill(_ i: Int) -> CGFloat {
        if i < index { return 1 }
        if i > index { return 0 }
        return min(max(progress, 0), 1)
    }

    private func header(_ story: StoryRow) -> some View {
        HStack(spacing: 10) {
            AvatarView(profile: session.profileFor(ownerId), size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.profileFor(ownerId).name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                HStack(spacing: 6) {
                    Text(ago(story.created_at))
                    Text("·")
                    Text(StoryAudience(rawValue: story.audience ?? "everyone")?.label ?? "Everyone")
                }
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.7))
            }
            Spacer(minLength: 0)
            if mine {
                Button {
                    confirmDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 32, height: 32)
                }
                .accessibilityIdentifier("deleteStory")
            }
            Button {
                isOpen = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.top, 10)
    }

    private func footer(_ story: StoryRow) -> some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                paused = true
                seenOpen = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "eye")
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(session.storyViewers(story.id).count) seen")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.45)))
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
            }
            .accessibilityIdentifier("storySeenCount")
        }
        .padding(.bottom, 26)
    }

    private var tapZones: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if index > 0 { index -= 1; progress = 0 } else { progress = 0 }
                }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { advance() }
        }
        .ignoresSafeArea()
        .onLongPressGesture(minimumDuration: 0.2, pressing: { down in paused = down }, perform: {})
    }

    @ViewBuilder
    private func media(_ story: StoryRow) -> some View {
        if let raw = story.media_url, let url = URL(string: raw) {
            if story.kind == "video" {
                StoryVideo(url: url)
            } else {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        ProgressView().tint(.white)
                    }
                }
            }
        } else {
            Color.black
        }
    }

    private func ago(_ raw: String?) -> String {
        guard let raw, let date = session.hushDate(raw) else { return "now" }
        let mins = Int(Date().timeIntervalSince(date) / 60)
        if mins < 1 { return "just now" }
        if mins < 60 { return "\(mins)m" }
        return "\(mins / 60)h"
    }
}

struct StoryVideo: View {
    let url: URL
    @State private var player = AVPlayer()

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                player.replaceCurrentItem(with: AVPlayerItem(url: url))
                player.isMuted = true
                player.play()
            }
            .onDisappear { player.pause() }
    }
}

// MARK: - who saw it

struct StorySeenSheet: View {
    @EnvironmentObject var session: Session
    let storyId: String
    @Binding var isOpen: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 4) {
                    let ids = session.storyViewers(storyId)
                    if ids.isEmpty {
                        Text("No one has watched it yet.")
                            .font(.system(size: 14))
                            .foregroundColor(HushTheme.muted2)
                            .padding(.top, 40)
                    } else {
                        ForEach(ids, id: \.self) { id in
                            HStack(spacing: 12) {
                                AvatarView(profile: session.profileFor(id), size: 38)
                                Text(session.profileFor(id).name)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(HushTheme.text)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        }
                    }
                }
                .padding(.top, 8)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Seen by")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isOpen = false }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
