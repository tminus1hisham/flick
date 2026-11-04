package dev.local.flick

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/** Browser-owned verification; only a preflighted HLS master leaves the session. */
class MoviepireBrowser(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "flick/moviepire")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MoviepirePending? = null
    private var web: WebView? = null
    private var dialog: Dialog? = null
    private var reply: MethodChannel.Result? = null
    @Volatile private var connection: HttpURLConnection? = null
    private var disposed = false
    private val timeout = Runnable { end("timeout") }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "resolve" -> {
                    val request = call.argument<String>("requestId")
                    val type = call.argument<String>("type")
                    val id = call.argument<Int>("tmdb")
                    val season = call.argument<Int>("season")
                    val episode = call.argument<Int>("episode")
                    when {
                        disposed -> result.error("unsupported", "Activity is unavailable", null)
                        request == null || request.length !in 1..100 || !MoviepirePolicy.input(type, id, season, episode) ->
                            result.error("invalid", "Invalid Moviepire request", null)
                        pending != null -> result.error("busy", "A Moviepire lookup is already open", null)
                        else -> {
                            pending = MoviepirePending(request)
                            reply = result
                            try {
                                val url = if (type == "movie") "https://screenfetch4.cyou/embed/movie?tmdb=$id&o=https%3A%2F%2Fmoviepire.sc"
                                    else "https://screenfetch4.cyou/embed/tv?tmdb=$id&season=$season&episode=$episode"
                                open(url)
                            } catch (_: Exception) { end("unsupported") }
                        }
                    }
                }
                "cancel" -> {
                    if (call.argument<String>("requestId") == pending?.id) end("cancelled")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun blocked() = WebResourceResponse("text/plain", "UTF-8", ByteArrayInputStream(byteArrayOf()))

    @SuppressLint("SetJavaScriptEnabled")
    private fun open(url: String) {
        val request = pending ?: return
        val view = WebView(activity)
        web = view
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
        val attempts = mutableSetOf<String>()
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(true)
            mediaPlaybackRequiresUserGesture = false
        }
        val userAgent = view.settings.userAgentString
        view.webChromeClient = WebChromeClient() // No popup window or permission handler.
        view.setDownloadListener { _, _, _, _, _ -> }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, r: WebResourceRequest): Boolean =
                !MoviepirePolicy.page(r.url.toString()) && (r.isForMainFrame || r.url.host != "challenges.cloudflare.com")

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                main.post { if (pending === request) end("unavailable") }
            }

            override fun shouldInterceptRequest(view: WebView, r: WebResourceRequest): WebResourceResponse? {
                if (!request.active()) return blocked()
                val target = r.url.toString()
                if (MoviepirePolicy.token(target)) {
                    val referer = r.requestHeaders.entries.firstOrNull { it.key.equals("Referer", true) }?.value
                    if (referer != null && !MoviepirePolicy.page(referer)) return blocked()
                    // The selected CDN issues its short-lived playlist token on this path.
                    return try { fctvMediaConnection(target).disconnect(); null } catch (_: Exception) { blocked() }
                }
                if (MoviepirePolicy.media(target)) {
                    val referer = r.requestHeaders.entries.firstOrNull { it.key.equals("Referer", true) }?.value
                    // WebView can omit generated Referer headers; the browsing session itself is restricted.
                    if (referer != null && !MoviepirePolicy.page(referer)) return blocked()
                    val first = synchronized(attempts) { attempts.size < 3 && attempts.add(target) }
                    if (first) {
                        val headers = mutableMapOf("Referer" to "https://stellarconductornexus.com/",
                            "User-Agent" to userAgent)
                        CookieManager.getInstance().getCookie(target)?.takeIf { '\r' !in it && '\n' !in it }?.let { headers["Cookie"] = it }
                        try { worker.execute { preflight(request, target, headers) } }
                        catch (_: RejectedExecutionException) { /* Activity teardown won the race. */ }
                    }
                    return blocked() // Native playback takes over; never play a second copy in WebView.
                }
                return if (MoviepirePolicy.resource(target)) null else blocked()
            }
        }
        val layout = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        layout.addView(TextView(activity).apply {
            text = "Finding Moviepire sources. Complete provider verification if requested."
            setPadding(24, 20, 24, 20)
            accessibilityLiveRegion = android.view.View.ACCESSIBILITY_LIVE_REGION_POLITE
        })
        layout.addView(view, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        layout.addView(Button(activity).apply { text = "Cancel"; setOnClickListener { end("cancelled") } })
        dialog = Dialog(activity).also {
            it.setContentView(layout)
            it.setOnCancelListener { end("cancelled") }
            it.show()
            it.window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        main.postDelayed(timeout, 90000)
        view.loadUrl(url, mapOf("Referer" to "https://moviepire.sc/"))
    }

    private fun preflight(request: MoviepirePending, url: String, headers: Map<String, String>) {
        if (!request.active()) return
        Log.d("Moviepire", "Checking media candidate")
        var conn: HttpURLConnection? = null
        try {
            val active = fctvMediaConnection(url)
            conn = active
            connection = active
            active.instanceFollowRedirects = false
            active.connectTimeout = 10000
            active.readTimeout = 10000
            headers.forEach { (key, value) -> active.setRequestProperty(key, value) }
            if (!request.active()) return
            if (active.responseCode != 200) {
                Log.d("Moviepire", "Media preflight HTTP ${active.responseCode}")
                return
            }
            val bytes = active.inputStream.use { input ->
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (out.size() <= 262144 && request.active()) {
                    val count = input.read(buffer, 0, minOf(buffer.size, 262145 - out.size()))
                    if (count < 0) break
                    out.write(buffer, 0, count)
                }
                out.toByteArray()
            }
            if (!MoviepirePolicy.playlist(bytes)) return
            main.post {
                if (pending === request && request.active()) {
                    Log.d("Moviepire", "Media validated")
                    end(media = mapOf("url" to url, "headers" to headers))
                }
            }
        } catch (e: Exception) {
            Log.d("Moviepire", "Media preflight failed: ${e.javaClass.simpleName}")
        } finally {
            conn?.disconnect()
            if (connection === conn) connection = null
        }
    }

    private fun end(error: String? = null, media: Map<String, Any>? = null) {
        val request = pending ?: return
        if (!request.finish()) return
        pending = null
        main.removeCallbacks(timeout)
        connection?.disconnect()
        connection = null
        dialog?.setOnCancelListener(null)
        web?.let { it.stopLoading(); it.loadUrl("about:blank"); (it.parent as? ViewGroup)?.removeView(it); it.destroy() }
        web = null
        dialog?.dismiss()
        dialog = null
        val result = reply
        reply = null
        if (media != null) result?.success(media) else result?.error(error ?: "unavailable", "Moviepire resolution ended", null)
    }

    fun dispose() {
        disposed = true
        end("cancelled")
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
    }
}
