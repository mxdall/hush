@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.mxdall.hush.ui

import androidx.compose.foundation.border
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.heightIn
import coil.compose.AsyncImage
import kotlinx.coroutines.launch
import androidx.compose.ui.platform.LocalContext
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.Friend
import com.mxdall.hush.core.HushDate
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushFonts
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session

@Composable
fun ChatListScreen(
    session: Session,
    onOpenChat: (String) -> Unit,
    onOpenGroup: (String) -> Unit,
    onOpenFriends: () -> Unit,
    onOpenSearch: () -> Unit,
    onOpenYou: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenProfile: (String) -> Unit = {},
    onOpenCamera: () -> Unit = {}
) {
    val palette = HushTheme.current
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var storyOpen by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf<String?>(null) }
    var pendingStory by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf<ByteArray?>(null) }
    val storyPicker = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val bytes = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                if (bytes != null) pendingStory = bytes
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.bg)
            .statusBarsPadding()
            .pointerInput(Unit) {
                detectHorizontalDragGestures { _, drag ->
                    if (drag < -90f) onOpenCamera()
                }
            }
    ) {
        // The web's chat list header: a lowercase title, then hairline discs, then your own disc.
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = HushDesign.padList, end = HushDesign.padList, top = 8.dp, bottom = 18.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "chats",
                fontSize = HushDesign.tTitle,
                fontWeight = FontWeight.Medium,
                fontFamily = HushFonts.read,
                color = palette.text,
                letterSpacing = HushDesign.titleTracking
            )
            Spacer(Modifier.weight(1f))
            HeaderDisc(WebIcons.plus, "New chat", onOpenFriends)
            Spacer(Modifier.width(10.dp))
            HeaderDisc(WebIcons.search, "Search", onOpenSearch)
            Spacer(Modifier.width(10.dp))
            HeaderDisc(WebIcons.gear, "Settings", onOpenSettings)
            Spacer(Modifier.width(12.dp))
            session.me?.let { me ->
                Box(Modifier.clickable { onOpenYou() }) {
                    Avatar(me, 30.dp)
                }
            }
        }

        if (!session.online) {
            OfflineStrip()
        }

        ErrorBanner(session.error) { session.error = null }

        session.shoutNotice?.let { body -> OwnerNoticeBar(body) }

        session.liveAnnouncements.forEach { note ->
            AnnouncementBanner(note) { session.dismissAnnouncement(note.id) }
        }

        if (session.appFlags["stories"] != false) {
            StoriesRow(session, onOpen = { owner -> storyOpen = owner }, onAdd = { storyPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })
        }

        val archivedCountValue = androidx.compose.runtime.remember(session.friends, session.prefs) {
            session.friends.count { session.isArchived(it.id) }
        }
        val visibleFriends = androidx.compose.runtime.remember(session.friends, session.prefs, session.showArchived) {
            session.friends.filter { session.showArchived || !session.isArchived(it.id) }
        }

        LazyColumn(Modifier.fillMaxSize()) {
            if (session.groups.isNotEmpty()) {
                item {
                    Text(
                        text = "GROUPS",
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.muted2,
                        letterSpacing = 0.6.sp,
                        modifier = Modifier.padding(start = 20.dp, top = 8.dp, bottom = 4.dp)
                    )
                }
                items(session.groups, key = { "g-" + it.id }) { group ->
                    androidx.compose.foundation.layout.Box(Modifier.animateItemPlacement()) {
                        GroupRow(session, group) { onOpenGroup(group.id) }
                        Hairline(Modifier.padding(start = 84.dp, end = 18.dp), alpha = 0.055f)
                    }
                }
                item { Spacer(Modifier.height(8.dp)) }
            }
            val archivedCount = archivedCountValue
            if (archivedCount > 0) {
                item {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable { session.toggleArchivedShown() }
                            .padding(horizontal = 18.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text("\uD83D\uDCE6", fontSize = 17.sp)
                        Spacer(Modifier.width(14.dp))
                        Column(Modifier.weight(1f)) {
                            Text("Archived", fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                            Text(
                                "$archivedCount chat" + (if (archivedCount == 1) "" else "s") + (if (session.showArchived) " shown" else ""),
                                fontSize = 12.5.sp,
                                color = palette.muted2
                            )
                        }
                        Text(if (session.showArchived) "\u2304" else "\u203A", fontSize = 15.sp, color = palette.muted2)
                    }
                    Hairline(Modifier.padding(start = 84.dp, end = 18.dp), alpha = 0.055f)
                }
            }
            items(visibleFriends, key = { it.id }) { friend ->
                androidx.compose.foundation.layout.Box(Modifier.animateItemPlacement()) {
                    ChatRow(session, friend, onOpenProfile) { onOpenChat(friend.id) }
                    Hairline(Modifier.padding(start = 84.dp, end = 18.dp), alpha = 0.055f)
                }
            }
            if (session.friends.isEmpty() && session.groups.isEmpty()) {
                item {
                    EmptyNote(
                        title = "No chats yet",
                        detail = "Add someone from the Friends tab and your conversations show up here."
                    )
                }
            }
            item { Spacer(Modifier.height(24.dp)) }
        }
    }

    storyOpen?.let { owner ->
        FullScreenOverlay { StoryViewer(session, owner) { storyOpen = null } }
    }

    pendingStory?.let { bytes ->
        FullScreenOverlay(onDismiss = { pendingStory = null }) {
            AudienceSheet(
                onPick = { audience ->
                    session.postStory(bytes, "image/jpeg", "image", null, audience)
                    pendingStory = null
                },
                onDismiss = { pendingStory = null }
            )
        }
    }
}

