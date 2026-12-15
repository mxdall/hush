import Foundation
import SwiftUI
import AVFoundation
import AVKit
import ReplayKit
import CoreMedia
import WebRTC

/// The sound the caller hears while the call is being placed: a two-tone
/// ringback, two seconds on and four off, generated in memory so it needs no
/// audio asset in the bundle.
@MainActor
final class Ringback {
    static let shared = Ringback()

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var running = false

    func start() {
        if running { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
              let buffer = Ringback.pattern(format: format) else { return }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
            player.play()
            self.engine = engine
            self.player = player
            running = true
        } catch {
            running = false
        }
    }

    func stop() {
        if !running { return }
        running = false
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }

    private static func pattern(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let onSeconds = 2.0
        let offSeconds = 4.0
        let frames = AVAudioFrameCount((onSeconds + offSeconds) * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        guard let samples = buffer.floatChannelData?[0] else { return nil }
        let onFrames = Int(onSeconds * rate)
        for i in 0..<Int(frames) {
            if i < onFrames {
                let t = Double(i) / rate
                let edge = min(t / 0.04, (onSeconds - t) / 0.04)
                let envelope = max(0, min(1, edge))
                let tone = sin(2 * Double.pi * 440 * t) * 0.5 + sin(2 * Double.pi * 480 * t) * 0.5
                samples[i] = Float(tone * 0.17 * envelope)
            } else {
                samples[i] = 0
            }
        }
        return buffer
    }
}

struct CallRow: Codable, Identifiable, Hashable {
    let id: String
    var caller: String? = nil
    var callee: String? = nil
    var kind: String? = nil
    var status: String? = nil
    var created_at: String? = nil
}

/// A Supabase Realtime broadcast channel, used for call signalling.
/// The topic and the event names must match the web client exactly:
/// topic realtime:hush-call-<id>, events offer / answer / ice / accept / end.
@MainActor
final class CallChannel {
    private let anonKey = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"
    private let endpoint = "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket"
    private let topic: String
    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var loop: Task<Void, Never>?
    private var refCount = 0
    private var joinRef = ""
    private var outbox: [[String: Any]] = []
    private var ready = false
    private var onReady: (() -> Void)?

    var onEvent: ((String, [String: Any]) -> Void)?
    var onStatus: ((String) -> Void)?

    init(callId: String) {
        topic = "realtime:hush-call-" + callId
    }

