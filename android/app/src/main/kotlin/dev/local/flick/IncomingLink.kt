package dev.local.flick

import java.io.ByteArrayOutputStream
import java.io.InputStream

/** What another app handed Flick, decided from the intent alone. Nothing is read or connected here. */
sealed class Incoming {
    /** A magnet, stremio:// or http(s) link, or the first one found in shared text. */
    data class Link(val value: String) : Incoming()
    /** A content: URI of a .torrent file; the activity reads it (capped) and turns it into a magnet. */
    data class Torrent(val uri: String) : Incoming()
    /** A content: URI of a video; media_kit opens it through a file descriptor. */
    data class Video(val uri: String) : Incoming()
    data class Fail(val message: String) : Incoming()
}

const val MAX_TORRENT_BYTES = 10 * 1024 * 1024
private const val MAX_TEXT = 8192
private val LINK = Regex("(?i)\\b(?:magnet:\\?|https?://)\\S+")
private const val TRAILING = ".,;:!?)]}>'\""

/** The first magnet or http(s) link in [text], without trailing punctuation; null when there is none. */
fun firstLink(text: String?): String? =
    LINK.find(text.orEmpty().take(MAX_TEXT))?.value?.trimEnd { it in TRAILING }

/**
 * [action], [mime] and [data] are the intent's; [text] is EXTRA_TEXT. Null means "not a link intent"
 * (the launcher's MAIN, for one), so nothing is shown.
 */
fun classifyIntent(action: String?, mime: String?, data: String?, text: String?): Incoming? =
    when (action) {
        "android.intent.action.SEND" ->
            firstLink(text)?.let { Incoming.Link(it) }
                ?: Incoming.Fail("There's no magnet or video link in what was shared.")
        "android.intent.action.VIEW" -> {
            val scheme = data?.substringBefore(':', "")?.lowercase().orEmpty()
            val type = mime?.lowercase().orEmpty()
            when {
                data == null -> Incoming.Fail("Flick can't open this.")
                scheme == "magnet" || scheme == "stremio" || scheme == "http" || scheme == "https" ->
                    Incoming.Link(data.take(MAX_TEXT))
                scheme == "content" && type == "application/x-bittorrent" -> Incoming.Torrent(data)
                scheme == "content" && type.startsWith("video/") -> Incoming.Video(data)
                else -> Incoming.Fail("Flick can't open this.")
            }
        }
        else -> null
    }

/** Reads at most [max] bytes; null when the stream is longer, so an oversized file is refused, not buffered. */
fun readCapped(input: InputStream, max: Int): ByteArray? {
    val out = ByteArrayOutputStream()
    val buf = ByteArray(16 * 1024)
    while (true) {
        val n = input.read(buf)
        if (n < 0) return out.toByteArray()
        if (out.size() + n > max) return null
        out.write(buf, 0, n)
    }
}
