package com.mxdall.hush.core

import android.content.Context
import android.media.AudioManager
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
import org.webrtc.audio.JavaAudioDeviceModule
import org.webrtc.MediaStream
import org.webrtc.MediaStreamTrack
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.RtpReceiver
import org.webrtc.RtpTransceiver
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import org.webrtc.SurfaceTextureHelper
import org.webrtc.SurfaceViewRenderer
import org.webrtc.VideoSource
import org.webrtc.VideoTrack

/**
 * A mesh group call: one peer connection per other participant, all sharing one Supabase
 * broadcast channel. The topic, the event names and the from/to fields are the same the iOS
 * and web clients use, so a mixed group call works:
 *
 *   topic  realtime:hush-call-group-<callId>
 *   events hello, offer, answer, candidate, bye - each carrying from and to user ids
 *
 * The lower user id in a pair always sends the offer, so the two sides never offer at once.
 */
class GroupCallController(private val context: Context) {

    data class Member(
        val id: String,
        val name: String,
        val video: Boolean = false,
        val connected: Boolean = false
    )

    var active by mutableStateOf(false)
        private set
    var callId by mutableStateOf<String?>(null)
        private set
    var groupId by mutableStateOf<String?>(null)
        private set
    var kind by mutableStateOf("audio")
        private set
    var muted by mutableStateOf(false)
        private set
    var videoOn by mutableStateOf(false)
        private set
    var speaker by mutableStateOf(false)
        private set
    var seconds by mutableStateOf(0)
        private set
    var detail by mutableStateOf("")
        private set
    var members by mutableStateOf<List<Member>>(emptyList())
        private set

    /** The screen attaches a renderer per participant as its tiles appear. */
    var localRenderer: SurfaceViewRenderer? = null
    private val remoteRenderers = HashMap<String, SurfaceViewRenderer>()

    private var factory: PeerConnectionFactory? = null
    private var eglBase: EglBase? = null
    private var audioModule: JavaAudioDeviceModule? = null
    private var audioTrack: AudioTrack? = null
    private var videoTrack: VideoTrack? = null
    private var capturer: CameraVideoCapturer? = null
    private var surfaceHelper: SurfaceTextureHelper? = null
    private var channel: CallChannel? = null

    private val peers = HashMap<String, PeerConnection>()
    private val pendingCandidates = HashMap<String, MutableList<IceCandidate>>()
    /** Peers we have already answered a hello from, so the greeting cannot ping-pong. */
    private val greeted = HashSet<String>()
    private val remoteSet = HashMap<String, Boolean>()

    private var me: String = ""
    private var token: String = ""
    private var timer: Thread? = null

    private val callAudio = CallAudio(context)

    private val turnUser = "a02be1ae-3aac-4d64-9c26-3853178196aa"
    private val turnPass = "39bb63a8d144cf2f2da59f611dcc35d2"

    var onEnded: (() -> Unit)? = null

    // ------------------------------------------------------------ lifecycle

    fun eglContext(): EglBase.Context? = eglBase?.eglBaseContext

    fun attachRemote(userId: String, renderer: SurfaceViewRenderer?) {
        if (renderer == null) {
            remoteRenderers.remove(userId)
        } else {
            remoteRenderers[userId] = renderer
        }
    }

    /** Joins a call that already exists (the caller does this straight after inserting the rows). */
    fun join(newCallId: String, group: String, callKind: String, newToken: String, meId: String) {
        if (active) return
        callId = newCallId
        groupId = group
        kind = callKind
        token = newToken
        me = meId
        videoOn = callKind == "video"
        speaker = callKind == "video"
        muted = false
        seconds = 0
        detail = ""
        members = emptyList()
        active = true
        callAudio.begin(speaker)
        buildFactory()

        val ch = CallChannel(newCallId, "realtime:hush-call-group-$newCallId")
        channel = ch
        ch.onStatus = { reason -> detail = reason }
        ch.onJoined = {
            broadcast("hello", JSONObject().put("video", videoOn))
            startTimer()
        }
        ch.onEvent = { event, body -> handle(event, body) }
        ch.join(token)
    }

