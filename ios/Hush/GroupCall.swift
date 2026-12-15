import Foundation
import SwiftUI
import AVFoundation
import WebRTC

/* Group calls on the iPhone.

   The one-to-one call in Call.swift holds a single peer connection. A group call
   is a mesh: every participant holds one connection to every other participant,
   signalled over one broadcast channel for the call. Three people means three
   connections, four means six. Joining adds connections, leaving closes them, and
   nobody restarts the call to do it.

   Signalling is deliberately dumb so it cannot half-fail: each broadcast carries
   `from` and, for the ones that are addressed, `to`. A peer ignores anything not
   addressed to it. The lower user id in a pair sends the offer, so both sides
   never offer at once. */

@MainActor
final class GroupCallController: NSObject, ObservableObject {

    struct Participant: Identifiable, Hashable {
        let id: String
        var name: String
        var emoji: String
        var joined: Bool
        var connected: Bool
    }

    enum State: String {
        case idle
        case joining
        case live
        case ended
        case failed
    }

    @Published var state: State = .idle
    @Published var kind = "audio"
    @Published var participants: [Participant] = []
    @Published var muted = false
    @Published var speaker = false
    @Published var videoOn = false
    @Published var seconds = 0
    @Published var detail = ""
    @Published var callId = ""
    @Published var groupName = ""
    @Published var localView: RTCMTLVideoView?

    private let turnUser = "a02be1ae-3aac-4d64-9c26-3853178196aa"
    private let turnPass = "39bb63a8d144cf2f2da59f611dcc35d2"

    private var channel: CallChannel?
    private var factory: RTCPeerConnectionFactory?
    private var connections: [String: RTCPeerConnection] = [:]
    private var delegates: [String: GroupPeerDelegate] = [:]
    private var pendingCandidates: [String: [RTCIceCandidate]] = [:]
    /// One offer per peer, so the directed hello below cannot cause two.
    private var offered: Set<String> = []
    private var views: [String: RTCMTLVideoView] = [:]
    private var localAudio: RTCAudioTrack?
    private var localVideo: RTCVideoTrack?
    private var capturer: RTCCameraVideoCapturer?
    private var timer: Timer?
    private var me = ""
    private var token = ""

    // MARK: - lifecycle

