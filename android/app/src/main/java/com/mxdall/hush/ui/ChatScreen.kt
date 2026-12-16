@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.mxdall.hush.ui

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.outlined.AttachFile
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.EmojiEmotions
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.outlined.Wallpaper
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushDate
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Message
import com.mxdall.hush.core.Session
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

@Composable
fun ChatScreen(session: Session, peerId: String, onBack: () -> Unit, onOpenProfile: (String) -> Unit = {}) {
    val palette = HushTheme.current
    val peer = session.profileFor(peerId)
    val accent = peer.accent
    val messages = session.chatMessages
    val listState = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var draft by remember { mutableStateOf("") }
    var pickerFor by remember { mutableStateOf<Message?>(null) }
    var showBackgrounds by remember { mutableStateOf(false) }
    var showPinned by remember { mutableStateOf(false) }
    var showAttach by remember { mutableStateOf(false) }
    var showEffects by remember { mutableStateOf(false) }
    var showStickers by remember { mutableStateOf(false) }
    var showMenu by remember { mutableStateOf(false) }
    var showTimer by remember { mutableStateOf(false) }
    // the effect chosen for the next message only; the web app resets it after each send
    var effect by remember { mutableStateOf<String?>(null) }
    val recorder = remember { VoiceRecorder(context) }
    var recording by remember { mutableStateOf(false) }
    var elapsed by remember { mutableStateOf(0) }

    fun beginRecording() {
        if (recorder.start()) {
            recording = true
            elapsed = 0
        }
    }

    fun endRecording(send: Boolean) {
        if (!recording) return
        recording = false
        if (send) {
            val out = recorder.stop()
            if (out != null) session.sendVoice(out.first, out.second)
        } else {
            recorder.cancel()
        }
    }

    LaunchedEffect(recording) {
        while (recording) {
            delay(200)
            elapsed += 1
        }
    }

    val micPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) beginRecording()
    }

    var pendingCall by remember { mutableStateOf<Boolean?>(null) }
    val callPermissions = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { result ->
        val video = pendingCall
        pendingCall = null
        val mic = result[android.Manifest.permission.RECORD_AUDIO] == true
        val cam = result[android.Manifest.permission.CAMERA] == true
        if (video != null && mic && (cam || !video)) session.startCall(peerId, video)
        else if (video != null) session.error = "Microphone is off. Allow it in Settings › Hush."
    }

    fun beginCall(video: Boolean) {
        val micOk = androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.RECORD_AUDIO
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        val camOk = !video || androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.CAMERA
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (micOk && camOk) {
            session.startCall(peerId, video)
        } else {
            pendingCall = video
            callPermissions.launch(
                if (video) arrayOf(android.Manifest.permission.RECORD_AUDIO, android.Manifest.permission.CAMERA)
                else arrayOf(android.Manifest.permission.RECORD_AUDIO)
            )
        }
    }

    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = withContext(Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                val type = context.contentResolver.getType(uri) ?: "image/jpeg"
                if (bytes != null) session.sendPhoto(bytes, type)
            }
        }
    }

    val stickerPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = withContext(Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                if (bytes != null) session.makeSticker(bytes)
            }
        }
    }

    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            scope.launch {
                val name = withContext(Dispatchers.IO) { displayName(context, uri) }
                val bytes = withContext(Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                val type = context.contentResolver.getType(uri) ?: "application/octet-stream"
                if (bytes != null) session.sendFile(bytes, name, type)
            }
        }
    }

    val bgPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = withContext(Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                if (bytes != null) session.uploadChatPhoto(bytes)
            }
        }
    }

    LaunchedEffect(messages.size, session.peerTyping) {
        if (messages.isNotEmpty()) {
            listState.animateScrollToItem(messages.lastIndex)
        }
    }

    Box(Modifier.fillMaxSize().background(palette.bg)) {

        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            // -------------------------------------------------- header
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                CircleIconButton(
                    icon = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Back",
                    iconSize = 20.dp,
                    onClick = onBack
                )
                Spacer(Modifier.width(10.dp))
                Box(Modifier.clickable { onOpenProfile(peerId) }) { Avatar(peer, 44.dp) }
                Spacer(Modifier.width(11.dp))
                Column(
                    Modifier
                        .weight(1f)
                        .combinedClickable(onClick = { onOpenProfile(peerId) }, onLongClick = { showMenu = true })
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = peer.name,
                            fontSize = 16.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        val streak = session.streakFor(peerId)
                        val brokenStreak = session.brokenStreakFor(peerId)
                        if (streak != null) {
                            val earned = streak.countedToday
                            val scale = streakBump(streak.count)
                            Spacer(Modifier.width(7.dp))
                            Text(
                                text = "\uD83D\uDD25 ${streak.count}",
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (earned) HushTheme.accent else palette.muted2,
                                modifier = Modifier
                                    .graphicsLayer {
                                        scaleX = scale
                                        scaleY = scale
                                    }
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(
                                        if (earned) HushTheme.accent.copy(alpha = 0.14f)
                                        else Color.Transparent
                                    )
                                    .border(
                                        1.dp,
                                        if (earned) Color.Transparent else Color.White.copy(alpha = 0.14f),
                                        RoundedCornerShape(8.dp)
                                    )
                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                            )
                        } else if (brokenStreak != null) {
                            Spacer(Modifier.width(7.dp))
                            Text(
                                text = "\uD83D\uDD25 $brokenStreak broken",
                                fontSize = 10.5.sp,
                                color = palette.muted2,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .border(1.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(8.dp))
                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                            )
                        }
                    }
                    Text(
                        text = listOfNotNull(
                            peer.handle.takeIf { it.isNotEmpty() },
                            if (session.peerTyping) "typing…" else session.statusLabel(peerId),
                            disappearingLabel(session.disappearSeconds(peerId))
                        ).joinToString(" · "),
                        fontSize = 12.5.sp,
                        color = if (session.peerTyping) HushTheme.accent else palette.muted,
                        maxLines = 1
                    )
                }
                CircleIconButton(
                    icon = Icons.Filled.Call,
                    contentDescription = "Voice call",
                    onClick = { beginCall(false) }
                )
                Spacer(Modifier.width(8.dp))
                CircleIconButton(
                    icon = Icons.Filled.Videocam,
                    contentDescription = "Video call",
                    onClick = { beginCall(true) }
                )
                Spacer(Modifier.width(8.dp))
                CircleIconButton(
                    icon = Icons.Outlined.Wallpaper,
                    contentDescription = "Chat background",
                    onClick = { showBackgrounds = true }
                )
            }

            Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))

            val pinned = androidx.compose.runtime.remember(messages, session.marks) {
                session.pinnedIn(messages)
            }
            if (pinned.isNotEmpty()) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { showPinned = true }
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("\uD83D\uDCCC", fontSize = 12.sp)
                    Spacer(Modifier.width(7.dp))
                    Text(
                        text = "${pinned.size} pinned · ${pinned.last().text}",
                        fontSize = 12.5.sp,
                        color = palette.muted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
            }

            if (!session.online) OfflineStrip()

            // -------------------------------------------------- messages
            Box(Modifier.weight(1f).fillMaxWidth()) {
                ChatBackground(session.chatThemes[peerId] ?: "", Modifier.fillMaxSize())
                if (messages.isEmpty()) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Text("No messages yet. Say something.", fontSize = 14.sp, color = palette.muted2)
                    }
                } else {
                    LazyColumn(
                        state = listState,
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp)
                    ) {
                        items(messages, key = { it.id }) { message ->
                            val index = messages.indexOf(message)
                            val previous = if (index > 0) messages[index - 1] else null
                            val showDay = previous == null ||
                                HushDate.dayKey(previous.created_at) != HushDate.dayKey(message.created_at)
                            Column {
                                if (showDay) DaySeparator(message.created_at)
                                MessageRow(
                                    session = session,
                                    message = message,
                                    accent = accent,
                                    mine = message.sender == session.me?.id,
                                    replyPreview = messages.firstOrNull { it.id == message.reply_to },
                                    grouped = previous != null && !showDay &&
                                        previous.sender == message.sender &&
                                        (HushDate.parse(message.created_at)?.toEpochMilli() ?: 0L) -
                                        (HushDate.parse(previous.created_at)?.toEpochMilli() ?: 0L) < 120_000,
                                    onLongPress = { pickerFor = message },
                                    onReply = { session.replyTo = message }
                                )
                            }
                        }
                    }
                }
            }

            if (session.peerTyping) {
                Text(
                    "typing…",
                    fontSize = 12.sp,
                    color = palette.muted2,
                    modifier = Modifier.padding(start = 22.dp, bottom = 4.dp)
                )
            }

            // -------------------------------------------------- reply banner
            session.replyTo?.let { target ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 4.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(palette.panel)
                        .padding(horizontal = 10.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.width(3.dp).height(26.dp).background(HushColor.accent(accent, 0.8f)))
                    Spacer(Modifier.width(8.dp))
                    Text(
                        target.text,
                        fontSize = 12.5.sp,
                        color = palette.muted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        "✕",
                        fontSize = 13.sp,
                        color = palette.muted2,
                        modifier = Modifier.clickable { session.replyTo = null }.padding(6.dp)
                    )
                }
            }

            // -------------------------------------------------- composer
            Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
            if (recording) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .imePadding()
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.size(9.dp).clip(CircleShape).background(HushTheme.danger))
                    Spacer(Modifier.width(10.dp))
                    Text(
                        "Recording… ${elapsed / 5}s",
                        fontSize = 15.sp,
                        color = palette.text,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        "Cancel",
                        fontSize = 13.5.sp,
                        color = palette.muted,
                        modifier = Modifier.clickable { endRecording(false) }.padding(8.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Box(
                        Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .background(HushTheme.accent)
                            .clickable { endRecording(true) },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            Icons.Filled.Stop,
                            contentDescription = "Stop and send",
                            tint = Color(0xFF111111),
                            modifier = Modifier.size(20.dp)
                        )
                    }
                }
            } else {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .imePadding()
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.Bottom
                ) {
                    CircleIconButton(
                        icon = Icons.Outlined.AttachFile,
                        contentDescription = "Attach",
                        size = 44.dp,
                        iconSize = 21.dp
                    ) { showAttach = true }
                    Spacer(Modifier.width(6.dp))
                    // the disappearing-message timer, right where the message is written
                    Box(
                        Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .background(
                                if (session.disappearSeconds(peerId) > 0) HushColor.accent(null, 0.18f)
                                else Color.White.copy(alpha = 0.05f)
                            )
                            .border(
                                1.dp,
                                if (session.disappearSeconds(peerId) > 0) HushColor.accent(null, 0.45f)
                                else Color.White.copy(alpha = 0.09f),
                                CircleShape
                            )
                            .clickable { showTimer = true },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            session.disappearSeconds(peerId).let { s ->
                                if (s <= 0) "⏱" else when {
                                    s >= 604800 -> "7d"
                                    s >= 86400 -> "24h"
                                    s >= 3600 -> "1h"
                                    else -> (s / 60).toString() + "m"
                                }
                            },
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (session.disappearSeconds(peerId) > 0) HushTheme.accent else palette.muted
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 46.dp, max = 132.dp)
                            .clip(RoundedCornerShape(23.dp))
                            .background(
                                Brush.verticalGradient(
                                    listOf(Color.White.copy(alpha = 0.055f), Color.White.copy(alpha = 0.015f))
                                )
                            )
                            .border(1.dp, Color.White.copy(alpha = 0.09f), RoundedCornerShape(23.dp))
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        if (draft.isEmpty()) {
                            Text("Message", color = palette.muted2, fontSize = 15.5.sp)
                        }
                        BasicTextField(
                            value = draft,
                            onValueChange = {
                                draft = it
                                if (it.isNotEmpty()) session.pingTyping()
                            },
                            textStyle = TextStyle(color = palette.text, fontSize = 15.5.sp),
                            cursorBrush = SolidColor(HushTheme.accent),
                            maxLines = 5,
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Default),
                            keyboardActions = KeyboardActions.Default,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    Box(
                        Modifier
                            .size(46.dp)
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = 0.05f))
                            .border(1.dp, Color.White.copy(alpha = 0.09f), CircleShape)
                            .clickable { micPermission.launch(android.Manifest.permission.RECORD_AUDIO) },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            Icons.Outlined.Mic,
                            contentDescription = "Record a voice note",
                            tint = palette.text,
                            modifier = Modifier.size(21.dp)
                        )
                    }
                    if (draft.isNotBlank()) {
                        Spacer(Modifier.width(8.dp))
                        Box(
                            Modifier
                                .size(44.dp)
                                .clip(CircleShape)
                                .background(HushTheme.accent)
                                .combinedClickable(
                                    onClick = {
                                        session.send(draft, peerId, effect)
                                        draft = ""
                                        effect = null
                                    },
                                    onLongClick = { showEffects = true }
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                Icons.AutoMirrored.Filled.Send,
                                contentDescription = "Send",
                                tint = Color(0xFF111111),
                                modifier = Modifier.size(20.dp)
                            )
                        }
                    }
                }
            }
        }

        if (effect != null) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    Modifier
                        .clip(CircleShape)
                        .background(HushColor.accent(null, 0.16f))
                        .border(1.dp, HushColor.accent(null, 0.35f), CircleShape)
                        .clickable { effect = null }
                        .padding(horizontal = 11.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("\u2728 " + (effect ?: "").replaceFirstChar { it.uppercase() }, fontSize = 11.5.sp, color = HushTheme.accent)
                    Spacer(Modifier.width(6.dp))
                    Text("\u00d7", fontSize = 13.sp, color = HushTheme.accent)
                }
            }
        }

        if (showTimer) {
            TimerSheet(
                current = session.disappearSeconds(peerId),
                onPick = { seconds ->
                    session.setDisappearing(peerId, seconds)
                    showTimer = false
                },
                onDismiss = { showTimer = false }
            )
        }

        if (showMenu) {
            ChatMenuSheet(session, peerId) { showMenu = false }
        }

        if (showStickers) {
            StickerSheet(
                session = session,
                onMake = {
                    showStickers = false
                    stickerPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
                onSend = { url ->
                    showStickers = false
                    session.sendSticker(url)
                },
                onDismiss = { showStickers = false }
            )
        }

        if (showEffects) {
            EffectSheet(
                current = effect,
                onPick = { picked ->
                    effect = picked
                    showEffects = false
                },
                onDismiss = { showEffects = false }
            )
        }

        if (showAttach) {
            AttachSheet(
                onPhoto = {
                    showAttach = false
                    imagePicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
                onSticker = {
                    showAttach = false
                    session.loadStickers()
                    showStickers = true
                },
                onFile = {
                    showAttach = false
                    filePicker.launch(arrayOf("*/*"))
                },
                onDismiss = { showAttach = false }
            )
        }

        if (showBackgrounds) {
            BackgroundSheet(
                current = session.chatThemes[peerId] ?: "",
                onPick = { key ->
                    session.setChatTheme(peerId, key)
                    showBackgrounds = false
                },
                onPickPhoto = {
                    showBackgrounds = false
                    bgPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
                onDismiss = { showBackgrounds = false }
            )
        }

        pickerFor?.let { message ->
            ReactionSheet(session = session, message = message, onDismiss = { pickerFor = null })
        }

        if (showPinned) {
            PinnedSheet(
                messages = session.pinnedIn(messages),
                onClose = { showPinned = false }
            )
        }
    }
}

private fun displayName(context: android.content.Context, uri: Uri): String {
    runCatching {
        context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst()) {
                val name = cursor.getString(index)
                if (!name.isNullOrBlank()) return name
            }
        }
    }
    return uri.lastPathSegment?.substringAfterLast('/') ?: "File"
}

