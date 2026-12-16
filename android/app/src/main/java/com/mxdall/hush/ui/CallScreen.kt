package com.mxdall.hush.ui

import android.app.Activity
import android.media.projection.MediaProjectionManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cached
import androidx.compose.material.icons.filled.CallEnd
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.MicOff
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.VideocamOff
import androidx.compose.material.icons.filled.VolumeOff
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material.icons.outlined.ScreenShare
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.mxdall.hush.core.CallController
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session
import org.webrtc.RendererCommon
import org.webrtc.SurfaceViewRenderer

@Composable
fun CallScreen(session: Session, onMinimize: () -> Unit) {
    val controller = session.calls
    val palette = HushTheme.current
    val context = LocalContext.current

    val projectionManager = context.getSystemService(android.content.Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
    val screenLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val data = result.data
        if (result.resultCode == Activity.RESULT_OK && data != null) {
            // Android 14 only releases the projection once a mediaProjection service is running
            com.mxdall.hush.ProjectionService.start(context)
            controller.startScreenShare(result.resultCode, data)
        } else {
            controller.detail = "Screen sharing was cancelled."
        }
    }

    var showRoutes by remember { mutableStateOf(false) }
    val answerPermissions = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { result ->
        val video = session.incomingCall?.kind == "video"
        val mic = result[android.Manifest.permission.RECORD_AUDIO] == true
        val cam = result[android.Manifest.permission.CAMERA] == true
        if (mic && (cam || !video)) session.acceptIncomingCall()
    }

    fun answer() {
        val video = session.incomingCall?.kind == "video"
        val micOk = androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.RECORD_AUDIO
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        val camOk = !video || androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.CAMERA
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (micOk && camOk) {
            session.acceptIncomingCall()
        } else {
            answerPermissions.launch(
                if (video) arrayOf(android.Manifest.permission.RECORD_AUDIO, android.Manifest.permission.CAMERA)
                else arrayOf(android.Manifest.permission.RECORD_AUDIO)
            )
        }
    }

    val timer = formatSeconds(controller.seconds)
    val status = when (controller.state) {
        CallController.State.Calling -> "Calling…"
        CallController.State.Connecting -> "Connecting…"
        CallController.State.Live -> timer
        CallController.State.Failed -> controller.detail.ifEmpty { "Call failed." }
        CallController.State.Idle -> ""
    }

    Box(Modifier.fillMaxSize().background(Color(0xFF07070A))) {

        // The remote surface exists for the whole video call, not only once a track has arrived:
        // a renderer created after the track was attached had nothing drawn into it, which is the
        // black remote video. The avatar shows underneath until frames actually come in.
        if (controller.kind == "video") {
            AndroidView(
                factory = { ctx ->
                    SurfaceViewRenderer(ctx).apply {
                        init(controller.eglContext(), null)
                        setEnableHardwareScaler(true)
                        setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
                        controller.remoteRenderer = this
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
        }
        if (!(controller.kind == "video" && controller.remoteVideo)) {
            Spotlight(
                modifier = Modifier.fillMaxSize(),
                tint = Color.White,
                intensity = 0.08f
            )
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(
                        Modifier.size(116.dp).clip(CircleShape)
                            .background(
                                androidx.compose.ui.graphics.Brush.verticalGradient(
                                    listOf(Color.White.copy(alpha = 0.10f), Color.White.copy(alpha = 0.02f))
                                )
                            )
                            .border(1.dp, Color.White.copy(alpha = 0.12f), CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(controller.peerEmoji, fontSize = 50.sp)
                    }
                    Spacer(Modifier.height(22.dp))
                    Text(
                        controller.peerName,
                        fontSize = 27.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.8).sp,
                        color = Color.White
                    )
                    Spacer(Modifier.height(10.dp))
                    Text(status, fontSize = 13.sp, letterSpacing = 0.4.sp, color = Color.White.copy(alpha = 0.55f))
                }
            }
        }

        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(16.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text(controller.peerName, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                    Text(
                        when (controller.kind) {
                            "video" -> "Video call · $status"
                            else -> "Voice call · $status"
                        },
                        fontSize = 12.5.sp,
                        color = Color.White.copy(alpha = 0.7f)
                    )
                }
                Text(
                    "Minimise",
                    fontSize = 13.sp,
                    color = Color.White.copy(alpha = 0.85f),
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color.White.copy(alpha = 0.12f))
                        .clickable(onClick = onMinimize)
                        .padding(horizontal = 12.dp, vertical = 7.dp)
                )
            }

            Spacer(Modifier.weight(1f))

            if (controller.kind == "video" && controller.videoOn) {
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
                        .align(Alignment.End)
                        .padding(end = 16.dp, bottom = 12.dp)
                        .size(104.dp, 150.dp)
                        .clip(RoundedCornerShape(14.dp))
                )
            }

            if (controller.detail.isNotEmpty() && controller.state == CallController.State.Failed) {
                Text(
                    controller.detail,
                    fontSize = 13.sp,
                    color = HushTheme.danger,
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp)
                )
            }

            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 20.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically
            ) {
                CallControl(
                    icon = if (controller.muted) Icons.Filled.MicOff else Icons.Filled.Mic,
                    label = if (controller.muted) "Unmute" else "Mute",
                    active = controller.muted,
                    onClick = { controller.toggleMute() }
                )
                CallControl(
                    icon = if (controller.speaker) Icons.Filled.VolumeUp else Icons.Filled.VolumeOff,
                    label = "Route",
                    active = controller.speaker,
                    onClick = { showRoutes = true }
                )
                if (controller.kind != "video") {
                    CallControl(
                        icon = Icons.Filled.Videocam,
                        label = "Camera",
                        active = false,
                        onClick = { controller.upgradeToVideo() }
                    )
                }
                if (controller.kind == "video") {
                    CallControl(
                        icon = if (controller.videoOn) Icons.Filled.Videocam else Icons.Filled.VideocamOff,
                        label = "Camera",
                        active = !controller.videoOn,
                        onClick = { controller.toggleVideo() }
                    )
                    CallControl(
                        icon = Icons.Filled.Cached,
                        label = "Flip",
                        active = false,
                        onClick = { controller.flipCamera() }
                    )
                    CallControl(
                        icon = Icons.Outlined.ScreenShare,
                        label = "Share",
                        active = controller.sharingScreen,
                        onClick = {
                            if (controller.sharingScreen) {
                                session.stopScreenShare()
                            } else if (projectionManager != null) {
                                runCatching {
                                    screenLauncher.launch(projectionManager.createScreenCaptureIntent())
                                }.onFailure { controller.detail = "This phone refused the screen share request." }
                            } else {
                                controller.detail = "Screen sharing is not available here."
                            }
                        }
                    )
                }
                CallControl(
                    icon = Icons.Filled.CallEnd,
                    label = "End",
                    danger = true,
                    onClick = { session.endCall() }
                )
            }
        }
    }

    if (showRoutes) {
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable { showRoutes = false },
            contentAlignment = Alignment.BottomCenter
        ) {
            Column(
                Modifier.sheetEntrance()
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(14.dp)
                    .clip(RoundedCornerShape(18.dp))
                    .background(HushTheme.current.panel)
                    .padding(vertical = 10.dp)
            ) {
                Text(
                    "Audio route",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = HushTheme.current.muted,
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 8.dp)
                )
                controller.routes().forEach { (id, label) ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable {
                                controller.selectRoute(id)
                                showRoutes = false
                            }
                            .padding(horizontal = 18.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(label, fontSize = 15.sp, color = HushTheme.current.text, modifier = Modifier.weight(1f))
                        if ((label == "Speaker" && controller.speaker) || (label == "Phone" && !controller.speaker)) {
                            Text("·", fontSize = 18.sp, color = HushTheme.accent)
                        }
                    }
                }
            }
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            controller.localRenderer = null
            controller.remoteRenderer = null
        }
    }
}

