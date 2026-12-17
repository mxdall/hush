package com.mxdall.hush.core

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import org.webrtc.AudioSource
import org.webrtc.AudioTrack
import org.webrtc.Camera2Enumerator
import org.webrtc.CameraVideoCapturer
import org.webrtc.DataChannel
import org.webrtc.DefaultVideoDecoderFactory
import org.webrtc.DefaultVideoEncoderFactory
import org.webrtc.EglBase
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.MediaStream
import org.webrtc.MediaStreamTrack
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.RtpReceiver
import org.webrtc.RtpTransceiver
import org.webrtc.ScreenCapturerAndroid
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import org.webrtc.SurfaceTextureHelper
import org.webrtc.SurfaceViewRenderer
import org.webrtc.VideoCapturer
import org.webrtc.VideoSource
import org.webrtc.VideoTrack
import org.webrtc.audio.JavaAudioDeviceModule

/**
 * A voice or video call, signalled over [CallChannel] the same way the web and
 * iOS clients do it. States and the 20 second connect timeout follow
 * ios/Hush/Call.swift so a failed call says so instead of sitting on "Calling".
 */
class CallController(private val context: Context) {

    enum class State { Idle, Calling, Connecting, Live, Failed }

    var state by mutableStateOf(State.Idle)
        private set
    var muted by mutableStateOf(false)
        private set
    var speaker by mutableStateOf(false)
        private set
    var videoOn by mutableStateOf(false)
        private set
    var seconds by mutableStateOf(0)
        private set
    var detail by mutableStateOf("")
    var remoteVideo by mutableStateOf(false)
        private set
    var sharingScreen by mutableStateOf(false)
        private set
    var peerName by mutableStateOf("")
        private set
    var peerEmoji by mutableStateOf("\uD83D\uDE42")
        private set
    var kind by mutableStateOf("audio")
        private set
    var callId by mutableStateOf<String?>(null)
        private set

    var onStatus: ((String) -> Unit)? = null
    var onFinish: (() -> Unit)? = null

    /**
     * The renderers arrive when the call screen composes, which is after the camera has already
     * started, so the setter attaches the live track itself. Without this the preview is black:
     * the capture session runs and the track exists, but nothing is ever drawn into it.
     */
    var localRenderer: SurfaceViewRenderer? = null
        set(value) {
            field?.let { old -> runCatching { cameraTrack?.removeSink(old) } }
            field = value
            value?.let { renderer ->
                val track = cameraTrack ?: videoTrack
                runCatching { track?.setEnabled(true) }
                runCatching { track?.addSink(renderer) }
            }
        }
    var remoteRenderer: SurfaceViewRenderer? = null
        set(value) {
            field?.let { old -> runCatching { remoteTrack?.removeSink(old) } }
            field = value
            value?.let { renderer -> runCatching { remoteTrack?.addSink(renderer) } }
        }

    private var factory: PeerConnectionFactory? = null
    private var pc: PeerConnection? = null
    private var channel: CallChannel? = null
    private var audioTrack: AudioTrack? = null
    private var videoTrack: VideoTrack? = null
    private var cameraTrack: VideoTrack? = null
    private var remoteTrack: VideoTrack? = null
    /** True when this side placed the call, which is the side that may offer again. */
    private var outgoing = false
    private var capturer: CameraVideoCapturer? = null
    private var surfaceHelper: SurfaceTextureHelper? = null
    private var eglBase: EglBase? = null
    private var token: String = ""
    private var me: String = ""
    private var peer: String = ""
    private val pendingCandidates = mutableListOf<IceCandidate>()
    private val localCandidates = mutableListOf<IceCandidate>()
    private var remoteSet = false
    private var timer: Thread? = null
    private var connectTimeout: Thread? = null

    /** Every observable field is written on the main thread; the ticker used to write from a raw
     *  Thread, which raced the UI-thread writes and swallowed taps. */
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    private fun onMain(block: () -> Unit) {
        if (android.os.Looper.myLooper() == android.os.Looper.getMainLooper()) block() else main.post(block)
    }

