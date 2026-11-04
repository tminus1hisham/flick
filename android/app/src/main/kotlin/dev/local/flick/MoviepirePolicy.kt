package dev.local.flick

import java.net.URI
import java.util.concurrent.atomic.AtomicBoolean

internal object MoviepirePolicy {
    private val pages = setOf("screenfetch4.cyou", "stellarconductornexus.com")
    private val assets = pages + setOf("data.vidsrc.sh", "cdn.jsdelivr.net", "challenges.cloudflare.com",
        "fonts.googleapis.com", "fonts.gstatic.com", "image.tmdb.org", "www.gstatic.com")

    private fun uri(value: String): URI? = try {
        URI(value).takeIf { it.scheme == "https" && it.host != null && it.rawUserInfo == null &&
            it.rawFragment == null && (it.port == -1 || it.port == 443) }
    } catch (_: Exception) { null }

    fun page(value: String): Boolean = uri(value)?.host in pages
    fun resource(value: String): Boolean = uri(value)?.host in assets
    fun token(value: String): Boolean = uri(value)?.path == "/generate.php"
    fun media(value: String): Boolean = uri(value)?.let {
        it.path.startsWith("/pl/") && it.path.endsWith("/master.m3u8")
    } == true
    fun input(type: String?, id: Int?, season: Int?, episode: Int?): Boolean =
        id != null && id > 0 && when (type) {
            "movie" -> season == null && episode == null
            "series" -> season != null && season >= 0 && episode != null && episode > 0
            else -> false
        }
    fun playlist(bytes: ByteArray): Boolean = bytes.size in 7..262144 &&
        bytes.toString(Charsets.UTF_8).trimStart('\uFEFF', ' ', '\r', '\n').startsWith("#EXTM3U")
}

internal class MoviepirePending(val id: String) {
    private val finished = AtomicBoolean(false)
    fun active() = !finished.get()
    fun finish() = finished.compareAndSet(false, true)
}
