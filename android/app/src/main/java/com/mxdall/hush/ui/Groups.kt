@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.mxdall.hush.ui

import com.mxdall.hush.core.Channel
import com.mxdall.hush.core.ChannelMessage
import com.mxdall.hush.core.PinnedMsg
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.Group
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushDate
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Message
import com.mxdall.hush.core.Session

@Composable
fun CreateGroupSheet(session: Session, onDismiss: () -> Unit, onCreated: (String) -> Unit) {
    val palette = HushTheme.current
    var name by remember { mutableStateOf("") }
    var picked by remember { mutableStateOf(setOf<String>()) }
    var working by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.5f))
            .clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp))
                .background(palette.panel)
                .padding(20.dp)
                .clickable(enabled = false) {}
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("New group", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                Spacer(Modifier.weight(1f))
                Text(
                    text = if (working) "Creating…" else "Create",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (name.isNotBlank() && picked.isNotEmpty() && !working) HushTheme.accent else palette.muted2,
                    modifier = Modifier
                        .clip(RoundedCornerShape(9.dp))
                        .clickable(enabled = name.isNotBlank() && picked.isNotEmpty() && !working) {
                            working = true
                            session.createGroup(name, picked.toList()) { id ->
                                working = false
                                if (id != null) onCreated(id) else onDismiss()
                            }
                        }
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                )
            }
            Spacer(Modifier.height(14.dp))
            FieldLabel("Name")
            HushField(name, { name = it }, "Group name")
            Spacer(Modifier.height(14.dp))
            FieldLabel("Members")
            if (session.friends.isEmpty()) {
                Text(
                    "Add a friend first, then you can put people in a group.",
                    fontSize = 13.sp,
                    color = palette.muted2
                )
            } else {
                Column(Modifier.height(260.dp).verticalScroll(rememberScrollState())) {
                    session.friends.forEach { friend ->
                        val on = picked.contains(friend.id)
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable {
                                    picked = if (on) picked - friend.id else picked + friend.id
                                }
                                .padding(vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Avatar(friend.profile, 34.dp)
                            Spacer(Modifier.width(10.dp))
                            Text(
                                friend.profile.name,
                                fontSize = 14.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.text,
                                modifier = Modifier.weight(1f)
                            )
                            Icon(
                                imageVector = if (on) Icons.Filled.CheckCircle else Icons.Outlined.Circle,
                                contentDescription = null,
                                tint = if (on) HushTheme.accent else palette.muted2,
                                modifier = Modifier.size(19.dp)
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
        }
    }
}

@Composable
fun GroupChatScreen(session: Session, groupId: String, onBack: () -> Unit) {
    val palette = HushTheme.current
    val group: Group = session.groups.firstOrNull { it.id == groupId }
        ?: Group(groupId, "Group", "\uD83D\uDC65")
    var draft by remember { mutableStateOf("") }
    var pinsOpen by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val messages = session.groupMessages

    LaunchedEffect(messages.size) {
        if (messages.isNotEmpty()) listState.animateScrollToItem(messages.lastIndex)
    }

    Column(Modifier.fillMaxSize().background(palette.bg).statusBarsPadding()) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            CircleIconButton(
                icon = Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = "Back",
                iconSize = 20.dp,
                onClick = onBack
            )
            Spacer(Modifier.width(10.dp))
            Box(
                Modifier.size(44.dp).clip(CircleShape).background(palette.panel),
                contentAlignment = Alignment.Center
            ) {
                Text(group.emoji, fontSize = 20.sp)
            }
            Spacer(Modifier.width(11.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    group.name,
                    fontSize = 16.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val count = session.groupMembers[groupId]?.size ?: 0
                Text("$count members", fontSize = 12.5.sp, color = palette.muted)
            }
            CircleIconButton(
                icon = Icons.Filled.Call,
                contentDescription = "Group voice call",
                onClick = { session.startGroupCall(groupId, false) }
            )
            Spacer(Modifier.width(6.dp))
            CircleIconButton(
                icon = Icons.Filled.Videocam,
                contentDescription = "Group video call",
                onClick = { session.startGroupCall(groupId, true) }
            )
            Spacer(Modifier.width(6.dp))
            Text(
                "Leave",
                fontSize = 13.sp,
                color = HushTheme.danger,
                modifier = Modifier
                    .clip(RoundedCornerShape(9.dp))
                    .clickable { session.leaveGroup(groupId) }
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            )
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))

        session.channelError?.let { message ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .background(HushTheme.danger.copy(alpha = 0.16f))
                    .clickable { session.clearChannelError() }
                    .padding(horizontal = 14.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(message, fontSize = 12.5.sp, color = Color(0xFFFFC9C9), modifier = Modifier.weight(1f))
                Text("✕", fontSize = 13.sp, color = Color(0xFFFFC9C9))
            }
        }

        val groupChannels = session.channels[groupId] ?: emptyList()
        val openCh = groupChannels.firstOrNull { it.id == session.openChannelId }
        val pins = session.openChannelId?.let { session.channelPins[it] } ?: emptyList()
        if (pins.isNotEmpty()) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { pinsOpen = true }
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("📌", fontSize = 12.sp)
                Spacer(Modifier.width(7.dp))
                Text(
                    text = "${pins.size} pinned · " + ((pins.last().body ?: "Attachment").replace("\n", " ")),
                    fontSize = 12.5.sp,
                    color = palette.muted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                Text("›", fontSize = 15.sp, color = palette.muted2)
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
        }
        if (groupChannels.isNotEmpty()) {
            ChannelStrip(session, groupId, groupChannels)
            Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
        }

        val channelOpen = session.openChannelId
        val groupChannelsNow = session.channels[groupId] ?: emptyList()
        if (channelOpen != null) {
            ChannelThread(session, channelOpen, Modifier.weight(1f))
        } else if (groupChannelsNow.isNotEmpty()) {
            // channels exist but the first one has not opened yet: do not fall back to the bare
            // group thread, or a message typed now would land somewhere he is not looking
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text("Opening #" + groupChannelsNow.first().name + "…", fontSize = 13.5.sp, color = palette.muted2)
            }
        } else
        Box(Modifier.weight(1f)) {
            if (messages.isEmpty()) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text("No messages yet.", fontSize = 14.sp, color = palette.muted2)
                }
            } else {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(
                        start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp
                    )
                ) {
                    items(messages, key = { it.id }) { message ->
                        GroupBubble(session, message, groupId)
                    }
                }
            }
        }

        Box(Modifier.fillMaxWidth().height(1.dp).background(palette.line))
        Row(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            Box(
                Modifier
                    .weight(1f)
                    .height(44.dp)
                    .clip(RoundedCornerShape(22.dp))
                    .background(palette.panel)
                    .border(1.dp, palette.line2, RoundedCornerShape(22.dp))
                    .padding(horizontal = 16.dp),
                contentAlignment = Alignment.CenterStart
            ) {
                val readOnlyChannel = openCh?.readonly == true
                if (draft.isEmpty()) {
                    val openName = session.openChannelId?.let { id ->
                        session.channels[groupId]?.firstOrNull { it.id == id }?.name
                    }
                    Text(
                        when {
                            readOnlyChannel -> "Read-only channel"
                            openName != null -> "Message #" + openName
                            else -> "Message"
                        },
                        color = palette.muted2,
                        fontSize = 15.5.sp
                    )
                }
                BasicTextField(
                    value = draft,
                    onValueChange = { draft = it },
                    enabled = !readOnlyChannel,
                    textStyle = TextStyle(color = palette.text, fontSize = 15.5.sp),
                    cursorBrush = SolidColor(HushTheme.accent),
                    maxLines = 4,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            Spacer(Modifier.width(8.dp))
            val canSend = draft.isNotBlank() && openCh?.readonly != true
            Box(
                Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(if (canSend) HushTheme.accent else palette.panel)
                    .clickable(enabled = canSend) {
                        // a channel is open: the message goes to that channel, not the bare group
                        val channel = session.openChannelId
                        if (channel != null) {
                            val text = draft
                            session.sendToChannel(groupId, channel, text) { ok ->
                                if (ok) draft = ""
                            }
                        } else {
                            session.sendGroup(draft, groupId)
                        }
                        draft = ""
                    },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.AutoMirrored.Filled.Send,
                    contentDescription = "Send",
                    tint = if (canSend) Color(0xFF111111) else palette.muted2,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }

    if (pinsOpen) {
        val channelId = session.openChannelId
        val sheetName = session.channels[groupId]?.firstOrNull { it.id == channelId }?.name ?: ""
        val sheetPins = channelId?.let { session.channelPins[it] } ?: emptyList()
        PinsSheet(
            session = session,
            channelName = sheetName,
            pins = sheetPins,
            onUnpin = { pin ->
                if (channelId != null) session.toggleChannelPin(channelId, pin.id, false)
            },
            onDismiss = { pinsOpen = false }
        )
    }
}

/** Everything pinned in the open channel, with the unpin action the web offers. */
@Composable
private fun PinsSheet(
    session: Session,
    channelName: String,
    pins: List<PinnedMsg>,
    onUnpin: (PinnedMsg) -> Unit,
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
                .padding(12.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(palette.panel)
                .padding(vertical = 14.dp)
        ) {
            Text(
                "Pinned in #$channelName",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(10.dp))
            if (pins.isEmpty()) {
                Text(
                    "Nothing pinned in this channel yet. Press and hold a message to pin it.",
                    fontSize = 13.5.sp,
                    color = palette.muted,
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                )
            } else {
                Column(Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState())) {
                    pins.forEach { pin ->
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                (pin.body ?: "Attachment").replace("\n", " "),
                                fontSize = 13.5.sp,
                                color = palette.text,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Spacer(Modifier.width(10.dp))
                            Text(
                                "Unpin",
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = HushTheme.accent,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(9.dp))
                                    .background(HushTheme.accent.copy(alpha = 0.14f))
                                    .clickable { onUnpin(pin) }
                                    .padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(6.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onDismiss)
                    .padding(horizontal = 18.dp, vertical = 11.dp)
            ) {
                Text("Done", fontSize = 14.5.sp, color = palette.muted)
            }
        }
    }
}

@Composable
private fun GroupBubble(session: Session, message: Message, groupId: String) {
    val palette = HushTheme.current
    val mine = message.sender == session.me?.id
    val sender = session.profileFor(message.sender)
    val shape = RoundedCornerShape(
        topStart = 19.dp,
        topEnd = 19.dp,
        bottomEnd = if (mine) 7.dp else 19.dp,
        bottomStart = if (mine) 19.dp else 7.dp
    )
    Column(
        Modifier.fillMaxWidth().padding(top = 7.dp),
        horizontalAlignment = if (mine) Alignment.End else Alignment.Start
    ) {
        if (!mine) {
            Text(
                sender.name,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted,
                modifier = Modifier.padding(start = 6.dp, bottom = 3.dp)
            )
        }
        Box(
            Modifier
                .widthIn(max = 300.dp)
                .clip(shape)
                .background(if (mine) HushColor.mix(sender.accent, HushTheme.base17, 0.30f) else palette.panel2)
                .border(1.dp, if (mine) HushColor.accent(sender.accent, 0.44f) else palette.line, shape)
                .padding(horizontal = 14.dp, vertical = 9.dp)
        ) {
            Text(message.body ?: message.text, fontSize = 15.sp, lineHeight = 21.sp, color = palette.text)
        }
        Text(
            text = if (message.pending) "Sending…" else HushDate.clock(message.created_at, HushDate.twelveHour),
            fontSize = 11.5.sp,
            color = if (message.failed) HushTheme.danger else palette.muted2,
            modifier = Modifier.padding(top = 4.dp, start = 4.dp, end = 4.dp)
        )
    }
}

/** The channel list for a group: tap to open, long press to rename or delete, plus to add one. */
@Composable
private fun ChannelStrip(session: Session, groupId: String, channels: List<Channel>) {
    val palette = HushTheme.current
    var creating by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<Channel?>(null) }
    var permsFor by remember { mutableStateOf<Channel?>(null) }
    var name by remember { mutableStateOf("") }

    androidx.compose.foundation.lazy.LazyRow(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        items(channels.size) { i ->
            val channel = channels[i]
            val on = session.openChannelId == channel.id
            Row(
                Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (on) HushTheme.accent.copy(alpha = 0.16f) else Color.White.copy(alpha = 0.05f))
                    .border(
                        1.dp,
                        if (on) HushTheme.accent.copy(alpha = 0.5f) else Color.White.copy(alpha = 0.08f),
                        RoundedCornerShape(10.dp)
                    )
                    .combinedClickable(
                        onClick = { session.openChannel(groupId, channel.id) },
                        onLongClick = {
                            editing = channel
                            name = channel.name
                        }
                    )
                    .padding(horizontal = 11.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    when {
                        channel.locked -> "🔒 "
                        channel.kind == "voice" -> "🔊 "
                        else -> "# "
                    } + channel.name,
                    fontSize = 12.5.sp,
                    fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (on) HushTheme.accent else palette.muted
                )
                if (channel.pins > 0) {
                    Spacer(Modifier.width(6.dp))
                    Text("📌" + channel.pins, fontSize = 10.sp, color = palette.muted2)
                }
                val unread = session.unreadIn(channel)
                if (unread > 0) {
                    Spacer(Modifier.width(6.dp))
                    Box(
                        Modifier
                            .size(16.dp)
                            .clip(androidx.compose.foundation.shape.CircleShape)
                            .background(HushTheme.accent),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            if (unread > 9) "9+" else "$unread",
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            color = Color(0xFF111111)
                        )
                    }
                }
            }
        }
        item {
            Box(
                Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color.White.copy(alpha = 0.05f))
                    .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(10.dp))
                    .clickable {
                        creating = true
                        name = ""
                    }
                    .padding(horizontal = 11.dp, vertical = 7.dp)
            ) {
                Text("+", fontSize = 13.sp, color = palette.muted)
            }
        }
    }

    if (creating || editing != null) {
        val target = editing
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)),
            contentAlignment = Alignment.BottomCenter
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .padding(12.dp)
                    .clip(RoundedCornerShape(20.dp))
                    .background(palette.panel)
                    .padding(16.dp)
            ) {
                Text(
                    if (target == null) "New channel" else "Rename or delete",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.muted2
                )
                Spacer(Modifier.height(10.dp))
                Box(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color.White.copy(alpha = 0.06f))
                        .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                ) {
                    androidx.compose.foundation.text.BasicTextField(
                        value = name,
                        onValueChange = { name = it },
                        textStyle = androidx.compose.ui.text.TextStyle(color = palette.text, fontSize = 15.sp),
                        cursorBrush = androidx.compose.ui.graphics.SolidColor(HushTheme.accent),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                if (target != null) {
                    Spacer(Modifier.height(10.dp))
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color.White.copy(alpha = 0.06f))
                            .clickable {
                                session.loadRoleCatalog()
                                session.loadChannelPerms(target.id)
                                permsFor = target
                                editing = null
                            }
                            .padding(vertical = 12.dp),
                        contentAlignment = Alignment.Center
                    ) { Text("Who can use #" + target.name, fontSize = 14.sp, color = palette.text) }
                }
                Spacer(Modifier.height(12.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (target != null) {
                        Box(
                            Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(12.dp))
                                .background(HushTheme.danger.copy(alpha = 0.16f))
                                .clickable {
                                    session.deleteChannel(groupId, target.id)
                                    editing = null
                                }
                                .padding(vertical = 12.dp),
                            contentAlignment = Alignment.Center
                        ) { Text("Delete", fontSize = 14.sp, color = HushTheme.danger) }
                    }
                    Box(
                        Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color.White.copy(alpha = 0.07f))
                            .clickable {
                                creating = false
                                editing = null
                            }
                            .padding(vertical = 12.dp),
                        contentAlignment = Alignment.Center
                    ) { Text("Cancel", fontSize = 14.sp, color = palette.muted) }
                    Box(
                        Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(12.dp))
                            .background(HushTheme.accent)
                            .clickable {
                                val clean = name.trim()
                                if (clean.isNotEmpty()) {
                                    if (target == null) {
                                        session.createChannel(groupId, clean)
                                    } else {
                                        session.renameChannel(groupId, target.id, clean)
                                    }
                                }
                                creating = false
                                editing = null
                            }
                            .padding(vertical = 12.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            if (target == null) "Create" else "Save",
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color(0xFF111111)
                        )
                    }
                }
            }
        }
    }

    permsFor?.let { ch ->
        ChannelPermSheet(session, ch, onDismiss = { permsFor = null })
    }
}

