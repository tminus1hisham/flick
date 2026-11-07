package dev.local.flick

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.URLEncoder
import org.libtorrent4j.TorrentInfo

class MainActivity : FlutterActivity() {
    private var miruroBrowser: MiruroBrowser? = null
    private var fctv: Fctv? = null
    private var trailers: TrailerViewFactory? = null
    private var pip: MethodChannel? = null
    private var pipPlaying = false
    private val supportsPip: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(pipPlaying)
        }
        return builder.build()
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        trailers = TrailerViewFactory(flutterEngine.dartExecutor.binaryMessenger).also {
            flutterEngine.platformViewsController.registry.registerViewFactory("flick/trailer", it)
        }
        flutterEngine.plugins.add(Torrents())
        miruroBrowser = MiruroBrowser(this, flutterEngine.dartExecutor.binaryMessenger)
        fctv = Fctv(flutterEngine.dartExecutor.binaryMessenger)
        pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flick/pip").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(supportsPip)
                    "playing" -> {
                        pipPlaying = call.arguments == true
                        if (supportsPip) setPictureInPictureParams(pipParams())
                        result.success(null)
                    }
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
        setUpIncoming(flutterEngine)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        pip?.invokeMethod("changed", inPip)
    }

    override fun onPause() {
        trailers?.pauseAll()
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        pip?.invokeMethod("stopped", null)
    }

    override fun onDestroy() {
        trailers?.dispose()
        trailers = null
        incoming?.setMethodCallHandler(null)
        incoming = null
        pip?.setMethodCallHandler(null)
        pip = null
        miruroBrowser?.dispose()
        miruroBrowser = null
        fctv?.dispose()
        fctv = null
        super.onDestroy()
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