/**
 * The owner's announcement bar, the same row the web draws from owner_shouts: a crown and the
 * words, in the accent tint, and it stays until the owner clears it - there is nothing to dismiss.
 */
@Composable
fun OwnerNoticeBar(body: String) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 3.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(HushTheme.accent.copy(alpha = 0.14f))
            .border(1.dp, HushTheme.accent.copy(alpha = 0.45f), RoundedCornerShape(14.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text("👑", fontSize = 14.sp)
        Spacer(Modifier.width(10.dp))
        Text(
            text = body,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
            modifier = Modifier.weight(1f)
        )
    }
}

/**
 * An announcement from app_public_state, drawn at the top of the chat list the way the web app
 * draws it: an accent-tinted pill with the words and an × that remembers the dismissal here.
 */
@Composable
fun AnnouncementBanner(note: com.mxdall.hush.core.Notice, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val wave = note.kind == "wave"
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 3.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(HushTheme.accent.copy(alpha = 0.14f))
            .border(1.dp, HushTheme.accent.copy(alpha = 0.45f), RoundedCornerShape(14.dp))
            .padding(start = 14.dp, end = 6.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            if (wave) WebIcons.wavingHand else WebIcons.bell,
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
        Box(
            modifier = Modifier
                .clip(CircleShape)
                .clickable(onClick = onDismiss)
                .padding(6.dp)
        ) {
            Icon(WebIcons.close, "Dismiss", tint = palette.muted, modifier = Modifier.size(16.dp))
        }
    }
}