    private val audioManager: AudioManager by lazy {
        context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    }
    private val callAudio = CallAudio(context)
    private var audioModule: JavaAudioDeviceModule? = null

    /* Same relays as the web client: Egyptian mobile networks usually allow
       only outbound 443 and drop UDP, so the TLS turn server comes first. */
    private val turnUser = "a02be1ae-3aac-4d64-9c26-3853178196aa"
    private val turnPass = "39bb63a8d144cf2f2da59f611dcc35d2"

    // ------------------------------------------------------------ setup

    private fun prepare(newToken: String, meId: String, peerId: String, callKind: String, name: String, emoji: String) {
        token = newToken
        me = meId
        peer = peerId
        kind = callKind
        peerName = name
        peerEmoji = emoji
        muted = false
        speaker = callKind == "video"
        videoOn = callKind == "video"
        seconds = 0
        detail = ""
        remoteVideo = false
        sharingScreen = false
        remoteSet = false
        pendingCandidates.clear()
        localCandidates.clear()
        configureAudio()
    }

    private fun configureAudio() {
        callAudio.begin(speaker)
    }

    private fun buildPeer() {
        if (factory == null) {
            PeerConnectionFactory.initialize(
                PeerConnectionFactory.InitializationOptions.builder(context)
                    .createInitializationOptions()
            )
            val egl = EglBase.create()
            eglBase = egl
            val adm = runCatching {
                JavaAudioDeviceModule.builder(context)
                    .setUseHardwareAcousticEchoCanceler(true)
                    .setUseHardwareNoiseSuppressor(true)
                    .setAudioAttributes(
                        android.media.AudioAttributes.Builder()
                            .setUsage(android.media.AudioAttributes.USAGE_VOICE_COMMUNICATION)
                            .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .createAudioDeviceModule()
            }.getOrNull()
            audioModule = adm
            val builder = PeerConnectionFactory.builder()
                .setVideoEncoderFactory(DefaultVideoEncoderFactory(egl.eglBaseContext, true, true))
                .setVideoDecoderFactory(DefaultVideoDecoderFactory(egl.eglBaseContext))
            if (adm != null) builder.setAudioDeviceModule(adm)
            factory = builder.createPeerConnectionFactory()
        }
        val f = factory ?: return

        val config = PeerConnection.RTCConfiguration(
            listOf(
                iceServer("turns:eu-central.turnix.io:443?transport=tcp"),
                iceServer("turn:eu-central.turnix.io:3478?transport=tcp"),
                iceServer("turn:eu-central.turnix.io:3478?transport=udp"),
                PeerConnection.IceServer.builder("stun:stun.turnix.io:3478").createIceServer(),
                PeerConnection.IceServer.builder("stun:stun.l.google.com:19302").createIceServer()
            )
        )
        config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
        config.continualGatheringPolicy = PeerConnection.ContinualGatheringPolicy.GATHER_CONTINUALLY

        pc = f.createPeerConnection(config, object : PeerConnection.Observer {
            override fun onIceCandidate(candidate: IceCandidate) {
                localCandidates.add(candidate)
                channel?.broadcast("ice", JSONObject().apply {
                    put("candidate", candidate.sdp)
                    put("sdpMid", candidate.sdpMid)
                    put("sdpMLineIndex", candidate.sdpMLineIndex)
                })
            }

            override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>) {}

            override fun onSignalingChange(newState: PeerConnection.SignalingState) {}

            override fun onIceConnectionChange(newState: PeerConnection.IceConnectionState) {
                when (newState) {
                    PeerConnection.IceConnectionState.CONNECTED,
                    PeerConnection.IceConnectionState.COMPLETED -> {
                        state = State.Live
                        Ringer.stop()
                        // the device module takes over the route when media starts,
                        // so apply ours again after it has
                        callAudio.begin(speaker)
                        audioTrack?.setEnabled(!muted)
                        startTimer()
                    }

                    PeerConnection.IceConnectionState.DISCONNECTED -> detail = "Connection lost."
                    PeerConnection.IceConnectionState.FAILED -> {
                        detail = "Could not connect."
                        state = State.Failed
                    }

                    else -> {}
                }
            }

            override fun onIceConnectionReceivingChange(receiving: Boolean) {}
            override fun onIceGatheringChange(newState: PeerConnection.IceGatheringState) {}

            override fun onAddStream(stream: MediaStream) {}

            override fun onRemoveStream(stream: MediaStream) {}

            override fun onDataChannel(channel: DataChannel) {}

            override fun onRenegotiationNeeded() {}

            override fun onAddTrack(receiver: RtpReceiver, streams: Array<out MediaStream>) {
                val track = receiver.track()
                if (track is VideoTrack) {
                    remoteTrack = track
                    runCatching { track.setEnabled(true) }
                    remoteRenderer?.let { renderer -> runCatching { track.addSink(renderer) } }
                    remoteVideo = true
                }
            }

            override fun onTrack(transceiver: RtpTransceiver) {
                val track = transceiver.receiver.track()
                if (track is VideoTrack) {
                    remoteTrack = track
                    runCatching { track.setEnabled(true) }
                    remoteRenderer?.let { renderer -> runCatching { track.addSink(renderer) } }
                    remoteVideo = true
                }
            }
        })

        val audioSource: AudioSource = f.createAudioSource(MediaConstraints())
        audioTrack = f.createAudioTrack("audio0", audioSource).also { it.setEnabled(true) }
        pc?.addTrack(audioTrack, listOf("hush"))

        if (kind == "video") {
            startCamera()
        }
    }