/**
 * Who may use a channel: one row per role in the server's catalog, ticked when the channel names
 * that role. Nothing ticked means the whole group can read and post, which is the server rule.
 */
@Composable
private fun ChannelPermSheet(session: Session, channel: Channel, onDismiss: () -> Unit) {
    val palette = HushTheme.current
    val allowed = (session.channelPerms[channel.id] ?: emptyList()).filter { it.canRead }.map { it.role }.toSet()
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(12.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(palette.panel)
                .padding(vertical = 14.dp)
        ) {
            Text(
                "Who can use #" + channel.name,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.muted2,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(6.dp))
            Text(
                if (allowed.isEmpty()) "Nobody ticked: everyone in this group can read and post here."
                else "Only these roles get in. Everyone else cannot read or post here.",
                fontSize = 12.5.sp,
                color = palette.muted,
                modifier = Modifier.padding(horizontal = 18.dp)
            )
            Spacer(Modifier.height(10.dp))
            if (session.roleCatalog.isEmpty()) {
                Text(
                    "Loading roles…",
                    fontSize = 13.5.sp,
                    color = palette.muted2,
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                )
            } else {
                Column(Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState())) {
                    session.roleCatalog.forEach { role ->
                        val on = allowed.contains(role.key)
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable { session.setChannelPerm(channel.id, role.key, !on) }
                                .padding(horizontal = 18.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                (role.emoji?.let { it + " " } ?: "") + role.label,
                                fontSize = 14.sp,
                                color = palette.text,
                                modifier = Modifier.weight(1f)
                            )
                            if (on) {
                                Text("✓", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = HushTheme.accent)
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(6.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onDismiss)
                    .padding(horizontal = 18.dp, vertical = 11.dp)
            ) {
                Text("Done", fontSize = 14.5.sp, color = palette.muted)
            }
        }
    }
}

/** The messages of one channel, oldest first, with the sender's name on each. */
@Composable
private fun ChannelThread(session: Session, channelId: String, modifier: Modifier = Modifier) {
    val palette = HushTheme.current
    val list = session.channelMessages
    var menuFor by remember { mutableStateOf<ChannelMessage?>(null) }
    val pinnedIds = (session.channelPins[channelId] ?: emptyList()).map { it.id }.toSet()
    val state = androidx.compose.foundation.lazy.rememberLazyListState()
    LaunchedEffect(list.size) {
        if (list.isNotEmpty()) runCatching { state.animateScrollToItem(list.lastIndex) }
    }
    if (list.isEmpty()) {
        Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text("Nothing in this channel yet.", fontSize = 14.sp, color = palette.muted2)
        }
        return
    }
    LazyColumn(
        state = state,
        modifier = modifier.fillMaxSize(),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(
            start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp
        ),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        items(list.size) { i ->
            val m = list[i]
            val mine = m.sender == session.me?.id
            Column(Modifier.fillMaxWidth()) {
                Text(
                    if (mine) "You" else (m.displayName ?: m.username ?: session.profileFor(m.sender).name),
                    fontSize = 11.5.sp,
                    color = palette.muted2,
                    modifier = Modifier.padding(start = 4.dp, bottom = 2.dp)
                )
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(if (mine) HushColor.accent(null, 0.16f) else Color(0xFF111114))
                        .combinedClickable(
                            onClick = {},
                            onLongClick = { menuFor = m }
                        )
                        .padding(horizontal = 12.dp, vertical = 9.dp)
                ) {
                    if (!m.attachmentUrl.isNullOrBlank() && m.attachmentType == "image") {
                        coil.compose.AsyncImage(
                            model = m.attachmentUrl,
                            contentDescription = null,
                            modifier = Modifier.widthIn(max = 200.dp).clip(RoundedCornerShape(10.dp)),
                            contentScale = androidx.compose.ui.layout.ContentScale.Crop
                        )
                    } else {
                        Text(
                            m.body ?: "",
                            fontSize = 14.5.sp,
                            color = palette.text
                        )
                    }
                }
            }
        }
    }

    menuFor?.let { target ->
        val pinned = pinnedIds.contains(target.id)
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f)).clickable { menuFor = null },
            contentAlignment = Alignment.BottomCenter
        ) {
            Column(
                Modifier
                    .sheetEntrance()
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(12.dp)
                    .clip(RoundedCornerShape(20.dp))
                    .background(palette.panel)
                    .padding(vertical = 10.dp)
            ) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable {
                            menuFor = null
                            session.toggleChannelPin(channelId, target.id, !pinned)
                        }
                        .padding(horizontal = 18.dp, vertical = 12.dp)
                ) {
                    Text(
                        if (pinned) "Unpin from this channel" else "Pin to this channel",
                        fontSize = 14.5.sp,
                        color = palette.text
                    )
                }
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { menuFor = null }
                        .padding(horizontal = 18.dp, vertical = 12.dp)
                ) {
                    Text("Cancel", fontSize = 14.5.sp, color = palette.muted)
                }
            }
        }
    }
}
