package dev.local.flick

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.os.Build
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import android.widget.LinearLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.URLEncoder
import org.libtorrent4j.TorrentInfo

/** What the window is asked for. Negative means the system's own value; 0 can turn some panels fully off. */
internal fun windowBrightness(level: Double): Float =
    if (level < 0) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
    else level.coerceIn(0.01, 1.0).toFloat()

/** The system setting as a level. Its scale varies by device; some go past 255. */
internal fun systemBrightnessLevel(raw: Int, max: Int): Double =
    (raw.toDouble() / max.coerceAtLeast(1)).coerceIn(0.0, 1.0)

private const val PIP_PREFIX = "dev.local.flick.PIP_"

class MainActivity : FlutterActivity() {
    private var companionChannel: MethodChannel? = null
    private var companionPermission: MethodChannel.Result? = null
    private var brightness: MethodChannel? = null
    private var miruroBrowser: MiruroBrowser? = null
    private var moviepireBrowser: MoviepireBrowser? = null
    private var fctv: Fctv? = null
    private var backupFiles: BackupFiles? = null
    private var mediaControls: MediaControls? = null
    private var audioFocus: AudioFocus? = null
    private var trailers: TrailerViewFactory? = null
    private var intro: IntroSound? = null
    private var pip: MethodChannel? = null
    private var pipPlaying = false
    private var pipSeekable = true
    private var pipReceiver: BroadcastReceiver? = null
    private val supportsPip: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
            .setActions(
                listOf(
                    pipAction(android.R.drawable.ic_media_rew, "Back 10 seconds", "seekBackward", pipSeekable),
                    if (pipPlaying) pipAction(android.R.drawable.ic_media_pause, "Pause", "pause")
                    else pipAction(android.R.drawable.ic_media_play, "Play", "play"),
                    pipAction(android.R.drawable.ic_media_ff, "Forward 10 seconds", "seekForward", pipSeekable),
                ),
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(pipPlaying)
        }
        return builder.build()
    }

    /** A button in the mini window; the press comes back to Dart on `flick/pip` as `command`. */
    private fun pipAction(icon: Int, label: String, command: String, enabled: Boolean = true): RemoteAction {
        val intent = Intent(PIP_PREFIX + command).setPackage(packageName)
        val pending = PendingIntent.getBroadcast(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        return RemoteAction(Icon.createWithResource(this, icon), label, label, pending)
            .apply { isEnabled = enabled }
    }

    private fun listenForPipActions() {
        if (!supportsPip || pipReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                intent.action?.removePrefix(PIP_PREFIX)?.let { pip?.invokeMethod("command", it) }
            }
        }
        val filter = IntentFilter().apply {
            listOf("seekBackward", "play", "pause", "seekForward").forEach { addAction(PIP_PREFIX + it) }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        pipReceiver = receiver
    }

    private fun enterPip(): Boolean {
        if (!supportsPip || !pipPlaying) return false
        return try {
            enterPictureInPictureMode(pipParams())
        } catch (_: IllegalStateException) {
            false
        } catch (_: IllegalArgumentException) {
            false
        }
    }

    private fun currentBrightness(): Double? {
        val set = window.attributes.screenBrightness
        if (set >= 0) return set.toDouble()
        val raw = try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS)
        } catch (_: Settings.SettingNotFoundException) {
            return null
        }
        val id = resources.getIdentifier("config_screenBrightnessSettingMaximum", "integer", "android")
        return systemBrightnessLevel(raw, if (id != 0) resources.getInteger(id) else 255)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        companionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flick/companion").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "networkAccess") result.notImplemented()
                else if (Build.VERSION.SDK_INT < 37 || applicationInfo.targetSdkVersion < 37 ||
                    checkSelfPermission("android.permission.ACCESS_LOCAL_NETWORK") == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else if (companionPermission != null) result.success(false)
                else {
                    companionPermission = result
                    requestPermissions(arrayOf("android.permission.ACCESS_LOCAL_NETWORK"), 7101)
                }
            }
        }
        brightness = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flick/brightness").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> result.success(currentBrightness())
                    "set" -> {
                        val level = call.arguments as? Double
                        if (level == null) {
                            result.error("badLevel", "Expected a number", null)
                        } else {
                            window.attributes = window.attributes.apply { screenBrightness = windowBrightness(level) }
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        intro = IntroSound(this, flutterEngine.dartExecutor.binaryMessenger)
        trailers = TrailerViewFactory(flutterEngine.dartExecutor.binaryMessenger).also {
            flutterEngine.platformViewsController.registry.registerViewFactory("flick/trailer", it)
        }
        flutterEngine.plugins.add(Torrents())
        miruroBrowser = MiruroBrowser(this, flutterEngine.dartExecutor.binaryMessenger)
        moviepireBrowser = MoviepireBrowser(this, flutterEngine.dartExecutor.binaryMessenger)
        fctv = Fctv(flutterEngine.dartExecutor.binaryMessenger)
        backupFiles = BackupFiles(this, flutterEngine.dartExecutor.binaryMessenger)
        mediaControls = MediaControls(this, flutterEngine.dartExecutor.binaryMessenger)
        audioFocus = AudioFocus(this, flutterEngine.dartExecutor.binaryMessenger)
        pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flick/pip").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(supportsPip)
                    "playing" -> {
                        pipPlaying = call.arguments == true
                        if (supportsPip) setPictureInPictureParams(pipParams())
                        result.success(null)
                    }
                    "seekable" -> {
                        pipSeekable = call.arguments == true
                        if (supportsPip) setPictureInPictureParams(pipParams())
                        result.success(null)
                    }
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
        listenForPipActions()
        setUpIncoming(flutterEngine)
        // Anti-clone: a repackaged/re-signed mirror is caught here. No-op unless a release build's
        // signing cert is configured and mismatches (see Integrity.kt, design/hardening.md).
        if (Integrity.isTampered(this)) window.decorView.post { showTamperNotice() }
    }

    private fun showTamperNotice() {
        if (isFinishing || isDestroyed) return
        val dialog = flickDialog(this)
        val layout = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        layout.addView(flickMessage(this, "This copy of Flick has been modified and isn't the " +
            "official build. Install Flick from its official source."))
        layout.addView(flickButton(this, "Close", primary = true).apply {
            setOnClickListener { dialog.dismiss(); finishAffinity() }
        }, flickButtonParams(this))
        dialog.setContentView(layout)
        dialog.setCancelable(false)
        dialog.show()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backupFiles?.onActivityResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        pip?.invokeMethod("changed", inPip)
    }

    override fun onResume() {
        super.onResume()
        intro?.foreground = true
    }

    override fun onPause() {
        intro?.foreground = false
        intro?.stop()
        trailers?.pauseAll()
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        pip?.invokeMethod("stopped", null)
    }

    override fun onDestroy() {
        companionPermission?.success(false)
        companionPermission = null
        companionChannel?.setMethodCallHandler(null)
        companionChannel = null
        brightness?.setMethodCallHandler(null)
        brightness = null
        intro?.dispose()
        intro = null
        trailers?.dispose()
        trailers = null
        incoming?.setMethodCallHandler(null)
        incoming = null
        pipReceiver?.let { unregisterReceiver(it) }
        pipReceiver = null
        pip?.setMethodCallHandler(null)
        pip = null
        miruroBrowser?.dispose()
        miruroBrowser = null
        moviepireBrowser?.dispose()
        moviepireBrowser = null
        fctv?.dispose()
        fctv = null
        backupFiles?.dispose()
        backupFiles = null
        mediaControls?.dispose()
        mediaControls = null
        audioFocus?.dispose()
        audioFocus = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7101) {
            companionPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            companionPermission = null
        }
    }

    // --- Open with Flick: links from other apps (flick/incoming). Dart confirms before anything happens. ---
    private var incoming: MethodChannel? = null
    private var pendingIncoming: Incoming? = null

    private fun readIncoming(i: Intent?): Incoming? {
        if (i == null) return null
        val data = i.data?.toString()
        val mime = i.type ?: i.data?.takeIf { it.scheme == "content" }?.let { contentResolver.getType(it) }
        return classifyIntent(i.action, mime, data, i.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString())
    }

    private fun setUpIncoming(engine: FlutterEngine) {
        pendingIncoming = readIncoming(intent)
        incoming = MethodChannel(engine.dartExecutor.binaryMessenger, "flick/incoming").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "take") return@setMethodCallHandler result.notImplemented()
                val p = pendingIncoming
                pendingIncoming = null
                when (p) {
                    null -> result.success(null)
                    is Incoming.Link -> result.success(mapOf("link" to p.value))
                    is Incoming.Video -> result.success(mapOf("video" to p.uri))
                    is Incoming.Fail -> result.success(mapOf("error" to p.message))
                    // A provider can be slow: read the file off the main thread.
                    is Incoming.Torrent -> Thread {
                        val answer = torrentMagnet(p.uri)
                        runOnUiThread { result.success(answer) }
                    }.start()
                }
            }
        }
    }

    /** A magnet for the .torrent at [uri], or an error message; never throws. */
    private fun torrentMagnet(uri: String): Map<String, String> = try {
        val bytes = contentResolver.openInputStream(android.net.Uri.parse(uri))?.use { readCapped(it, MAX_TORRENT_BYTES) }
        if (bytes == null) {
            mapOf("error" to "That torrent file is too big or couldn't be read.")
        } else {
            val info = TorrentInfo(bytes)
            val hash = info.infoHash().toHex()
            // ponytail: v1 info-hash and name only, no trackers; DHT finds peers. Pure v2 torrents have no v1 hash.
            if (hash.all { it == '0' }) {
                mapOf("error" to "Flick can't open this kind of torrent file.")
            } else {
                mapOf("link" to "magnet:?xt=urn:btih:$hash&dn=" + URLEncoder.encode(info.name(), "UTF-8"))
            }
        }
    } catch (_: Exception) {
        mapOf("error" to "That isn't a valid torrent file.")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val next = readIncoming(intent) ?: return
        pendingIncoming = next
        incoming?.invokeMethod("arrived", null)
    }
}