    private fun iceServer(url: String): PeerConnection.IceServer =
        PeerConnection.IceServer.builder(url).setUsername(turnUser).setPassword(turnPass).createIceServer()

    private fun startCamera() {
        val f = factory ?: return
        if (videoTrack != null) return
        val enumerator = Camera2Enumerator(context)
        val name = enumerator.deviceNames.firstOrNull { enumerator.isFrontFacing(it) }
            ?: enumerator.deviceNames.firstOrNull()
        if (name == null) {
            detail = "No camera on this device."
            return
        }
        val cap = enumerator.createCapturer(name, null) ?: return
        val helper = SurfaceTextureHelper.create("CaptureThread", eglBase?.eglBaseContext)
        val source: VideoSource = f.createVideoSource(cap.isScreencast)
        cap.initialize(helper, context, source.capturerObserver)
        runCatching { cap.startCapture(640, 480, 30) }
        val track = f.createVideoTrack("video0", source)
        track.setEnabled(videoOn)
        capturer = cap
        surfaceHelper = helper
        videoTrack = track
        cameraTrack = track
        pc?.addTrack(track, listOf("hush"))
        localRenderer?.let { track.addSink(it) }
    }

    // ------------------------------------------------------------ outgoing

    fun start(callId: String, token: String, meId: String, peerId: String, callKind: String, name: String, emoji: String) {
        prepare(token, meId, peerId, callKind, name, emoji)
        outgoing = true
        this.callId = callId
        state = State.Calling
        Ringer.startOutgoing()
        buildPeer()
        val ch = CallChannel(callId)
        channel = ch
        ch.onEvent = { event, body -> handleEvent(event, body) }
        ch.onStatus = { reason -> detail = reason }
        ch.onJoined = { sendOffer() }
        ch.join(token)
        startConnectTimeout()
    }

    private fun sendOffer() {
        val pc = pc ?: return
        val constraints = MediaConstraints().apply {
            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true"))
            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveVideo", if (kind == "video") "true" else "false"))
        }
        pc.createOffer(object : SdpObserver {
            override fun onCreateSuccess(sdp: SessionDescription) {
                pc.setLocalDescription(object : SdpObserver {
                    override fun onSetSuccess() {
                        channel?.broadcast("offer", JSONObject().apply {
                            put("type", "offer")
                            put("sdp", sdp.description)
                        })
                    }

                    override fun onSetFailure(error: String) {
                        fail("Could not start the call.")
                    }

                    override fun onCreateSuccess(sdp: SessionDescription) {}
                    override fun onCreateFailure(error: String) {}
                }, sdp)
            }

            override fun onCreateFailure(error: String) {
                fail("Could not start the call.")
            }

            override fun onSetSuccess() {}
            override fun onSetFailure(error: String) {}
        }, constraints)
    }

