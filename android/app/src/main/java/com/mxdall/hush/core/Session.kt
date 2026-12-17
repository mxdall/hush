package com.mxdall.hush.core

import android.app.Application
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.text.format.DateFormat
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.IOException
import java.util.Locale
import java.util.UUID

/**
 * The whole app state, kept as Compose state so any screen recomposes when
 * something changes. Deliberately the same shape as ios/Hush/Session.swift:
 * the same calls, in the same order, against the same Supabase project.
 *
 * Offline behaviour lives here too: the cache is loaded before the first frame
 * (so a cold launch with no network shows the last known chats), and anything
 * written while offline sits in the outbox until a send succeeds.
 */
class Session(private val app: Application) {

    enum class Phase { Booting, SignedOut, SignedIn }

    private val store = Store(app)
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    // ------------------------------------------------------------ state

    var phase by mutableStateOf(Phase.Booting)
        private set
    var me by mutableStateOf<Profile?>(null)
        private set
    var friends by mutableStateOf<List<Friend>>(emptyList())
        private set
    var lastByPeer by mutableStateOf<Map<String, Message>>(emptyMap())
        private set
    var chatMessages by mutableStateOf<List<Message>>(emptyList())
        private set
    var incoming by mutableStateOf<List<Friendship>>(emptyList())
        private set
    var outgoing by mutableStateOf<List<Friendship>>(emptyList())
        private set
    var searchHits by mutableStateOf<List<Profile>>(emptyList())
        private set
    var searchRan by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
    var online by mutableStateOf(true)
        private set
    var openPeer by mutableStateOf<String?>(null)
        private set
    var replyTo by mutableStateOf<Message?>(null)
    var presence by mutableStateOf<Map<String, Presence>>(emptyMap())
        private set
    var peerTyping by mutableStateOf(false)
        private set
    var reactions by mutableStateOf<Map<String, Map<String, String>>>(emptyMap())
        private set
    /** Pinned and starred message ids for this account, from message_marks. */
    var marks by mutableStateOf<Map<String, Set<String>>>(emptyMap())
        private set
    var theme by mutableStateOf("midnight")
        private set
    var showLastSeen by mutableStateOf(true)
        private set
    var callHistory by mutableStateOf<List<CallRow>>(emptyList())
        private set
    /** Streaks from the chat_streaks view, per peer. A missing peer has no streak. */
    var streaks by mutableStateOf<Map<String, Streak>>(emptyMap())
        private set
    /** The last live streak seen per peer, so a lapse can be shown as broken. */
    var streakHistory by mutableStateOf<Map<String, StreakMemory>>(emptyMap())
        private set
    var bootedFromCache by mutableStateOf(false)
        private set
    var googlePending by mutableStateOf(false)
        private set
    /** Announcements from app_public_state. Dismissal is remembered on this device by id. */
    var announcements by mutableStateOf<List<Notice>>(emptyList())
        private set
    /** Notices aimed at me from my_notices. Each shows once, then is marked seen. */
    var notices by mutableStateOf<List<Notice>>(emptyList())
        private set
    var dismissedAnnouncements by mutableStateOf<Set<String>>(emptySet())
        private set
    /** Feature flags from app_public_state. A missing key means on. */
    var appFlags by mutableStateOf<Map<String, Boolean>>(emptyMap())
        private set
    /** Non-null when Android is under maintenance: the words to show instead of the app. */
    var maintenanceNote by mutableStateOf<String?>(null)
        private set
    /** The owner's active announcement bar (owner_shouts kind notice), the web's notice bar. */
    var shoutNotice by mutableStateOf<String?>(null)
        private set
    /** True while the full-screen owner wave is on screen. */
    var waveOn by mutableStateOf(false)
        private set

    // ------------------------------------------------------------ internals

    private var access: String? = null
    private var refreshToken: String? = null
    private var expiresAt = 0L
    private val profilesById = HashMap<String, Profile>()
    private val threads = HashMap<String, List<Message>>()
    private val outbox = mutableListOf<OutboxItem>()
    private var allFriendships: List<Friendship> = emptyList()
    private val delivering = HashSet<String>()
    private val seenNotices = LinkedHashSet<String>()
    private var lastWaveAt = 0L
    /** True once the chat_streaks view has answered in this session. */
    private var streaksLoaded = false

    private var chatJob: Job? = null
    private var listJob: Job? = null
    private var presenceJob: Job? = null
    private var shoutsJob: Job? = null
    private var outboxJob: Job? = null
    private var realtime: Realtime? = null
    private var didBoot = false
    private var tick = 0
    private var chatPollTick = 0
    private var persistJob: kotlinx.coroutines.Job? = null
    /** Newest message per peer, kept between polls so the poll can ask only for what is new. */
    private val newestByPeer = HashMap<String, Message>()
    private var newestAt: String? = null
    private var persistSignature: String? = null
    /** Wall clock of the last full poll, for the You tab. */
    var lastTickMs by mutableStateOf(0L)
        private set
    private val lastCalls = HashMap<String, List<CallRow>>()

    /** Set when a notification opens a specific chat. */
    var pendingOpenPeer by mutableStateOf<String?>(null)

    val isForeground: Boolean get() = foreground

    suspend fun accessTokenOrNull(): String? = try {
        token()
    } catch (e: Exception) {
        null
    }

    /** The background service saw a ringing call; surface it in the app. */
    fun onServiceRinging(callId: String) {
        if (callOpen) return
        val uid = me?.id ?: return
        scope.launch {
            val t = accessTokenOrNull() ?: return@launch
            val row = runCatching { Api.ringingCalls(uid, t) }.getOrNull()?.firstOrNull { it.id == callId }
            if (row != null && incomingCall == null) incomingCall = row
        }
    }

    // ------------------------------------------------------------ calls
    val calls = CallController(app)
    var callOpen by mutableStateOf(false)
        private set
    var callMinimized by mutableStateOf(false)
        private set
    var incomingCall by mutableStateOf<CallRow?>(null)
        private set
    private var currentCallId: String? = null

