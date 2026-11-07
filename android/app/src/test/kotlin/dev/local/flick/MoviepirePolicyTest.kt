package dev.local.flick

import org.junit.Assert.*
import org.junit.Test

class MoviepirePolicyTest {
    @Test fun lookupRequiresExactMovieOrEpisodeCoordinates() {
        assertTrue(MoviepirePolicy.input("movie", 155, null, null))
        assertTrue(MoviepirePolicy.input("series", 1399, 0, 1))
        assertFalse(MoviepirePolicy.input("movie", 155, 1, 1))
        assertFalse(MoviepirePolicy.input("series", 1399, 1, 0))
        assertFalse(MoviepirePolicy.input("series", 1399, null, null))
        assertFalse(MoviepirePolicy.input("movie", 0, null, null))
    }
    @Test fun navigationAndMediaAreSeparateAndOnlyHttpsIsAllowed() {
        assertTrue(MoviepirePolicy.page("https://screenfetch4.cyou/embed/movie?tmdb=155"))
        assertTrue(MoviepirePolicy.page("https://stellarconductornexus.com/embed/player/movie/155"))
        assertTrue(MoviepirePolicy.media("https://cdn.example.com/pl/token/master.m3u8"))
        assertFalse(MoviepirePolicy.media("https://screenfetch4.cyou/embed/movie?tmdb=155"))
        for (url in listOf("http://screenfetch4.cyou/", "https://screenfetch4.cyou.evil.test/",
            "https://screenfetch4.cyou@evil.test/", "https://screenfetch4.cyou:444/", "file:///tmp/video")) {
            assertFalse(url, MoviepirePolicy.page(url))
            assertFalse(url, MoviepirePolicy.resource(url))
        }
        assertFalse(MoviepirePolicy.resource("https://ad.example.com/popup.js"))
        assertTrue(MoviepirePolicy.token("https://cdn.example.com/generate.php"))
        assertFalse(MoviepirePolicy.token("http://cdn.example.com/generate.php"))
        assertFalse(MoviepirePolicy.token("https://cdn.example.com:444/generate.php"))
        assertFalse(MoviepirePolicy.token("https://cdn.example.com/ads/generate.php"))
        assertFalse(MoviepirePolicy.token("https://user@cdn.example.com/generate.php"))
    }
    @Test fun onlyBoundedPlaylistsAreAccepted() {
        assertTrue(MoviepirePolicy.playlist("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nindex.m3u8".toByteArray()))
        assertFalse(MoviepirePolicy.playlist("<html>not media</html>".toByteArray()))
        assertFalse(MoviepirePolicy.playlist(ByteArray(262145)))
    }
    @Test fun cancellationAndCompletionAreTerminal() {
        val pending = MoviepirePending("one")
        assertTrue(pending.active())
        assertTrue(pending.finish())
        assertFalse(pending.active())
        assertFalse(pending.finish())
    }
}
