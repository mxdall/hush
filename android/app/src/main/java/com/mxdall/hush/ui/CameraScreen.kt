package com.mxdall.hush.ui

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.video.VideoRecordEvent
import androidx.camera.video.VideoCapture
import androidx.camera.video.Recording
import androidx.camera.video.Recorder
import androidx.camera.video.QualitySelector
import androidx.camera.video.Quality
import androidx.camera.video.FallbackStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import coil.compose.AsyncImage
import com.mxdall.hush.core.HushTheme
import com.mxdall.hush.core.Session
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Camera first: a live preview, one shutter, then a choice of where the photo goes - a chat or a
 * story. Swipe right, or tap the X, to go back to the chats. No dependency on any table, so this
 * works whatever the schema work on the other clients decides.
 */
@Composable
fun CameraScreen(session: Session, onClose: () -> Unit, onOpenChat: (String) -> Unit) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    var lensFront by remember { mutableStateOf(true) }
    var capture by remember { mutableStateOf<ImageCapture?>(null) }
    var shot by remember { mutableStateOf<ByteArray?>(null) }
    var shotIsVideo by remember { mutableStateOf(false) }
    var videoMode by remember { mutableStateOf(false) }
    var videoCapture by remember { mutableStateOf<VideoCapture<Recorder>?>(null) }
    var recording by remember { mutableStateOf<Recording?>(null) }
    var recordStarted by remember { mutableStateOf(0L) }
    var sending by remember { mutableStateOf(false) }
    var pickChat by remember { mutableStateOf(false) }
    var pickAudience by remember { mutableStateOf(false) }
    val executor = remember { Executors.newSingleThreadExecutor() }
    DisposableEffect(Unit) { onDispose { executor.shutdown() } }

    var granted by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        )
    }
    val askCamera = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        granted = ok
    }
    LaunchedEffect(Unit) { if (!granted) askCamera.launch(Manifest.permission.CAMERA) }

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(Unit) {
                detectHorizontalDragGestures { _, drag ->
                    if (drag > 60f) onClose()
                }
            }
    ) {
        if (granted) {
            // keyed on the lens so flipping rebuilds the preview and rebinds the camera
            androidx.compose.runtime.key(lensFront) {
            AndroidView(
                factory = { ctx ->
                    PreviewView(ctx).apply {
                        scaleType = PreviewView.ScaleType.FILL_CENTER
                        val future = ProcessCameraProvider.getInstance(ctx)
                        future.addListener({
                            val provider = future.get()
                            val preview = Preview.Builder().build().also {
                                it.setSurfaceProvider(surfaceProvider)
                            }
                            val captureUse = ImageCapture.Builder()
                                .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                                .build()
                            capture = captureUse
                            val recorder = Recorder.Builder()
                                .setQualitySelector(
                                    QualitySelector.from(
                                        Quality.HD,
                                        FallbackStrategy.lowerQualityOrHigherThan(Quality.SD)
                                    )
                                )
                                .build()
                            val videoUse = VideoCapture.withOutput(recorder)
                            videoCapture = videoUse
                            val selector = if (lensFront) {
                                CameraSelector.DEFAULT_FRONT_CAMERA
                            } else {
                                CameraSelector.DEFAULT_BACK_CAMERA
                            }
                            runCatching {
                                provider.unbindAll()
                                provider.bindToLifecycle(lifecycleOwner, selector, preview, captureUse, videoUse)
                            }
                        }, ContextCompat.getMainExecutor(ctx))
                    }
                },
                modifier = Modifier.fillMaxSize()
            )
            }
        } else {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("The camera needs permission", fontSize = 15.sp, color = Color.White)
                    Spacer(Modifier.height(10.dp))
                    Text(
                        "Allow camera",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = HushTheme.accent,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color.White.copy(alpha = 0.1f))
                            .clickable { askCamera.launch(Manifest.permission.CAMERA) }
                            .padding(horizontal = 14.dp, vertical = 9.dp)
                    )
                }
            }
        }

        // top row: close, flip
        Row(
            Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Circle(icon = "✕", onClick = onClose)
            Spacer(Modifier.weight(1f))
            Circle(icon = "⟲", onClick = {
                lensFront = !lensFront
                // rebinding happens on the next preview creation; force it by clearing the view
                shot = null
            })
        }

        if (shot == null) {
            // shutter: a photo, or start and stop a video, in the same place
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(bottom = 26.dp)
                    .size(76.dp)
                    .clip(CircleShape)
                    .background(
                        if (videoMode && recording != null) HushTheme.danger.copy(alpha = 0.35f)
                        else Color.White.copy(alpha = 0.22f)
                    )
                    .border(3.dp, Color.White, CircleShape)
                    .clickable {
                        if (!videoMode) {
                            val use = capture ?: return@clickable
                            sending = true
                            use.takePicture(
                                ImageCapture.OutputFileOptions.Builder(
                                    java.io.File.createTempFile("snap", ".jpg", context.cacheDir)
                                ).build(),
                                executor,
                                object : ImageCapture.OnImageSavedCallback {
                                    override fun onImageSaved(output: ImageCapture.OutputFileResults) {
                                        val file = output.savedUri?.path?.let { java.io.File(it) }
                                        val bytes = runCatching { file?.readBytes() }.getOrNull()
                                        sending = false
                                        if (bytes != null) {
                                            shotIsVideo = false
                                            shot = bytes
                                        }
                                    }

                                    override fun onError(exception: ImageCaptureException) {
                                        sending = false
                                        session.error = "The camera did not take that: " + (exception.message ?: "unknown")
                                    }
                                }
                            )
                        } else {
                            val active = recording
                            if (active != null) {
                                active.stop()
                                recording = null
                            } else {
                                val use = videoCapture ?: return@clickable
                                val file = java.io.File.createTempFile("snap", ".mp4", context.cacheDir)
                                val output = androidx.camera.video.FileOutputOptions.Builder(file)
                                    .build()
                                val audioOk = ContextCompat.checkSelfPermission(
                                    context, Manifest.permission.RECORD_AUDIO
                                ) == PackageManager.PERMISSION_GRANTED
                                var pending = use.output.prepareRecording(context, output)
                                if (audioOk) pending = pending.withAudioEnabled()
                                recording = pending
                                    .start(ContextCompat.getMainExecutor(context)) { event ->
                                        if (event is VideoRecordEvent.Finalize) {
                                            val ok = !event.hasError()
                                            val bytes = if (ok) runCatching { file.readBytes() }.getOrNull() else null
                                            recording = null
                                            if (bytes != null && bytes.isNotEmpty()) {
                                                shotIsVideo = true
                                                shot = bytes
                                            } else if (!ok) {
                                                session.error = "The video did not record: " + event.error
                                            }
                                        }
                                    }
                                recordStarted = System.currentTimeMillis()
                                // a snap, not a film: stop at 30 seconds
                                val current = recording
                                if (current != null) {
                                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                                        runCatching { current.stop() }
                                    }, 30_000)
                                }
                            }
                        }
                    }
            )

            // photo / video switch
            Row(
                Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(bottom = 116.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                listOf(false to "Photo", true to "Video").forEach { (isVideo, label) ->
                    val on = videoMode == isVideo
                    Text(
                        label,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (on) HushTheme.current.accInk else Color.White,
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (on) Color.White else Color.Black.copy(alpha = 0.4f))
                            .clickable {
                                videoMode = isVideo
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                }
            }

            if (sending) {
                Text(
                    "Capturing…",
                    fontSize = 12.sp,
                    color = Color.White.copy(alpha = 0.8f),
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .navigationBarsPadding()
                        .padding(bottom = 110.dp)
                )
            }
        } else {
            // the shot, with the three things you can do with it
            Box(Modifier.fillMaxSize().background(Color.Black)) {
                if (shotIsVideo) {
                    androidx.compose.ui.viewinterop.AndroidView(
                        factory = { ctx ->
                            android.widget.VideoView(ctx).apply {
                                val f = java.io.File.createTempFile("preview", ".mp4", ctx.cacheDir)
                                f.writeBytes(shot ?: ByteArray(0))
                                setVideoURI(android.net.Uri.fromFile(f))
                                setOnPreparedListener { it.isLooping = true; start() }
                            }
                        },
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    AsyncImage(
                        model = shot,
                        contentDescription = "Your photo",
                        modifier = Modifier.fillMaxSize(),
                        contentScale = androidx.compose.ui.layout.ContentScale.Fit
                    )
                }
                Column(
                    Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Action("Send to a chat") { pickChat = true }
                    Action("Add to your story") { pickAudience = true }
                    Action("Retake", muted = true) { shot = null }
                }
            }
        }
    }

    if (pickChat) {
        FullScreenOverlay(onDismiss = { pickChat = false }) {
            Sheet {
                Text("Send to", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = HushTheme.current.muted2)
                Spacer(Modifier.height(10.dp))
                Column(Modifier.heightIn(max = 340.dp)) {
                    session.friends.forEach { friend ->
                        val profile = session.profileFor(friend.id)
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable {
                                    val bytes = shot
                                    pickChat = false
                                    shot = null
                                    if (bytes != null) {
                                        session.openChat(friend.id)
                                        if (shotIsVideo) session.sendVideoFile(bytes) else session.sendPhoto(bytes, "image/jpeg")
                                        onOpenChat(friend.id)
                                    }
                                }
                                .padding(vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Avatar(profile, 38.dp)
                            Spacer(Modifier.width(12.dp))
                            Text(profile.name, fontSize = 14.5.sp, color = HushTheme.current.text)
                        }
                    }
                    if (session.friends.isEmpty()) {
                        Text(
                            "Add a friend first and the photo can go straight into a chat.",
                            fontSize = 13.sp,
                            color = HushTheme.current.muted
                        )
                    }
                }
            }
        }
    }

    if (pickAudience) {
        FullScreenOverlay(onDismiss = { pickAudience = false }) {
            Sheet {
                Text(
                    "Who can see this story",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = HushTheme.current.muted2
                )
                Spacer(Modifier.height(10.dp))
                listOf(
                    "everyone" to "Everyone",
                    "friends" to "Friends",
                    "only_me" to "Only me"
                ).forEach { (value, label) ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable {
                                val bytes = shot
                                pickAudience = false
                                shot = null
                                if (bytes != null) {
                                    if (shotIsVideo) {
                                        session.postStory(bytes, "video/mp4", "video", null, value)
                                    } else {
                                        session.postStory(bytes, "image/jpeg", "image", null, value)
                                    }
                                }
                                onClose()
                            }
                            .padding(vertical = 12.dp)
                    ) {
                        Text(label, fontSize = 15.sp, color = HushTheme.current.text)
                    }
                }
            }
        }
    }
}

@Composable
private fun Circle(icon: String, onClick: () -> Unit) {
    Box(
        Modifier
            .size(40.dp)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(icon, fontSize = 16.sp, color = Color.White)
    }
}

@Composable
private fun Action(label: String, muted: Boolean = false, onClick: () -> Unit) {
    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(15.dp))
            .background(if (muted) Color.White.copy(alpha = 0.08f) else HushTheme.accent)
            .clickable(onClick = onClick)
            .padding(vertical = 15.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (muted) Color.White else HushTheme.current.accInk
        )
    }
}

@Composable
private fun Sheet(content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)),
        contentAlignment = Alignment.BottomCenter
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(12.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(HushTheme.current.panel)
                .padding(16.dp),
            content = content
        )
    }
}
