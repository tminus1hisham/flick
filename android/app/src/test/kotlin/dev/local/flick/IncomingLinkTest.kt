package dev.local.flick

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class IncomingLinkTest {
    private val send = "android.intent.action.SEND"
    private val view = "android.intent.action.VIEW"

    @Test fun firstLinkIgnoresWordsAndPunctuation() {
        assertEquals("https://a.example/v.mp4", firstLink("Watch this (https://a.example/v.mp4). Great!"))
        assertEquals("magnet:?xt=urn:btih:abc", firstLink("x magnet:?xt=urn:btih:abc y https://later.example"))
        assertNull(firstLink("nothing here, javascript:alert(1) ftp://x"))
        assertNull(firstLink(null))
    }

    @Test fun sharedTextBecomesLinkOrFailure() {
        assertEquals(Incoming.Link("https://a.example/x"), classifyIntent(send, "text/plain", null, "see https://a.example/x"))
        assertEquals(
            Incoming.Fail("There's no magnet or video link in what was shared."),
            classifyIntent(send, "text/plain", null, "hello"),
        )
    }

    @Test fun viewSchemes() {
        assertEquals(Incoming.Link("magnet:?xt=urn:btih:abc"), classifyIntent(view, null, "magnet:?xt=urn:btih:abc", null))
        assertEquals(
            Incoming.Link("stremio://h.example/manifest.json"),
            classifyIntent(view, null, "stremio://h.example/manifest.json", null),
        )
        assertEquals(Incoming.Link("https://h.example/v.mp4"), classifyIntent(view, "video/mp4", "https://h.example/v.mp4", null))
        assertEquals(Incoming.Torrent("content://p/1"), classifyIntent(view, "application/x-bittorrent", "content://p/1", null))
        assertEquals(Incoming.Video("content://p/2"), classifyIntent(view, "video/x-matroska", "content://p/2", null))
    }

    @Test fun unsupportedAndNonLinkIntents() {
        assertEquals(Incoming.Fail("Flick can't open this."), classifyIntent(view, "video/mp4", "file:///sdcard/a.mp4", null))
        assertEquals(Incoming.Fail("Flick can't open this."), classifyIntent(view, "text/html", "content://p/3", null))
        assertNull(classifyIntent("android.intent.action.MAIN", null, null, null))
    }

    @Test fun readCappedRefusesOversize() {
        assertEquals(10, readCapped(ByteArray(10).inputStream(), 10)!!.size)
        assertNull(readCapped(ByteArray(11).inputStream(), 10))
    }
}