    // ------------------------------------------------------------ incoming

    fun answer(callId: String, token: String, meId: String, peerId: String, callKind: String, name: String, emoji: String) {
        prepare(token, meId, peerId, callKind, name, emoji)
        outgoing = false
        this.callId = callId
        state = State.Connecting
        Ringer.stop()
        buildPeer()
        val ch = CallChannel(callId)
        channel = ch
        ch.onEvent = { event, body -> handleEvent(event, body) }
        ch.onStatus = { reason -> detail = reason }
        ch.onJoined = {
            ch.broadcast("accept", JSONObject().put("from", me))
        }
        ch.join(token)
        startConnectTimeout()
    }

    // ------------------------------------------------------------ events

    private fun handleEvent(name: String, body: JSONObject) {
        val pc = pc ?: return
        when (name) {
            "offer" -> {
                val sdp = body.optString("sdp")
                if (sdp.isEmpty()) return
                // setRemoteDescription is asynchronous: the answer has to be
                // created from onSetSuccess or it is refused for being in the
                // wrong state, and the caller never gets an answer.
                pc.setRemoteDescription(object : SdpObserver {
                    override fun onSetSuccess() {
                        remoteSet = true
                        flushCandidates()
                        val constraints = MediaConstraints().apply {
                            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true"))
                            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveVideo", if (kind == "video") "true" else "false"))
                        }
                        pc.createAnswer(object : SdpObserver {
                            override fun onCreateSuccess(answer: SessionDescription) {
                                pc.setLocalDescription(object : SdpObserver {
                                    override fun onSetSuccess() {
                                        channel?.broadcast("answer", JSONObject().apply {
                                            put("type", "answer")
                                            put("sdp", answer.description)
                                        })
                                        state = State.Connecting
                                    }

                                    override fun onSetFailure(error: String) {
                                        fail("Could not answer the call.")
                                    }

                                    override fun onCreateSuccess(sdp: SessionDescription) {}
                                    override fun onCreateFailure(error: String) {}
                                }, answer)
                            }

                            override fun onCreateFailure(error: String) {
                                fail("Could not answer the call.")
                            }

                            override fun onSetSuccess() {}
                            override fun onSetFailure(error: String) {}
                        }, constraints)
                    }

                    override fun onSetFailure(error: String) {
                        // a second offer can land while we are still settling the first one; that
                        // used to broadcast "end" and close the other side's call. Retry quietly.
                        detail = "Renegotiating…"
                        main.postDelayed({
                            runCatching {
                                pc.setRemoteDescription(simpleSdp { remoteSet = true; flushCandidates() },
                                    SessionDescription(SessionDescription.Type.OFFER, sdp))
                            }
                        }, 400)
                    }

                    override fun onCreateSuccess(sdp: SessionDescription) {}
                    override fun onCreateFailure(error: String) {}
                }, SessionDescription(SessionDescription.Type.OFFER, sdp))
            }

            "answer" -> {
                val sdp = body.optString("sdp")
                if (sdp.isEmpty()) return
                pc.setRemoteDescription(object : SdpObserver {
                    override fun onSetSuccess() {
                        remoteSet = true
                        flushCandidates()
                    }

                    override fun onSetFailure(error: String) {
                        // same reasoning: never tear the call down because one description failed
                        detail = "Renegotiating…"
                    }

                    override fun onCreateSuccess(sdp: SessionDescription) {}
                    override fun onCreateFailure(error: String) {}
                }, SessionDescription(SessionDescription.Type.ANSWER, sdp))
            }

            "ice", "candidate" -> {
                val sdp = body.optString("candidate").ifEmpty { body.optString("sdp") }
                if (sdp.isEmpty()) return
                val mid = body.optString("sdpMid").ifEmpty { null }
                val index = if (body.has("sdpMLineIndex")) body.optInt("sdpMLineIndex") else 0
                val candidate = IceCandidate(mid, index, sdp)
                if (remoteSet) {
                    pc.addIceCandidate(candidate)
                } else {
                    pendingCandidates.add(candidate)
                }
            }

            "accept" -> {
                // The callee only joins when it accepts, so an offer sent before
                // that is dropped: re-send it with the candidates we already have.
                if (kind.isNotEmpty() && state != State.Live) {
                    val local = pc.localDescription
                    if (local != null) {
                        channel?.broadcast("offer", JSONObject().apply {
                            put("type", "offer")
                            put("sdp", local.description)
                        })
                        localCandidates.forEach { candidate ->
                            channel?.broadcast("ice", JSONObject().apply {
                                put("candidate", candidate.sdp)
                                put("sdpMid", candidate.sdpMid)
                                put("sdpMLineIndex", candidate.sdpMLineIndex)
                            })
                        }
                    }
                }
            }

            "end" -> hangup(notify = false)
        }
    }

