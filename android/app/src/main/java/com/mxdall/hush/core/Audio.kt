package com.mxdall.hush.core

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator

/**
 * Ringing. The caller hears a ringback while the call is ringing, the person
 * being called hears the phone's own ringtone and feels it vibrate.
 */
object Ringer {

    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private var tone: ToneGenerator? = null
    private var ringback: Runnable? = null
    private val handler = Handler(Looper.getMainLooper())
    private var mode: String? = null

    /** The callee's side: the phone's ringtone, looping, plus vibration. */
    fun startIncoming(context: Context) {
        if (mode == "incoming") return
        stop()
        mode = "incoming"
        runCatching {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ringtone = RingtoneManager.getRingtone(context.applicationContext, uri)?.apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) isLooping = true
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                play()
            }
        }
        runCatching {
            val v = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            vibrator = v
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                v?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 700, 900), 0))
            } else {
                @Suppress("DEPRECATION")
                v?.vibrate(longArrayOf(0, 700, 900), 0)
            }
        }
    }

    /** The caller's side: a soft ringback tone every few seconds. */
    fun startOutgoing() {
        if (mode == "outgoing") return
        stop()
        mode = "outgoing"
        val generator = runCatching { ToneGenerator(AudioManager.STREAM_VOICE_CALL, 35) }.getOrNull() ?: return
        tone = generator
        val beep = object : Runnable {
            override fun run() {
                runCatching { generator.startTone(ToneGenerator.TONE_SUP_RINGTONE, 1200) }
                handler.postDelayed(this, 3000)
            }
        }
        ringback = beep
        handler.post(beep)
    }

    fun stop() {
        ringback?.let { handler.removeCallbacks(it) }
        ringback = null
        runCatching { tone?.stopTone() }
        runCatching { tone?.release() }
        tone = null
        runCatching { ringtone?.stop() }
        ringtone = null
        runCatching { vibrator?.cancel() }
        vibrator = null
        mode = null
    }
}

/** Audio focus and routing for a call, the part that decides whether you hear anyone. */
class CallAudio(private val context: Context) {

    private val manager: AudioManager by lazy {
        context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    }
    private var focus: AudioFocusRequest? = null

    fun begin(speaker: Boolean) {
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setAcceptsDelayedFocusGain(false)
                    .build()
                focus = request
                manager.requestAudioFocus(request)
            } else {
                @Suppress("DEPRECATION")
                manager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_VOICE_CALL,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                )
            }
            manager.mode = AudioManager.MODE_IN_COMMUNICATION
            manager.isSpeakerphoneOn = speaker
        }
    }

    fun setSpeaker(on: Boolean) {
        runCatching { manager.isSpeakerphoneOn = on }
    }

    fun end() {
        runCatching {
            manager.mode = AudioManager.MODE_NORMAL
            manager.isSpeakerphoneOn = false
        }
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focus?.let { manager.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                manager.abandonAudioFocus(null)
            }
        }
        focus = null
    }
}