@Composable
private fun AttachSheet(onPhoto: () -> Unit, onSticker: () -> Unit, onFile: () -> Unit, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier.sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(18.dp))
                .background(palette.panel)
                .border(1.dp, palette.line2, RoundedCornerShape(18.dp))
                .padding(vertical = 8.dp)
        ) {
            AttachRow(Icons.Outlined.Image, "Photo", onPhoto)
            AttachRow(Icons.Outlined.EmojiEmotions, "Sticker", onSticker)
            AttachRow(Icons.Outlined.Description, "File", onFile)
        }
    }
}

@Composable
private fun AttachRow(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, onClick: () -> Unit) {
    val palette = HushTheme.current
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 18.dp, vertical = 15.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, contentDescription = null, tint = palette.text, modifier = Modifier.size(21.dp))
        Spacer(Modifier.width(13.dp))
        Text(label, fontSize = 15.5.sp, color = palette.text)
    }
}

@Composable
private fun DaySeparator(raw: String?) {
    val palette = HushTheme.current
    Box(Modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
        Text(
            text = HushDate.dayLabel(raw),
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.muted2,
            letterSpacing = 0.6.sp
        )
    }
}

@Composable
private fun MessageRow(
    session: Session,
    message: Message,
    accent: String?,
    mine: Boolean,
    replyPreview: Message?,
    grouped: Boolean,
    onLongPress: () -> Unit,
    onReply: () -> Unit
) {
    if (message.sticker && !message.attachment_url.isNullOrBlank()) {
        StickerBubble(message, mine, onLongPress)
        return
    }

    val kindTag = message.attachment_type
    if (kindTag == "call_missed" || kindTag == "call_in" || kindTag == "call_out") {
        CallEntry(session, message)
        return
    }

    val palette = HushTheme.current
    val shape = RoundedCornerShape(
        topStart = 19.dp,
        topEnd = 19.dp,
        bottomEnd = if (mine) 7.dp else 19.dp,
        bottomStart = if (mine) 19.dp else 7.dp
    )
    val bubbleColor = if (mine) HushColor.mix(accent, Color(0xFF0B0B0E), 0.22f) else Color(0xFF111114)
    val bubbleBorder = if (mine) HushColor.accent(accent, 0.30f) else Color.White.copy(alpha = 0.075f)
    val chips = androidx.compose.runtime.remember(message.id, session.reactions[message.id], session.me?.id) {
        session.reactionChips(message)
    }
    var drag by remember { mutableStateOf(0f) }

    // a bubble that has just arrived rises and fades in; one already on screen does not move
    val appeared = remember { androidx.compose.animation.core.MutableTransitionState(false) }
    LaunchedEffect(Unit) { appeared.targetState = true }

    // the effect rides on the bubble: each key is the web app's own animation, retimed for Compose
    val enter = when (message.effect) {
        "slam" -> androidx.compose.animation.scaleIn(
            animationSpec = androidx.compose.animation.core.tween(340, easing = androidx.compose.animation.core.FastOutSlowInEasing),
            initialScale = 0.6f
        ) + androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(140))
        "loud" -> androidx.compose.animation.scaleIn(
            animationSpec = androidx.compose.animation.core.spring(
                dampingRatio = 0.35f,
                stiffness = androidx.compose.animation.core.Spring.StiffnessMedium
            ),
            initialScale = 0.8f
        ) + androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(120))
        "gentle" -> androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(650)) +
            androidx.compose.animation.slideInVertically(
                animationSpec = androidx.compose.animation.core.tween(650),
                initialOffsetY = { it / 4 }
            )
        "confetti" -> androidx.compose.animation.scaleIn(
            animationSpec = androidx.compose.animation.core.spring(dampingRatio = 0.4f),
            initialScale = 0.7f
        ) + androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(150))
        else -> androidx.compose.animation.fadeIn(
            animationSpec = androidx.compose.animation.core.tween(180)
        ) + androidx.compose.animation.slideInVertically(
            animationSpec = androidx.compose.animation.core.tween(220),
            initialOffsetY = { it / 3 }
        )
    }

    androidx.compose.animation.AnimatedVisibility(
        visibleState = appeared,
        enter = enter
    ) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = if (grouped) 3.dp else 9.dp),
        horizontalAlignment = if (mine) Alignment.End else Alignment.Start
    ) {
        Box(
            modifier = Modifier
                .widthIn(max = 300.dp)
                .clip(shape)
                .background(bubbleColor)
                .border(1.dp, bubbleBorder, shape)
                // long press opens the reaction picker: 0.55s hold, cancelled by a move
                .pointerInput(message.id) {
                    val slop = 14.dp.toPx()
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        var cancelled = false
                        // held 550ms without lifting or moving past 14dp: open the picker
                        val finished = withTimeoutOrNull(550) {
                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id }
                                if (change == null || !change.pressed) {
                                    cancelled = true
                                    break
                                }
                                if ((change.position - down.position).getDistance() > slop) {
                                    cancelled = true
                                    break
                                }
                            }
                            true
                        }
                        if (finished == null && !cancelled) onLongPress()
                    }
                }
                // swipe right to quote
                .pointerInput(message.id) {
                    detectHorizontalDragGestures(
                        onDragEnd = {
                            if (drag > 70.dp.toPx()) onReply()
                            drag = 0f
                        },
                        onDragCancel = { drag = 0f },
                        onHorizontalDrag = { change, amount ->
                            drag += amount
                            change.consume()
                        }
                    )
                }
                .padding(
                    horizontal = if (message.hasAttachment) 5.dp else 14.dp,
                    vertical = if (message.hasAttachment) 5.dp else 9.dp
                )
        ) {
            Column {
                if (replyPreview != null) {
                    Row(
                        modifier = Modifier
                            .padding(bottom = 6.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .background(Color.White.copy(alpha = 0.07f))
                    ) {
                        Box(Modifier.width(3.dp).height(34.dp).background(HushColor.accent(accent, 0.7f)))
                        Text(
                            text = replyPreview.text,
                            fontSize = 12.5.sp,
                            color = palette.muted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 9.dp)
                        )
                    }
                }

                when (message.attachment_type) {
                    "image" -> if (!message.attachment_url.isNullOrBlank()) {
                        AsyncImage(
                            model = message.attachment_url,
                            contentDescription = null,
                            modifier = Modifier.widthIn(max = 240.dp).clip(RoundedCornerShape(15.dp)),
                            contentScale = androidx.compose.ui.layout.ContentScale.Crop
                        )
                    }

                    "video" -> if (!message.attachment_url.isNullOrBlank()) {
                        VideoBubble(message.attachment_url)
                    }

                    "audio" -> VoiceBubble(message.attachment_url, message.attachment_duration, accent)

                    "file" -> Row(
                        Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            Icons.Outlined.Description,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(22.dp)
                        )
                        Spacer(Modifier.width(9.dp))
                        Column {
                            Text(
                                message.attachment_name ?: "File",
                                fontSize = 14.sp,
                                color = palette.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                message.attachment_size?.let { "${it / 1024} KB" } ?: "",
                                fontSize = 11.5.sp,
                                color = palette.muted
                            )
                        }
                    }
                }

                if (!message.body.isNullOrEmpty()) {
                    Text(
                        text = message.body!!,
                        fontSize = 15.sp,
                        lineHeight = 21.sp,
                        color = palette.text,
                        modifier = Modifier.padding(
                            horizontal = if (message.hasAttachment) 9.dp else 0.dp,
                            vertical = if (message.hasAttachment) 6.dp else 0.dp
                        )
                    )
                }
            }
        }

        if (chips.isNotEmpty()) {
            Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                chips.forEach { chip ->
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(11.dp))
                            .background(
                                if (chip.mine) HushColor.accent(accent, 0.26f) else Color.White.copy(alpha = 0.07f)
                            )
                            .border(
                                1.dp,
                                if (chip.mine) HushColor.accent(accent, 0.58f) else palette.line2,
                                RoundedCornerShape(11.dp)
                            )
                            .clickable { session.toggleReaction(message.id, chip.emoji) }
                            .padding(horizontal = 7.dp, vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(chip.emoji, fontSize = 12.sp)
                        if (chip.count > 1) {
                            Spacer(Modifier.width(3.dp))
                            Text("${chip.count}", fontSize = 11.sp, color = palette.muted)
                        }
                    }
                }
            }
        }

        val marks = buildString {
            if (session.hasMark(message.id, "pin")) append("\uD83D\uDCCC ")
            if (session.hasMark(message.id, "star")) append("\u2605 ")
        }
        val seen = mine && !message.pending && !message.failed && message.seen_at != null
        val clock = androidx.compose.runtime.remember(message.created_at, HushDate.twelveHour) {
            HushDate.clock(message.created_at, HushDate.twelveHour)
        }
        // my messages carry a real send status: queued, confirmed in the database, then read
        val stamp = marks + when {
            message.failed -> "Failed \u00b7 Tap to retry" +
                (message.failReason?.let { " \u00b7 " + it.take(70) } ?: "")
            message.pending -> "Sending\u2026"
            seen -> "Seen \u00b7 " + clock
            mine -> "Sent \u00b7 " + clock
            else -> clock
        }
        Text(
            text = stamp,
            fontSize = 11.5.sp,
            color = if (message.failed) HushTheme.danger else palette.muted2,
            modifier = Modifier
                .padding(top = 4.dp, start = 4.dp, end = 4.dp)
                .clickable(enabled = message.failed) { session.retry(message) }
        )
    }
    }
}