/** The stories strip at the top of the chat list: your own first, then anyone with one up. */
@Composable
private fun StoriesRow(session: Session, onOpen: (String) -> Unit, onAdd: () -> Unit) {
    val palette = HushTheme.current
    val groups = androidx.compose.runtime.remember(session.stories, session.seenStories) { session.storyGroups() }
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Column(
            Modifier.padding(start = 18.dp).width(64.dp).clickable(onClick = onAdd),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(contentAlignment = Alignment.BottomEnd) {
                session.me?.let { me ->
                    Avatar(me, 56.dp)
                }
                Box(
                    Modifier
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(HushTheme.accent),
                    contentAlignment = Alignment.Center
                ) { Text("+", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = HushTheme.current.accInk) }
            }
            Spacer(Modifier.height(5.dp))
            Text("Your story", fontSize = 10.5.sp, color = palette.muted2, maxLines = 1)
        }
        groups.forEach { (owner, items) ->
            val unseen = items.any { !session.seenStories.contains(it.id) }
            val profile = session.profileFor(owner)
            Column(
                Modifier.width(64.dp).clickable { onOpen(owner) },
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(
                    Modifier
                        .size(62.dp)
                        .clip(CircleShape)
                        .background(
                            if (unseen) Brush.linearGradient(listOf(palette.acc, palette.acc2))
                            else SolidColor(palette.line2)
                        )
                        .padding(2.5.dp)
                ) {
                    Avatar(profile, 57.dp)
                }
                Spacer(Modifier.height(5.dp))
                Text(
                    if (owner == session.me?.id) "you" else profile.name,
                    fontSize = 10.sp,
                    letterSpacing = 0.02f.sp,
                    color = palette.muted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

/** Full-screen story viewer: tap to move on, it marks each one seen as it shows it. */
@Composable
private fun StoryViewer(session: Session, owner: String, onClose: () -> Unit) {
    val items = session.stories.filter { it.owner == owner }
    var index by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(0) }
    if (items.isEmpty()) {
        androidx.compose.runtime.LaunchedEffect(Unit) { onClose() }
        return
    }
    val story = items[index.coerceIn(0, items.size - 1)]
    val mine = story.owner == session.me?.id
    androidx.compose.runtime.LaunchedEffect(story.id) {
        if (mine) session.loadStoryViewers(story) else session.markStorySeen(story)
    }
    var showWatchers by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    var confirmDelete by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .clickable {
                if (index + 1 < items.size) index += 1 else onClose()
            }
    ) {
        if (story.kind == "video") {
            androidx.compose.ui.viewinterop.AndroidView(
                factory = { ctx ->
                    android.widget.VideoView(ctx).apply {
                        setVideoURI(android.net.Uri.parse(story.mediaUrl))
                        setOnPreparedListener { it.isLooping = true; start() }
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            AsyncImage(
                model = story.mediaUrl,
                contentDescription = "Story",
                contentScale = androidx.compose.ui.layout.ContentScale.Fit,
                modifier = Modifier.fillMaxSize()
            )
        }
        // the web's storyview chrome: 2dp progress bars inset 10dp, then a header row with a close
        // glyph, the 30dp avatar, the name at 13sp and the time at 10sp in white 55%
        Column(Modifier.fillMaxWidth().statusBarsPadding()) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(start = 10.dp, end = 10.dp, top = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                items.indices.forEach { i ->
                    Box(
                        Modifier
                            .weight(1f)
                            .height(2.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(if (i <= index) Color.White else Color.White.copy(alpha = 0.28f))
                    )
                }
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(start = 8.dp, end = 14.dp, top = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconAction(
                    icon = WebIcons.close,
                    contentDescription = "Close",
                    tint = Color.White.copy(alpha = 0.9f),
                    onClick = onClose
                )
                Avatar(session.profileFor(story.owner), 30.dp)
                Spacer(Modifier.width(8.dp))
                Text(
                    session.profileFor(story.owner).name,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (mine) {
                    Text(
                        "Delete",
                        fontSize = 11.sp,
                        color = Color.White.copy(alpha = 0.85f),
                        modifier = Modifier
                            .clickable { confirmDelete = true }
                            .padding(horizontal = 8.dp, vertical = 4.dp)
                    )
                } else {
                    Text(
                        HushDate.short(story.created_at, HushDate.twelveHour),
                        fontSize = 10.sp,
                        color = Color.White.copy(alpha = 0.55f)
                    )
                }
            }
        }
        Column(
            Modifier
                .align(Alignment.BottomStart)
                .navigationBarsPadding()
                .padding(start = 22.dp, end = 22.dp, bottom = 34.dp)
        ) {
            story.caption?.takeIf { it.isNotBlank() }?.let {
                Text(it, fontSize = HushDesign.tBody, color = Color.White)
                Spacer(Modifier.height(6.dp))
            }
            Text(
                HushDate.short(story.created_at, HushDate.twelveHour),
                fontSize = 11.5.sp,
                color = Color.White.copy(alpha = 0.7f)
            )
            if (mine) {
                val watchers = session.storyWatchers[story.id] ?: emptyList()
                Spacer(Modifier.height(8.dp))
                Text(
                    "\uD83D\uDC41 " + watchers.size + (if (watchers.size == 1) " view" else " views"),
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color.Black.copy(alpha = 0.4f))
                        .clickable { showWatchers = true }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                )
            }
        }
    }

    if (confirmDelete) {
        FullScreenOverlay(onDismiss = { confirmDelete = false }) {
        ConfirmSheet(
            title = "Delete this story?",
            detail = "It disappears for everyone straight away, not at the end of the day.",
            confirm = "Delete",
            onConfirm = {
                confirmDelete = false
                session.deleteStory(story)
                if (index + 1 < items.size) index += 1 else onClose()
            },
            onDismiss = { confirmDelete = false }
        )
        }
    }

    if (showWatchers) {
        FullScreenOverlay(onDismiss = { showWatchers = false }) {
            WatchersSheet(session, session.storyWatchers[story.id] ?: emptyList()) { showWatchers = false }
        }
    }
}

/** Who can see the story being posted: the same three values as videos. */
@Composable
private fun AudienceSheet(onPick: (String) -> Unit, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.55f))
            .clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                // above the keyboard and the gesture bar, not underneath them
                .imePadding()
                .navigationBarsPadding()
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, palette.line, RoundedCornerShape(22.dp))
                .padding(14.dp)
        ) {
            Kicker("Who can see this story")
            Spacer(Modifier.height(10.dp))
            listOf(
                Triple("everyone", "Everyone", "Anyone on Hush"),
                Triple("friends", "Friends", "Only people you have added"),
                Triple("only_me", "Only me", "Just for you")
            ).forEach { (value, label, detail) ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 58.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(palette.line)
                        .clickable { onPick(value) }
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(label, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                        Text(detail, fontSize = 12.sp, color = palette.muted2)
                    }
                    Text("\u203A", fontSize = 17.sp, color = palette.muted2)
                }
                Spacer(Modifier.height(8.dp))
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 52.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .clickable(onClick = onDismiss),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Cancel", fontSize = 15.sp, color = palette.muted)
            }
        }
    }
}

