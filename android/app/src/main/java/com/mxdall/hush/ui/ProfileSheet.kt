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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushDesign
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Profile
import com.mxdall.hush.core.Session

/**
 * The profile card: banner, avatar, name, handle, bio, pronouns, link, presence
 * and streak, plus the two things you would want next - message and call.
 */
@Composable
fun ProfileSheet(
    session: Session,
    profile: Profile,
    onClose: () -> Unit,
    onMessage: (String) -> Unit,
    onCall: (String, Boolean) -> Unit
) {
    val palette = HushTheme.current
    val uriHandler = LocalUriHandler.current
    val isMe = profile.id == session.me?.id
    val status = session.statusOf(profile.id)
    val streak = session.streakFor(profile.id)

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)).clickable(onClick = onClose),
        contentAlignment = Alignment.BottomCenter
    ) {
        SheetEntrance {
        Column(
            Modifier
                .fillMaxWidth()
                .height(600.dp)
                .background(palette.panel2)
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
        ) {
            // banner: a preset style, or the photo they uploaded
            Box(Modifier.fillMaxWidth().height(120.dp)) {
                if (!profile.banner_url.isNullOrBlank()) {
                    coil.compose.AsyncImage(
                        model = profile.banner_url,
                        contentDescription = null,
                        modifier = Modifier.fillMaxSize(),
                        contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                        alpha = 0.75f
                    )
                } else {
                    BannerArt(
                        key = profile.banner_style?.takeIf { it.isNotBlank() } ?: "aurora",
                        modifier = Modifier.fillMaxSize()
                    )
                }
                // only a thin fade at the very bottom, so the banner itself stays visible
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(
                            Brush.verticalGradient(
                                0.72f to Color.Transparent,
                                1f to palette.panel.copy(alpha = 0.85f)
                            )
                        )
                )
            }

            Column(
                Modifier.padding(horizontal = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(Modifier.padding(top = 0.dp)) {
                    Avatar(profile, 92.dp)
                }
                Spacer(Modifier.height(12.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        profile.name,
                        fontSize = 23.sp,
                        fontWeight = FontWeight.Light,
                        letterSpacing = (-0.02f).sp,
                        color = palette.text
                    )
                    if (streak != null) {
                        Spacer(Modifier.width(8.dp))
                        Text(
                            "🔥 ${streak.count}",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (streak.countedToday) HushTheme.accent else palette.muted2
                        )
                    }
                }
                if (profile.handle.isNotEmpty()) {
                    Spacer(Modifier.height(9.dp))
                    Text(
                        profile.handle,
                        fontSize = HushDesign.tCap,
                        letterSpacing = 0.22f.sp,
                        color = palette.muted2
                    )
                }
                // live roles, highest rank first; nothing at all for a plain member
                val roles = session.rolesFor(profile.id)
                if (roles.isNotEmpty()) {
                    Spacer(Modifier.height(8.dp))
                    RoleBadges(roles)
                }
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        Modifier
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(
                                when (status) {
                                    "online" -> HushTheme.online
                                    "away" -> Color(0xFFFFC65C)
                                    "dnd" -> HushTheme.danger
                                    else -> HushTheme.offline
                                }
                            )
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        session.statusLabel(profile.id),
                        fontSize = 12.5.sp,
                        color = palette.muted2
                    )
                    val lastSeen = session.lastSeenLine(profile.id)
                    if (lastSeen.isNotEmpty() && status != "online") {
                        Text(" · $lastSeen", fontSize = 12.5.sp, color = palette.muted2)
                    }
                }

                if (!profile.pronouns.isNullOrBlank()) {
                    Spacer(Modifier.height(8.dp))
                    Text(profile.pronouns!!, fontSize = 12.5.sp, color = palette.muted2)
                }
                if (!profile.bio.isNullOrBlank()) {
                    Spacer(Modifier.height(12.dp))
                    Text(
                        profile.bio!!,
                        fontSize = 14.sp,
                        lineHeight = 20.sp,
                        color = palette.text,
                        textAlign = TextAlign.Center
                    )
                }
                if (!profile.link.isNullOrBlank()) {
                    Spacer(Modifier.height(10.dp))
                    Text(
                        profile.link!!,
                        fontSize = 13.sp,
                        color = HushTheme.accent,
                        modifier = Modifier.clickable {
                            runCatching {
                                val url = if (profile.link!!.startsWith("http")) profile.link!! else "https://${profile.link}"
                                uriHandler.openUri(url)
                            }
                        }
                    )
                }

                if (!isMe) {
                    Spacer(Modifier.height(20.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(
                            Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.panel2)
                                .border(1.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(14.dp))
                                .clickable { onMessage(profile.id) }
                                .padding(vertical = 13.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text("Message", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                        }
                        Box(
                            Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(14.dp))
                                .background(HushTheme.accent)
                                .clickable { onCall(profile.id, false) }
                                .padding(vertical = 13.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text("Call", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.current.accInk)
                        }
                        Box(
                            Modifier
                                .clip(RoundedCornerShape(14.dp))
                                .background(palette.panel2)
                                .border(1.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(14.dp))
                                .clickable { onCall(profile.id, true) }
                                .padding(horizontal = 16.dp, vertical = 13.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text("Video", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                        }
                    }
                }

                Spacer(Modifier.height(22.dp))
            }
        }
        }
    }
}
