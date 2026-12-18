package com.mxdall.hush.ui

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.Friend
import com.mxdall.hush.core.Friendship
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Profile
import com.mxdall.hush.core.Session

@Composable
fun FriendsScreen(
    session: Session,
    onCreateGroup: () -> Unit = {},
    onOpenChat: (String) -> Unit,
    onOpenProfile: (String) -> Unit = {}
) {
    val palette = HushTheme.current
    var query by remember { mutableStateOf("") }

    Column(
        Modifier
            .fillMaxSize()
            .background(palette.bg)
            .statusBarsPadding()
    ) {
        // the web's header: one word at 22sp medium with its tight tracking
        Text(
            "friends",
            fontSize = HushDesign.tTitle,
            fontWeight = FontWeight.Medium,
            letterSpacing = HushDesign.titleTracking,
            color = palette.text,
            modifier = Modifier.padding(start = HushDesign.padList, end = HushDesign.padList, top = 8.dp, bottom = 14.dp)
        )

        Box(Modifier.padding(horizontal = 16.dp)) {
            HushField(
                value = query,
                onValueChange = {
                    query = it
                    session.searchUsers(it)
                },
                placeholder = "Search by username",
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search)
            )
        }

        Spacer(Modifier.height(8.dp))
        ErrorBanner(session.error) { session.error = null }

        LazyColumn(Modifier.fillMaxSize()) {
            item {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable(onClick = onCreateGroup)
                        .padding(horizontal = 20.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        "New group",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = HushTheme.accent
                    )
                }
            }

            if (session.incoming.isNotEmpty()) {
                item { SectionLabel("Requests") }
                items(session.incoming.size) { index ->
                    val request = session.incoming[index]
                    val profile = session.profileFor(request.requester)
                    RequestRow(
                        profile = profile,
                        onAccept = { session.accept(request) },
                        onDecline = { session.decline(request) }
                    )
                }
            }

            if (session.outgoing.isNotEmpty()) {
                item { SectionLabel("Sent") }
                items(session.outgoing.size) { index ->
                    val request = session.outgoing[index]
                    PendingRow(session.profileFor(request.addressee))
                }
            }

            if (session.searchRan && session.searchHits.isNotEmpty()) {
                item { SectionLabel("Found") }
                items(session.searchHits.size) { index ->
                    val profile = session.searchHits[index]
                    AddRow(profile) { session.addFriend(profile) }
                }
            }

            if (session.friends.isNotEmpty()) {
                item { SectionLabel("Your friends") }
                items(session.friends.size) { index ->
                    val friend: Friend = session.friends[index]
                    FriendRow(friend, session.statusOf(friend.id), { onOpenProfile(friend.id) }) {
                        onOpenChat(friend.id)
                    }
                }
            }

            if (session.friends.isEmpty() && session.incoming.isEmpty() && session.outgoing.isEmpty() &&
                !(session.searchRan && session.searchHits.isNotEmpty())
            ) {
                item {
                    EmptyNote(
                        title = if (query.isBlank()) "No friends yet" else "No one found",
                        detail = if (query.isBlank()) {
                            "Search a username above to send someone a friend request."
                        } else {
                            "Nobody matches that username yet. Usernames are what people signed up with."
                        }
                    )
                }
            }

            item { Spacer(Modifier.height(28.dp)) }
        }
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(
        text = text.uppercase(),
        fontSize = 11.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = HushTheme.current.muted2,
        letterSpacing = 0.6.sp,
        modifier = Modifier.padding(start = 20.dp, top = 16.dp, bottom = 6.dp)
    )
}

@Composable
private fun FriendRow(friend: Friend, status: String, onOpenProfile: () -> Unit, onClick: () -> Unit) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.clickable(onClick = onOpenProfile)) {
            Avatar(friend.profile, 48.dp, status = status)
        }
        Spacer(Modifier.width(13.dp))
        Column(Modifier.weight(1f)) {
            Text(friend.profile.name, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Text(
                friend.profile.handle.ifBlank { "Hush" },
                fontSize = 13.sp,
                color = palette.muted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun RequestRow(profile: Profile, onAccept: () -> Unit, onDecline: () -> Unit) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Avatar(profile, 48.dp)
        Spacer(Modifier.width(13.dp))
        Column(Modifier.weight(1f)) {
            Text(profile.name, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Text(profile.handle, fontSize = 13.sp, color = palette.muted)
        }
        SmallButton("Accept", filled = true, onClick = onAccept)
        Spacer(Modifier.width(7.dp))
        SmallButton("Decline", filled = false, onClick = onDecline)
    }
}

@Composable
private fun PendingRow(profile: Profile) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Avatar(profile, 48.dp)
        Spacer(Modifier.width(13.dp))
        Column(Modifier.weight(1f)) {
            Text(profile.name, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Text("Waiting for them to accept", fontSize = 13.sp, color = palette.muted)
        }
    }
}

@Composable
private fun AddRow(profile: Profile, onAdd: () -> Unit) {
    val palette = HushTheme.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Avatar(profile, 48.dp)
        Spacer(Modifier.width(13.dp))
        Column(Modifier.weight(1f)) {
            Text(profile.name, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
            Text(profile.handle, fontSize = 13.sp, color = palette.muted)
        }
        SmallButton("Add", filled = true, onClick = onAdd)
    }
}

@Composable
private fun SmallButton(text: String, filled: Boolean, onClick: () -> Unit) {
    val palette = HushTheme.current
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(11.dp))
            .background(if (filled) HushTheme.accent else palette.panel)
            .border(1.dp, if (filled) HushTheme.accent else palette.line2, RoundedCornerShape(11.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 13.dp, vertical = 7.dp)
    ) {
        Text(
            text = text,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (filled) androidx.compose.ui.graphics.Color(0xFF111111) else palette.text
        )
    }
}

/** Kept for the friendship rows the UI does not render directly. */
internal fun Friendship.pendingLabel(): String = status ?: "pending"
