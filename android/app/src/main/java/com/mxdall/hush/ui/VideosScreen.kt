package com.mxdall.hush.ui

import android.net.Uri
import android.widget.MediaController
import android.widget.VideoView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.mxdall.hush.core.HushDate
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session
import com.mxdall.hush.core.VideoItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun VideosScreen(session: Session) {
    val palette = HushTheme.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var posting by remember { mutableStateOf(false) }
    var shareItem by remember { mutableStateOf<VideoItem?>(null) }
    var manageItem by remember { mutableStateOf<VideoItem?>(null) }

    var pendingVideo by remember { mutableStateOf<ByteArray?>(null) }
    var caption by remember { mutableStateOf("") }

    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            posting = true
            scope.launch {
                val bytes = withContext(Dispatchers.IO) {
                    runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                }
                posting = false
                if (bytes != null) pendingVideo = bytes
            }
        }
    }

    LaunchedEffect(Unit) { session.loadVideos() }

    Column(
        Modifier
            .fillMaxSize()
            .background(palette.bg)
            .statusBarsPadding()
    ) {
        // the web's header: the word at 22sp medium with its tight tracking, the action a bare glyph.
        // The web's feed carries no post control at all; this one keeps it because it is the only way
        // to post from Android.
        Row(
            Modifier.fillMaxWidth().padding(start = HushDesign.padList, end = 16.dp, top = 8.dp, bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "feed",
                fontSize = HushDesign.tTitle,
                fontWeight = FontWeight.Medium,
                letterSpacing = HushDesign.titleTracking,
                color = palette.text
            )
            Spacer(Modifier.weight(1f))
            IconAction(
                icon = HushIcons.Outlined.Add,
                contentDescription = if (posting) "Posting" else "Post a video",
                tint = if (posting) palette.muted2 else palette.text,
                onClick = {
                    if (!posting) {
                        videoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.VideoOnly))
                    }
                }
            )
        }

        ErrorBanner(session.error) { session.error = null }

        if (session.videos.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                EmptyNote(
                    title = if (session.videosLoading) "loading" else "nothing posted yet.",
                    detail = "Post one and it shows up here for your friends."
                )
            }
        } else {
            LazyColumn(Modifier.fillMaxSize().padding(top = 10.dp)) {
                items(session.videos, key = { it.id }) { item ->
                    VideoCard(
                        session,
                        item,
                        onShare = { shareItem = item },
                        onManage = { manageItem = item }
                    )
                }
                item { Spacer(Modifier.height(20.dp)) }
            }
        }
    }

    shareItem?.let { item ->
        ShareSheet(session, item) { shareItem = null }
    }

    manageItem?.let { item ->
        VideoOwnerSheet(session, item) { manageItem = null }
    }

    pendingVideo?.let { bytes ->
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)),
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
                    .padding(18.dp)
            ) {
                Text("New video", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                Spacer(Modifier.height(12.dp))
                HushField(caption, { caption = it }, "Say something about it", singleLine = false)
                Spacer(Modifier.height(12.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(
                        Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(13.dp))
                            .background(palette.panel2)
                            .clickable { pendingVideo = null; caption = "" }
                            .padding(vertical = 13.dp),
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Text("Cancel", fontSize = 14.5.sp, color = palette.text)
                    }
                    Row(
                        Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(13.dp))
                            .background(HushTheme.accent)
                            .clickable {
                                val text = caption
                                pendingVideo = null
                                caption = ""
                                posting = true
                                session.postVideo(bytes, text) { posting = false }
                            }
                            .padding(vertical = 13.dp),
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Text(
                            "Post",
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color(0xFF111111)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun VideoCard(
    session: Session,
    item: VideoItem,
    onShare: () -> Unit,
    onManage: () -> Unit
) {
    val palette = HushTheme.current
    val owner = session.profileFor(item.owner)
    var playing by remember { mutableStateOf(false) }

    // The web's feed has no poster frames, so its "bare" tile is the one to draw: the same avatar
    // column as a chat row, the name at 15sp medium, and the play disc inline with the caption.
    // Tapping plays in place with the native player, which the web does in its viewer.
    Column(Modifier.fillMaxWidth()) {
        if (playing) {
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = HushDesign.padList)
                    .height(320.dp)
                    .clip(RoundedCornerShape(topStart = 2.dp, topEnd = 14.dp, bottomEnd = 2.dp, bottomStart = 14.dp))
                    .background(Color.Black)
                    .clickable { playing = false }
            ) {
                AndroidView(
                    factory = { ctx ->
                        VideoView(ctx).apply {
                            setVideoURI(Uri.parse(item.url))
                            val controls = MediaController(ctx)
                            controls.setAnchorView(this)
                            setMediaController(controls)
                            setOnPreparedListener { it.isLooping = true; start() }
                            setOnCompletionListener { playing = false }
                        }
                    },
                    modifier = Modifier.fillMaxSize()
                )
            }
            Spacer(Modifier.height(10.dp))
        }

        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = HushDesign.padList)
                .clickable { playing = !playing }
                .padding(top = 11.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Avatar(owner, 44.dp)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    owner.name,
                    fontSize = HushDesign.tName,
                    fontWeight = FontWeight.Medium,
                    letterSpacing = (-0.005f).sp,
                    color = palette.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(2.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        Modifier
                            .size(15.dp)
                            .clip(CircleShape)
                            .border(1.dp, palette.line2, CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            HushIcons.Filled.PlayArrow,
                            contentDescription = null,
                            tint = palette.muted,
                            modifier = Modifier.size(9.dp)
                        )
                    }
                    Spacer(Modifier.width(7.dp))
                    Text(
                        item.caption?.takeIf { it.isNotBlank() } ?: "video",
                        fontSize = 13.sp,
                        color = palette.muted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            Spacer(Modifier.width(10.dp))
            Text(
                HushDate.short(item.created_at, HushDate.twelveHour),
                fontSize = 10.sp,
                letterSpacing = HushDesign.timeTracking,
                color = palette.muted2
            )
        }

        // the native extras: like, save, send, and the owner's own menu. Bare glyphs, web greys.
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = HushDesign.padList)
                .padding(bottom = 11.dp),
            horizontalArrangement = Arrangement.End,
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (item.featured || (item.owner == session.me?.id && item.audience != "everyone")) {
                Text(
                    if (item.featured) "FEATURED" else if (item.audience == "only_me") "ONLY ME" else "FRIENDS",
                    fontSize = HushDesign.tCap,
                    letterSpacing = 0.14f.sp,
                    color = palette.muted2,
                    modifier = Modifier.padding(end = 10.dp)
                )
            }
            if (item.owner == session.me?.id) {
                IconAction(
                    icon = HushIcons.Outlined.MoreHoriz,
                    contentDescription = "Your post",
                    size = 30.dp,
                    iconSize = 17.dp,
                    onClick = onManage
                )
            }
            IconAction(
                icon = if (item.liked) HushIcons.Filled.Favorite else HushIcons.Outlined.FavoriteBorder,
                contentDescription = "Like",
                size = 30.dp,
                iconSize = 17.dp,
                tint = if (item.liked) palette.text else palette.muted2,
                onClick = { session.toggleVideoLike(item) }
            )
            if (item.likes > 0) {
                Text("${item.likes}", fontSize = 11.sp, color = palette.muted2, modifier = Modifier.padding(end = 6.dp))
            }
            IconAction(
                icon = HushIcons.Outlined.Send,
                contentDescription = "Send to a chat",
                size = 30.dp,
                iconSize = 17.dp,
                onClick = onShare
            )
            IconAction(
                icon = HushIcons.Outlined.BookmarkBorder,
                contentDescription = "Save",
                size = 30.dp,
                iconSize = 17.dp,
                tint = if (item.saved) palette.text else palette.muted2,
                onClick = { session.toggleVideoSave(item) }
            )
            if (item.saves > 0) {
                Text("${item.saves}", fontSize = 11.sp, color = palette.muted2)
            }
        }

        Box(Modifier.fillMaxWidth().padding(horizontal = HushDesign.padList).height(1.dp).background(palette.line))
    }
}