    fun leave(notify: Boolean = true) {
        if (notify) runCatching { broadcast("bye", JSONObject()) }
        peers.values.forEach { runCatching { it.close() } }
        peers.clear()
        pendingCandidates.clear()
        greeted.clear()
        remoteSet.clear()
        runCatching { capturer?.stopCapture() }
        runCatching { capturer?.dispose() }
        capturer = null
        runCatching { surfaceHelper?.dispose() }
        surfaceHelper = null
        runCatching { videoTrack?.dispose() }
        videoTrack = null
        runCatching { audioTrack?.dispose() }
        audioTrack = null
        runCatching { channel?.close() }
        channel = null
        timer?.interrupt()
        timer = null
        callAudio.end()
        active = false
        members = emptyList()
        callId = null
        groupId = null
        onEnded?.invoke()
    }

    fun toggleMute() {
        muted = !muted
        audioTrack?.setEnabled(!muted)
    }

    fun toggleVideo() {
        videoOn = !videoOn
        if (videoOn && videoTrack == null) startCamera()
        videoTrack?.setEnabled(videoOn)
        broadcast("hello", JSONObject().put("video", videoOn))
    }

    fun toggleSpeaker() {
        speaker = !speaker
        callAudio.begin(speaker)
    }

    // ------------------------------------------------------------ signalling

    private fun broadcast(event: String, payload: JSONObject) {
        payload.put("from", me)
        channel?.broadcast(event, payload)
    }

    private fun sendTo(event: String, to: String, payload: JSONObject) {
        payload.put("from", me)
        payload.put("to", to)
        channel?.broadcast(event, payload)
    }

    private fun handle(event: String, body: JSONObject) {
        val from = body.optString("from")
        if (from.isEmpty() || from == me) return
        val to = body.optString("to")
        if (to.isNotEmpty() && to != me) return
        when (event) {
            "hello" -> onHello(from, body.optBoolean("video", false))
            "offer" -> onOffer(from, body.optString("sdp"))
            "answer" -> {
                val pc = peers[from] ?: return
                pc.setRemoteDescription(simpleObserver { remoteSet[from] = true; flush(from) }, description(body, SessionDescription.Type.ANSWER))
            }
            "candidate" -> {
                val pc = peers[from] ?: return
                val candidate = IceCandidate(
                    body.optString("sdpMid"),
                    body.optInt("sdpMLineIndex", 0),
                    body.optString("candidate")
                )
                if (remoteSet[from] == true) pc.addIceCandidate(candidate)
                else pendingCandidates.getOrPut(from) { mutableListOf() }.add(candidate)
            }
            "bye" -> {
                peers.remove(from)?.let { runCatching { it.close() } }
                members = members.filterNot { it.id == from }
            }
        }
    }

    private fun onHello(from: String, theirVideo: Boolean) {
        if (members.none { it.id == from }) {
            members = members + Member(from, "", theirVideo)
        }
        // someone who joined after us only knows about themselves: answer once so both sides
        // have a member row for the other, which is what the offer decision depends on
        if (greeted.add(from)) {
            broadcast("hello", JSONObject().put("video", videoOn))
        }
        // the lower id offers, so the pair never negotiates twice
        if (me < from && !peers.containsKey(from)) {
            val pc = buildPeer(from) ?: return
            createOffer(from, pc)
        }
    }

    private fun onOffer(from: String, sdp: String) {
        if (sdp.isEmpty()) return
        val pc = peers[from] ?: buildPeer(from) ?: return
        pc.setRemoteDescription(simpleObserver {
            remoteSet[from] = true
            flush(from)
            val constraints = MediaConstraints().apply {
                mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true"))
                mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveVideo", "true"))
            }
            pc.createAnswer(object : SdpObserver {
                override fun onCreateSuccess(answer: SessionDescription) {
                    pc.setLocalDescription(simpleObserver {
                        sendTo("answer", from, JSONObject().apply {
                            put("type", "answer")
                            put("sdp", answer.description)
                        })
                    }, answer)
                }

                override fun onCreateFailure(error: String) {}
                override fun onSetSuccess() {}
                override fun onSetFailure(error: String) {}
            }, constraints)
        }, SessionDescription(SessionDescription.Type.OFFER, sdp))
    }

