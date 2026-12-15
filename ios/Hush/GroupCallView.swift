import SwiftUI
import WebRTC

/* The screen a group call lives on. The mesh controller does the connections;
   this only shows who is in it and gives the four controls a call needs. It is
   opened by the session's activeGroupCall, so a call started from the group
   chat, joined from the banner, or opened from a notification all land here. */

struct GroupCallView: View {
    @EnvironmentObject var session: Session
    let call: GroupCallRow
    @Environment(\.dismiss) private var dismiss

    @StateObject private var mesh = GroupCallController()
    @State private var joined = false

    private var isVideo: Bool { (call.kind ?? "audio") == "video" }
    private var title: String {
        mesh.groupName.isEmpty ? session.groupNameFor(call.group_id) : mesh.groupName
    }
    private var connected: [GroupCallController.Participant] {
        mesh.participants.filter { $0.connected }
    }

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()

            VStack(spacing: 14) {
                topBar

                if isVideo {
                    videoStage
                } else {
                    audioStage
                }

                controls
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .task { await start() }
        .onDisappear {
            mesh.leave()
            Ringback.shared.stop()
        }
        .onChange(of: mesh.state) { value in
            if value == .live { Ringback.shared.stop() }
        }
    }

    // MARK: - pieces

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(HushTheme.muted2)
            }
            Spacer(minLength: 0)
            Button {
                Task { await hangUp() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
        }
    }

    private var subtitle: String {
        switch mesh.state {
        case .joining: return "Connecting…"
        case .live: return connected.count <= 1 ? "Waiting for others · " + mesh.clock : "\(connected.count) in the call · " + mesh.clock
        case .ended: return "Call ended"
        case .failed: return mesh.detail.isEmpty ? "Could not connect" : mesh.detail
        case .idle: return "Starting…"
        }
    }

    private var audioStage: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(mesh.participants) { person in
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(HushTheme.panel2)
                                .frame(width: 74, height: 74)
                            Text(person.emoji)
                                .font(.system(size: 30))
                        }
                        .overlay(
                            Circle().stroke(person.connected ? HushTheme.online : HushTheme.line, lineWidth: person.connected ? 2 : 1)
                        )
                        Text(person.id == session.me?.id ? "You" : person.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(person.connected ? HushTheme.text : HushTheme.muted2)
                            .lineLimit(1)
                        Text(person.connected ? "in the call" : (person.joined ? "joining…" : "invited"))
                            .font(.system(size: 11))
                            .foregroundColor(person.connected ? HushTheme.online : HushTheme.muted2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(HushTheme.glass)
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
                    )
                }
            }
            .padding(.top, 4)
        }
    }

    private var videoStage: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(mesh.participants) { person in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(HushTheme.panel2)
                        if let view = mesh.view(for: person.id) {
                            VideoBox(view: view)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            Text(person.emoji).font(.system(size: 30))
                        }
                        VStack {
                            Spacer()
                            HStack {
                                Text(person.id == session.me?.id ? "You" : person.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.45)))
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(8)
                    }
                    .frame(height: 210)
                }
            }
            .padding(.top, 4)
        }
    }

    private var controls: some View {
        HStack(spacing: 18) {
            control(mesh.muted ? "mic.slash.fill" : "mic.fill", on: mesh.muted) {
                mesh.setMuted(!mesh.muted)
            }
            control(mesh.speaker ? "speaker.wave.3.fill" : "speaker.wave.2.fill", on: mesh.speaker) {
                mesh.speaker.toggle()
            }
            if isVideo {
                control(mesh.videoOn ? "video.fill" : "video.slash.fill", on: mesh.videoOn) {
                    mesh.setVideo(!mesh.videoOn)
                }
            }
            Button {
                Task { await hangUp() }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(HushTheme.danger))
            }
            .accessibilityIdentifier("leaveGroupCall")
        }
        .padding(.top, 4)
    }

    private func control(_ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(on ? HushTheme.accentDeep : HushTheme.text)
                .frame(width: 54, height: 54)
                .background(Circle().fill(on ? AnyShapeStyle(HushTheme.accentButton) : AnyShapeStyle(HushTheme.panel)))
                .overlay(Circle().stroke(on ? Color.clear : HushTheme.line, lineWidth: 1))
        }
    }

    // MARK: - joining and leaving

    private func start() async {
        guard !joined, let uid = session.me?.id else { return }
        joined = true
        Ringback.shared.start()
        guard let t = try? await session.token() else { return }
        let members = session.groupMembers[call.group_id] ?? [uid]
        let people = members.map { id -> GroupCallController.Participant in
            let p = session.profileFor(id)
            return GroupCallController.Participant(id: id, name: p.name, emoji: p.emoji,
                                                   joined: id == uid, connected: false)
        }
        mesh.join(callId: call.id, token: t, me: uid, kind: call.kind ?? "audio",
                  groupName: session.groupNameFor(call.group_id), participants: people)
    }

    private func hangUp() async {
        Ringback.shared.stop()
        mesh.leave()
        await session.leaveGroupCall()
        dismiss()
    }
}

// MARK: - being invited

struct IncomingGroupCallSheet: View {
    let title: String
    let who: String
    let kind: String
    let onJoin: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: kind == "video" ? "video.fill" : "phone.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundColor(HushTheme.accent)
                .frame(width: 96, height: 96)
                .background(Circle().fill(HushTheme.panel2))

            Text(title)
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(HushTheme.text)
                .multilineTextAlignment(.center)

            Text(who + " started a " + (kind == "video" ? "video" : "voice") + " call")
                .font(.system(size: 13.5))
                .foregroundColor(HushTheme.muted)
                .multilineTextAlignment(.center)

            HStack(spacing: 40) {
                Button(action: onDecline) {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(HushTheme.danger))
                }
                Button(action: onJoin) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(HushTheme.online))
                }
                .accessibilityIdentifier("joinGroupCall")
            }
            .padding(.top, 6)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .background(HushTheme.glass)
        .overlay(alignment: .top) { Rectangle().fill(HushTheme.glassStroke).frame(height: 1) }
    }
}
