package dev.local.flick

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** What Dart hears for a focus change; null for ducking, which Android does itself from API 26. */
internal fun focusEvent(change: Int): String? = when (change) {
    AudioManager.AUDIOFOCUS_GAIN -> "gained"
    AudioManager.AUDIOFOCUS_LOSS -> "lost"
    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> "lostTransient"
    else -> null
}

/**
 * Audio focus and headphone unplugging (channel `flick/audio`). This only relays: what to pause and when to resume is
 * decided in lib/audio_focus.dart. The unplug receiver lives as long as the focus is held. Main thread only.
 */
internal class AudioFocus(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "flick/audio")
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var listening = false

    private val listener = AudioManager.OnAudioFocusChangeListener { change -> focusEvent(change)?.let(::send) }

    private val request by lazy {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) null
        else AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build())
            .setOnAudioFocusChangeListener(listener, Handler(Looper.getMainLooper()))
            .build()
    }

    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) send("noisy")
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> result.success(request())
                "abandon" -> { abandon(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun send(event: String) = channel.invokeMethod("event", event)

    @Suppress("DEPRECATION")
    private fun request(): Boolean {
        val held = request
        val answer = if (held != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) manager.requestAudioFocus(held)
            else manager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        if (answer != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        if (!listening) {
            // A protected system broadcast, so no exported flag is needed.
            context.registerReceiver(unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
            listening = true
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun abandon() {
        val held = request
        if (held != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) manager.abandonAudioFocusRequest(held)
        else manager.abandonAudioFocus(listener)
        if (listening) {
            context.unregisterReceiver(unplugged)
            listening = false
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        abandon()
    }
}
