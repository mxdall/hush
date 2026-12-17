package com.mxdall.hush.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.Hush
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushFonts
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

private enum class Tab(val label: String, val icon: ImageVector) {
    Chats("Chats", HushIcons.Outlined.ChatBubbleOutline),
    Videos("Videos", HushIcons.Outlined.VideoLibrary),
    Friends("Friends", HushIcons.Outlined.PeopleOutline),
    You("You", HushIcons.Outlined.PersonOutline)
}

@Composable
fun HushRoot(onGoogle: () -> Unit) {
    val session = Hush.session
    val palette = HushTheme.current
    // Every Text in the app inherits Satoshi unless it asks for something else, which is how the
    // web works too: one reading face, with Space Grotesk only where a title or numeral wants it.
    androidx.compose.runtime.CompositionLocalProvider(
        androidx.compose.material3.LocalTextStyle provides androidx.compose.ui.text.TextStyle(
            fontFamily = HushFonts.read,
            color = palette.text,
            fontSize = HushDesign.tBody
        )
    ) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = HushTheme.accent,
            background = palette.bg,
            surface = palette.panel,
            onPrimary = androidx.compose.ui.graphics.Color(0xFF111111),
            onBackground = palette.text,
            onSurface = palette.text
        )
    ) {
        Box(Modifier.fillMaxSize().background(palette.bg)) {
            when (session.phase) {
                Session.Phase.Booting -> Splash()
                Session.Phase.SignedOut -> SignInScreen(session, onGoogle)
                Session.Phase.SignedIn -> {
                    val notifPermission = androidx.activity.compose.rememberLauncherForActivityResult(
                        androidx.activity.result.contract.ActivityResultContracts.RequestPermission()
                    ) { }
                    LaunchedEffect(Unit) {
                        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                            notifPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                        }
                    }
                    SignedIn(session)
                }
            }

            // Notices sit above whatever screen is open; a wave lands here within the minute.
            if (session.phase == Session.Phase.SignedIn) NoticeToasts(session)

            session.maintenanceNote?.let { note ->
                MaintenanceOverlay(note) { session.refreshAppState() }
            }

            if (session.waveOn) OwnerWave(session)
        }
    }
    }
}

@Composable
private fun Splash() {
    val palette = HushTheme.current
    Column(
        Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        HushMark(64.dp)
        Spacer(Modifier.height(16.dp))
        Text("hush", fontSize = 26.sp, fontWeight = FontWeight.Bold, color = palette.text, letterSpacing = (-1).sp)
        Spacer(Modifier.height(24.dp))
        CircularProgressIndicator(
            modifier = Modifier.size(20.dp),
            color = HushTheme.accent,
            strokeWidth = 2.dp
        )
    }
}