    func join(token: String, onReady: @escaping () -> Void) {
        self.onReady = onReady
        guard var parts = URLComponents(string: endpoint) else { return }
        parts.queryItems = [
            URLQueryItem(name: "apikey", value: anonKey),
            URLQueryItem(name: "vsn", value: "1.0.0")
        ]
        guard let url = parts.url else { return }
        let socket = session.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        joinRef = nextRef()

        loop = Task { [weak self] in
            guard let self else { return }
            self.send([
                "topic": self.topic,
                "event": "phx_join",
                "payload": ["config": ["broadcast": ["self": false], "presence": ["key": ""]], "access_token": token],
                "ref": self.joinRef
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

        /* Supabase drops a broadcast sent before the join reply lands. The web
           client waits for SUBSCRIBED for the same reason. If the reply never
           comes, send anyway rather than hang on "Calling...". */
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !self.ready { self.becameReady() }
        }
    }

    func leave() {
        loop?.cancel()
        loop = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        ready = false
        outbox = []
    }

    func broadcast(_ event: String, _ payload: [String: Any]) {
        let message: [String: Any] = [
            "topic": topic,
            "event": "broadcast",
            "payload": ["type": "broadcast", "event": event, "payload": payload],
            "ref": nextRef()
        ]
        if ready {
            send(message)
        } else {
            outbox.append(message)
        }
    }

    private func becameReady() {
        guard !ready else { return }
        ready = true
        onReady?()
        let queued = outbox
        outbox = []
        for message in queued { send(message) }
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
        let event = object["event"] as? String ?? ""
        if event == "phx_reply" {
            guard (object["ref"] as? String) == joinRef else { return }
            let payload = object["payload"] as? [String: Any] ?? [:]
            if payload["status"] as? String == "ok" {
                becameReady()
            } else {
                onStatus?("Could not reach the call server.")
            }
            return
        }
        if event == "phx_error" || event == "phx_close" {
            onStatus?("Could not reach the call server.")
            return
        }
        guard event == "broadcast",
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

    @Published var state: State = .idle {
        didSet {
            /* Ringback belongs to the caller: it starts the moment the call is
               placed and stops the moment the call stops being placed. */
            if state == .calling {
                Ringback.shared.start()
            } else {
                Ringback.shared.stop()
            }
        }
    }
    @Published var kind = "audio"
    @Published var peerName = ""
    @Published var peerEmoji = "🙂"
    @Published var muted = false
    @Published var speaker = false
    @Published var videoOn = false
    /// Which camera is capturing. The local preview is mirrored only for the
    /// front one, so the transform follows this.
    @Published var usingFront = true
    @Published var seconds = 0
    @Published var remoteView: RTCMTLVideoView?
    @Published var localView: RTCMTLVideoView?
    @Published var sharingScreen = false
    /// Why a call stopped. Shown on the call screen so a failed call is never
    /// just a frozen "Calling...".
    @Published var detail = ""
    @Published var screenFrames = 0
    @Published var remoteVideo = false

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
    private var localCandidates: [RTCIceCandidate] = []
    private var screenCapturer: ScreenCapturer?
    private var screenTrack: RTCVideoTrack?
    private var cameraSender: RTCRtpSender?
    private var connectTimer: Timer?

    var onFinish: (() -> Void)?
    var onStatus: ((String) -> Void)?

    /* Same relays as the web client. Egyptian mobile networks usually allow
       only outbound 443 and drop UDP, so the TLS turn server comes first. */
    private let turnUser = "a02be1ae-3aac-4d64-9c26-3853178196aa"
    private let turnPass = "39bb63a8d144cf2f2da59f611dcc35d2"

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
        detail = ""
        screenFrames = 0
        remoteVideo = false
        pendingCandidates = []
        localCandidates = []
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
        /* The plain initialiser builds a factory with no video encoder or
           decoder, so video tracks exist but no frame is ever encoded and
           nothing arrives on the other side. Both factories are required. */
        let factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
        self.factory = factory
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
            usingFront = true
            /* Touching the camera without permission kills the process, so the
               capture only starts once access is authorised. */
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
    }

    // MARK: - outgoing

    func start(callId: String, token: String, me: String, peer: String, kind: String, peerName: String, peerEmoji: String) {
        prepare(token: token, me: me, peer: peer, kind: kind, peerName: peerName, peerEmoji: peerEmoji)
        self.callId = callId
        state = .calling
        Task { @MainActor in
            /* The microphone prompt has to be answered before any capture, and
               a denied permission must show on screen, not freeze the call. */
            if let blocked = await ensureMediaAccess() {
                fail(blocked)
                return
            }
            guard self.state == .calling else { return }
            self.buildPeer()
            let channel = CallChannel(callId: callId)
            self.channel = channel
            channel.onEvent = { [weak self] name, body in
                Task { @MainActor in self?.handleEvent(name, body) }
            }
            channel.onStatus = { [weak self] reason in
                Task { @MainActor in self?.detail = reason }
            }
            self.startTimer()
            self.startConnectTimeout()
            channel.join(token: token) { [weak self] in
                Task { @MainActor in self?.sendOffer() }
            }
        }
    }

    private func ensureMediaAccess() async -> String? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            if !(await AVCaptureDevice.requestAccess(for: .audio)) {
                return "Microphone is off. Allow it in Settings \u{203A} Hush."
            }
        default:
            return "Microphone is off. Allow it in Settings \u{203A} Hush."
        }
        if kind == "video" {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                break
            case .notDetermined:
                if !(await AVCaptureDevice.requestAccess(for: .video)) {
                    return "Camera is off. Allow it in Settings \u{203A} Hush."
                }
            default:
                return "Camera is off. Allow it in Settings \u{203A} Hush."
            }
        }
        return nil
    }

    private func fail(_ reason: String) {
        detail = reason
        state = .failed
        channel?.broadcast("end", [:])
        connectTimer?.invalidate()
        connectTimer = nil
    }