    fun startCall(peerId: String, video: Boolean) {
        val uid = me?.id ?: return
        val profile = profileFor(peerId)
        scope.launch {
            try {
                val t = token()
                val id = UUID.randomUUID().toString().lowercase(Locale.US)
                currentCallId = id
                runCatching { Api.insertCall(id, uid, peerId, if (video) "video" else "audio", t) }
                calls.onStatus = { status -> scope.launch { markCall(status) } }
                calls.onFinish = {
                    scope.launch {
                        callOpen = false
                        callMinimized = false
                        currentCallId = null
                    }
                }
                callOpen = true
                callMinimized = false
                // the microphone and camera need a foreground service of their own type or the
                // OS cuts them the moment the app leaves the screen
                runCatching { com.mxdall.hush.CallService.start(app, video) }
                calls.start(id, t, uid, peerId, if (video) "video" else "audio", profile.name, profile.emoji)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun acceptIncomingCall() {
        Ringer.stop()
        Notifier.cancel(app, Notifier.CALL_ID)
        val row = incomingCall ?: return
        val uid = me?.id ?: return
        val peerId = row.caller ?: return
        val profile = profileFor(peerId)
        scope.launch {
            try {
                val t = token()
                currentCallId = row.id
                runCatching { Api.updateCall(row.id, "accepted", t) }
                calls.onStatus = { status -> scope.launch { markCall(status) } }
                calls.onFinish = {
                    scope.launch {
                        callOpen = false
                        callMinimized = false
                        currentCallId = null
                    }
                }
                incomingCall = null
                callOpen = true
                callMinimized = false
                runCatching { com.mxdall.hush.CallService.start(app, row.kind == "video") }
                calls.answer(row.id, t, uid, peerId, row.kind ?: "audio", profile.name, profile.emoji)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun declineIncomingCall() {
        Ringer.stop()
        Notifier.cancel(app, Notifier.CALL_ID)
        val row = incomingCall ?: return
        incomingCall = null
        scope.launch {
            runCatching { Api.updateCall(row.id, "declined", token()) }
        }
    }

    fun ringIncoming() {
        if (incomingCall != null) Ringer.startIncoming(app)
    }

    fun stopScreenShare() {
        runCatching { calls.stopScreenShare() }
        runCatching { com.mxdall.hush.ProjectionService.stop(app) }
    }

    fun endCall() {
        // the screen closes first: a teardown that throws must not leave the call screen stuck
        val id = currentCallId
        callOpen = false
        callMinimized = false
        currentCallId = null
        runCatching { Ringer.stop() }
        runCatching { com.mxdall.hush.ProjectionService.stop(app) }
        runCatching { com.mxdall.hush.CallService.stop(app) }
        runCatching { calls.hangup(true) }
        if (id != null) {
            scope.launch { runCatching { Api.updateCall(id, "ended", token()) } }
        }
    }

    fun minimizeCall() {
        if (!callOpen) return
        callMinimized = true
    }

    fun restoreCall() {
        if (!callOpen) return
        callMinimized = false
    }

    private suspend fun markCall(status: String) {
        val id = currentCallId ?: return
        runCatching { Api.updateCall(id, status, token()) }
    }

    // ------------------------------------------------------------ videos
    var videos by mutableStateOf<List<VideoItem>>(emptyList())
        private set
    var videosLoading by mutableStateOf(false)
        private set

    fun loadVideos() {
        val uid = me?.id ?: return
        videosLoading = true
        scope.launch {
            try {
                val t = token()
                val rows = Api.videos(t)
                val ids = rows.map { it.id }
                val likes = Api.videoPairs("video_likes", ids, t)
                val saves = Api.videoPairs("video_saves", ids, t)
                videos = rows.mapNotNull { row ->
                    val owner = row.owner ?: return@mapNotNull null
                    val url = row.video_url ?: return@mapNotNull null
                    VideoItem(
                        id = row.id,
                        owner = owner,
                        url = url,
                        caption = row.caption,
                        created_at = row.created_at,
                        likes = likes.count { it.first == row.id },
                        saves = saves.count { it.first == row.id },
                        liked = likes.any { it.first == row.id && it.second == uid },
                        saved = saves.any { it.first == row.id && it.second == uid },
                        audience = row.audience ?: "everyone",
                        pinned = row.pinned,
                        featured = row.featured
                    )
                }.sortedWith(compareByDescending<VideoItem> { videoRank(it) }.thenByDescending { it.created_at ?: "" })
                videosLoading = false
            } catch (e: Exception) {
                videosLoading = false
                error = messageFor(e)
            }
        }
    }

    fun toggleVideoLike(item: VideoItem) {
        val uid = me?.id ?: return
        val next = !item.liked
        videos = videos.map {
            if (it.id == item.id) it.copy(liked = next, likes = (it.likes + if (next) 1 else -1).coerceAtLeast(0)) else it
        }
        scope.launch {
            try {
                val t = token()
                if (next) Api.addVideoPair("video_likes", item.id, uid, t)
                else Api.removeVideoPair("video_likes", item.id, uid, t)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun setVideoAudience(item: VideoItem, audience: String) {
        val uid = me?.id ?: return
        val was = item.audience
        videos = videos.map { if (it.id == item.id) it.copy(audience = audience) else it }
        scope.launch {
            try {
                Api.setVideoAudience(item.id, audience, uid, token())
                error = null
            } catch (e: Exception) {
                // the server refused it: put the old audience back and say why, never retry
                videos = videos.map { if (it.id == item.id) it.copy(audience = was) else it }
                error = messageFor(e)
            }
        }
    }

    /** The feed's order: featured first, then pinned, then newest - the web app's rank. */
    private fun videoRank(v: VideoItem): Int = (if (v.featured) 2 else 0) + (if (v.pinned) 1 else 0)

    private fun resortVideos(): List<VideoItem> =
        videos.sortedWith(compareByDescending<VideoItem> { videoRank(it) }.thenByDescending { it.created_at ?: "" })

    fun toggleVideoPinned(item: VideoItem) {
        val uid = me?.id ?: return
        val next = !item.pinned
        videos = resortVideos().map { if (it.id == item.id) it.copy(pinned = next) else it }
        videos = resortVideos()
        scope.launch {
            try {
                Api.setVideoPinned(item.id, next, uid, token())
                error = null
            } catch (e: Exception) {
                videos = resortVideos().map { if (it.id == item.id) it.copy(pinned = !next) else it }
                videos = resortVideos()
                error = messageFor(e)
            }
        }
    }

    /** Featuring puts your own video at the top of the feed; the server owns the flag. */
    fun toggleVideoFeatured(item: VideoItem) {
        val uid = me?.id ?: return
        if (item.owner != uid) return
        val next = !item.featured
        videos = resortVideos().map { if (it.id == item.id) it.copy(featured = next) else it }
        videos = resortVideos()
        scope.launch {
            try {
                Api.ownerSetFeatured(item.id, next, token())
            } catch (e: Exception) {
                videos = videos.map { if (it.id == item.id) it.copy(featured = !next) else it }
                videos = resortVideos()
                error = messageFor(e)
            }
        }
    }

    fun deleteVideo(item: VideoItem) {
        val uid = me?.id ?: return
        if (item.owner != uid) return
        videos = videos.filterNot { it.id == item.id }
        scope.launch {
            try {
                Api.deleteVideo(item.id, uid, token())
            } catch (e: Exception) {
                error = messageFor(e)
                loadVideos()
            }
        }
    }

    fun toggleVideoSave(item: VideoItem) {
        val uid = me?.id ?: return
        val next = !item.saved
        videos = videos.map {
            if (it.id == item.id) it.copy(saved = next, saves = (it.saves + if (next) 1 else -1).coerceAtLeast(0)) else it
        }
        scope.launch {
            try {
                val t = token()
                if (next) Api.addVideoPair("video_saves", item.id, uid, t)
                else Api.removeVideoPair("video_saves", item.id, uid, t)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun postVideo(bytes: ByteArray, caption: String, audience: String = "everyone", onDone: (Boolean) -> Unit) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val t = token()
                val path = "$uid/video-${System.currentTimeMillis()}.mp4"
                val url = Api.uploadMedia(path, bytes, "video/mp4", t)
                Api.postVideo(uid, url, caption, audience, t)
                loadVideos()
                onDone(true)
            } catch (e: Exception) {
                error = messageFor(e)
                onDone(false)
            }
        }
    }
    private var foreground = true
    private var typingSentAt = 0L
    private var googleRequestId: String? = null

    // ------------------------------------------------------------ boot

    fun boot() {
        if (didBoot) return
        didBoot = true
        HushDate.twelveHour = DateFormat.is24HourFormat(app)
        watchNetwork()
        // The cache read used to happen on the main thread before the first frame. On a slow
        // phone that is a visible freeze at launch; now it happens off the main thread and the
        // UI paints the boot state instead.
        scope.launch {
            val loaded = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                Triple(store.loadSession(), store.loadCache(), store.loadOutbox())
            }
            applyBoot(loaded.first, loaded.second, loaded.third)
        }
    }

    private fun applyBoot(
        saved: SavedSession?,
        cache: Cache,
        outboxItems: List<OutboxItem>
    ) {
        // older builds stored one of fourteen palettes; they now map onto light or dark
        theme = HushTheme.normalise(cache.theme)
        HushTheme.current = HushTheme.palette(theme)
        profilesById.putAll(cache.profiles)
        cache.profiles.forEach { (id, p) -> if (id.isNotEmpty()) profilesById[id] = p }
        outbox.clear()
        outbox.addAll(outboxItems)
        channelSeen = runCatching { store.loadChannelSeen() }.getOrDefault(emptyMap())
        lastWaveAt = runCatching { store.loadLastWave() }.getOrDefault(0L)
        streakHistory = runCatching { store.loadStreakHistory() }.getOrDefault(emptyMap())
        dismissedAnnouncements = runCatching { store.loadDismissedAnnouncements() }.getOrDefault(emptySet())
        seenNotices.clear()
        seenNotices.addAll(runCatching { store.loadSeenNotices() }.getOrDefault(emptyList()))
        threads.clear()
        threads.putAll(cache.threads)

        if (saved == null) {
            phase = Phase.SignedOut
            scope.launch { loadAppState() }
            return
        }

        // Show the last known state immediately; the network catches up behind it.
        me = cache.profiles[saved.userId] ?: Profile(saved.userId)
        access = saved.access
        refreshToken = saved.refresh
        expiresAt = saved.expiresAt
        lastByPeer = cache.lastByPeer
        allFriendships = cache.friendships
        applyFriendships(cache.friendships)
        bootedFromCache = true
        phase = Phase.SignedIn

        com.mxdall.hush.HushService.start(app)
        scope.launch { resume() }
        loadRoles(force = true)
    }

    private suspend fun resume() {
        try {
            token()
        } catch (e: Api.ApiError) {
            if (e.isInvalidCredentials || e.code == 400 || e.code == 401) {
                signOut()
                return
            }
        } catch (e: IOException) {
            online = false
            startLoops()
            return
        } catch (e: Exception) {
            online = false
            startLoops()
            return
        }
        val uid = me?.id
        if (uid != null) {
            runCatching { Api.profile(uid, token()) }.getOrNull()?.let { me = it }
        }
        loadAll()
        startRealtime()
        startLoops()
        flushOutbox()
    }

    private fun startLoops() {
        listJob?.cancel()
        listJob = scope.launch {
            while (true) {
                delay(5_000)
                if (foreground && phase == Phase.SignedIn) loadAll()
            }
        }
        presenceJob?.cancel()
        presenceJob = scope.launch {
            while (true) {
                // The presence beat doubles as the app-state beat: announcements, notices and the
                // maintenance note land within the minute without a push server.
                loadAppState()
                beatPresence()
                loadPresence()
                delay(45_000)
            }
        }
        shoutsJob?.cancel()
        shoutsJob = scope.launch {
            while (true) {
                if (foreground && phase == Phase.SignedIn) loadShouts()
                delay(20_000)
            }
        }
        outboxJob?.cancel()
        outboxJob = scope.launch {
            while (true) {
                delay(15_000)
                if (outbox.isNotEmpty()) flushOutbox()
            }
        }
    }

    private fun startRealtime() {
        realtime?.stop()
        val t = access ?: return
        realtime = Realtime(
            onInsert = {
                scope.launch {
                    delay(250)
                    loadAll()
                    val peer = openPeer
                    if (peer != null) loadChat(peer)
                }
            },
            onChannels = {
                val group = openGroupId
                if (group != null) {
                    scope.launch {
                        delay(150)
                        loadChannels(group)
                    }
                }
            }
        ).also { it.start(t) }
    }

    // ------------------------------------------------------------ network

    private fun watchNetwork() {
        val cm = app.getSystemService(Application.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        online = isConnected(cm)
        runCatching {
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    scope.launch {
                        val was = online
                        online = true
                        if (!was && phase == Phase.SignedIn) {
                            loadAll()
                            openPeer?.let { loadChat(it) }
                            startRealtime()
                            flushOutbox()
                        }
                    }
                }

                override fun onLost(network: Network) {
                    scope.launch { online = isConnected(cm) }
                }
            })
        }
    }

    private fun isConnected(cm: ConnectivityManager): Boolean {
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    fun setForeground(value: Boolean) {
        foreground = value
        if (value && phase == Phase.SignedIn) {
            scope.launch {
                loadAll()
                openPeer?.let { loadChat(it) }
                flushOutbox()
            }
        }
    }

    // ------------------------------------------------------------ tokens

    private suspend fun token(): String {
        val now = System.currentTimeMillis()
        val current = access
        if (current != null && now < expiresAt - 60_000) return current
        val r = refreshToken ?: throw Api.ApiError("You are signed out.", 401)
        val fresh = Api.refresh(r)
        adopt(fresh)
        return fresh.access
    }

    private fun adopt(t: AuthTokens) {
        access = t.access
        refreshToken = t.refresh
        expiresAt = System.currentTimeMillis() + t.expiresIn * 1000
        val uid = me?.id ?: t.userId
        if (uid != null) store.saveSession(SavedSession(t.refresh, uid, t.access, expiresAt))
        if (t.userId != null && me == null) me = profilesById[t.userId] ?: Profile(t.userId)
    }

    // ------------------------------------------------------------ auth

    fun signIn(usernameRaw: String, password: String) {
        val username = clean(usernameRaw)
        if (username.length < 3) {
            error = "Usernames are at least 3 characters."
            return
        }
        if (password.length < 8) {
            error = "Password needs at least 8 characters."
            return
        }
        busy = true
        error = null
        scope.launch {
            try {
                val t = Api.signIn(username, password)
                finishAuth(t, username)
            } catch (e: Api.ApiError) {
                busy = false
                error = if (e.isInvalidCredentials) "Wrong username or password." else messageFor(e)
            } catch (e: Exception) {
                busy = false
                error = messageFor(e)
            }
        }
    }

    fun signUp(usernameRaw: String, display: String, password: String) {
        val username = clean(usernameRaw)
        val name = display.trim()
        if (username.length < 3) {
            error = "Usernames are at least 3 characters."
            return
        }
        if (password.length < 8) {
            error = "Password needs at least 8 characters."
            return
        }
        busy = true
        error = null
        scope.launch {
            try {
                val t = Api.signUp(username, password, name.ifBlank { username })
                finishAuth(t, username)
            } catch (e: Api.ApiError) {
                busy = false
                error = if (e.isAlreadyRegistered) "That username is taken. Try another." else messageFor(e)
            } catch (e: Exception) {
                busy = false
                error = messageFor(e)
            }
        }
    }

    private suspend fun finishAuth(t: AuthTokens, username: String) {
        access = t.access
        refreshToken = t.refresh
        expiresAt = System.currentTimeMillis() + t.expiresIn * 1000
        val uid = t.userId ?: Api.authUser(t.access).first
        me = profilesById[uid] ?: Profile(uid)
        store.saveSession(SavedSession(t.refresh, uid, t.access, expiresAt))
        try {
            val existing = Api.profile(uid, token())
            me = existing ?: Api.createProfile(uid, username, token())
        } catch (e: Api.ApiError) {
            error = messageFor(e)
        }
        busy = false
        phase = Phase.SignedIn
        loadAll()
        startRealtime()
        startLoops()
        flushOutbox()
        com.mxdall.hush.HushService.start(app)
    }

    /** Adopt a session that arrived from the Google OAuth redirect. */
    fun adoptGoogle(accessToken: String, refresh: String, expiresIn: Long) {
        busy = true
        error = null
        scope.launch {
            try {
                access = accessToken
                refreshToken = refresh
                expiresAt = System.currentTimeMillis() + expiresIn * 1000
                val (uid, email) = Api.authUser(accessToken)
                me = profilesById[uid] ?: Profile(uid)
                store.saveSession(SavedSession(refresh, uid, accessToken, expiresAt))
                val existing = Api.profile(uid, token())
                if (existing != null) {
                    me = existing
                } else {
                    val handle = handleFrom(email)
                    me = Api.createProfile(uid, handle, token())
                }
                busy = false
                googlePending = false
                phase = Phase.SignedIn
                loadAll()
                startRealtime()
                startLoops()
                flushOutbox()
                com.mxdall.hush.HushService.start(app)
            } catch (e: Api.ApiError) {
                busy = false
                googlePending = false
                error = messageFor(e)
            } catch (e: Exception) {
                busy = false
                googlePending = false
                error = messageFor(e)
            }
        }
    }

    fun beginGoogle() {
        googlePending = true
        error = null
    }

    fun cancelGoogle() {
        googlePending = false
    }

    /** A Google account has no Hush username: the email's first half becomes one. */
    fun handleFrom(email: String?): String {
        var base = (email ?: "").substringBefore("@").lowercase(Locale.US)
        base = base.map { ch ->
            if (ch.isLetterOrDigit() || ch == '.' || ch == '_') ch else '.'
        }.joinToString("")
        base = base.trim('.', '_')
        if (base.length < 3) base = "hush" + (1000..9999).random()
        if (base.length > 20) base = base.substring(0, 20)
        return base
    }

    fun signOut() {
        com.mxdall.hush.HushService.stop(app)
        Ringer.stop()
        Notifier.cancel(app, Notifier.CALL_ID)
        chatJob?.cancel()
        listJob?.cancel()
        presenceJob?.cancel()
        outboxJob?.cancel()
        realtime?.stop()
        realtime = null
        store.clearSession()
        store.saveCache(Cache())
        store.saveOutbox(emptyList())
        access = null
        refreshToken = null
        expiresAt = 0
        me = null
        friends = emptyList()
        lastByPeer = emptyMap()
        chatMessages = emptyList()
        reactions = emptyMap()
        replyTo = null
        openPeer = null
        error = null
        incoming = emptyList()
        outgoing = emptyList()
        searchHits = emptyList()
        searchRan = false
        presence = emptyMap()
        notices = emptyList()
        seenNotices.clear()
        shoutNotice = null
        waveOn = false
        streaksLoaded = false
        newestByPeer.clear()
        newestAt = null
        persistSignature = null
        peerTyping = false
        profilesById.clear()
        threads.clear()
        outbox.clear()
        phase = Phase.SignedOut
    }

    fun clean(raw: String): String {
        var u = raw.trim().lowercase(Locale.US)
        if (u.startsWith("@")) u = u.substring(1)
        return u
    }

    private fun messageFor(e: Throwable): String {
        val m = (e.message ?: "").lowercase(Locale.US)
        if (m.contains("rate limit") || m.contains("too many")) return "Too many tries. Wait a minute and try again."
        if (m.contains("failed to fetch") || m.contains("network") || m.contains("unable to resolve") ||
            m.contains("timeout") || m.contains("offline") || e is IOException
        ) {
            return "Could not reach the server. Check your connection."
        }
        return e.message ?: "Something went wrong."
    }

    // ------------------------------------------------------------ chats

    fun loadAll() {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val started = System.currentTimeMillis()
                val t = token()

                // Friendships change slowly; every fifth of a second was a request per tick for
                // rows that almost never move. A friend request still lands within half a minute,
                // and the message poll keeps chats live in the meantime.
                val friendships = if (tick % 6 == 0 || allFriendships.isEmpty()) {
                    Api.friendships(uid, t).also { applyFriendships(it) }
                } else allFriendships

                // Profiles: ask only for the people we do not know yet. Everyone else is refreshed
                // on a slow sweep, because a name or avatar changes far less often than we polled.
                val ids = friendships.mapNotNull { it.other(uid) }.distinct()
                val unknown = ids.filter { !profilesById.containsKey(it) }
                if (unknown.isNotEmpty()) {
                    Api.profiles(unknown, t).forEach { profilesById[it.id] = it }
                }
                if (tick % 60 == 0 && ids.isNotEmpty()) {
                    Api.profiles(ids, t).forEach { profilesById[it.id] = it }
                }

                // Messages: a full sweep every thirty ticks, and only the new rows in between.
                // Same newest-message-per-peer answer, a fraction of the bytes on a quiet minute.
                val fullSweep = newestAt == null || tick % 30 == 0
                val messages = if (fullSweep) {
                    newestByPeer.clear()
                    Api.recentMessages(uid, t)
                } else {
                    Api.messagesSince(uid, newestAt!!, t)
                }
                for (m in messages) {
                    val sender = m.sender ?: continue
                    val recipient = m.recipient ?: continue
                    val peer = if (sender == uid) recipient else sender
                    val held = newestByPeer[peer]
                    if (held == null || (m.created_at ?: "") > (held.created_at ?: "")) {
                        newestByPeer[peer] = m
                    }
                    val at = m.created_at
                    if (!at.isNullOrBlank() && (newestAt == null || at > newestAt!!)) newestAt = at
                }
                lastByPeer = HashMap(newestByPeer)
                // streaks and marks move slowly; they were being fetched every two seconds
                if (tick % 5 == 0) loadStreaks(t)
                if (tick % 5 == 2) runCatching { marks = Api.marks(uid, t) }
                online = true
                error = null

                // one ringing query per tick, used for both "did it stop" and "is there one now"
                val ringing = if (!callOpen) runCatching { Api.ringingCalls(uid, t) }.getOrNull() else null

                val shown = incomingCall
                if (shown != null && !callOpen && ringing != null) {
                    if (ringing.none { it.id == shown.id }) {
                        incomingCall = null
                        Ringer.stop()
                        Notifier.cancel(app, Notifier.CALL_ID)
                        noteMissedCall(shown)
                    }
                }

                if (incomingCall == null && !callOpen && ringing != null) {
                    val row = ringing.firstOrNull()
                    val created = HushDate.parse(row?.created_at)
                    if (row != null && created != null &&
                        System.currentTimeMillis() - created.toEpochMilli() < 60_000
                    ) {
                        incomingCall = row
                    }
                }

                persist()
                lastTickMs = System.currentTimeMillis() - started
                tick += 1
                if (tick % 6 == 1) {
                    loadChatThemes()
                    loadGroupsNow()
                }
                if (tick == 1 || tick % 30 == 0) {
                    loadPrefs()
                    loadStories()
                }
                if (tick % 60 == 0) loadRoles()
                groupCallPollTick += 1
                if (groupCallPollTick % 3 == 0) runCatching { checkGroupCalls() }
            } catch (e: Api.ApiError) {
                if (e.isDeadSession) {
                    runCatching { token() }
                }
            } catch (e: IOException) {
                online = false
            } catch (e: Exception) {
                // keep what is on screen
            }
        }
    }

    /** The view is the only source: no local counting, so all platforms agree. */
    private suspend fun loadStreaks(t: String) {
        val uid = me?.id ?: return
        val rows = Api.chatStreaks(uid, t) ?: return
        streaks = rows
        streaksLoaded = true

        // Remember the count while it is alive, so the day it disappears the app can say the
        // streak broke instead of quietly showing nothing. A row with one day means a new streak
        // started, which clears the old one.
        val now = System.currentTimeMillis()
        val next = HashMap(streakHistory)
        var changed = false
        rows.forEach { (peer, streak) ->
            if (streak.count >= 2) {
                val old = next[peer]
                if (old == null || old.count != streak.count) {
                    next[peer] = StreakMemory(streak.count, now)
                    changed = true
                }
            } else if (next.remove(peer) != null) {
                changed = true
            }
        }
        if (changed) {
            streakHistory = next
            scope.launch(kotlinx.coroutines.Dispatchers.IO) { runCatching { store.saveStreakHistory(next) } }
        }
    }

    /**
     * The streak to show for a conversation, or null when there is none worth
     * showing. A row only exists while the streak is alive, so a missing peer
     * means broken, and a count of one is not worth a flame.
     */
    fun streakFor(peer: String): Streak? {
        val streak = streaks[peer] ?: return null
        return if (streak.count >= 2) streak else null
    }

    /**
     * The count of a streak that has lapsed, or null when nothing broke. The view only keeps a row
     * while the streak is alive, so a row that was here and is gone is a break. A break older than
     * three days is dropped: it is worth telling someone the day it happens, not weeks later.
     */
    fun brokenStreakFor(peer: String): Int? {
        // Nothing is broken until the view has actually answered in this session: before that the
        // map is empty because it has not loaded, not because every streak lapsed.
        if (!streaksLoaded) return null
        if (streakFor(peer) != null) return null
        if (streaks.containsKey(peer)) return null
        val mem = streakHistory[peer] ?: return null
        if (mem.count < 2) return null
        val age = System.currentTimeMillis() - mem.at
        if (age > 3L * 24 * 60 * 60 * 1000) return null
        return mem.count
    }

    private fun applyFriendships(list: List<Friendship>) {
        allFriendships = list
        val uid = me?.id
        incoming = list.filter { it.addressee == uid && it.status == "pending" }
        outgoing = list.filter { it.requester == uid && it.status == "pending" }
        val rows = ArrayList<Friend>()
        for (f in list) {
            if (f.status != "accepted") continue
            val id = f.other(uid) ?: continue
            if (rows.any { it.id == id }) continue
            val p = profilesById[id] ?: continue
            rows.add(Friend(id, p))
        }
        rows.sortWith { a, b ->
            val ta = lastByPeer[a.id]?.created_at ?: ""
            val tb = lastByPeer[b.id]?.created_at ?: ""
            if (ta != tb) tb.compareTo(ta) else a.profile.name.lowercase(Locale.US)
                .compareTo(b.profile.name.lowercase(Locale.US))
        }
        friends = rows
    }

    fun openChat(peer: String) {
        openPeer = peer
        replyTo = null
        peerTyping = false
        chatMessages = threads[peer] ?: emptyList()
        chatJob?.cancel()
        chatJob = scope.launch {
            loadChat(peer)
            markSeen(peer)
            var n = 0
            while (openPeer == peer) {
                // With the realtime socket up a new message arrives by itself, so this poll is
                // only the safety net for receipts and a missed insert: every four seconds is
                // plenty. With the socket down, keep the faster poll.
                delay(if (realtime?.isRunning == true) 4_000 else 2_000)
                loadChat(peer)
                if (n % 2 == 0) checkPeerTyping(peer)
                n += 1
            }
        }
    }

    fun closeChat() {
        openPeer = null
        chatMessages = emptyList()
        replyTo = null
        peerTyping = false
        chatJob?.cancel()
        chatJob = null
    }

    private suspend fun loadChat(peer: String) {
        val uid = me?.id ?: return
        try {
            val t = token()
            val raw = Api.thread(uid, peer, t)
            // a disappearing message is hidden once its expiry passes; parsed, not string-compared,
            // because Postgres hands back an offset the lexicographic order would misjudge
            val nowMs = System.currentTimeMillis()
            val list = raw.filter { m ->
                val exp = m.expires_at ?: return@filter true
                (HushDate.parse(exp)?.toEpochMilli() ?: Long.MAX_VALUE) > nowMs
            }
            val queued = (threads[peer] ?: emptyList()).filter { it.pending || it.failed }
            // calls and reactions do not change twice a second: fetching them on every poll meant
            // three network round trips every two seconds on a phone that cannot afford them
            chatPollTick += 1
            val calls = if (chatPollTick % 8 == 1) {
                runCatching { Api.callsWith(uid, peer, t) }.getOrNull()?.also { lastCalls[peer] = it }
            } else lastCalls[peer]
            val withCalls = calls?.let { mergeCallEntries(uid, list, it) } ?: list
            // the poll runs every two seconds: assigning an identical list would recompose the
            // whole thread each time, which is what made scrolling and tapping feel heavy
            val next = withCalls + queued
            if (threads[peer] != next) {
                threads[peer] = next
                if (openPeer == peer) chatMessages = next
            }
            if (chatPollTick % 5 == 1) loadReactions(list)
            persist()
        } catch (e: IOException) {
            online = false
        } catch (e: Exception) {
            // keep what we have
        }
    }

    private suspend fun markSeen(peer: String) {
        try {
            Api.markSeen(peer, token())
        } catch (e: Exception) {
            // not important enough to surface
        }
    }

    /**
     * Calls are rendered from the calls table rather than written into messages, so a missed
     * call never shows up as an empty message on the web or iOS side. The pseudo ids start with
     * "call-" and are never sent anywhere.
     */
    private fun mergeCallEntries(uid: String, list: List<Message>, calls: List<CallRow>): List<Message> {
        if (calls.isEmpty()) return list
        val entries = calls.mapNotNull { row ->
            val status = row.status ?: return@mapNotNull null
            if (status == "ringing") return@mapNotNull null
            val mine = row.caller == uid
            val kind = if (row.kind == "video") "video" else "voice"
            val label = when {
                mine && status == "accepted" -> "call_out"
                mine -> "call_out"
                status == "missed" || status == "declined" -> "call_missed"
                else -> "call_in"
            }
            Message(
                id = "call-" + row.id,
                sender = row.caller,
                recipient = row.callee,
                body = kind,
                created_at = row.created_at,
                attachment_type = label
            )
        }
        if (entries.isEmpty()) return list
        return (list + entries).sortedBy { it.created_at ?: "" }
    }

    /** A ringing call ended before it was answered: record it and say so. */
    private fun noteMissedCall(row: CallRow) {
        val uid = me?.id ?: return
        val peer = row.caller ?: return
        val profile = profileFor(peer)
        scope.launch {
            runCatching { Api.updateCall(row.id, "missed", token()) }
            runCatching { loadCallHistory() }
            if (openPeer == peer) runCatching { loadChat(peer) }
            runCatching {
                app.getSystemService(android.app.NotificationManager::class.java)
                    ?.notify(Notifier.MISSED_ID, Notifier.missed(app, profile.name, row.kind == "video"))
            }
        }
        if (uid.isEmpty()) return
    }

    /**
     * Sends a video from the feed into a chat as a video attachment, and records the share,
     * matching what the web app writes for the same action.
     */
    fun shareVideo(video: VideoItem, peer: String) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val t = token()
                val meta = org.json.JSONObject().apply {
                    put("shared_video", video.id)
                    put("from", profileFor(video.owner).username ?: "")
                }
                val m = Api.sendAttachment(uid, peer, video.url, "video", video.caption, meta, null, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
                runCatching { Api.recordVideoShare(video.id, uid, t) }
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    // ------------------------------------------------------------ group calls

    val groupCall = GroupCallController(app)
    var groupCallOpen by mutableStateOf(false)
        private set
    var incomingGroupCall by mutableStateOf<GroupCall?>(null)
        private set

    private var groupCallPollTick = 0
    /** Who started the call in progress, so only they end it for everyone when they leave. */
    private var groupCallOwner: String? = null

    fun startGroupCall(groupId: String, video: Boolean) {
        val uid = me?.id ?: return
        if (groupCall.active) return
        scope.launch {
            try {
                val t = token()
                val id = UUID.randomUUID().toString().lowercase(Locale.US)
                Api.insertGroupCall(id, groupId, uid, if (video) "video" else "audio", t)
                Api.addGroupCallMember(id, uid, "joined", t)
                (groupMembers[groupId] ?: emptyList())
                    .filter { it != uid }
                    .forEach { runCatching { Api.addGroupCallMember(id, it, "invited", t) } }
                groupCall.onEnded = {
                    scope.launch { groupCallOpen = false }
                }
                groupCallOpen = true
                groupCallOwner = uid
                groupCall.join(id, groupId, if (video) "video" else "audio", t, uid)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun acceptGroupCall(call: GroupCall) {
        val uid = me?.id ?: return
        incomingGroupCall = null
        Ringer.stop()
        scope.launch {
            try {
                val t = token()
                Api.addGroupCallMember(call.id, uid, "joined", t)
                groupCallOwner = call.startedBy
                groupCall.onEnded = { scope.launch { groupCallOpen = false } }
                groupCallOpen = true
                groupCall.join(call.id, call.groupId, call.kind, t, uid)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun declineGroupCall(call: GroupCall) {
        incomingGroupCall = null
        Ringer.stop()
        scope.launch { runCatching { Api.addGroupCallMember(call.id, me?.id ?: return@launch, "declined", token()) } }
    }

    fun leaveGroupCall() {
        val id = groupCall.callId
        val uid = me?.id
        val wasStarter = id != null && uid != null && groupCallOwner == uid
        groupCall.leave()
        groupCallOpen = false
        groupCallOwner = null
        if (id != null && uid != null) {
            scope.launch {
                runCatching { Api.addGroupCallMember(id, uid, "left", token()) }
                if (wasStarter) runCatching { Api.updateGroupCall(id, "ended", token()) }
            }
        }
    }

    /** Ringing group calls the user is invited to, from its own member rows. */
    private suspend fun checkGroupCalls() {
        val uid = me?.id ?: return
        if (groupCall.active || groupCallOpen) return
        val t = token()
        val ringing = runCatching { Api.groupCallsFor(uid, t) }.getOrNull() ?: return
        for (raw in ringing) {
            val call = GroupCall.from(raw)
            if (call.id.isEmpty() || call.groupId.isEmpty()) continue
            val mine = runCatching { Api.groupCallMembers(call.id, t) }.getOrNull()
                ?.firstOrNull { it.text("user_id") == uid } ?: continue
            if (mine.text("status") == "invited" && incomingGroupCall == null) {
                incomingGroupCall = call
                Ringer.startIncoming(app)
                return
            }
        }
    }

    // ------------------------------------------------------------ stories

    var stories by mutableStateOf<List<Story>>(emptyList())
        private set
    var seenStories by mutableStateOf<Set<String>>(emptySet())
        private set
    var storiesLoading by mutableStateOf(false)
        private set

    fun loadStories() {
        scope.launch {
            storiesLoading = true
            runCatching { Api.stories(token()) }.onSuccess { rows ->
                stories = rows.map { Story.from(it) }.filter { it.mediaUrl.isNotBlank() }
            }
            runCatching { Api.storyViews(token()) }.onSuccess { rows ->
                seenStories = rows.mapNotNull { it.text("story_id") }.toSet()
            }
            storiesLoading = false
        }
    }

    fun postStory(bytes: ByteArray, contentType: String, kind: String, caption: String?, audience: String) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val t = token()
                // a photo story is shown full screen: 1080 on the long edge. Video is left alone.
                val payload = if (kind == "image") {
                    kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
                        shrinkImage(bytes, 1080, 88)
                    }
                } else bytes
                val payloadType = if (kind == "image") "image/jpeg" else contentType
                val ext = when {
                    contentType == "image/png" -> "png"
                    kind == "video" -> "mp4"
                    contentType.startsWith("image/") -> "jpg"
                    else -> "bin"
                }
                val path = "$uid/story-${System.currentTimeMillis()}.$ext"
                val url = Api.uploadMedia(path, payload, payloadType, t)
                Api.addStory(uid, kind, url, caption, audience, t)
                loadStories()
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun markStorySeen(story: Story) {
        if (seenStories.contains(story.id)) return
        seenStories = seenStories + story.id
        scope.launch {
            runCatching { Api.markStorySeen(story.id, me?.id ?: return@launch, token()) }
        }
    }

    fun deleteStory(story: Story) {
        if (story.owner != me?.id) return
        stories = stories.filterNot { it.id == story.id }
        scope.launch {
            runCatching { Api.deleteStory(story.id, token()) }.onFailure {
                error = messageFor(it)
                loadStories()
            }
        }
    }

    var storyWatchers by mutableStateOf<Map<String, List<Pair<String, String?>>>>(emptyMap())
        private set

    /** Loads who watched one of my stories: viewer id and the time they watched. */
    fun loadStoryViewers(story: Story) {
        if (story.owner != me?.id) return
        scope.launch {
            runCatching { Api.storyViewers(story.id, token()) }.onSuccess { rows ->
                val list = rows.mapNotNull { o ->
                    val who = o.text("viewer") ?: return@mapNotNull null
                    who to o.text("seen_at")
                }
                storyWatchers = storyWatchers + (story.id to list)
            }
        }
    }

    /** Stories grouped by owner, mine first, then anyone with something unseen. */    /** Stories grouped by owner, mine first, then anyone with something unseen. */
    fun storyGroups(): List<Pair<String, List<Story>>> =
        stories.groupBy { it.owner }
            .toList()
            .sortedWith(
                compareByDescending<Pair<String, List<Story>>> { it.first == me?.id }
                    .thenByDescending { pair -> pair.second.any { !seenStories.contains(it.id) } }
                    .thenByDescending { pair -> pair.second.firstOrNull()?.created_at ?: "" }
            )

    // ------------------------------------------------------------ chat preferences

    /** mute, archive and disappearing messages, keyed by peer, from public.chat_prefs. */
    var prefs by mutableStateOf<Map<String, ChatPref>>(emptyMap())
        private set
    var showArchived by mutableStateOf(false)
        private set

    fun toggleArchivedShown() { showArchived = !showArchived }

    fun isMuted(peer: String): Boolean {
        val until = prefs[peer]?.mutedUntil ?: return false
        val at = HushDate.parse(until) ?: return false
        return at.toEpochMilli() > System.currentTimeMillis()
    }

    fun isArchived(peer: String): Boolean = prefs[peer]?.archivedAt != null

    fun disappearSeconds(peer: String): Int = prefs[peer]?.disappear ?: 0

    fun loadPrefs() {
        val uid = me?.id ?: return
        scope.launch {
            runCatching { Api.chatPrefs(uid, token()) }.onSuccess { rows ->
                val map = HashMap<String, ChatPref>()
                rows.forEach { o ->
                    val peer = o.text("peer") ?: return@forEach
                    map[peer] = ChatPref(
                        mutedUntil = o.text("muted_until"),
                        archivedAt = o.text("archived_at"),
                        disappear = o.optInt("disappear_seconds", 0)
                    )
                }
                prefs = map
            }
        }
    }

    private fun putPref(peer: String, mutedUntil: String?, archivedAt: String?, disappear: Int?) {
        val uid = me?.id ?: return
        val cur = prefs[peer] ?: ChatPref(null, null, 0)
        val next = ChatPref(
            mutedUntil = mutedUntil,
            archivedAt = archivedAt,
            disappear = disappear ?: cur.disappear
        )
        prefs = prefs + (peer to next) // painted at once, as the web app does
        scope.launch {
            runCatching {
                Api.setChatPref(uid, peer, next.mutedUntil, next.archivedAt, next.disappear, token())
            }.onFailure {
                prefs = prefs + (peer to cur)
                error = messageFor(it)
            }
        }
    }

    fun setMuted(peer: String, muted: Boolean) {
        val until = if (muted) {
            java.time.Instant.now().plusSeconds(8 * 3600).toString()
        } else null
        putPref(peer, until, prefs[peer]?.archivedAt, null)
    }

    fun setArchived(peer: String, archived: Boolean) {
        val at = if (archived) java.time.Instant.now().toString() else null
        putPref(peer, prefs[peer]?.mutedUntil, at, null)
    }

    fun setDisappearing(peer: String, seconds: Int) {
        putPref(peer, prefs[peer]?.mutedUntil, prefs[peer]?.archivedAt, seconds)
    }

    // ------------------------------------------------------------ roles

    var rolesByUser by mutableStateOf<Map<String, List<RoleBadge>>>(emptyMap())
        private set

    private var rolesLoadedAt = 0L

    /** One call for the whole map, cached; the server already orders each list by rank. */
    fun loadRoles(force: Boolean = false) {
        if (!force && System.currentTimeMillis() - rolesLoadedAt < 60_000) return
        scope.launch {
            runCatching { Api.rolesAll(token()) }.onSuccess { json ->
                val out = HashMap<String, List<RoleBadge>>()
                json.keys().forEach { uid ->
                    val arr = json.optJSONArray(uid) ?: return@forEach
                    val list = ArrayList<RoleBadge>()
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        list.add(
                            RoleBadge(
                                key = o.text("key") ?: "",
                                label = o.text("label") ?: "",
                                emoji = o.text("emoji") ?: "",
                                color = o.text("color")
                            )
                        )
                    }
                    if (list.isNotEmpty()) out[uid] = list
                }
                rolesByUser = out
                rolesLoadedAt = System.currentTimeMillis()
            }
        }
    }

    fun rolesFor(uid: String?): List<RoleBadge> = uid?.let { rolesByUser[it] } ?: emptyList()

    // ------------------------------------------------------------ diagnostics    // ------------------------------------------------------------ diagnostics

    /** The last crash the app recorded, or null. Shown in the You tab so it can be copied out. */
    fun lastCrash(): String? = runCatching {
        val f = java.io.File(app.filesDir, "last-crash.txt")
        if (f.exists()) f.readText() else null
    }.getOrNull()

    fun clearLastCrash() {
        runCatching { java.io.File(app.filesDir, "last-crash.txt").delete() }
    }

    // ------------------------------------------------------------ stickers

    var stickers by mutableStateOf<List<String>>(emptyList())
        private set
    var stickersLoading by mutableStateOf(false)
        private set

    fun loadStickers() {
        val uid = me?.id ?: return
        scope.launch {
            stickersLoading = true
            runCatching { Api.stickers(uid, token()) }.onSuccess { stickers = it }
            stickersLoading = false
        }
    }

    /** Crops a photo to a square, uploads it and saves it as one of my stickers. */
    fun makeSticker(bytes: ByteArray) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val t = token()
                val square = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
                    val src = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        ?: throw IllegalStateException("That photo could not be read.")
                    val side = minOf(src.width, src.height)
                    val left = (src.width - side) / 2
                    val top = (src.height - side) / 2
                    val cropped = android.graphics.Bitmap.createBitmap(src, left, top, side, side)
                    val max = 512
                    val scaled = if (side > max) {
                        android.graphics.Bitmap.createScaledBitmap(cropped, max, max, true)
                    } else cropped
                    val out = java.io.ByteArrayOutputStream()
                    scaled.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, out)
                    out.toByteArray()
                }
                val path = "$uid/sticker-${System.currentTimeMillis()}.png"
                val url = Api.uploadMedia(path, square, "image/png", t)
                Api.addSticker(uid, url, t)
                stickers = listOf(url) + stickers
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun sendSticker(url: String) {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        val reply = replyTo?.id
        scope.launch {
            try {
                val t = token()
                val meta = org.json.JSONObject().put("sticker", true)
                val m = Api.sendAttachment(uid, peer, url, "image", null, meta, reply, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
                replyTo = null
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    // ------------------------------------------------------------ sending

    fun send(text: String, peer: String, effect: String? = null) {
        val body = text.trim()
        if (body.isEmpty()) return
        val uid = me?.id ?: return
        val localId = "tmp-" + UUID.randomUUID().toString()
        val local = Message(
            id = localId,
            sender = uid,
            recipient = peer,
            body = body,
            created_at = Api.isoNow(),
            reply_to = replyTo?.id,
            pending = true,
            effect = effect
        )
        appendLocal(peer, local)
        outbox.add(OutboxItem(localId, peer, body, replyTo?.id, System.currentTimeMillis(), effect))
        store.saveOutbox(outbox)
        replyTo = null
        scope.launch { deliver(localId) }
    }

    private fun appendLocal(peer: String, msg: Message) {
        val list = (threads[peer] ?: emptyList()) + msg
        threads[peer] = list
        if (openPeer == peer) chatMessages = list
        if (lastByPeer[peer]?.created_at == null || (lastByPeer[peer]?.created_at ?: "") < (msg.created_at ?: "")) {
            lastByPeer = lastByPeer + (peer to msg)
        }
        persist()
    }

    private suspend fun deliver(localId: String) {
        val item = outbox.firstOrNull { it.localId == localId } ?: return
        val uid = me?.id ?: return
        if (!delivering.add(localId)) return
        try {
            val t = token()
            val secs = disappearSeconds(item.peer)
            val expires = if (secs > 0) java.time.Instant.now().plusSeconds(secs.toLong()).toString() else null
            val sent = Api.sendMessage(uid, item.peer, item.body, item.replyTo, t, item.effect, expires)
            replaceLocal(item.peer, localId, sent)
            outbox.removeAll { it.localId == localId }
            store.saveOutbox(outbox)
            persist()
        } catch (e: Api.ApiError) {
            if (e.code == 401) return // token trouble: leave it queued, the next flush retries
            markFailed(item.peer, localId, messageFor(e))
            outbox.removeAll { it.localId == localId }
            store.saveOutbox(outbox)
            error = messageFor(e)
        } catch (e: IOException) {
            online = false // stays queued, pending
        } catch (e: Exception) {
            // leave it queued
        } finally {
            delivering.remove(localId)
        }
    }

    private fun replaceLocal(peer: String, localId: String, server: Message) {
        val list = (threads[peer] ?: emptyList()).map { if (it.id == localId) server else it }
        threads[peer] = list
        if (openPeer == peer) chatMessages = list
        lastByPeer = lastByPeer + (peer to server)
        persist()
    }

    private fun markFailed(peer: String, localId: String, reason: String? = null) {
        val list = (threads[peer] ?: emptyList()).map {
            if (it.id == localId) it.copy(pending = false, failed = true, failReason = reason) else it
        }
        threads[peer] = list
        if (openPeer == peer) chatMessages = list
        persist()
    }

    fun retry(message: Message) {
        val uid = me?.id ?: return
        val peer = message.recipient ?: return
        if (!message.failed && !message.pending) return
        val localId = message.id
        val list = (threads[peer] ?: emptyList()).map {
            if (it.id == localId) it.copy(pending = true, failed = false) else it
        }
        threads[peer] = list
        if (openPeer == peer) chatMessages = list
        if (outbox.none { it.localId == localId }) {
            outbox.add(OutboxItem(localId, peer, message.body ?: "", message.reply_to, System.currentTimeMillis(), message.effect))
            store.saveOutbox(outbox)
        }
        scope.launch { deliver(localId) }
    }

    fun flushOutbox() {
        if (outbox.isEmpty()) return
        val pending = outbox.map { it.localId }
        scope.launch {
            for (id in pending) {
                if (outbox.none { it.localId == id }) continue
                deliver(id)
                delay(120)
            }
        }
    }

    // ------------------------------------------------------------ media

    fun sendPhoto(bytes: ByteArray, contentType: String) {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        val reply = replyTo?.id
        scope.launch {
            try {
                val t = token()
                val ext = when {
                    contentType == "image/png" -> "png"
                    contentType.startsWith("image/") -> "jpg"
                    else -> "bin"
                }
                val path = "$uid/msg-${System.currentTimeMillis()}.$ext"
                val url = Api.uploadMedia(path, bytes, contentType, t)
                val m = Api.sendAttachment(uid, peer, url, "image", null, null, reply, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
                replyTo = null
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    /** A video file captured in the app, sent as a video attachment into the open chat. */
    fun sendVideoFile(bytes: ByteArray, contentType: String = "video/mp4") {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        scope.launch {
            try {
                val t = token()
                val ext = if (contentType.contains("mp4")) "mp4" else "bin"
                val path = "$uid/vid-${System.currentTimeMillis()}.$ext"
                val url = Api.uploadMedia(path, bytes, contentType, t)
                val m = Api.sendAttachment(uid, peer, url, "video", null, null, null, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun sendVoice(bytes: ByteArray, duration: Int) {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        val reply = replyTo?.id
        scope.launch {
            try {
                val t = token()
                val path = "$uid/voice-${System.currentTimeMillis()}.m4a"
                val url = Api.uploadMedia(path, bytes, "audio/mp4", t)
                val meta = JSONObject().put("duration", duration)
                val m = Api.sendAttachment(uid, peer, url, "audio", null, meta, reply, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
                replyTo = null
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun sendFile(bytes: ByteArray, name: String, contentType: String) {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        val reply = replyTo?.id
        scope.launch {
            try {
                val t = token()
                val safe = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
                val path = "$uid/file-${System.currentTimeMillis()}-$safe"
                val url = Api.uploadMedia(path, bytes, contentType, t)
                val meta = JSONObject().apply {
                    put("name", name)
                    put("size", bytes.size)
                }
                val m = Api.sendAttachment(uid, peer, url, "file", null, meta, reply, t)
                if (threads[peer]?.any { it.id == m.id } != true) appendLocal(peer, m)
                replyTo = null
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    // ------------------------------------------------------------ owner shouts

    /**
     * The owner's bar and wave, read the way the web reads them: the active rows from
     * owner_shouts every 20 seconds, the newest notice row becomes the bar, and a wave row shows
     * the full-screen band once, only while it is under three minutes old.
     */
    suspend fun loadShouts() {
        val t = runCatching { token() }.getOrNull() ?: return
        val rows = runCatching { Api.ownerShouts(t) }.getOrNull() ?: return

        val notice = rows.firstOrNull { it.text("kind") == "notice" }?.text("body")?.takeIf { it.isNotBlank() }
        if (notice != shoutNotice) shoutNotice = notice

        val wave = rows.firstOrNull { it.text("kind") == "wave" } ?: return
        val at = HushDate.parse(wave.text("created_at"))?.toEpochMilli() ?: return
        if (at <= lastWaveAt) return
        if (System.currentTimeMillis() - at > 180_000L) return
        lastWaveAt = at
        val stamp = at
        scope.launch(kotlinx.coroutines.Dispatchers.IO) { runCatching { store.saveLastWave(stamp) } }
        waveOn = true
    }

    fun clearWave() {
        waveOn = false
    }

    // ------------------------------------------------------------ announcements and notices

    /** Announcements still on screen: everything not dismissed on this device. */
    val liveAnnouncements: List<Notice>
        get() = announcements.filterNot { dismissedAnnouncements.contains(it.id) }

    fun refreshAppState() {
        scope.launch { loadAppState() }
    }

    /** Reads app_public_state (public, so this works signed out too) and then my notices. */
    suspend fun loadAppState() {
        val t = runCatching { token() }.getOrNull()
        val state = runCatching { Api.appPublicState(t) }.getOrNull() ?: return
        val next = state.optJSONArray("announcements")?.toObjectList()?.map { Notice.from(it) }
            ?.filter { it.id.isNotEmpty() && it.body.isNotBlank() } ?: emptyList()
        if (next != announcements) announcements = next

        state.optJSONObject("flags")?.let { flags ->
            val map = HashMap<String, Boolean>()
            flags.keys().forEach { k -> map[k] = flags.optBoolean(k, true) }
            if (map != appFlags) appFlags = map
        }

        val android = state.optJSONObject("platforms")?.optJSONObject("android")
        val note = if (android != null && android.optBoolean("maintenance", false)) {
            android.text("message")?.takeIf { it.isNotBlank() }
                ?: "Hush is down for maintenance. Back shortly."
        } else null
        if (note != maintenanceNote) maintenanceNote = note

        if (t != null) loadNotices(t)
    }

    private suspend fun loadNotices(t: String) {
        val rows = runCatching { Api.myNotices(t) }.getOrNull() ?: return
        val onScreen = notices.map { it.id }.toSet()
        val fresh = rows.map { Notice.from(it) }
            .filter { it.id.isNotEmpty() && it.body.isNotBlank() }
            .filterNot { seenNotices.contains(it.id) || onScreen.contains(it.id) }
        if (fresh.isNotEmpty()) notices = notices + fresh
    }

    fun dismissAnnouncement(id: String) {
        dismissedAnnouncements = dismissedAnnouncements + id
        val snapshot = dismissedAnnouncements
        scope.launch(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { store.saveDismissedAnnouncements(snapshot) }
        }
    }

    fun dismissNotice(id: String) {
        notices = notices.filterNot { it.id == id }
        seenNotices.add(id)
        val keep = seenNotices.toList().takeLast(200)
        scope.launch(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { store.saveSeenNotices(keep) }
            runCatching { Api.noticesSeen(listOf(id), token()) }
        }
    }

    // ------------------------------------------------------------ presence

    fun statusOf(uid: String?): String {
        if (uid.isNullOrEmpty()) return "offline"
        if (uid == me?.id) return "online"
        val manual = profilesById[uid]?.presence ?: "online"
        if (manual == "offline") return "offline"
        val row = presence[uid] ?: return "offline"
        val minutes = HushDate.minutesAgo(row.last_seen) ?: return "offline"
        if (minutes >= 2) return "offline"
        if (manual == "dnd") return "dnd"
        if (manual == "away") return "away"
        return "online"
    }

    fun statusLabel(uid: String?): String = when (statusOf(uid)) {
        "online" -> "Online"
        "away" -> "Away"
        "dnd" -> "Do not disturb"
        else -> "Offline"
    }

    fun lastSeenLine(uid: String?): String {
        if (uid.isNullOrEmpty()) return ""
        val row = presence[uid] ?: return ""
        if (row.visible == false) return ""
        return HushDate.lastSeenLine(row.last_seen, true)
    }

    private suspend fun loadPresence() {
        val uid = me?.id ?: return
        val ids = (friends.map { it.id } + listOfNotNull(openPeer)).distinct()
        if (ids.isEmpty()) return
        try {
            val rows = Api.presences(ids, token())
            val next = HashMap<String, Presence>()
            rows.forEach { next[it.user_id] = it }
            // the presence query runs on every tick; assigning an identical map recomposed the
            // whole chat list each time for nothing
            if (presence != next) presence = next
        } catch (e: Exception) {
            // decoration only
        }
    }

    fun applyShowLastSeen(value: Boolean) {
        showLastSeen = value
        scope.launch { beatPresence() }
    }

    fun myStatus(): String = me?.presence ?: "online"

    fun setStatus(key: String) {
        me = me?.copy(presence = key)
        saveProfile(mapOf("presence" to key))
    }

    fun loadCallHistory() {
        val uid = me?.id ?: return
        scope.launch {
            try {
                callHistory = Api.calls(uid, token())
            } catch (e: Exception) {
                // history is decoration
            }
        }
    }

    private suspend fun beatPresence() {
        val uid = me?.id ?: return
        try {
            Api.beatPresence(uid, showLastSeen, token())
        } catch (e: Exception) {
            // ignore
        }
    }

    fun pingTyping() {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        val now = System.currentTimeMillis()
        if (now - typingSentAt < 2_500) return
        typingSentAt = now
        scope.launch {
            runCatching { Api.pingTyping(uid, peer, token()) }
        }
    }

    private suspend fun checkPeerTyping(peer: String) {
        val uid = me?.id ?: return
        try {
            val stamp = Api.peerTyping(peer, uid, token())
            val minutes = HushDate.parse(stamp)?.let {
                (System.currentTimeMillis() - it.toEpochMilli()) / 1000.0
            }
            peerTyping = minutes != null && minutes < 6
        } catch (e: Exception) {
            peerTyping = false
        }
    }

    // ------------------------------------------------------------ reactions

    fun reactionChips(message: Message): List<ReactionChip> {
        val map = reactions[message.id] ?: return emptyList()
        val counts = HashMap<String, Int>()
        map.values.forEach { counts[it] = (counts[it] ?: 0) + 1 }
        val mine = map[me?.id]
        return counts.entries
            .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
            .map { ReactionChip(it.key, it.value, mine == it.key) }
    }

    private suspend fun loadReactions(messages: List<Message>) {
        val ids = messages.map { it.id }.filter { it.isNotEmpty() && !it.startsWith("tmp-") }
        if (ids.isEmpty()) return
        try {
            val list = Api.reactions(ids, token())
            val next = HashMap(reactions)
            val grouped = HashMap<String, MutableMap<String, String>>()
            list.forEach { r ->
                grouped.getOrPut(r.message_id) { HashMap() }[r.user_id] = r.emoji
            }
            grouped.forEach { (id, m) -> next[id] = m }
            reactions = next
        } catch (e: Exception) {
            // decoration
        }
    }

    fun hasMark(messageId: String, kind: String): Boolean = marks[messageId]?.contains(kind) == true

    fun toggleMark(messageId: String, kind: String) {
        val uid = me?.id ?: return
        if (messageId.isEmpty() || messageId.startsWith("tmp-")) return
        val on = hasMark(messageId, kind)
        val set = HashSet(marks[messageId] ?: emptySet())
        if (on) set.remove(kind) else set.add(kind)
        val next = HashMap(marks)
        if (set.isEmpty()) next.remove(messageId) else next[messageId] = set
        marks = next
        scope.launch {
            try {
                val t = token()
                if (on) Api.removeMark(messageId, uid, kind, t)
                else Api.addMark(messageId, uid, kind, t)
            } catch (e: Exception) {
                // put it back if the write was refused
                val back = HashMap(marks)
                val undo = HashSet(back[messageId] ?: emptySet())
                if (on) undo.add(kind) else undo.remove(kind)
                if (undo.isEmpty()) back.remove(messageId) else back[messageId] = undo
                marks = back
                error = messageFor(e)
            }
        }
    }

    fun pinnedIn(messages: List<Message>): List<Message> = messages.filter { hasMark(it.id, "pin") }

    fun toggleReaction(messageId: String, emoji: String) {
        val uid = me?.id ?: return
        if (messageId.isEmpty() || messageId.startsWith("tmp-")) return
        val had = reactions[messageId]?.get(uid)
        val next = if (had == emoji) null else emoji
        val map = HashMap(reactions)
        val forMessage = HashMap(map[messageId] ?: emptyMap())
        if (next != null) forMessage[uid] = next else forMessage.remove(uid)
        if (forMessage.isEmpty()) map.remove(messageId) else map[messageId] = forMessage
        reactions = map
        scope.launch {
            try {
                val t = token()
                if (next != null) Api.setReaction(messageId, uid, next, t) else Api.clearReaction(messageId, uid, t)
            } catch (e: Exception) {
                error = messageFor(e)
                loadReactions(chatMessages)
            }
        }
    }

    // ------------------------------------------------------------ friends

    fun profileFor(id: String?): Profile {
        if (id.isNullOrEmpty()) return Profile("unknown")
        me?.let { if (it.id == id) return it }
        friends.firstOrNull { it.id == id }?.let { return it.profile }
        profilesById[id]?.let { return it }
        searchHits.firstOrNull { it.id == id }?.let { return it }
        return Profile(id)
    }

    fun searchUsers(text: String) {
        val needle = text.lowercase(Locale.US).filter { it.isLetterOrDigit() || it == '.' || it == '_' }
        if (needle.length < 2) {
            searchRan = false
            searchHits = emptyList()
            return
        }
        scope.launch {
            try {
                val list = Api.searchProfiles(needle, token())
                val known = friends.map { it.id }.toSet() +
                    incoming.mapNotNull { it.requester } +
                    outgoing.mapNotNull { it.addressee }
                searchHits = list.filter { it.id != me?.id && !known.contains(it.id) }
                searchHits.forEach { profilesById[it.id] = it }
                searchRan = true
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun addFriend(profile: Profile) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                Api.addFriendship(uid, profile.id, token())
                profilesById[profile.id] = profile
                searchHits = searchHits.filterNot { it.id == profile.id }
                outgoing = outgoing + Friendship(
                    id = "local-" + profile.id,
                    requester = uid,
                    addressee = profile.id,
                    status = "pending"
                )
                loadAll()
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun accept(friendship: Friendship) {
        scope.launch {
            try {
                Api.acceptFriendship(friendship.id, token())
                loadAll()
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun decline(friendship: Friendship) {
        scope.launch {
            try {
                Api.deleteFriendship(friendship.id, token())
                incoming = incoming.filterNot { it.id == friendship.id }
                outgoing = outgoing.filterNot { it.id == friendship.id }
                loadAll()
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    // ------------------------------------------------------------ profile

    fun uploadAvatar(bytes: ByteArray) {
        val uid = me?.id ?: return
        scope.launch {
            try {
                val t = token()
                // an avatar is shown at 52dp: 512 on the long edge is plenty and uploads fast
                val small = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
                    shrinkImage(bytes, 512, 86)
                }
                val url = Api.uploadMedia("$uid/avatar-${System.currentTimeMillis()}.jpg", small, "image/jpeg", t)
                saveProfile(mapOf("avatar_url" to url))
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    /** Set when a profile write did not land as sent, so the editor can say so. */
    var profileSaveError by mutableStateOf<String?>(null)
        private set
    var profileSaved by mutableStateOf(false)
        private set

    fun clearProfileSaveState() {
        profileSaveError = null
        profileSaved = false
    }

    /**
     * Saves profile fields and then checks its own work. PostgREST answers a PATCH that row level
     * security refuses with an empty body rather than an error, so "no error thrown" is not
     * "saved": the row that comes back (or a fresh read) is compared against what was sent, and
     * anything that did not stick is reported instead of being treated as saved.
     */
    fun saveProfile(fields: Map<String, Any?>) {
        val uid = me?.id ?: return
        profileSaveError = null
        profileSaved = false
        scope.launch {
            try {
                val payload = JSONObject()
                fields.forEach { (k, v) ->
                    if (v == null) payload.put(k, JSONObject.NULL) else payload.put(k, v)
                }
                val t = token()
                val updated = Api.updateProfile(uid, payload, t)
                val landed = updated ?: Api.profile(uid, t)
                if (landed == null) {
                    profileSaveError = "The profile update was not accepted and the row could not be read back."
                    error = profileSaveError
                    return@launch
                }
                val missed = fields.keys.filterNot { key -> fieldMatches(landed, key, fields[key]) }
                if (missed.isNotEmpty()) {
                    profileSaveError = "Saved nothing for: " + missed.joinToString(", ") +
                        ". The server kept its own values, so this is being refused, not stored."
                    error = profileSaveError
                } else {
                    profileSaved = true
                }
                me = landed
                profilesById[landed.id] = landed
                persist()
            } catch (e: Api.ApiError) {
                profileSaveError = "Profile not saved: " + e.message + " (HTTP " + e.code + ")"
                error = profileSaveError
            } catch (e: Exception) {
                profileSaveError = "Profile not saved: " + messageFor(e)
                error = profileSaveError
            }
        }
    }

    /** Does the row that came back carry the value we sent for this column? */
    private fun fieldMatches(p: Profile, key: String, sent: Any?): Boolean {
        val want = sent?.toString()
        val got = when (key) {
            "display_name" -> p.display_name
            "avatar_url" -> p.avatar_url
            "avatar_emoji" -> p.emoji
            "accent" -> p.accent
            "ring" -> p.ring
            "bio" -> p.bio
            "pronouns" -> p.pronouns
            "link" -> p.link
            "banner_url" -> p.banner_url
            "banner_style" -> p.banner_style
            "mood" -> null
            "status" -> p.presence
            else -> return true
        }
        if (want == null || want == "null") return got.isNullOrEmpty()
        return got == want
    }


    fun applyTheme(key: String) {
        theme = HushTheme.normalise(key)
        HushTheme.current = HushTheme.palette(key)
        persist()
        val uid = me?.id ?: return
        scope.launch {
            runCatching {
                Api.updateProfile(uid, JSONObject().put("app_theme", key), token())
            }
        }
    }

    fun inviteLink(): String {
        val u = me?.username
        return if (!u.isNullOrBlank()) {
            "https://mxdall.github.io/hush/?invite=" + java.net.URLEncoder.encode(u, "UTF-8")
        } else {
            "https://mxdall.github.io/hush/"
        }
    }

    // ------------------------------------------------------------ chat backgrounds

    var chatThemes by mutableStateOf<Map<String, String>>(emptyMap())
        private set

    private suspend fun loadChatThemes() {
        val uid = me?.id ?: return
        try {
            chatThemes = Api.chatThemes(uid, token())
        } catch (e: Exception) {
            // decoration
        }
    }

    fun setChatTheme(peer: String, theme: String) {
        val uid = me?.id ?: return
        chatThemes = if (theme.isEmpty()) chatThemes - peer else chatThemes + (peer to theme)
        scope.launch {
            try {
                val t = token()
                if (theme.isEmpty()) Api.clearChatTheme(uid, peer, t) else Api.setChatTheme(uid, peer, theme, t)
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun uploadChatPhoto(bytes: ByteArray) {
        val uid = me?.id ?: return
        val peer = openPeer ?: return
        scope.launch {
            try {
                val t = token()
                val path = "$uid/bg-${System.currentTimeMillis()}.jpg"
                val url = Api.uploadMedia(path, bytes, "image/jpeg", t)
                setChatTheme(peer, "img:$url")
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    /** Banner upload state, so the editor can stop spinning and say what went wrong. */
    var bannerUploading by mutableStateOf(false)
        private set
    var bannerUploadError by mutableStateOf<String?>(null)
        private set
    var bannerUploadProgress by mutableStateOf(0f)
        private set

    /**
     * Uploads a banner photo. The image is downscaled to 1440 wide and re-encoded as JPEG first:
     * a camera photo straight off the phone is several megabytes and the upload looked like it
     * had hung.
     */
    fun uploadBanner(bytes: ByteArray, contentType: String = "image/jpeg") {
        val uid = me?.id ?: return
        scope.launch {
            bannerUploading = true
            bannerUploadError = null
            bannerUploadProgress = 0f
            try {
                val small = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { shrinkImage(bytes, 512, 86) }
                val t = token()
                val path = "$uid/banner-${System.currentTimeMillis()}.jpg"
                val url = Api.uploadMedia(path, small, "image/jpeg", t) { p ->
                    bannerUploadProgress = p
                }
                saveProfile(mapOf("banner_url" to url))
                bannerUploadProgress = 1f
                bannerUploading = false
            } catch (e: Exception) {
                bannerUploading = false
                bannerUploadError = messageFor(e)
                error = bannerUploadError
            }
        }
    }

    /** Downscales so the long edge is at most [maxEdge] and re-encodes as JPEG. */
    internal fun shrinkImage(bytes: ByteArray, maxEdge: Int, quality: Int): ByteArray {
        val src = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: throw IllegalStateException("That photo could not be read.")
        val longEdge = maxOf(src.width, src.height)
        val scaled = if (longEdge > maxEdge) {
            val ratio = maxEdge.toFloat() / longEdge
            val w = (src.width * ratio).toInt().coerceAtLeast(1)
            val h = (src.height * ratio).toInt().coerceAtLeast(1)
            android.graphics.Bitmap.createScaledBitmap(src, w, h, true)
        } else src
        val out = java.io.ByteArrayOutputStream()
        scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, quality, out)
        return out.toByteArray()
    }

    // ------------------------------------------------------------ groups

    var groups by mutableStateOf<List<Group>>(emptyList())
        private set
    var groupMembers by mutableStateOf<Map<String, List<String>>>(emptyMap())
        private set
    var groupMessages by mutableStateOf<List<Message>>(emptyList())
        private set
    var openGroupId by mutableStateOf<String?>(null)
        private set
    private var groupJob: Job? = null

    fun loadGroups() {
        scope.launch { loadGroupsNow() }
    }

    private suspend fun loadGroupsNow() {
        val uid = me?.id ?: return
        try {
            val t = token()
            val rows = Api.groups(t)
            val map = Api.groupMembers(t).groupBy({ it.first }, { it.second })
            groupMembers = map
            groups = rows
                .filter { map[it.id]?.contains(uid) == true }
                .map { Group(it.id, it.name, it.emoji, it.created_by) }
        } catch (e: Exception) {
            // keep what we have
        }
    }

    fun createGroup(name: String, members: List<String>, onDone: (String?) -> Unit) {
        val uid = me?.id ?: return
        val trimmed = name.trim().take(32)
        if (trimmed.isEmpty() || members.isEmpty()) {
            onDone(null)
            return
        }
        scope.launch {
            try {
                val t = token()
                val id = UUID.randomUUID().toString().lowercase(Locale.US)
                Api.createGroup(id, trimmed, uid, members, t)
                loadGroupsNow()
                onDone(id)
            } catch (e: Exception) {
                error = messageFor(e)
                onDone(null)
            }
        }
    }

    fun openGroup(id: String) {
        openGroupId = id
        groupMessages = emptyList()
        loadChannels(id)
        groupJob?.cancel()
        groupJob = scope.launch {
            var n = 0
            while (openGroupId == id) {
                loadGroupMessages(id)
                // someone else adding a channel should show up without reopening the group
                if (n % 4 == 0) loadChannels(id)
                delay(2_500)
                n += 1
            }
        }
    }

    fun closeGroup() {
        openGroupId = null
        groupMessages = emptyList()
        groupJob?.cancel()
        groupJob = null
    }

    private suspend fun loadGroupMessages(id: String) {
        try {
            groupMessages = Api.groupMessages(id, token())
        } catch (e: Exception) {
            // keep what we have
        }
    }

    fun sendGroup(text: String, id: String) {
        val body = text.trim()
        if (body.isEmpty()) return
        val uid = me?.id ?: return
        val local = Message(
            id = "tmp-" + UUID.randomUUID().toString(),
            sender = uid,
            recipient = id,
            body = body,
            created_at = Api.isoNow(),
            pending = true
        )
        groupMessages = groupMessages + local
        scope.launch {
            try {
                val t = token()
                val sent = Api.sendGroupMessage(id, uid, body, t)
                groupMessages = groupMessages.map { if (it.id == local.id) sent ?: it else it }
            } catch (e: Exception) {
                val reason = messageFor(e)
                groupMessages = groupMessages.map {
                    if (it.id == local.id) it.copy(pending = false, failed = true, failReason = reason) else it
                }
                // a refusal here is final (ban, blocked words, rate limit, capability); say why
                channelError = reason
            }
        }
    }

    fun leaveGroup(id: String) {
        scope.launch {
            try {
                Api.leaveGroup(id, token())
                groups = groups.filterNot { it.id == id }
                if (openGroupId == id) closeGroup()
                loadGroupsNow()
            } catch (e: Exception) {
                error = messageFor(e)
            }
        }
    }

    fun groupName(id: String): String = groups.firstOrNull { it.id == id }?.name ?: "Group"

    // ------------------------------------------------------------ group channels

    var channels by mutableStateOf<Map<String, List<Channel>>>(emptyMap())
        private set
    var openChannelId by mutableStateOf<String?>(null)
        private set
    var channelMessages by mutableStateOf<List<ChannelMessage>>(emptyList())
        private set
    var channelError by mutableStateOf<String?>(null)
        private set

    /** Messages a channel had when it was last read, keyed by channel id. */
    var channelSeen by mutableStateOf<Map<String, Int>>(emptyMap())
        private set

    private var channelJob: Job? = null

    fun loadChannels(groupId: String) {
        scope.launch {
            runCatching { Api.groupChannels(groupId, token()) }.onSuccess { rows ->
                val list = rows.map { o ->
                    Channel(
                        id = o.text("id") ?: "",
                        name = o.text("name") ?: "general",
                        kind = o.text("kind") ?: "text",
                        position = o.optInt("position", 0),
                        messages = o.optInt("messages", 0),
                        locked = o.optBoolean("locked", false),
                        readonly = o.optBoolean("readonly", false),
                        pins = o.optInt("pins", 0)
                    )
                }.filter { it.id.isNotEmpty() }
                channels = channels + (groupId to list)
                // a group with channels opens on the first one I am allowed in, so there is
                // always somewhere to type - a locked channel would be a dead end
                if (openGroupId == groupId && openChannelId == null) {
                    (list.firstOrNull { !it.locked } ?: list.firstOrNull())?.let { openChannel(groupId, it.id) }
                }
            }
        }
    }

    fun openChannel(groupId: String, channelId: String) {
        val target = channels[groupId]?.firstOrNull { it.id == channelId }
        if (target != null && target.locked) {
            // the server refuses a read here too; say so instead of opening an empty thread
            channelError = "That channel is for other roles."
            return
        }
        channelError = null
        openChannelId = channelId
        val count = channels[groupId]?.firstOrNull { it.id == channelId }?.messages ?: 0
        if (count > 0) markChannelSeen(channelId, count)
        channelMessages = emptyList()
        loadPinsNow(channelId)
        channelJob?.cancel()
        channelJob = scope.launch {
            while (openChannelId == channelId) {
                runCatching { Api.channelMessages(channelId, 80, token()) }.onSuccess { rows ->
                    val next = rows.map { ChannelMessage.from(it) }
                    if (channelMessages != next) channelMessages = next
                }
                delay(2_000)
            }
        }
    }

    fun closeChannel() {
        openChannelId = null
        channelMessages = emptyList()
        channelJob?.cancel()
        channelJob = null
    }

    /**
     * Posts to a channel. A refusal from the server is final - a channel that is not part of this
     * group, a ban, a blocked word, a rate limit or a missing capability can never succeed on a
     * retry - so the reason is surfaced as-is and [onDone] tells the composer whether to clear the
     * draft or leave the words where they are.
     */
    fun sendToChannel(groupId: String, channelId: String, text: String, onDone: (Boolean) -> Unit = {}) {
        val uid = me?.id ?: return
        val body = text.trim()
        if (body.isEmpty()) return
        scope.launch {
            try {
                Api.sendChannelMessage(groupId, uid, body, channelId, null, token())
                channelError = null
                runCatching { Api.channelMessages(channelId, 80, token()) }.onSuccess { rows ->
                    channelMessages = rows.map { ChannelMessage.from(it) }
                }
                onDone(true)
            } catch (e: Api.ApiError) {
                // 42501 is the channel-in-this-group refusal; the rest are the older send triggers
                channelError = when (e.code) {
                    403, 42501 -> messageFor(e)
                    else -> messageFor(e)
                }
                onDone(false)
            } catch (e: Exception) {
                channelError = messageFor(e)
                onDone(false)
            }
        }
    }

    fun clearChannelError() {
        channelError = null
    }

    // ------------------------------------------------------------ channel pins

    /** Pinned messages per channel, as channel_pins() returns them. */
    var channelPins by mutableStateOf<Map<String, List<PinnedMsg>>>(emptyMap())
        private set

    private fun loadPinsNow(channelId: String) {
        scope.launch {
            runCatching { Api.channelPins(channelId, token()) }.onSuccess { rows ->
                val list = rows.map { PinnedMsg.from(it) }.filter { it.id.isNotEmpty() }
                channelPins = channelPins + (channelId to list)
            }
        }
    }

    fun refreshPins(channelId: String) = loadPinsNow(channelId)

    /**
     * Pins or unpins a message in the channel it lives in. A refusal is final: it is shown as the
     * server's own words and never retried.
     */
    fun toggleChannelPin(channelId: String, messageId: String, pinned: Boolean) {
        scope.launch {
            try {
                Api.messagePin(messageId, pinned, token())
                channelError = null
                runCatching { Api.channelPins(channelId, token()) }.onSuccess { rows ->
                    channelPins = channelPins + (channelId to rows.map { PinnedMsg.from(it) }.filter { it.id.isNotEmpty() })
                }
                val gid = openGroupId
                if (gid != null) runCatching { Api.groupChannels(gid, token()) }.onSuccess { rows ->
                    channels = channels + (gid to rows.map { o ->
                        Channel(
                            id = o.text("id") ?: "",
                            name = o.text("name") ?: "general",
                            kind = o.text("kind") ?: "text",
                            position = o.optInt("position", 0),
                            messages = o.optInt("messages", 0),
                            locked = o.optBoolean("locked", false),
                            readonly = o.optBoolean("readonly", false),
                            pins = o.optInt("pins", 0)
                        )
                    }.filter { it.id.isNotEmpty() })
                }
            } catch (e: Exception) {
                channelError = messageFor(e)
            }
        }
    }

    // ------------------------------------------------------------ channel permissions

    /** Who may use a channel, per role. No rows means the whole group. */
    var channelPerms by mutableStateOf<Map<String, List<ChannelPerm>>>(emptyMap())
        private set
    var roleCatalog by mutableStateOf<List<RoleOption>>(emptyList())
        private set

    fun loadRoleCatalog() {
        if (roleCatalog.isNotEmpty()) return
        scope.launch {
            runCatching { Api.rolesCatalog(access) }.onSuccess { rows ->
                roleCatalog = rows.mapNotNull { o ->
                    val key = o.text("key") ?: return@mapNotNull null
                    RoleOption(key, o.text("label") ?: key, o.text("emoji"))
                }
            }
        }
    }

    fun loadChannelPerms(channelId: String) {
        scope.launch {
            runCatching { Api.channelPerms(channelId, token()) }.onSuccess { rows ->
                channelPerms = channelPerms + (channelId to rows.map { ChannelPerm.from(it) }.filter { it.role.isNotEmpty() })
            }
        }
    }

    /**
     * Ticking a role gives it read and post in the channel; unticking removes the row. A refusal
     * is shown as the server's message, never swallowed.
     */
    fun setChannelPerm(channelId: String, role: String, allowed: Boolean) {
        scope.launch {
            try {
                if (allowed) Api.channelPermSet(channelId, role, true, true, token())
                else Api.channelPermClear(channelId, role, token())
                channelError = null
                runCatching { Api.channelPerms(channelId, token()) }.onSuccess { rows ->
                    channelPerms = channelPerms + (channelId to rows.map { ChannelPerm.from(it) }.filter { it.role.isNotEmpty() })
                }
            } catch (e: Exception) {
                channelError = messageFor(e)
            }
        }
    }

    fun markChannelSeen(channelId: String, count: Int) {
        if ((channelSeen[channelId] ?: 0) >= count) return
        channelSeen = channelSeen + (channelId to count)
        scope.launch(kotlinx.coroutines.Dispatchers.IO) { runCatching { store.saveChannelSeen(channelSeen) } }
    }

    fun unreadIn(channel: Channel): Int =
        (channel.messages - (channelSeen[channel.id] ?: 0)).coerceAtLeast(0)

    fun createChannel(groupId: String, name: String, kind: String = "text") {
        scope.launch {
            runCatching { Api.channelCreate(groupId, name, kind, token()) }
                .onSuccess { loadChannels(groupId) }
                .onFailure { channelError = messageFor(it) }
        }
    }

    fun renameChannel(groupId: String, channelId: String, name: String) {
        scope.launch {
            runCatching { Api.channelRename(channelId, name, token()) }
                .onSuccess { loadChannels(groupId) }
                .onFailure { channelError = messageFor(it) }
        }
    }

    fun deleteChannel(groupId: String, channelId: String) {
        scope.launch {
            runCatching { Api.channelDelete(channelId, token()) }
                .onSuccess { result ->
                    if (!result) channelError = "The last channel cannot be deleted."
                    if (openChannelId == channelId) closeChannel()
                    loadChannels(groupId)
                }
                .onFailure { channelError = messageFor(it) }
        }
    }

    // ------------------------------------------------------------ persistence

    /**
     * Writes the cache off the main thread, debounced. This used to run synchronously on the UI
     * thread after every poll - twice a second while a chat was open - serialising every thread
     * to JSON and writing it to disk. That is the single heaviest thing the app did on the main
     * thread.
     */
    private fun persist() {
        val uid = me?.id
        if (uid == null) return
        // The cache used to be rewritten on every poll whether or not anything had moved. A
        // signature of what would be written makes a quiet minute cost nothing on disk.
        val signature = buildString {
            append(uid).append('|').append(theme).append('|')
            append(allFriendships.size).append('|').append(profilesById.size).append('|')
            lastByPeer.forEach { (peer, m) -> append(peer).append(m.id).append(',') }
            threads.forEach { (peer, list) -> append(peer).append(list.size).append(',') }
        }
        if (signature == persistSignature) return
        persistSignature = signature
        if (access != null && refreshToken != null) {
            store.saveSession(SavedSession(refreshToken!!, uid, access, expiresAt))
        }
        val allProfiles = HashMap(profilesById)
        me?.let { allProfiles[it.id] = it }
        friends.forEach { allProfiles[it.id] = it.profile }
        val trimmed = HashMap<String, List<Message>>(threads.size)
        threads.forEach { (peer, list) ->
            trimmed[peer] = if (list.size > 200) list.takeLast(200) else list
        }
        val snapshot = Cache(
            profiles = allProfiles,
            friendships = allFriendships,
            lastByPeer = HashMap(lastByPeer),
            threads = trimmed,
            meId = uid,
            theme = theme
        )
        persistJob?.cancel()
        persistJob = scope.launch(kotlinx.coroutines.Dispatchers.IO) {
            kotlinx.coroutines.delay(500)
            runCatching { store.saveCache(snapshot) }
        }
    }
}
