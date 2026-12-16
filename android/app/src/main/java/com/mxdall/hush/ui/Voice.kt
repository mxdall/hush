package com.mxdall.hush.ui

import android.content.Context
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mxdall.hush.core.HushColor
import com.mxdall.hush.core.HushTheme
import java.io.File

/** Records a voice note to a temporary m4a, the same format the web and iOS send. */
class VoiceRecorder(private val context: Context) {

    private var recorder: MediaRecorder? = null
    private var file: File? = null
    private var startedAt = 0L

    var recording: Boolean = false
        private set

    fun start(): Boolean {
        val target = File(context.cacheDir, "voice-${System.currentTimeMillis()}.m4a")
        return try {
            val rec = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                @Suppress("DEPRECATION")
                MediaRecorder()
            }
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioSamplingRate(44_100)
            rec.setAudioEncodingBitRate(64_000)
            rec.setOutputFile(target.absolutePath)
            rec.prepare()
            rec.start()
            recorder = rec
            file = target
            startedAt = System.currentTimeMillis()
            recording = true
            true
        } catch (e: Exception) {
            runCatching { recorder?.release() }
            recorder = null
            file?.delete()
            file = null
            recording = false
            false
        }
    }

    /** Returns the recorded bytes and a whole-second duration. */
    fun stop(): Pair<ByteArray, Int>? {
        val rec = recorder ?: return null
        val seconds = ((System.currentTimeMillis() - startedAt) / 1000).toInt().coerceAtLeast(1)
        recording = false
        recorder = null
        runCatching { rec.stop() }
        runCatching { rec.release() }
        val f = file
        file = null
        if (f == null || !f.exists()) return null
        val bytes = runCatching { f.readBytes() }.getOrNull()
        f.delete()
        if (bytes == null || bytes.isEmpty()) return null
        return bytes to seconds
    }

    fun cancel() {
        recording = false
        val rec = recorder
        recorder = null
        runCatching { rec?.stop() }
        runCatching { rec?.release() }
        file?.delete()
        file = null
    }
}

/** A voice note bubble: play/pause, the web's 14 bar waveform, and the duration. */
@Composable
fun VoiceBubble(url: String?, seconds: Int?, tint: String?) {
    val palette = HushTheme.current
    var player by remember { mutableStateOf<MediaPlayer?>(null) }
    var playing by remember { mutableStateOf(false) }

    DisposableEffect(url) {
        onDispose {
            runCatching { player?.stop() }
            runCatching { player?.release() }
            player = null
        }
    }

    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(15.dp))
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(CircleShape)
                .background(HushColor.mix(tint, HushTheme.base17, 0.35f))
                .border(1.dp, HushColor.accent(tint, 0.5f), CircleShape)
                .clickable {
                    if (url.isNullOrBlank()) return@clickable
                    if (playing) {
                        runCatching { player?.pause() }
                        playing = false
                    } else {
                        if (player == null) {
                            player = runCatching {
                                MediaPlayer().apply {
                                    setDataSource(url)
                                    setOnCompletionListener {
                                        playing = false
                                        runCatching { seekTo(0) }
                                    }
                                    prepare()
                                }
                            }.getOrNull()
                        }
                        runCatching { player?.start() }
                        playing = player != null
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                contentDescription = if (playing) "Pause" else "Play",
                tint = palette.text,
                modifier = Modifier.size(18.dp)
            )
        }
        Spacer(Modifier.width(10.dp))
        Column {
            Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                val heights = listOf(8, 14, 20, 12, 18, 24, 16, 10, 20, 14, 22, 12, 18, 9)
                heights.forEach { h ->
                    Box(
                        Modifier
                            .width(2.5.dp)
                            .height(h.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(HushColor.accent(tint, if (playing) 0.95f else 0.55f))
                    )
                }
            }
            Spacer(Modifier.height(3.dp))
            Text(
                text = if (playing) "Playing… ${seconds ?: 0}s" else "Voice note · ${seconds ?: 0}s",
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                color = palette.muted
            )
        }
    }
}