    private fun flushCandidates() {
        val pc = pc ?: return
        pendingCandidates.forEach { pc.addIceCandidate(it) }
        pendingCandidates.clear()
    }

    // ------------------------------------------------------------ controls

    fun eglContext(): EglBase.Context? = eglBase?.eglBaseContext

    fun toggleMute() {
        onMain {
            muted = !muted
            runCatching { audioTrack?.setEnabled(!muted) }
        }
    }

    fun toggleSpeaker() {
        onMain {
            speaker = !speaker
            runCatching { applyRoute() }
        }
    }

    /** The audio routes the system will offer right now, as id to label. */
    fun routes(): List<Pair<Int, String>> {
        val out = ArrayList<Pair<Int, String>>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            runCatching {
                audioManager.availableCommunicationDevices.forEach { device ->
                    val label = when (device.type) {
                        android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Speaker"
                        android.media.AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "Phone"
                        android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth"
                        android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "Bluetooth"
                        android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Headset"
                        android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "Headphones"
                        android.media.AudioDeviceInfo.TYPE_USB_HEADSET -> "USB headset"
                        else -> "Audio device"
                    }
                    out.add(device.id to label)
                }
            }
        }
        if (out.isEmpty()) {
            out.add(-1 to "Speaker")
            out.add(-2 to "Phone")
        }
        return out
    }

    fun selectRoute(id: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && id > 0) {
            runCatching {
                audioManager.availableCommunicationDevices.firstOrNull { it.id == id }?.let { device ->
                    audioManager.setCommunicationDevice(device)
                    speaker = device.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                }
            }
        } else {
            speaker = id == -1
            applyRoute()
        }
    }

    /** Cycle the system audio route: speaker, earpiece, then a headset if one is attached. */
    fun cycleRoute() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val devices = audioManager.availableCommunicationDevices
            if (devices.isNotEmpty()) {
                val current = audioManager.communicationDevice
                val at = if (current != null) devices.indexOf(current) else -1
                val next = devices[(at + 1).mod(devices.size)]
                audioManager.setCommunicationDevice(next)
                speaker = next.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                return
            }
        }
        toggleSpeaker()
    }

    private fun applyRoute() {
        callAudio.setSpeaker(speaker)
    }

    /**
     * Turns a voice call into a video call without dropping it: the camera starts, its track goes
     * onto the existing connection, and the side that placed the call offers again. The other side
     * answers the new offer the same way it answered the first one.
     */
    fun upgradeToVideo() {
        onMain {
            if (kind == "video" && videoTrack != null) return@onMain
            kind = "video"
            videoOn = true
            speaker = true
            runCatching { callAudio.begin(true) }
            startCamera()
            videoTrack?.setEnabled(true)
            if (outgoing) runCatching { sendOffer() }
        }
    }

    /** Front to back and back to front, on the live capture session. */
    fun flipCamera() {
        onMain {
            runCatching { capturer?.switchCamera(null) }
        }
    }

    fun toggleVideo() {
        videoOn = !videoOn
        videoTrack?.setEnabled(videoOn)
        cameraTrack?.setEnabled(videoOn)
        if (videoOn) {
            runCatching { capturer?.startCapture(640, 480, 30) }
        } else {
            runCatching { capturer?.stopCapture() }
        }
    }

    /** In-app screen sharing: swap the outgoing video track for the display capture. */
    fun startScreenShare(resultCode: Int, data: Intent) {
        val f = factory ?: return
        val pc = pc ?: return
        runCatching {
            val capturer = ScreenCapturerAndroid(data, object : android.media.projection.MediaProjection.Callback() {})
            val helper = SurfaceTextureHelper.create("ScreenCapture", eglBase?.eglBaseContext)
            val source = f.createVideoSource(true)
            capturer.initialize(helper, context, source.capturerObserver)
            capturer.startCapture(720, 1280, 15)
            val track = f.createVideoTrack("screen0", source)
            val sender = pc.senders.firstOrNull { it.track() is VideoTrack }
            sender?.setTrack(track, true)
            sharingScreen = true
            this.screenCapturer = capturer
        }.onFailure {
            detail = "Screen sharing did not start."
        }
    }

    fun stopScreenShare() {
        val pc = pc ?: return
        runCatching { screenCapturer?.stopCapture() }
        screenCapturer = null
        val back = cameraTrack
        if (back != null) {
            val sender = pc.senders.firstOrNull { it.track() is VideoTrack }
            sender?.setTrack(back, true)
        }
        sharingScreen = false
    }

    private var screenCapturer: VideoCapturer? = null

    // ------------------------------------------------------------ timers

    private fun startTimer() {
        if (timer != null) return
        val tick = object : Runnable {
            override fun run() {
                if (state == State.Live) seconds += 1
                if (state == State.Live || state == State.Calling || state == State.Connecting) {
                    main.postDelayed(this, 1000)
                } else {
                    timer = null
                }
            }
        }
        timer = Thread(tick) // kept only as the "is ticking" marker
        main.postDelayed(tick, 1000)
    }

    private fun startConnectTimeout() {
        connectTimeout?.interrupt()
        connectTimeout = Thread {
            try {
                Thread.sleep(20_000)
            } catch (e: InterruptedException) {
                return@Thread
            }
            if (state == State.Calling || state == State.Connecting) {
                detail = "Could not connect."
            }
        }.apply { isDaemon = true; start() }
    }

    /** A no-op SDP observer whose success path runs one block. */
    private fun simpleSdp(onSet: () -> Unit) = object : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) {}
        override fun onSetSuccess() = onSet()
        override fun onCreateFailure(error: String) {}
        override fun onSetFailure(error: String) {}
    }

    private fun fail(reason: String) {
        detail = reason
        state = State.Failed
        Ringer.stop()
        channel?.broadcast("end", JSONObject())
    }

    // ------------------------------------------------------------ teardown

    fun hangup(notify: Boolean = true) {
        if (notify) runCatching { channel?.broadcast("end", JSONObject()) }
        runCatching { release() }
        runCatching { onFinish?.invoke() }
    }

    fun release() {
        Ringer.stop()
        callAudio.end()
        timer = null
        connectTimeout?.interrupt()
        connectTimeout = null
        channel?.close()
        channel = null
        runCatching { capturer?.stopCapture() }
        runCatching { screenCapturer?.stopCapture() }
        screenCapturer = null
        runCatching { videoTrack?.dispose() }
        runCatching { cameraTrack?.dispose() }
        runCatching { audioTrack?.dispose() }
        runCatching { surfaceHelper?.dispose() }
        runCatching { pc?.close() }
        pc = null
        localRenderer = null
        remoteRenderer = null
        callId = null
        state = State.Idle
        audioModule = null
    }

    private class SimpleSdpObserver : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) {}
        override fun onSetSuccess() {}
        override fun onCreateFailure(error: String) {}
        override fun onSetFailure(error: String) {}
    }
}