@Composable
private fun SignedIn(session: Session) {
    var tab by remember { mutableStateOf(Tab.Chats) }
    var openPeer by remember { mutableStateOf<String?>(null) }
    var openGroupId by remember { mutableStateOf<String?>(null) }
    var creatingGroup by remember { mutableStateOf(false) }
    var settingsOpen by remember { mutableStateOf(false) }
    var callsOpen by remember { mutableStateOf(false) }
    var profileOpen by remember { mutableStateOf<String?>(null) }
    var pendingProfileCall by remember { mutableStateOf<Pair<String, Boolean>?>(null) }

    val profileCallPermissions = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions()
    ) { result ->
        val call = pendingProfileCall
        pendingProfileCall = null
        if (call != null &&
            result[android.Manifest.permission.RECORD_AUDIO] == true &&
            (result[android.Manifest.permission.CAMERA] == true || !call.second)
        ) {
            profileOpen = null
            session.startCall(call.first, call.second)
        }
    }

    fun callFromProfile(id: String, video: Boolean) {
        val context = session.let { null }
        val micOk = true // permission is checked by the launcher result
        pendingProfileCall = id to video
        profileCallPermissions.launch(
            if (video) arrayOf(android.Manifest.permission.RECORD_AUDIO, android.Manifest.permission.CAMERA)
            else arrayOf(android.Manifest.permission.RECORD_AUDIO)
        )
    }

    fun openChat(peer: String) {
        session.openChat(peer)
        openPeer = peer
    }

    fun closeChat() {
        session.closeChat()
        openPeer = null
    }

    fun openGroup(id: String) {
        session.openGroup(id)
        openGroupId = id
    }

    fun closeGroup() {
        session.closeGroup()
        openGroupId = null
    }

    BackHandler(enabled = openPeer != null || openGroupId != null) {
        if (openPeer != null) closeChat() else closeGroup()
    }

    var cameraOpen by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }

    LaunchedEffect(session.pendingOpenPeer) {
        val peer = session.pendingOpenPeer
        if (peer != null) {
            session.pendingOpenPeer = null
            openChat(peer)
        }
    }

    LaunchedEffect(session.incomingCall?.id) {
        if (session.incomingCall != null) session.ringIncoming()
    }

    if (cameraOpen) {
        CameraScreen(
            session = session,
            onClose = { cameraOpen = false },
            onOpenChat = { peer ->
                cameraOpen = false
                openChat(peer)
            }
        )
        return
    }

    // The incoming call sheets have to sit above whatever screen is open: a chat, a group, a
    // running call. Each branch below draws it on top instead of returning past it.
    if (session.groupCallOpen) {
        Box(Modifier.fillMaxSize()) {
            GroupCallScreen(session)
            IncomingOverlays(session)
        }
        return
    }

    if (session.callOpen && !session.callMinimized) {
        Box(Modifier.fillMaxSize()) {
            CallScreen(session, onMinimize = { session.minimizeCall() })
            IncomingOverlays(session)
        }
        return
    }

    val peer = openPeer
    if (peer != null) {
        Box(Modifier.fillMaxSize()) {
            ChatScreen(session, peer, onBack = { closeChat() }, onOpenProfile = { profileOpen = it })
            IncomingOverlays(session)
        }
        return
    }

    val groupId = openGroupId
    if (groupId != null) {
        Box(Modifier.fillMaxSize()) {
            GroupChatScreen(session, groupId, onBack = { closeGroup() })
            IncomingOverlays(session)
        }
        return
    }

    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) {
            androidx.compose.animation.Crossfade(
                targetState = tab,
                animationSpec = androidx.compose.animation.core.tween(180),
                label = "tab"
            ) { shown ->
            when (shown) {
                Tab.Chats -> ChatListScreen(
                    onOpenCamera = { cameraOpen = true },
                    session = session,
                    onOpenChat = { openChat(it) },
                    onOpenGroup = { openGroup(it) },
                    onOpenFriends = { tab = Tab.Friends },
                    onOpenSearch = { tab = Tab.Friends },
                    onOpenYou = { tab = Tab.You },
                    onOpenSettings = { settingsOpen = true },
                    onOpenProfile = { profileOpen = it }
                )

                Tab.Videos -> VideosScreen(session)

                Tab.Friends -> FriendsScreen(
                    session = session,
                    onCreateGroup = { creatingGroup = true },
                    onOpenChat = { openChat(it) },
                    onOpenProfile = { profileOpen = it }
                )

                Tab.You -> YouScreen(session)
            }
            }
        }
        if (session.callOpen && session.callMinimized) {
            FloatingCallBar(session) { session.restoreCall() }
        }
        BottomBar(tab) { tab = it }
    }

    if (session.incomingCall != null) {
        IncomingCallSheet(session)
    }

    session.incomingGroupCall?.let { call ->
        IncomingGroupCallSheet(session, call)
    }

    if (settingsOpen) {
        SettingsSheet(
            session = session,
            onClose = { settingsOpen = false },
            onOpenCalls = {
                settingsOpen = false
                callsOpen = true
            }
        )
    }

    if (callsOpen) {
        CallHistoryScreen(session) { callsOpen = false }
    }

    profileOpen?.let { id ->
        ProfileSheet(
            session = session,
            profile = session.profileFor(id),
            onClose = { profileOpen = null },
            onMessage = { peer ->
                profileOpen = null
                openChat(peer)
            },
            onCall = { peer, video -> callFromProfile(peer, video) }
        )
    }

    if (creatingGroup) {
        CreateGroupSheet(
            session = session,
            onDismiss = { creatingGroup = false },
            onCreated = { id ->
                creatingGroup = false
                openGroup(id)
            }
        )
    }
}

