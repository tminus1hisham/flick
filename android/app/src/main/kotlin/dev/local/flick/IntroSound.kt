package dev.local.flick

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal fun introSoundAllowed(ringerMode: Int, interruptionFilter: Int, musicActive: Boolean, foreground: Boolean, ageMs: Long) =
    ringerMode == AudioManager.RINGER_MODE_NORMAL &&
        interruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
        !musicActive && foreground && ageMs in 0L..120L

/** Optional one-shot branding audio: loading never queues a future play. */
class IntroSound(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "flick/intro")
    private var pool: SoundPool? = null
    private var sound = 0
    private var stream = 0
    private var loaded = false
    private var attempted = false
    var foreground = false

    init {
        try {
            val player = SoundPool.Builder().setMaxStreams(1).setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            ).build()
            pool = player
            player.setOnLoadCompleteListener { _, _, status -> loaded = status == 0 }
            sound = player.load(context, R.raw.flick_intro, 1)
        } catch (_: RuntimeException) {
            pool?.release()
            pool = null
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> { play((call.arguments as? Number)?.toLong()); result.success(null) }
                "stop" -> { stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun play(requestedAt: Long?) {
        if (attempted) return
        attempted = true
        if (!loaded || requestedAt == null) return
        try {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val notifications = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (introSoundAllowed(
                    audio.ringerMode, notifications.currentInterruptionFilter,
                    audio.isMusicActive, foreground, System.currentTimeMillis() - requestedAt
                )) {
                stream = pool?.play(sound, .65f, .65f, 1, 0, 1f) ?: 0
            }
        } catch (_: RuntimeException) {
            // Audio service failure must not affect startup.
        }
    }

    fun stop() {
        attempted = true
        if (stream != 0) pool?.stop(stream)
        stream = 0
    }

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
        pool?.setOnLoadCompleteListener(null)
        pool?.release()
        pool = null
    }
}