@Composable
private fun ReactionSheet(session: Session, message: Message, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val emojis = listOf("\u2764\uFE0F", "\uD83D\uDD25", "\uD83D\uDE02", "\uD83D\uDC4D", "\uD83D\uDE2E", "\uD83D\uDE22")
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            modifier = Modifier.sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(18.dp))
                .background(palette.panel)
                .border(1.dp, palette.line2, RoundedCornerShape(18.dp))
                .padding(vertical = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                emojis.forEach { emoji ->
                    Box(
                        modifier = Modifier
                            .size(40.dp)
                            .clip(CircleShape)
                            .clickable {
                                session.toggleReaction(message.id, emoji)
                                onDismiss()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(emoji, fontSize = 22.sp)
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val pinned = session.hasMark(message.id, "pin")
                val starred = session.hasMark(message.id, "star")
                listOf(
                    "Reply" to {
                        session.replyTo = message
                        onDismiss()
                    },
                    (if (pinned) "Unpin" else "Pin") to {
                        session.toggleMark(message.id, "pin")
                        onDismiss()
                    },
                    (if (starred) "Unstar" else "Star") to {
                        session.toggleMark(message.id, "star")
                        onDismiss()
                    }
                ).forEach { (label, action) ->
                    Text(
                        text = label,
                        fontSize = 14.sp,
                        color = palette.text,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color.White.copy(alpha = 0.06f))
                            .clickable { action() }
                            .padding(horizontal = 16.dp, vertical = 9.dp)
                    )
                }
            }
        }
    }
}