/** Who watched one of my stories, newest first, with the time. */
@Composable
private fun WatchersSheet(
    session: Session,
    watchers: List<Pair<String, String?>>,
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
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, palette.line, RoundedCornerShape(22.dp))
                .padding(14.dp)
        ) {
            Kicker("Seen by " + watchers.size)
            Spacer(Modifier.height(10.dp))
            if (watchers.isEmpty()) {
                Text("Nobody has watched it yet.", fontSize = 13.5.sp, color = palette.muted)
            } else {
                Column(Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState())) {
                    watchers.forEach { (who, at) ->
                        val profile = session.profileFor(who)
                        Row(
                            Modifier.fillMaxWidth().padding(vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Avatar(profile, 38.dp)
                            Spacer(Modifier.width(12.dp))
                            Text(profile.name, fontSize = 14.5.sp, color = palette.text, modifier = Modifier.weight(1f))
                            Text(
                                HushDate.short(at, HushDate.twelveHour),
                                fontSize = 11.5.sp,
                                color = palette.muted2
                            )
                        }
                    }
                }
            }
        }
    }
}

/** A small confirm sheet for destructive actions. */
@Composable
private fun ConfirmSheet(
    title: String,
    detail: String,
    confirm: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit
) {
    val palette = HushTheme.current
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(palette.panel)
                .border(1.dp, palette.line, RoundedCornerShape(22.dp))
                .padding(16.dp)
        ) {
            Text(title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Spacer(Modifier.height(6.dp))
            Text(detail, fontSize = 13.sp, color = palette.muted)
            Spacer(Modifier.height(14.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    Modifier
                        .weight(1f)
                        .heightIn(min = 50.dp)
                        .clip(RoundedCornerShape(13.dp))
                        .background(palette.line)
                        .clickable(onClick = onDismiss),
                    contentAlignment = Alignment.Center
                ) { Text("Keep", fontSize = 14.5.sp, color = palette.text) }
                Box(
                    Modifier
                        .weight(1f)
                        .heightIn(min = 50.dp)
                        .clip(RoundedCornerShape(13.dp))
                        .background(HushTheme.danger)
                        .clickable(onClick = onConfirm),
                    contentAlignment = Alignment.Center
                ) {
                    // the web's destructive action is text-coloured, not red: ink follows the palette
                    Text(
                        confirm,
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.bg
                    )
                }
            }
        }
    }
}