    func join(callId: String, token: String, me: String, kind: String, groupName: String, participants: [Participant]) {
        self.callId = callId
        self.token = token
        self.me = me
        self.kind = kind
        self.groupName = groupName
        self.participants = participants
        self.state = .joining

        RTCInitializeSSL()
        let factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
        self.factory = factory

        let channel = CallChannel(callId: "group-" + callId)
        self.channel = channel
        channel.onEvent = { [weak self] event, payload in
            Task { @MainActor in self?.handle(event: event, payload: payload) }
        }
        channel.onStatus = { _ in }
        channel.join(token: token) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.channel?.broadcast("hello", ["from": self.me, "kind": self.kind])
                self.state = .live
                self.startTimer()
            }
        }
    }

    func leave() {
        if !callId.isEmpty, !me.isEmpty {
            channel?.broadcast("bye", ["from": me])
        }
        for (_, pc) in connections { pc.close() }
        connections.removeAll()
        delegates.removeAll()
        views.removeAll()
        pendingCandidates.removeAll()
        capturer?.stopCapture()
        capturer = nil
        localAudio = nil
        localVideo = nil
        timer?.invalidate()
        timer = nil
        channel?.leave()
        channel = nil
        state = .ended
    }

    // MARK: - signalling

    private func handle(event: String, payload: [String: Any]) {
        let from = payload["from"] as? String ?? ""
        guard !from.isEmpty, from != me else { return }
        let to = payload["to"] as? String ?? ""
        if !to.isEmpty, to != me { return }

        switch event {
        case "hello":
            /* Both sides would offer on hello, so only the lower id does. A
               hello said before someone joined is never heard by them, so when
               the later joiner is the lower id nobody would offer: answering a
               hello from a higher id with one addressed back to it closes that
               hole, and offered keeps it to a single offer. */
            if me < from { offer(to: from) }
            else if !offered.contains(from) {
                channel?.broadcast("hello", ["from": me, "to": from, "kind": kind])
            }
        case "offer":
            if let sdp = payload["sdp"] as? String {
                answer(to: from, sdp: sdp)
            }
        case "answer":
            if let sdp = payload["sdp"] as? String {
                let desc = RTCSessionDescription(type: .answer, sdp: sdp)
                connections[from]?.setRemoteDescription(desc) { [weak self] error in
                    guard let self, error == nil else { return }
                    Task { @MainActor in self.flushCandidates(from: from) }
                }
            }
        case "candidate":
            if let sdp = payload["candidate"] as? String,
               let mid = payload["mid"] as? String {
                let index = (payload["index"] as? NSNumber)?.int32Value ?? 0
                let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: index, sdpMid: mid)
                if let pc = connections[from] {
                    pc.add(candidate)
                } else {
                    pendingCandidates[from, default: []].append(candidate)
                }
            }
        case "bye":
            drop(from)
        default:
            break
        }
    }

    private func connection(to peer: String) -> RTCPeerConnection? {
        if let existing = connections[peer] { return existing }
        guard let factory else { return nil }

        let config = RTCConfiguration()
        config.iceServers = [
            RTCIceServer(urlStrings: ["turns:eu-central.turnix.io:443?transport=tcp"], username: turnUser, credential: turnPass),
            RTCIceServer(urlStrings: ["turn:eu-central.turnix.io:3478?transport=tcp"], username: turnUser, credential: turnPass),
            RTCIceServer(urlStrings: ["turn:eu-central.turnix.io:3478?transport=udp"], username: turnUser, credential: turnPass),
            RTCIceServer(urlStrings: ["stun:stun.turnix.io:3478"]),
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])
        ]
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": kind == "video" ? "true" : "false"],
            optionalConstraints: nil
        )
        guard let pc = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else { return nil }

        let delegate = GroupPeerDelegate(peer: peer)
        delegate.onCandidate = { [weak self] candidate in
            Task { @MainActor in
                self?.channel?.broadcast("candidate", [
                    "from": self?.me ?? "",
                    "to": peer,
                    "candidate": candidate.sdp,
                    "mid": candidate.sdpMid ?? "",
                    "index": candidate.sdpMLineIndex
                ])
            }
        }
        delegate.onVideo = { [weak self] track in
            Task { @MainActor in self?.attach(track: track, from: peer) }
        }
        delegate.onState = { [weak self] connected in
            Task { @MainActor in self?.mark(peer: peer, connected: connected) }
        }
        pc.delegate = delegate
        delegates[peer] = delegate
        connections[peer] = pc

        /* one microphone and one camera for the whole call, added to every
           connection, so a four person call still captures once */
        if localAudio == nil {
            let source = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
            localAudio = factory.audioTrack(with: source, trackId: "group-audio")
        }
        if let audio = localAudio { pc.add(audio, streamIds: ["hush"]) }

        if kind == "video" {
            if localVideo == nil {
                let source = factory.videoSource()
                let track = factory.videoTrack(with: source, trackId: "group-video")
                localVideo = track
                let cap = RTCCameraVideoCapturer(delegate: source)
                capturer = cap
                if AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                   let device = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position == .front }) ?? RTCCameraVideoCapturer.captureDevices().first,
                   let format = RTCCameraVideoCapturer.supportedFormats(for: device).last {
                    let fps = min(30, Int(format.videoSupportedFrameRateRanges.first?.maxFrameRate ?? 30))
                    cap.startCapture(with: device, format: format, fps: fps) { _ in }
                }
                let local = RTCMTLVideoView(frame: .zero)
                local.videoContentMode = .scaleAspectFill
                local.transform = CGAffineTransform(scaleX: -1, y: 1)
                track.add(local)
                localView = local
            }
            if let video = localVideo { pc.add(video, streamIds: ["hush"]) }
        }
        return pc
    }

    private func offer(to peer: String) {
        if offered.contains(peer) { return }
        offered.insert(peer)
        guard let pc = connection(to: peer) else { return }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc.offer(for: constraints) { [weak self] desc, error in
            guard let self, let desc, error == nil else { return }
            pc.setLocalDescription(desc) { _ in
                Task { @MainActor in
                    self.channel?.broadcast("offer", ["from": self.me, "to": peer, "sdp": desc.sdp])
                }
            }
        }
    }

    private func answer(to peer: String, sdp: String) {
        guard let pc = connection(to: peer) else { return }
        let remote = RTCSessionDescription(type: .offer, sdp: sdp)
        pc.setRemoteDescription(remote) { [weak self] error in
            guard let self, error == nil else { return }
            Task { @MainActor in self.flushCandidates(from: peer) }
            let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
            pc.answer(for: constraints) { desc, error in
                guard let desc, error == nil else { return }
                pc.setLocalDescription(desc) { _ in
                    Task { @MainActor in
                        self.channel?.broadcast("answer", ["from": self.me, "to": peer, "sdp": desc.sdp])
                    }
                }
            }
        }
    }

    private func flushCandidates(from peer: String) {
        guard let pc = connections[peer], let queued = pendingCandidates[peer] else { return }
        for candidate in queued { pc.add(candidate) }
        pendingCandidates[peer] = []
    }

    private func drop(_ peer: String) {
        connections[peer]?.close()
        connections[peer] = nil
        delegates[peer] = nil
        views[peer] = nil
        if let index = participants.firstIndex(where: { $0.id == peer }) {
            participants[index].joined = false
            participants[index].connected = false
        }
    }

    private func mark(peer: String, connected: Bool) {
        if let index = participants.firstIndex(where: { $0.id == peer }) {
            participants[index].connected = connected
        }
    }

    private func attach(track: RTCVideoTrack, from peer: String) {
        let view = views[peer] ?? RTCMTLVideoView(frame: .zero)
        view.videoContentMode = .scaleAspectFill
        track.add(view)
        views[peer] = view
        /* republish so the grid redraws with the new tile */
        participants = participants
    }

    // MARK: - controls

    func setMuted(_ value: Bool) {
        muted = value
        localAudio?.isEnabled = !value
    }

    func setVideo(_ value: Bool) {
        videoOn = value
        localVideo?.isEnabled = value
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.seconds += 1 }
        }
    }

    var clock: String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }

    func view(for peer: String) -> RTCMTLVideoView? { views[peer] }
}

/// One delegate per peer connection: WebRTC keeps a weak delegate, so the
/// controller holds these or callbacks silently stop.
final class GroupPeerDelegate: NSObject, RTCPeerConnectionDelegate {
    let peer: String
    var onCandidate: ((RTCIceCandidate) -> Void)?
    var onVideo: ((RTCVideoTrack) -> Void)?
    var onState: ((Bool) -> Void)?

    init(peer: String) {
        self.peer = peer
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        switch newState {
        case .connected, .completed: onState?(true)
        case .failed, .closed, .disconnected: onState?(false)
        default: break
        }
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        onCandidate?(candidate)
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        if let track = rtpReceiver.track as? RTCVideoTrack { onVideo?(track) }
    }
}
