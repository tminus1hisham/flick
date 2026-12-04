package dev.local.flick

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * System media controls for single-video playback (channel `flick/media`; contract in lib/media_controls.dart):
 * a framework MediaSession (headset buttons, lock screen, TV "Now playing") plus, on phones, a MediaStyle
 * notification. Everything runs on the main thread except the artwork download.
 */
internal class MediaControls(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "flick/media")
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val tv = activity.resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK ==
        Configuration.UI_MODE_TYPE_TELEVISION
    private var session: MediaSession? = null
    private var artworkUrl: String? = null
    private var artwork: Bitmap? = null
    private var title = ""
    private var subtitle: String? = null
    private var playing = false
    private var positionMs = 0L
    private var durationMs = 0L
    private var canNext = false
    private var rate = 1f
    private var receiverRegistered = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            intent.action?.removePrefix(PREFIX)?.let { send(it) }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> { update(call.arguments as? Map<*, *> ?: emptyMap<String, Any>()); result.success(null) }
                "clear" -> { clear(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun send(action: String, positionMs: Long? = null) {
        val args = mutableMapOf<String, Any>("action" to action)
        positionMs?.let { args["positionMs"] = it }
        channel.invokeMethod("command", args)
    }

    @Suppress("DEPRECATION")
    private fun ensureSession(): MediaSession = session ?: MediaSession(activity, "Flick").also { s ->
        s.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
        s.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = send("play")
            override fun onPause() = send("pause")
            override fun onStop() = send("stop")
            override fun onSkipToNext() = send("next")
            override fun onFastForward() = send("seekForward")
            override fun onRewind() = send("seekBackward")
            override fun onSeekTo(pos: Long) = send("seekTo", pos)
        }, main)
        s.isActive = true
        session = s
    }

    private fun update(args: Map<*, *>) {
        title = args["title"] as? String ?: ""
        subtitle = args["subtitle"] as? String
        playing = args["playing"] == true
        positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
        durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L
        canNext = args["canNext"] == true
        rate = (args["rate"] as? Number)?.toFloat()?.takeIf { it > 0f } ?: 1f
        val url = (args["artwork"] as? String)?.takeIf { it.startsWith("http://") || it.startsWith("https://") }
        if (url != artworkUrl) {
            artworkUrl = url
            artwork = null
            if (url != null) loadArtwork(url)
        }
        publish()
    }

    private fun publish() {
        val s = ensureSession()
        val meta = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, if (durationMs > 0) durationMs else -1L)
        artwork?.let { meta.putBitmap(MediaMetadata.METADATA_KEY_ART, it) }
        s.setMetadata(meta.build())
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_STOP or PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND
        if (durationMs > 0) actions = actions or PlaybackState.ACTION_SEEK_TO
        if (canNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        s.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(
                    if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    positionMs, if (playing) rate else 0f, SystemClock.elapsedRealtime(),
                ).build(),
        )
        notifyPhone(s)
    }

    /** Phones only; the TV uses the session alone. Without the notification permission the session still works. */
    private fun notifyPhone(s: MediaSession) {
        if (tv || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val manager = activity.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Now playing", NotificationManager.IMPORTANCE_LOW))
        if (!receiverRegistered) {
            val filter = IntentFilter().apply { ACTIONS.forEach { addAction(PREFIX + it) } }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                activity.registerReceiver(receiver, filter)
            }
            receiverRegistered = true
        }
        val builder = Notification.Builder(activity, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setLargeIcon(artwork)
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(android.R.drawable.ic_media_rew, "Back 10 seconds", "seekBackward"))
            .addAction(
                if (playing) action(android.R.drawable.ic_media_pause, "Pause", "pause")
                else action(android.R.drawable.ic_media_play, "Play", "play"),
            )
            .addAction(action(android.R.drawable.ic_media_ff, "Forward 10 seconds", "seekForward"))
        if (canNext) builder.addAction(action(android.R.drawable.ic_media_next, "Next episode", "next"))
        activity.packageManager.getLaunchIntentForPackage(activity.packageName)?.let {
            builder.setContentIntent(PendingIntent.getActivity(activity, 0, it, PendingIntent.FLAG_IMMUTABLE))
        }
        builder.setStyle(Notification.MediaStyle().setMediaSession(s.sessionToken).setShowActionsInCompactView(0, 1, 2))
        manager.notify(NOTIFICATION_ID, builder.build())
    }

    private fun action(icon: Int, label: String, command: String): Notification.Action {
        val intent = Intent(PREFIX + command).setPackage(activity.packageName)
        val pending = PendingIntent.getBroadcast(activity, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(Icon.createWithResource(activity, icon), label, pending).build()
    }

    /** Best-effort, capped at ~1 MB of download and a 512 px bitmap; any failure just leaves no artwork. */
    private fun loadArtwork(url: String) {
        io.execute {
            val bitmap = try {
                val connection = URL(url).openConnection() as HttpURLConnection
                connection.connectTimeout = 8000
                connection.readTimeout = 8000
                try {
                    val bytes = connection.inputStream.use { input ->
                        val out = java.io.ByteArrayOutputStream()
                        val buf = ByteArray(8192)
                        while (out.size() < MAX_ART_BYTES) {
                            val n = input.read(buf, 0, minOf(buf.size, MAX_ART_BYTES - out.size()))
                            if (n < 0) break
                            out.write(buf, 0, n)
                        }
                        out.toByteArray()
                    }
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                    var sample = 1
                    while (bounds.outWidth / sample > 512 || bounds.outHeight / sample > 512) sample *= 2
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
                } finally {
                    connection.disconnect()
                }
            } catch (_: Exception) {
                null
            }
            if (bitmap != null) main.post {
                if (artworkUrl == url && session != null) { artwork = bitmap; publish() }
            }
        }
    }

    fun clear() {
        artworkUrl = null
        artwork = null
        session?.release()
        session = null
        activity.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID)
    }

    fun dispose() {
        clear()
        channel.setMethodCallHandler(null)
        if (receiverRegistered) {
            try { activity.unregisterReceiver(receiver) } catch (_: IllegalArgumentException) {}
            receiverRegistered = false
        }
        io.shutdownNow()
    }

    private companion object {
        const val CHANNEL = "flick_media"
        const val NOTIFICATION_ID = 7300
        const val PREFIX = "dev.local.flick.MEDIA_"
        const val MAX_ART_BYTES = 1_000_000
        val ACTIONS = listOf("seekBackward", "play", "pause", "seekForward", "next")
    }
}