    private fun createOffer(to: String, pc: PeerConnection) {
        val constraints = MediaConstraints().apply {
            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true"))
            mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveVideo", "true"))
        }
        pc.createOffer(object : SdpObserver {
            override fun onCreateSuccess(offer: SessionDescription) {
                pc.setLocalDescription(simpleObserver {
                    sendTo("offer", to, JSONObject().apply {
                        put("type", "offer")
                        put("sdp", offer.description)
                    })
                }, offer)
            }

            override fun onCreateFailure(error: String) {}
            override fun onSetSuccess() {}
            override fun onSetFailure(error: String) {}
        }, constraints)
    }

    private fun flush(peerId: String) {
        val pc = peers[peerId] ?: return
        pendingCandidates.remove(peerId)?.forEach { runCatching { pc.addIceCandidate(it) } }
    }

    private fun description(body: JSONObject, type: SessionDescription.Type) =
        SessionDescription(type, body.optString("sdp"))

    private fun simpleObserver(onSet: () -> Unit = {}) = object : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) {}
        override fun onSetSuccess() = onSet()
        override fun onCreateFailure(error: String) {}
        override fun onSetFailure(error: String) {}
    }

    // ------------------------------------------------------------ media

    private fun buildFactory() {
        if (factory != null) return
        PeerConnectionFactory.initialize(
            PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions()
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

        val f = factory ?: return
        val audioSource: AudioSource = f.createAudioSource(MediaConstraints())
        audioTrack = f.createAudioTrack("audio0", audioSource).also { it.setEnabled(true) }
        if (kind == "video") startCamera()
    }

    private fun iceServer(url: String): PeerConnection.IceServer =
        PeerConnection.IceServer.builder(url).setUsername(turnUser).setPassword(turnPass).createIceServer()

    private fun buildPeer(peerId: String): PeerConnection? {
        val f = factory ?: return null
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

        val pc = f.createPeerConnection(config, object : PeerConnection.Observer {
            override fun onIceCandidate(candidate: IceCandidate) {
                sendTo("candidate", peerId, JSONObject().apply {
                    put("candidate", candidate.sdp)
                    put("sdpMid", candidate.sdpMid)
                    put("sdpMLineIndex", candidate.sdpMLineIndex)
                })
            }

            override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>) {}
            override fun onSignalingChange(newState: PeerConnection.SignalingState) {}
            override fun onIceConnectionChange(newState: PeerConnection.IceConnectionState) {
                if (newState == PeerConnection.IceConnectionState.CONNECTED ||
                    newState == PeerConnection.IceConnectionState.COMPLETED
                ) {
                    members = members.map { if (it.id == peerId) it.copy(connected = true) else it }
                    callAudio.begin(speaker)
                    audioTrack?.setEnabled(!muted)
                }
            }

            override fun onIceConnectionReceivingChange(receiving: Boolean) {}
            override fun onIceGatheringChange(newState: PeerConnection.IceGatheringState) {}
            override fun onAddStream(stream: MediaStream) {}
            override fun onRemoveStream(stream: MediaStream) {}
            override fun onDataChannel(channel: DataChannel) {}
            override fun onRenegotiationNeeded() {}
            override fun onAddTrack(receiver: RtpReceiver, streams: Array<out MediaStream>) {
                (receiver.track() as? VideoTrack)?.let { attach(peerId, it) }
            }

            override fun onTrack(transceiver: RtpTransceiver) {
                (transceiver.receiver.track() as? VideoTrack)?.let { attach(peerId, it) }
            }
        }) ?: return null

        audioTrack?.let { pc.addTrack(it, listOf("hush")) }
        videoTrack?.let { pc.addTrack(it, listOf("hush")) }
        peers[peerId] = pc
        return pc
    }

    private fun attach(peerId: String, track: VideoTrack) {
        remoteRenderers[peerId]?.let { renderer -> track.addSink(renderer) }
        members = members.map { if (it.id == peerId) it.copy(video = true) else it }
    }

    private fun startCamera() {
        val f = factory ?: return
        if (videoTrack != null) return
        val enumerator = Camera2Enumerator(context)
        val name = enumerator.deviceNames.firstOrNull { enumerator.isFrontFacing(it) }
            ?: enumerator.deviceNames.firstOrNull() ?: return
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
        peers.values.forEach { it.addTrack(track, listOf("hush")) }
        localRenderer?.let { track.addSink(it) }
    }

    private fun startTimer() {
        if (timer != null) return
        timer = Thread {
            while (active) {
                Thread.sleep(1000)
                if (active) seconds += 1
            }
        }.also { it.isDaemon = true; it.start() }
    }
}