@Composable
private fun CallControl(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    active: Boolean = false,
    danger: Boolean = false,
    onClick: () -> Unit
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier
                .size(54.dp)
                .clip(CircleShape)
                .background(
                    when {
                        danger -> HushTheme.danger
                        active -> Color.White
                        else -> Color.White.copy(alpha = 0.06f)
                    }
                )
                .border(
                    1.dp,
                    if (active || danger) Color.Transparent else Color.White.copy(alpha = 0.10f),
                    CircleShape
                )
                .clickable(onClick = onClick),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = label,
                tint = if (active && !danger) Color(0xFF111111) else Color.White,
                modifier = Modifier.size(23.dp)
            )
        }
        Spacer(Modifier.height(7.dp))
        Text(
            label,
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.3.sp,
            color = Color.White.copy(alpha = 0.55f)
        )
    }
}

/** The bar a minimised call collapses into, so the app stays usable. */
@Composable
fun FloatingCallBar(session: Session, onOpen: () -> Unit) {
    val controller = session.calls
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(HushTheme.accent)
            .clickable(onClick = onOpen)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(controller.peerEmoji, fontSize = 18.sp)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(
                controller.peerName,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = Color(0xFF111111)
            )
            Text(
                if (controller.state == CallController.State.Live) {
                    formatSeconds(controller.seconds)
                } else {
                    controller.state.name.lowercase().replaceFirstChar { it.uppercase() }
                },
                fontSize = 11.5.sp,
                color = Color(0xFF111111).copy(alpha = 0.7f)
            )
        }
        Box(
            Modifier
                .size(34.dp)
                .clip(CircleShape)
                .background(HushTheme.danger)
                .clickable { session.endCall() },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Filled.CallEnd,
                contentDescription = "End call",
                tint = Color.White,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

/** The incoming call sheet: answer or decline, the same row the caller wrote. */
@Composable
fun IncomingCallSheet(session: Session) {
    val row = session.incomingCall ?: return
    val caller = session.profileFor(row.caller)
    val palette = HushTheme.current
    val context = LocalContext.current
    val video = row.kind == "video"

    val permissions = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { result ->
        val mic = result[android.Manifest.permission.RECORD_AUDIO] == true
        val cam = result[android.Manifest.permission.CAMERA] == true
        if (mic && (cam || !video)) session.acceptIncomingCall()
    }

    fun answer() {
        val micOk = androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.RECORD_AUDIO
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        val camOk = !video || androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.CAMERA
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (micOk && camOk) {
            session.acceptIncomingCall()
        } else {
            permissions.launch(
                if (video) arrayOf(android.Manifest.permission.RECORD_AUDIO, android.Manifest.permission.CAMERA)
                else arrayOf(android.Manifest.permission.RECORD_AUDIO)
            )
        }
    }
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier.sheetEntrance()
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(14.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(palette.panel)
                .border(1.dp, palette.line2, RoundedCornerShape(20.dp))
                .padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Avatar(caller, 72.dp)
            Spacer(Modifier.height(12.dp))
            Text(caller.name, fontSize = 18.sp, fontWeight = FontWeight.Bold, color = palette.text)
            Spacer(Modifier.height(4.dp))
            Text(
                if (row.kind == "video") "Incoming video call" else "Incoming voice call",
                fontSize = 13.5.sp,
                color = palette.muted
            )
            Spacer(Modifier.height(18.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(palette.panel2)
                        .clickable { session.declineIncomingCall() }
                        .padding(vertical = 14.dp),
                    horizontalArrangement = Arrangement.Center
                ) {
                    Text("Decline", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = palette.text)
                }
                Row(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(HushTheme.online)
                        .clickable { answer() }
                        .padding(vertical = 14.dp),
                    horizontalArrangement = Arrangement.Center
                ) {
                    Text("Accept", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF07240F))
                }
            }
        }
    }
}

fun formatSeconds(total: Int): String {
    val minutes = total / 60
    val seconds = total % 60
    return "%d:%02d".format(minutes, seconds)
}