@Composable
private fun PinnedSheet(messages: List<Message>, onClose: () -> Unit) {
    val palette = HushTheme.current
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f)).clickable(onClick = onClose),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier.sheetEntrance()
                .fillMaxWidth()
                .heightIn(max = 460.dp)
                .clip(RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp))
                .background(palette.panel)
                .navigationBarsPadding()
                .padding(18.dp)
        ) {
            Text("Pinned messages", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Spacer(Modifier.height(12.dp))
            if (messages.isEmpty()) {
                Text("Nothing pinned in this chat.", fontSize = 13.5.sp, color = palette.muted2)
            } else {
                LazyColumn(Modifier.fillMaxWidth()) {
                    items(messages, key = { "pin-" + it.id }) { m ->
                        Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
                            Text(
                                m.text,
                                fontSize = 14.sp,
                                color = palette.text,
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis
                            )
                            Spacer(Modifier.height(3.dp))
                            Text(
                                HushDate.clock(m.created_at, HushDate.twelveHour),
                                fontSize = 11.5.sp,
                                color = palette.muted2
                            )
                        }
                        Box(Modifier.fillMaxWidth().height(1.dp).background(Color.White.copy(alpha = 0.05f)))
                    }
                }
            }
        }
    }
}

/** A call in the thread: what happened, when, and one tap to call back. */
@Composable
private fun CallEntry(session: Session, message: Message) {
    val palette = HushTheme.current
    val mine = message.sender == session.me?.id
    val peer = if (mine) message.recipient else message.sender
    val video = message.body == "video"
    val missed = message.attachment_type == "call_missed"
    val what = if (video) "video call" else "call"
    val label = when {
        missed -> "Missed " + what
        mine -> "Outgoing " + what
        else -> "Incoming " + what
    }
    val clock = HushDate.clock(message.created_at, HushDate.twelveHour)

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 7.dp),
        horizontalArrangement = Arrangement.Center
    ) {
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(15.dp))
                .background(Color.White.copy(alpha = 0.055f))
                .border(1.dp, Color.White.copy(alpha = 0.07f), RoundedCornerShape(15.dp))
                .clickable(enabled = peer != null) { peer?.let { session.startCall(it, video) } }
                .padding(horizontal = 13.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(if (video) "\uD83D\uDCF9" else "\uD83D\uDCDE", fontSize = 12.5.sp)
            Spacer(Modifier.width(7.dp))
            Text(
                label + (if (clock.isNotEmpty()) "  \u00b7  " + clock else ""),
                fontSize = 12.5.sp,
                color = if (missed) HushTheme.danger else palette.muted,
                fontWeight = if (missed) FontWeight.SemiBold else FontWeight.Normal
            )
            if (peer != null) {
                Spacer(Modifier.width(9.dp))
                Text("Call back", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
            }
        }
    }
}

