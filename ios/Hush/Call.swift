import Foundation
import SwiftUI
import AVFoundation
import AVKit
import ReplayKit
import CoreMedia
import WebRTC

struct CallRow: Codable, Identifiable, Hashable {
    let id: String
    var caller: String? = nil
    var callee: String? = nil
    var kind: String? = nil
    var status: String? = nil
    var created_at: String? = nil
}

/// A Supabase Realtime broadcast channel, used for call signalling.
@MainActor
final class CallChannel {
    private let anonKey = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"
    private let endpoint = "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket"
    private let topic: String
    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var loop: Task<Void, Never>?
    private var refCount = 0

    var onEvent: ((String, [String: Any]) -> Void)?

    init(callId: String) {
        topic = "realtime:call-" + callId
    }

    func join(token: String) {
        guard var parts = URLComponents(string: endpoint) else { return }
        parts.queryItems = [
            URLQueryItem(name: "apikey", value: anonKey),
            URLQueryItem(name: "vsn", value: "1.0.0")
        ]
        guard let url = parts.url else { return }
        let socket = session.webSocketTask(with: url)
        self.socket = socket
        socket.resume()

        loop = Task { [weak self] in
            guard let self else { return }
            self.send([
                "topic": self.topic,
                "event": "phx_join",
                "payload": ["config": ["broadcast": ["self": false], "presence": ["key": ""]], "access_token": token],
                "ref": self.nextRef()
            ])
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    self.handle(message)
                } catch {
                    break
                }
            }
        }
    }

    func leave() {
        loop?.cancel()
        loop = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    func broadcast(_ event: String, _ payload: [String: Any]) {
        send([
            "topic": topic,
            "event": "broadcast",
            "payload": ["type": "broadcast", "event": event, "payload": payload],
            "ref": nextRef()
        ])
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data?
        switch message {
        case .string(let text): data = text.data(using: .utf8)
        case .data(let raw): data = raw
        @unknown default: data = nil
        }
        guard let data,
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let object = parsed as? [String: Any] else { return }
        guard object["event"] as? String == "broadcast",
              let payload = object["payload"] as? [String: Any] else { return }
        let name = payload["event"] as? String ?? ""
        let body = payload["payload"] as? [String: Any] ?? [:]
        onEvent?(name, body)
    }

    private func send(_ payload: [String: Any]) {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { _ in }
    }

    private func nextRef() -> String {
        refCount += 1
        return String(refCount)
    }
}

/// Feeds ReplayKit screen frames into a WebRTC video source.
final class ScreenCapturer: RTCVideoCapturer {
    override init(delegate: RTCVideoCapturerDelegate) {
        super.init(delegate: delegate)
    }

    func capture(_ sample: CMSampleBuffer) {
        guard let image = CMSampleBufferGetImageBuffer(sample) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        let nanos = Int64(CMTimeGetSeconds(time) * 1_000_000_000)
        let buffer = RTCCVPixelBuffer(pixelBuffer: image)
        let frame = RTCVideoFrame(buffer: buffer, rotation: ._0, timeStampNs: nanos)
        delegate?.capturer(self, didCapture: frame)
    }
}

@MainActor
final class CallController: NSObject, ObservableObject {
    enum State: String {
        case idle
        case calling
        case ringing
        case connecting
        case live
        case ended
        case failed
    }

    @Published var state: State = .idle
    @Published var kind = "audio"
    @Published var peerName = ""
    @Published var peerEmoji = "🙂"
    @Published var muted = false
    @Published var speaker = false
    @Published var videoOn = false
    @Published var seconds = 0
    @Published var remoteView: RTCMTLVideoView?
    @Published var localView: RTCMTLVideoView?
    @Published var sharingScreen = false

    private var factory: RTCPeerConnectionFactory?
    private var pc: RTCPeerConnection?
    private var channel: CallChannel?
    private var localAudio: RTCAudioTrack?
    private var localVideo: RTCVideoTrack?
    private var capturer: RTCCameraVideoCapturer?
    private var callId: String?
    private var timer: Timer?
    private var token: String = ""
    private var me: String = ""
    private var peer: String = ""
    private var pendingCandidates: [RTCIceCandidate] = []
    private var screenCapturer: ScreenCapturer?
    private var screenTrack: RTCVideoTrack?
    private var cameraSender: RTCRtpSender?

