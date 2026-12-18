package com.mxdall.hush.ui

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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.mxdall.hush.core.GroupCall
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session
import org.webrtc.RendererCommon
import org.webrtc.SurfaceViewRenderer

/**
 * The group call screen: one tile per participant, a self tile when the camera is on, and the
 * usual controls. The mesh itself lives in GroupCallController.
 */
@Composable
fun GroupCallScreen(session: Session) {
    val controller = session.groupCall
    val palette = HushTheme.current
    val tiles = controller.members

    Column(
        Modifier
            .fillMaxSize()
            .background(Color(0xFF07070A))
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(14.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(
                    "Group call",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White
                )
                Text(
                    if (controller.detail.isNotBlank()) controller.detail
                    else "${tiles.count { it.connected } + 1} in the call · " + clock(controller.seconds),
                    fontSize = 12.5.sp,
                    color = Color.White.copy(alpha = 0.6f)
                )
            }
        }

        Spacer(Modifier.height(12.dp))

        if (tiles.isEmpty()) {
            Box(
                Modifier.weight(1f).fillMaxWidth(),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    "Waiting for everyone to join…",
                    fontSize = 14.sp,
                    color = Color.White.copy(alpha = 0.65f)
                )
            }
        } else {
            Column(
                Modifier.weight(1f).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                tiles.chunked(2).forEach { row ->
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        row.forEach { member ->
                            Tile(
                                session = session,
                                member = member,
                                modifier = Modifier.weight(1f).aspectRatio(0.82f)
                            )
                        }
                        if (row.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
        }

        Spacer(Modifier.height(12.dp))

        if (controller.videoOn) {
            AndroidView(
                factory = { ctx ->
                    SurfaceViewRenderer(ctx).apply {
                        init(controller.eglContext(), null)
                        setEnableHardwareScaler(true)
                        setMirror(true)
                        setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
                        controller.localRenderer = this
                    }
                },
                modifier = Modifier
                    .size(84.dp)
                    .clip(RoundedCornerShape(12.dp))
            )
            Spacer(Modifier.height(12.dp))
        }

        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Control(
                label = if (controller.muted) "Unmute" else "Mute",
                active = controller.muted,
                onClick = { controller.toggleMute() }
            )
            Control(
                label = if (controller.videoOn) "Camera off" else "Camera on",
                active = controller.videoOn,
                onClick = { controller.toggleVideo() }
            )
            Control(
                label = if (controller.speaker) "Speaker off" else "Speaker on",
                active = controller.speaker,
                onClick = { controller.toggleSpeaker() }
            )
            Control(
                label = "Leave",
                active = false,
                danger = true,
                onClick = { session.leaveGroupCall() }
            )
        }
    }
}

@Composable
private fun Tile(session: Session, member: com.mxdall.hush.core.GroupCallController.Member, modifier: Modifier = Modifier) {
    val profile = session.profileFor(member.id)
    Box(
        modifier
            .clip(RoundedCornerShape(16.dp))
            .background(Color(0xFF111116))
            .border(1.dp, Color.White.copy(alpha = 0.07f), RoundedCornerShape(16.dp)),
        contentAlignment = Alignment.Center
    ) {
        if (member.video) {
            AndroidView(
                factory = { ctx ->
                    SurfaceViewRenderer(ctx).apply {
                        init(session.groupCall.eglContext(), null)
                        setEnableHardwareScaler(true)
                        setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
                        session.groupCall.attachRemote(member.id, this)
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    Modifier.size(56.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.10f)),
                    contentAlignment = Alignment.Center
                ) {
                    Text(profile.emoji.ifBlank { "\uD83D\uDE42" }, fontSize = 26.sp)
                }
                Spacer(Modifier.height(8.dp))
                Text(
                    profile.name,
                    fontSize = 13.sp,
                    color = Color.White.copy(alpha = 0.85f)
                )
                Text(
                    if (member.connected) "Connected" else "Connecting…",
                    fontSize = 11.sp,
                    color = Color.White.copy(alpha = 0.45f)
                )
            }
        }
    }
}

@Composable
private fun Control(label: String, active: Boolean, danger: Boolean = false, onClick: () -> Unit) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier
                .size(56.dp)
                .clip(CircleShape)
                .background(
                    when {
                        danger -> HushTheme.danger
                        active -> Color.White.copy(alpha = 0.22f)
                        else -> Color.White.copy(alpha = 0.10f)
                    }
                )
                .clickable(onClick = onClick),
            contentAlignment = Alignment.Center
        ) {
            Text(
                label.take(1).uppercase(),
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = if (danger) Color.White else Color.White.copy(alpha = 0.9f)
            )
        }
        Spacer(Modifier.height(6.dp))
        Text(label, fontSize = 11.sp, color = Color.White.copy(alpha = 0.6f))
    }
}

/** Someone started a group call: join or decline. */
@Composable
fun IncomingGroupCallSheet(session: Session, call: GroupCall) {
    val palette = HushTheme.current
    val group = session.groups.firstOrNull { it.id == call.groupId }
    val caller = session.profileFor(call.startedBy)
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.72f)),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(24.dp)
                .clip(RoundedCornerShape(24.dp))
                .background(palette.panel)
                .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(24.dp))
                .padding(22.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                (group?.emoji ?: "\uD83D\uDC65") + "  " + (group?.name ?: "Group"),
                fontSize = 17.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text
            )
            Spacer(Modifier.height(6.dp))
            Text(
                caller.name + " started a " + (if (call.kind == "video") "video" else "voice") + " call",
                fontSize = 13.5.sp,
                color = palette.muted
            )
            Spacer(Modifier.height(18.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(Color.White.copy(alpha = 0.08f))
                        .clickable { session.declineGroupCall(call) }
                        .padding(vertical = 14.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text("Decline", fontSize = 14.5.sp, color = palette.text)
                }
                Box(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(HushTheme.accent)
                        .clickable { session.acceptGroupCall(call) }
                        .padding(vertical = 14.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text("Join", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.current.accInk)
                }
            }
        }
    }
}

private fun clock(seconds: Int): String {
    val m = seconds / 60
    val s = seconds % 60
    return "%d:%02d".format(m, s)
}