/** The four effects the web app offers, applied to the next message only. */
@Composable
private fun EffectSheet(current: String?, onPick: (String?) -> Unit, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val options = listOf(
        "slam" to "Slam",
        "loud" to "Loud",
        "gentle" to "Gentle",
        "confetti" to "Confetti"
    )
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(22.dp))
                .padding(16.dp)
        ) {
            Kicker("Send with an effect")
            Spacer(Modifier.height(10.dp))
            options.forEach { (key, label) ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(13.dp))
                        .clickable { onPick(key) }
                        .padding(horizontal = 12.dp, vertical = 13.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(label, fontSize = 15.sp, color = palette.text, modifier = Modifier.weight(1f))
                    if (current == key) Text("\u2713", fontSize = 14.sp, color = HushTheme.accent)
                }
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .clickable { onPick(null) }
                    .padding(horizontal = 12.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("None", fontSize = 15.sp, color = palette.text, modifier = Modifier.weight(1f))
                if (current == null) Text("\u2713", fontSize = 14.sp, color = HushTheme.accent)
            }
        }
    }
}

/** A sticker: just the picture, no bubble, no chrome. */
@Composable
private fun StickerBubble(message: Message, mine: Boolean, onLongPress: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(top = 7.dp, bottom = 3.dp),
        horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start
    ) {
        AsyncImage(
            model = message.attachment_url,
            contentDescription = "Sticker",
            modifier = Modifier
                .size(146.dp)
                .combinedClickable(onClick = {}, onLongClick = onLongPress)
        )
    }
}