    var onFinish: (() -> Void)?
    var onStatus: ((String) -> Void)?

    private let iceServers = [
        "stun:stun.l.google.com:19302",
        "stun:stun1.l.google.com:19302"
    ]

    // MARK: - setup

    private func prepare(token: String, me: String, peer: String, kind: String, peerName: String, peerEmoji: String) {
        self.token = token
        self.me = me
        self.peer = peer
        self.kind = kind
        self.peerName = peerName
        self.peerEmoji = peerEmoji
        muted = false
        speaker = kind == "video"
        videoOn = kind == "video"
        seconds = 0
        state = .idle
        pendingCandidates = []
        configureAudio()
    }

    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
        try? session.setActive(true)
        try? session.overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    private func buildPeer() {
        RTCInitializeSSL()
        let factory = RTCPeerConnectionFactory()
        self.factory = factory
        let config = RTCConfiguration()
        config.iceServers = iceServers.map { RTCIceServer(urlStrings: [$0]) }
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": kind == "video" ? "true" : "false"],
            optionalConstraints: nil
        )
        pc = factory.peerConnection(with: config, constraints: constraints, delegate: self)

        let audioSource = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let audio = factory.audioTrack(with: audioSource, trackId: "audio0")
        localAudio = audio
        pc?.add(audio, streamIds: ["hush"])