/** Picks which friend the video goes to. The same insert the web app makes. */
@Composable
private fun ShareSheet(session: Session, item: VideoItem, onDismiss: () -> Unit) {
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
                .padding(vertical = 14.dp)
        ) {
            Text(
                "Send to",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(10.dp))
            if (session.friends.isEmpty()) {
                Text(
                    "Add a friend first and the video can go straight into a chat.",
                    fontSize = 13.5.sp,
                    color = palette.muted,
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                )
            } else {
                Column(Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState())) {
                    session.friends.forEach { friend ->
                        val profile = session.profileFor(friend.id)
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable {
                                    session.shareVideo(item, friend.id)
                                    onDismiss()
                                }
                                .padding(horizontal = 18.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Avatar(profile, 40.dp)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(profile.name, fontSize = 14.5.sp, color = palette.text)
                                Text("@" + (profile.username ?: ""), fontSize = 12.sp, color = palette.muted2)
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * The owner's controls on their own post, the same set the web viewer offers:
 * feature it to the top of the feed, pin it, change who can see it, or remove it.
 */
@Composable
private fun VideoOwnerSheet(session: Session, item: VideoItem, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val live = session.videos.firstOrNull { it.id == item.id } ?: item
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
                .padding(vertical = 16.dp)
        ) {
            Text(
                "Your post",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(12.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { session.toggleVideoFeatured(live) }
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    if (live.featured) "Unfeature" else "Feature at the top of the feed",
                    fontSize = 14.5.sp,
                    color = palette.text,
                    modifier = Modifier.weight(1f)
                )
                if (live.featured) {
                    Text("On", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
                }
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { session.toggleVideoPinned(live) }
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    if (live.pinned) "Unpin" else "Pin to the top",
                    fontSize = 14.5.sp,
                    color = palette.text,
                    modifier = Modifier.weight(1f)
                )
                if (live.pinned) {
                    Text("On", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.accent)
                }
            }
            Spacer(Modifier.height(6.dp))
            Text(
                "Who can see this",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(8.dp))
            Row(
                Modifier.padding(horizontal = 18.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                listOf(
                    "everyone" to "Everyone",
                    "friends" to "Friends",
                    "only_me" to "Only me"
                ).forEach { (value, label) ->
                    val on = live.audience == value
                    Text(
                        label,
                        fontSize = 13.sp,
                        fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (on) HushTheme.accent else palette.text,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (on) HushTheme.accent.copy(alpha = 0.16f) else palette.panel2)
                            .clickable { session.setVideoAudience(live, value) }
                            .padding(horizontal = 13.dp, vertical = 8.dp)
                    )
                }
            }
            Spacer(Modifier.height(14.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable {
                        session.deleteVideo(live)
                        onDismiss()
                    }
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Remove", fontSize = 14.5.sp, color = HushTheme.danger)
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onDismiss)
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Done", fontSize = 14.5.sp, color = palette.muted)
            }
        }
    }
}