/** My stickers, plus the way to make a new one from a photo. */
@Composable
private fun StickerSheet(
    session: Session,
    onMake: () -> Unit,
    onSend: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val palette = HushTheme.current
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(22.dp))
                .padding(16.dp)
        ) {
            Kicker("Stickers")
            Spacer(Modifier.height(12.dp))
            if (session.stickers.isEmpty()) {
                Text(
                    if (session.stickersLoading) "Loading your stickers..." else "No stickers yet. Make one from a photo.",
                    fontSize = 13.sp,
                    color = palette.muted,
                    modifier = Modifier.padding(vertical = 14.dp)
                )
            } else {
                androidx.compose.foundation.lazy.grid.LazyVerticalGrid(
                    columns = androidx.compose.foundation.lazy.grid.GridCells.Fixed(4),
                    modifier = Modifier.fillMaxWidth().heightIn(max = 260.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(session.stickers.size) { i ->
                        val url = session.stickers[i]
                        AsyncImage(
                            model = url,
                            contentDescription = "Sticker",
                            modifier = Modifier
                                .size(72.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(Color.White.copy(alpha = 0.04f))
                                .clickable { onSend(url) }
                        )
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(Color.White.copy(alpha = 0.06f))
                    .clickable(onClick = onMake)
                    .padding(horizontal = 13.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Make a sticker from a photo", fontSize = 14.5.sp, color = palette.text)
            }
        }
    }
}

/** A video in the thread: a still frame until tapped, then it plays in place. */
@Composable
private fun VideoBubble(url: String) {
    var playing by remember { mutableStateOf(false) }
    Box(
        Modifier
            .width(220.dp)
            .height(270.dp)
            .clip(RoundedCornerShape(15.dp))
            .background(Color.Black)
            .clickable { playing = !playing },
        contentAlignment = Alignment.Center
    ) {
        if (playing) {
            androidx.compose.ui.viewinterop.AndroidView(
                factory = { ctx ->
                    android.widget.VideoView(ctx).apply {
                        setVideoURI(android.net.Uri.parse(url))
                        val controls = android.widget.MediaController(ctx)
                        controls.setAnchorView(this)
                        setMediaController(controls)
                        setOnPreparedListener { it.isLooping = false; start() }
                        setOnCompletionListener { playing = false }
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                Modifier.size(56.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.18f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.Filled.PlayArrow,
                    contentDescription = "Play video",
                    tint = Color.White,
                    modifier = Modifier.size(30.dp)
                )
            }
        }
    }
}

/** Mute, archive and disappearing messages for one chat, from public.chat_prefs. */
@Composable
private fun ChatMenuSheet(session: Session, peerId: String, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    var showDisappear by remember { mutableStateOf(false) }
    val muted = session.isMuted(peerId)
    val archived = session.isArchived(peerId)
    val disappear = session.disappearSeconds(peerId)

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(22.dp))
                .padding(vertical = 8.dp)
        ) {
            if (!showDisappear) {
                MenuRow(if (muted) "Unmute notifications" else "Mute for 8 hours") {
                    session.setMuted(peerId, !muted)
                    onDismiss()
                }
                MenuRow(if (archived) "Unarchive chat" else "Archive chat") {
                    session.setArchived(peerId, !archived)
                    onDismiss()
                }
                MenuRow("Disappearing messages") { showDisappear = true }
            } else {
                MenuRow("Off") {
                    session.setDisappearing(peerId, 0)
                    onDismiss()
                }
                MenuRow("1 hour") {
                    session.setDisappearing(peerId, 3600)
                    onDismiss()
                }
                MenuRow("24 hours") {
                    session.setDisappearing(peerId, 86400)
                    onDismiss()
                }
                MenuRow("7 days") {
                    session.setDisappearing(peerId, 604800)
                    onDismiss()
                }
                MenuRow("Back") { showDisappear = false }
            }
        }
    }
}

@Composable
private fun MenuRow(label: String, onClick: () -> Unit) {
    val palette = HushTheme.current
    Text(
        text = label,
        fontSize = 15.sp,
        color = palette.text,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 14.dp)
    )
}

/** "⏱ 24 hours" when disappearing messages are on, otherwise nothing. */
private fun disappearingLabel(seconds: Int): String? {
    if (seconds <= 0) return null
    val span = when {
        seconds >= 604800 -> "7 days"
        seconds >= 86400 -> "24 hours"
        seconds >= 3600 -> "1 hour"
        else -> (seconds / 60).toString() + " min"
    }
    return "\u23F1 " + span
}

/** How long messages in this chat stay before they vanish, set from the composer. */
@Composable
private fun TimerSheet(current: Int, onPick: (Int) -> Unit, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val options = listOf(
        0 to "Off",
        3600 to "1 hour",
        86400 to "24 hours",
        604800 to "7 days"
    )
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(12.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(palette.panel)
                .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(20.dp))
                .padding(vertical = 10.dp)
        ) {
            Text(
                "Disappearing messages",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp, vertical = 6.dp)
            )
            options.forEach { (seconds, label) ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .clickable { onPick(seconds) }
                        .padding(horizontal = 18.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(label, fontSize = 15.sp, color = palette.text, modifier = Modifier.weight(1f))
                    if (current == seconds) Text("✓", fontSize = 14.sp, color = HushTheme.accent)
                }
            }
        }
    }
}