        if kind == "video" {
            let source = factory.videoSource()
            let track = factory.videoTrack(with: source, trackId: "video0")
            localVideo = track
            pc?.add(track, streamIds: ["hush"])
            let cap = RTCCameraVideoCapturer(delegate: source)
            capturer = cap
            if let device = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position == .front }) ?? RTCCameraVideoCapturer.captureDevices().first,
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
    }

    // MARK: - outgoing

    func start(callId: String, token: String, me: String, peer: String, kind: String, peerName: String, peerEmoji: String) {
        prepare(token: token, me: me, peer: peer, kind: kind, peerName: peerName, peerEmoji: peerEmoji)
        self.callId = callId
        state = .calling
        buildPeer()
        let channel = CallChannel(callId: callId)
        self.channel = channel
        channel.onEvent = { [weak self] name, body in
            Task { @MainActor in self?.handleEvent(name, body) }
        }
        channel.join(token: token)
        startTimer()

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self.makeOffer()
        }
    }

    private func makeOffer() {
        guard let pc else { return }
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": kind == "video" ? "true" : "false"],
            optionalConstraints: nil
        )
        pc.offer(for: constraints) { [weak self] sdp, error in
            Task { @MainActor in
                guard let self, let sdp else {
                    self?.state = .failed
                    return
                }
                pc.setLocalDescription(sdp) { _ in
                    Task { @MainActor in
                        self.channel?.broadcast("offer", ["sdp": sdp.sdp, "type": "offer"])
                    }
                }
            }
        }
    }

    // MARK: - incoming

    func answer(callId: String, token: String, me: String, peer: String, kind: String, peerName: String, peerEmoji: String) {
        prepare(token: token, me: me, peer: peer, kind: kind, peerName: peerName, peerEmoji: peerEmoji)
        self.callId = callId
        state = .connecting
        buildPeer()
        let channel = CallChannel(callId: callId)
        self.channel = channel
        channel.onEvent = { [weak self] name, body in
            Task { @MainActor in self?.handleEvent(name, body) }
        }
        channel.join(token: token)
        startTimer()
    }

    private func handleEvent(_ name: String, _ body: [String: Any]) {
        switch name {
        case "offer":
            guard let sdpString = body["sdp"] as? String else { return }
            let offer = RTCSessionDescription(type: .offer, sdp: sdpString)
            pc?.setRemoteDescription(offer) { [weak self] error in
                Task { @MainActor in
                    guard let self, error == nil, let pc = self.pc else { return }
                    let constraints = RTCMediaConstraints(
                        mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": self.kind == "video" ? "true" : "false"],
                        optionalConstraints: nil
                    )
                    pc.answer(for: constraints) { sdp, _ in
                        Task { @MainActor in
                            guard let sdp else { return }
                            pc.setLocalDescription(sdp) { _ in
                                Task { @MainActor in
                                    self.channel?.broadcast("answer", ["sdp": sdp.sdp, "type": "answer"])
                                    self.state = .connecting
                                }
                            }
                        }
                    }
                    self.flushCandidates()
                }
            }
        case "answer":
            guard let sdpString = body["sdp"] as? String else { return }
            let answer = RTCSessionDescription(type: .answer, sdp: sdpString)
            pc?.setRemoteDescription(answer) { [weak self] _ in
                Task { @MainActor in
                    self?.state = .connecting
                    self?.flushCandidates()
                }
            }
        case "candidate":
            guard let sdp = body["sdp"] as? String else { return }
            let mid = body["mid"] as? String
            let index = (body["index"] as? NSNumber)?.int32Value ?? 0
            let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: index, sdpMid: mid)
            if pc?.remoteDescription == nil {
                pendingCandidates.append(candidate)
            } else {
                pc?.add(candidate) { _ in }
            }
        case "accept":
            state = .connecting
        case "end":
            finish(status: "ended")
        default:
            break
        }
    }

    private func flushCandidates() {
        let queued = pendingCandidates
        pendingCandidates = []
        for candidate in queued {
            pc?.add(candidate) { _ in }
        }
    }

    // MARK: - controls

    func toggleMute() {
        muted.toggle()
        localAudio?.isEnabled = !muted
    }

    func toggleSpeaker() {
        speaker.toggle()
        let session = AVAudioSession.sharedInstance()
        try? session.overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    /// Share the Hush screen itself. Whole-phone sharing needs a broadcast
    /// extension and an app group, which a free Apple ID cannot sign.
    func startScreenShare() {
        guard kind == "video", !sharingScreen, let factory else { return }
        let source = factory.videoSource()
        let capturer = ScreenCapturer(delegate: source)
        let track = factory.videoTrack(with: source, trackId: "screen0")
        screenCapturer = capturer
        screenTrack = track
        cameraSender = pc?.senders.first(where: { ($0.track as? RTCVideoTrack) != nil })
        cameraSender?.track = track
        RPScreenRecorder.shared().startCapture { [weak self] sample, type, error in
            guard error == nil, type == .video else { return }
            self?.screenCapturer?.capture(sample)
        }
        sharingScreen = true
    }

    func stopScreenShare() {
        guard sharingScreen else { return }
        RPScreenRecorder.shared().stopCapture { _ in }
        if let camera = localVideo {
            cameraSender?.track = camera
        }
        sharingScreen = false
    }

    func toggleScreenShare() {
        if sharingScreen {
            stopScreenShare()
        } else {
            startScreenShare()
        }
    }

    func toggleVideo() {
        videoOn.toggle()
        localVideo?.isEnabled = videoOn
    }

    func hangUp() {
        channel?.broadcast("end", [:])
        finish(status: state == .live || state == .connecting ? "ended" : "missed")
    }

    private func finish(status: String) {
        if sharingScreen {
            RPScreenRecorder.shared().stopCapture { _ in }
            sharingScreen = false
        }
        timer?.invalidate()
        timer = nil
        capturer?.stopCapture()
        capturer = nil
        pc?.close()
        pc = nil
        localVideo = nil
        localAudio = nil
        channel?.leave()
        channel = nil
        state = status == "ended" ? .ended : .failed
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let id = callId
        callId = nil
        onFinish?()
        _ = id
        onStatus?(status)
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.state == .live { self.seconds += 1 }
            }
        }
    }

    var clock: String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }
}