@Composable
private fun BottomBar(current: Tab, onSelect: (Tab) -> Unit) {
    val palette = HushTheme.current
    Column {
        Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(top = 8.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Tab.entries.forEach { tab ->
                val selected = tab == current
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier
                        .clickable { onSelect(tab) }
                        .padding(horizontal = 18.dp, vertical = 2.dp)
                ) {
                    Icon(
                        imageVector = tab.icon,
                        contentDescription = tab.label,
                        tint = if (selected) palette.text else palette.muted2,
                        modifier = Modifier.size(20.dp)
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = tab.label.uppercase(),
                        fontSize = HushDesign.tCap,
                        fontFamily = HushFonts.read,
                        letterSpacing = HushDesign.capTracking,
                        color = if (selected) palette.text else palette.muted2
                    )
                }
            }
        }
    }
}

/** Both incoming call sheets, drawn above whatever screen is showing. */
@Composable
private fun IncomingOverlays(session: Session) {
    if (session.incomingCall != null) {
        IncomingCallSheet(session)
    }
    session.incomingGroupCall?.let { call ->
        IncomingGroupCallSheet(session, call)
    }
}

/**
 * One notice at a time along the bottom of the shell: the words, a ×, and seven seconds before it
 * marks itself seen on the server so it never comes back.
 */
@Composable
private fun NoticeToasts(session: Session) {
    val palette = HushTheme.current
    val note = session.notices.firstOrNull() ?: return
    LaunchedEffect(note.id) {
        kotlinx.coroutines.delay(7_000)
        session.dismissNotice(note.id)
    }
    Box(
        Modifier.fillMaxSize().padding(bottom = 92.dp, start = 16.dp, end = 16.dp),
        contentAlignment = Alignment.BottomCenter
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(palette.panel2)
                .border(1.dp, palette.line2, RoundedCornerShape(16.dp))
                .clickable { session.dismissNotice(note.id) }
                .padding(14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                if (note.kind == "wave") HushIcons.Outlined.WavingHand else HushIcons.Outlined.Campaign,
                contentDescription = null,
                tint = HushTheme.accent,
                modifier = Modifier.size(18.dp)
            )
            Spacer(Modifier.width(10.dp))
            Text(
                text = note.body,
                fontSize = 13.5.sp,
                color = palette.text,
                modifier = Modifier.weight(1f)
            )
            Spacer(Modifier.width(6.dp))
            Icon(HushIcons.Outlined.Close, "Dismiss", tint = palette.muted, modifier = Modifier.size(16.dp))
        }
    }
}

/** Full-screen pause when app_public_state says Android is under maintenance. */
@Composable
private fun MaintenanceOverlay(note: String, onRetry: () -> Unit) {
    val palette = HushTheme.current
    Box(Modifier.fillMaxSize().background(palette.bg), contentAlignment = Alignment.Center) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.padding(32.dp)
        ) {
            Text("Hush is paused", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = palette.text)
            Spacer(Modifier.height(8.dp))
            Text(
                text = note,
                fontSize = 14.sp,
                color = palette.muted,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center
            )
            Spacer(Modifier.height(18.dp))
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(12.dp))
                    .background(HushTheme.accent.copy(alpha = 0.16f))
                    .border(1.dp, HushTheme.accent.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                    .clickable(onClick = onRetry)
                    .padding(horizontal = 18.dp, vertical = 10.dp)
            ) {
                Text("Try again", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
            }
        }
    }
}

/**
 * The owner's wave, the same four seconds the web shows: a band across the middle with the crown
 * and THE OWNER IS HERE, a short buzz, then it clears itself.
 */
@Composable
private fun OwnerWave(session: Session) {
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(Unit) {
        runCatching {
            val vibrator = context.getSystemService(android.content.Context.VIBRATOR_SERVICE) as? android.os.Vibrator
            if (vibrator != null && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                vibrator.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(14, 40, 14), -1))
            }
        }
        kotlinx.coroutines.delay(4_300)
        session.clearWave()
    }
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.62f)),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("👑", fontSize = 40.sp)
            Spacer(Modifier.height(10.dp))
            Text(
                "THE OWNER IS HERE",
                fontSize = 19.sp,
                fontWeight = FontWeight.Bold,
                color = HushTheme.accent,
                letterSpacing = 2.sp
            )
        }
    }
}