    private func startConnectTimeout() {
        connectTimer?.invalidate()
        connectTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.state == .calling || self.state == .connecting else { return }
                self.detail = "Could not connect."
            }
        }
    }

    private func sendOffer() {
        guard let pc else { return }
        guard pc.localDescription == nil else { return }
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": kind == "video" ? "true" : "false"],
            optionalConstraints: nil
        )
        pc.offer(for: constraints) { [weak self] sdp, error in
            Task { @MainActor in
                guard let self else { return }
                guard let sdp, error == nil else {
                    self.fail("Could not start the call.")
                    return
                }
                pc.setLocalDescription(sdp) { setError in
                    Task { @MainActor in
                        guard setError == nil else {
                            self.fail("Could not start the call.")
                            return
                        }
                        self.channel?.broadcast("offer", ["type": "offer", "sdp": sdp.sdp])
                        if self.state != .live { self.state = .calling }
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
        Task { @MainActor in
            if let blocked = await ensureMediaAccess() {
                fail(blocked)
                return
            }
            guard self.state == .connecting else { return }
            self.buildPeer()
            let channel = CallChannel(callId: callId)
            self.channel = channel
            channel.onEvent = { [weak self] name, body in
                Task { @MainActor in self?.handleEvent(name, body) }
            }
            channel.onStatus = { [weak self] reason in
                Task { @MainActor in self?.detail = reason }
            }
            self.startTimer()
            self.startConnectTimeout()
            channel.join(token: token) { [weak self] in
                Task { @MainActor in self?.channel?.broadcast("accept", ["from": me]) }
            }
        }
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
        case "ice", "candidate":
            /* The web sends {candidate, sdpMid, sdpMLineIndex}. Accept the
               older {sdp, mid, index} shape too so neither side breaks. */
            guard let sdp = (body["candidate"] as? String) ?? (body["sdp"] as? String) else { return }
            let mid = (body["sdpMid"] as? String) ?? (body["mid"] as? String)
            let index = (body["sdpMLineIndex"] as? NSNumber)?.int32Value
                ?? (body["index"] as? NSNumber)?.int32Value
                ?? 0
            let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: index, sdpMid: mid)
            if pc?.remoteDescription == nil {
                pendingCandidates.append(candidate)
            } else {
                pc?.add(candidate) { _ in }
            }
        case "accept":
            if state != .live { state = .connecting }
            /* The callee only joins the channel when it accepts, so an offer
               sent before that is dropped. Re-send it with the candidates we
               already gathered; the web caller offers here for the same reason. */
            if let local = pc?.localDescription {
                channel?.broadcast("offer", ["type": "offer", "sdp": local.sdp])
                for candidate in localCandidates { broadcast(candidate) }
            } else {
                sendOffer()
            }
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
        guard !sharingScreen else { return }
        guard kind == "video" else {
            detail = "Screen sharing needs a video call."
            return
        }
        guard let factory, let pc else {
            detail = "Screen sharing needs a live call."
            return
        }
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            detail = "Screen sharing is not available on this device."
            return
        }
        /* Capture audio would fight the call's own audio. */
        recorder.isMicrophoneEnabled = false

        let source = factory.videoSource()
        let capturer = ScreenCapturer(delegate: source)
        let track = factory.videoTrack(with: source, trackId: "screen0")

        /* Swap the camera out of the video sender. If the call has no video
           sender yet there is nothing to swap, so add one and renegotiate -
           the old code did nothing here and still showed the button as on. */
        if let sender = pc.senders.first(where: { ($0.track as? RTCVideoTrack) != nil }) {
            sender.track = track
            cameraSender = sender
        } else {
            pc.add(track, streamIds: ["hush"])
            cameraSender = pc.senders.first(where: { ($0.track as? RTCVideoTrack) != nil })
            renegotiate()
        }
        screenCapturer = capturer
        screenTrack = track

        recorder.startCapture { [weak self] sample, type, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.detail = "Screen sharing stopped: \(error.localizedDescription)"
                    self.sharingScreen = false
                    return
                }
                guard type == .video else { return }
                self.screenFrames += 1
                self.screenCapturer?.capture(sample)
            }
        } completionHandler: { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.sharingScreen = false
                    self.detail = "Screen sharing did not start: \(error.localizedDescription)"
                } else {
                    self.sharingScreen = true
                }
            }
        }
    }

    /// Used when the call has no video sender to swap into (an audio call that
    /// turned on the camera, or a sender that was never negotiated).
    private func renegotiate() {
        guard let pc else { return }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc.offer(for: constraints) { [weak self] sdp, error in
            Task { @MainActor in
                guard let self, let sdp, error == nil else { return }
                pc.setLocalDescription(sdp) { setError in
                    Task { @MainActor in
                        guard setError == nil else { return }
                        self.channel?.broadcast("offer", ["type": "offer", "sdp": sdp.sdp])
                    }
                }
            }
        }
    }

    func stopScreenShare() {
        guard sharingScreen else { return }
        RPScreenRecorder.shared().stopCapture { _ in }
        if let camera = localVideo, let sender = cameraSender {
            sender.track = camera
        }
        sharingScreen = false
        screenCapturer = nil
        screenTrack = nil
        detail = ""
    }

    func toggleScreenShare() {
        if sharingScreen {
            stopScreenShare()
        } else {
            startScreenShare()
        }
    }

    /// Front to back and back to front during a video call. The same video
    /// track keeps going and only the capture device changes, so the other side
    /// sees no renegotiation and no black frame beyond the switch itself.
    func flipCamera() {
        guard kind == "video", let cap = capturer else { return }
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard devices.count > 1 else { return }
        let want: AVCaptureDevice.Position = usingFront ? .back : .front
        guard let device = devices.first(where: { $0.position == want }) else { return }
        guard let format = RTCCameraVideoCapturer.supportedFormats(for: device).last else { return }
        let fps = min(30, Int(format.videoSupportedFrameRateRanges.first?.maxFrameRate ?? 30))
        usingFront = !usingFront
        cap.stopCapture()
        cap.startCapture(with: device, format: format, fps: fps) { _ in }
        localView?.transform = usingFront ? CGAffineTransform(scaleX: -1, y: 1) : .identity
    }

    func toggleVideo() {
        videoOn.toggle()
        localVideo?.isEnabled = videoOn
    }

    /// Turn a voice call into a video call: build the video track that a voice
    /// call never had, start the camera, show the preview and renegotiate.
    func enableVideo() {
        guard kind != "video" else { return }
        Task { @MainActor in
            if let blocked = await ensureMediaAccess() {
                fail(blocked)
                return
            }
            guard let factory, let pc else { return }
            let source = factory.videoSource()
            let track = factory.videoTrack(with: source, trackId: "video0")
            localVideo = track
            pc.add(track, streamIds: ["hush"])
            let cap = RTCCameraVideoCapturer(delegate: source)
            capturer = cap
            usingFront = true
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
            kind = "video"
            videoOn = true
            speaker = true
            configureAudio()
            /* the other side has to be told: a new track means a new offer */
            let constraints = RTCMediaConstraints(
                mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": "true"],
                optionalConstraints: nil
            )
            pc.offer(for: constraints) { [weak self] sdp, _ in
                guard let self, let sdp else { return }
                pc.setLocalDescription(sdp) { _ in
                    Task { @MainActor in
                        self.channel?.broadcast("offer", ["type": "offer", "sdp": sdp.sdp])
                    }
                }
            }
        }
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
        connectTimer?.invalidate()
        connectTimer = nil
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
            self.localCandidates.append(candidate)
            self.broadcast(candidate)
        }
    }

    private func broadcast(_ candidate: RTCIceCandidate) {
        channel?.broadcast("ice", [
            "candidate": candidate.sdp,
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": Int(candidate.sdpMLineIndex),
            "usernameFragment": NSNull()
        ])
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        Task { @MainActor in
            if let track = stream.videoTracks.first {
                self.attachRemote(track)
            }
        }
    }

    private func attachRemote(_ track: RTCVideoTrack) {
        let view = RTCMTLVideoView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        view.videoContentMode = .scaleAspectFill
        view.clipsToBounds = true
        track.add(view)
        remoteView = view
        remoteVideo = true
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        Task { @MainActor in
            if let track = rtpReceiver.track as? RTCVideoTrack {
                self.attachRemote(track)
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
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x0B0B0E), Color(hex: 0x040405)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if let remote = call.remoteView {
                VideoBox(view: remote)
                    .ignoresSafeArea()
            }

            VStack(spacing: 18) {
                Spacer(minLength: 40)

                if call.remoteView == nil {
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

                if !call.detail.isEmpty {
                    Text(call.detail)
                        .font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .foregroundColor(HushTheme.danger)
                        .padding(.horizontal, 12)
                }

                if call.kind == "video", call.state == .live, !call.remoteVideo {
                    Text("Their video has not arrived yet.")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.5))
                }

                if Session.callLog {
                    Text(callDiagnostics)
                        .font(.system(size: 10, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white.opacity(0.45))
                        .padding(.horizontal, 12)
                        .accessibilityIdentifier("callDiagnostics")
                }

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
        .overlay(alignment: .topLeading) {
            if call.state != .ended && call.state != .failed {
                Button {
                    session.minimizeCall()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .padding(.leading, 18)
                .padding(.top, 6)
                .accessibilityIdentifier("minimizeCall")
            }
        }
    }

    private var callDiagnostics: String {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "mic ok" : "mic no"
        let cam = AVCaptureDevice.authorizationStatus(for: .video) == .authorized ? "cam ok" : "cam no"
        let remote = call.remoteVideo ? "remote on" : "remote off"
        let share = call.sharingScreen ? "share on \(call.screenFrames)f" : "share off"
        return "\(mic) · \(cam) · \(remote) · \(share)"
    }

    private var statusText: String {
        switch call.state {
        case .calling: return "Calling…"
        case .ringing: return "Ringing…"
        case .connecting: return "Connecting…"
        case .live: return call.sharingScreen ? "Sharing screen · \(call.clock)" : call.clock
        case .ended: return "Call ended"
        case .failed: return "Call failed"
        case .idle: return ""
        }
    }

    private var controls: some View {
        VStack(spacing: 22) {
            /* a video call has six controls, so they get tighter and smaller or
               the last one falls off the edge of a phone */
            HStack(spacing: call.kind == "video" ? 12 : 26) {
                circleButton(call.muted ? "mic.slash.fill" : "mic.fill", active: call.muted) {
                    call.toggleMute()
                }

                circleButton(call.speaker ? "speaker.wave.2.fill" : "speaker.fill", active: call.speaker) {
                    call.toggleSpeaker()
                }

                RoutePicker()
                    .frame(width: call.kind == "video" ? 30 : 34, height: call.kind == "video" ? 30 : 34)
                    .padding(call.kind == "video" ? 11 : 14)
                    .background(Circle().fill(Color.white.opacity(0.12)))

                /* a voice call gets a camera button: pressing it builds the
                   video track the call never had, rather than only flipping a
                   flag on a track that does not exist */
                if call.kind != "video" {
                    circleButton("video.fill", active: false) {
                        call.enableVideo()
                    }
                    .accessibilityIdentifier("startVideo")
                }

                if call.kind == "video" {
                    circleButton(call.videoOn ? "video.fill" : "video.slash.fill", active: !call.videoOn) {
                        call.toggleVideo()
                    }

                    circleButton("camera.rotate", active: false) {
                        call.flipCamera()
                    }
                    .accessibilityIdentifier("flipCamera")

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
                .frame(width: call.kind == "video" ? 52 : 62, height: call.kind == "video" ? 52 : 62)
                .background(Circle().fill(active ? Color.white.opacity(0.30) : Color.white.opacity(0.12)))
        }
    }
}

struct VideoBox: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.clipsToBounds = true
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(view)
        return container
    }

    /* updateUIView used to be empty, so when the peer connection handed over a
       different renderer the old one stayed on screen and the new track was
       never shown. */
    func updateUIView(_ container: UIView, context: Context) {
        if view.superview !== container {
            view.removeFromSuperview()
            container.addSubview(view)
        }
        /* a zero-sized renderer draws nothing: it has to follow the container */
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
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
        .background(HushTheme.glass)
        .overlay(alignment: .top) { Rectangle().fill(HushTheme.glassStroke).frame(height: 1) }
    }
}

/// The minimised call: a small floating tile over the tabs. The call keeps
/// running because the controller, its peer connection and its renderers are
/// untouched - only the view that hosts the renderer changes.
struct MiniCallBar: View {
    @ObservedObject var call: CallController
    let onTap: () -> Void

    @State private var offset: CGSize = .zero
    @State private var drag: CGSize = .zero

    var body: some View {
        HStack(spacing: 10) {
            if let remote = call.remoteView {
                VideoBox(view: remote)
                    .frame(width: 62, height: 86)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text(call.peerEmoji)
                    .font(.system(size: 24))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(HushTheme.panel2))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(call.peerName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .lineLimit(1)
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundColor(HushTheme.muted)
            }

            Spacer(minLength: 6)

            Button {
                call.toggleMute()
            } label: {
                Image(systemName: call.muted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(call.muted ? 0.28 : 0.12)))
            }

            Button {
                call.hangUp()
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(HushTheme.danger))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(HushTheme.glass))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.5), radius: 16, x: 0, y: 8)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .offset(x: offset.width + drag.width, y: offset.height + drag.height)
        .gesture(
            DragGesture()
                .onChanged { drag = $0.translation }
                .onEnded { value in
                    offset.width = max(-120, min(120, offset.width + value.translation.width))
                    offset.height = max(-340, min(40, offset.height + value.translation.height))
                    drag = .zero
                }
        )
        .onTapGesture { onTap() }
        .accessibilityIdentifier("miniCallBar")
    }

    private var status: String {
        switch call.state {
        case .live: return call.sharingScreen ? "Sharing · \(call.clock)" : call.clock
        case .calling: return "Calling…"
        case .connecting: return "Connecting…"
        case .ringing: return "Ringing…"
        case .ended: return "Call ended"
        case .failed: return "Call failed"
        case .idle: return ""
        }
    }
}