extension CallController: RTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        Task { @MainActor in
            switch newState {
            case .connected, .completed:
                if state != .live {
                    state = .live
                    seconds = 0
                }
            case .failed:
                finish(status: "failed")
            case .disconnected:
                if state == .live { state = .connecting }
            default:
                break
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        Task { @MainActor in
            channel?.broadcast("candidate", [
                "sdp": candidate.sdp,
                "mid": candidate.sdpMid ?? "",
                "index": Int(candidate.sdpMLineIndex)
            ])
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        Task { @MainActor in
            if let track = stream.videoTracks.first {
                let view = RTCMTLVideoView(frame: .zero)
                view.videoContentMode = .scaleAspectFill
                track.add(view)
                remoteView = view
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        Task { @MainActor in
            if let track = rtpReceiver.track as? RTCVideoTrack {
                let view = RTCMTLVideoView(frame: .zero)
                view.videoContentMode = .scaleAspectFill
                track.add(view)
                remoteView = view
            }
        }
    }

    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
}

/// The system audio route picker, so he can send the call to a headset or the speaker.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.activeTintColor = .white
        view.tintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct CallView: View {
    @ObservedObject var call: CallController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x14141A), Color(hex: 0x0A0A0C)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if call.kind == "video", let remote = call.remoteView {
                VideoBox(view: remote)
                    .ignoresSafeArea()
            }

            VStack(spacing: 18) {
                Spacer(minLength: 40)

                if call.kind != "video" || call.remoteView == nil {
                    Text(call.peerEmoji)
                        .font(.system(size: 64))
                        .frame(width: 132, height: 132)
                        .background(Circle().fill(HushTheme.panel2))
                        .overlay(Circle().stroke(HushTheme.line2, lineWidth: 1))
                }

                Text(call.peerName)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)

                Text(statusText)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))

                Spacer()

                if call.kind == "video", let local = call.localView {
                    VideoBox(view: local)
                        .frame(width: 108, height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.bottom, 8)
                }

                controls
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 24)
        }
    }

    private var statusText: String {
        switch call.state {
        case .calling: return "Calling…"
        case .ringing: return "Ringing…"
        case .connecting: return "Connecting…"
        case .live: return call.clock
        case .ended: return "Call ended"
        case .failed: return "Call failed"
        case .idle: return ""
        }
    }

    private var controls: some View {
        VStack(spacing: 22) {
            HStack(spacing: 26) {
                circleButton(call.muted ? "mic.slash.fill" : "mic.fill", active: call.muted) {
                    call.toggleMute()
                }

                circleButton(call.speaker ? "speaker.wave.2.fill" : "speaker.fill", active: call.speaker) {
                    call.toggleSpeaker()
                }

                RoutePicker()
                    .frame(width: 34, height: 34)
                    .padding(14)
                    .background(Circle().fill(Color.white.opacity(0.12)))

                if call.kind == "video" {
                    circleButton(call.videoOn ? "video.fill" : "video.slash.fill", active: !call.videoOn) {
                        call.toggleVideo()
                    }

                    circleButton("rectangle.on.rectangle", active: call.sharingScreen) {
                        call.toggleScreenShare()
                    }
                }
            }

            Button {
                call.hangUp()
                dismiss()
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(HushTheme.danger))
            }
        }
    }

    private func circleButton(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 62, height: 62)
                .background(Circle().fill(active ? Color.white.opacity(0.30) : Color.white.opacity(0.12)))
        }
    }
}

struct VideoBox: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct IncomingCallSheet: View {
    @ObservedObject var call: CallController
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(call.peerEmoji)
                .font(.system(size: 54))
                .frame(width: 108, height: 108)
                .background(Circle().fill(HushTheme.panel2))

            Text(call.peerName)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(HushTheme.text)

            Text(call.kind == "video" ? "Incoming video call" : "Incoming call")
                .font(.system(size: 14))
                .foregroundColor(HushTheme.muted)

            HStack(spacing: 40) {
                Button(action: onDecline) {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(HushTheme.danger))
                }

                Button(action: onAccept) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(HushTheme.online))
                }
            }
            .padding(.top, 8)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(HushTheme.panel)
    }
}