@Composable
private fun GroupRow(session: Session, group: com.mxdall.hush.core.Group, onClick: () -> Unit) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.size(56.dp).clip(CircleShape).background(palette.panel),
            contentAlignment = Alignment.Center
        ) {
            Text(group.emoji, fontSize = 24.sp)
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(
                group.name,
                fontSize = 16.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(2.dp))
            val count = session.groupMembers[group.id]?.size ?: 0
            Text("$count members", fontSize = 14.5.sp, color = palette.muted)
        }
    }
}

/** The web's 34dp hairline disc used for the header actions. */
@Composable
private fun HeaderDisc(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, onClick: () -> Unit) {
    val palette = HushTheme.current
    Box(
        Modifier
            .size(34.dp)
            .clip(CircleShape)
            .border(1.dp, palette.line2, CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, label, tint = palette.muted, modifier = Modifier.size(16.dp))
    }
}

@Composable
private fun ChatRow(session: Session, friend: Friend, onOpenProfile: (String) -> Unit, onClick: () -> Unit) {
    val palette = HushTheme.current
    val last = session.lastByPeer[friend.id]
    val mine = last?.sender == session.me?.id
    val preview = when {
        last == null -> "Say hello"
        else -> (if (mine) "You: " else "") + last.text
    }
    val unread = last != null && !mine && last.seen_at == null

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = HushDesign.padList, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.clickable { onOpenProfile(friend.id) }) {
            Avatar(friend.profile, 44.dp, status = session.statusOf(friend.id))
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(
                text = friend.profile.name + if (session.isMuted(friend.id)) "  \uD83D\uDD15" else "",
                fontSize = HushDesign.tName,
                fontWeight = FontWeight.Medium,
                fontFamily = HushFonts.read,
                color = palette.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = preview,
                fontSize = 13.sp,
                fontFamily = HushFonts.read,
                color = palette.muted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Spacer(Modifier.width(10.dp))
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.Center) {
            val streak = session.streakFor(friend.id)
            val broken = session.brokenStreakFor(friend.id)
            if (streak != null) {
                val scale = streakBump(streak.count)
                Text(
                    text = "\uD83D\uDD25 ${streak.count}",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (streak.countedToday) HushTheme.accent else palette.muted2,
                    modifier = Modifier.graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                    }
                )
                Spacer(Modifier.height(4.dp))
            } else if (broken != null) {
                Text(
                    text = "\uD83D\uDD25 $broken broken",
                    fontSize = 10.5.sp,
                    color = palette.muted2
                )
                Spacer(Modifier.height(4.dp))
            }
            Text(
                text = HushDate.short(last?.created_at, HushDate.twelveHour),
                fontSize = 12.5.sp,
                color = palette.muted2
            )
            if (unread) {
                Spacer(Modifier.height(6.dp))
                Box(
                    Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(HushTheme.accent)
                )
            }
        }
    }
}

@Composable
fun OfflineStrip() {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 6.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(palette.panel)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(HushTheme.offline)
        )
        Spacer(Modifier.width(9.dp))
        Text(
            text = "Offline. Showing your saved chats; messages you send will go out when you are back.",
            fontSize = 12.5.sp,
            color = palette.muted
        )
    }
}
