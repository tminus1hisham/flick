package dev.local.flick

import org.junit.Assert.*
import org.junit.Test

class LiveMediaSessionTest {
    private class Media : AutoCloseable {
        var closes = 0
        override fun close() { closes++ }
    }

    @Test fun slotsSwitchCancelAndStopIndependently() {
        val sessions = LiveMediaSessions<Media>()
        val first = sessions.get("one")
        val second = sessions.get("two")
        val a = Media(); val b = Media(); val pending = Media()
        first.media.stage("a", a); first.media.commit("a")
        second.media.stage("b", b); second.media.commit("b")
        first.media.stage("pending", pending)
        sessions.cancel("one")
        assertEquals(1, pending.closes)
        assertEquals(0, a.closes)
        assertTrue(sessions.current("two", second, 0))
        sessions.stop("one")
        assertEquals(1, a.closes)
        assertEquals(0, b.closes)
        assertFalse(sessions.current("one", first, first.generation))
        assertThrows(IllegalStateException::class.java) { sessions.existing("one") }
        val replacement = sessions.get("one")
        assertNotSame(first, replacement)
        assertFalse(sessions.current("one", first, first.generation))
        sessions.close()
        assertEquals(1, b.closes)
    }

    @Test fun registryBoundsSessionsAndClosesAllResources() {
        val sessions = LiveMediaSessions<Media>()
        val media = (1..6).map { id ->
            Media().also { candidate -> sessions.get("tile-$id").media.apply { stage("live", candidate); commit("live") } }
        }
        assertThrows(IllegalStateException::class.java) { sessions.get("seventh") }
        assertThrows(IllegalArgumentException::class.java) { sessions.get("bad/id") }
        sessions.stop("tile-1")
        sessions.get("replacement")
        sessions.close(); sessions.close()
        assertTrue(media.all { it.closes == 1 })
    }

    @Test fun stagingAndCancellationKeepTheCurrentBroadcastAlive() {
        val session = LiveMediaSession<Media>()
        val current = Media()
        val candidate = Media()
        session.stage("current", current)
        session.commit("current")
        session.stage("candidate", candidate)
        assertEquals(0, current.closes)
        session.cancel()
        assertEquals(1, candidate.closes)
        assertEquals(0, current.closes)
        assertThrows(IllegalStateException::class.java) { session.commit("candidate") }
        session.close()
        assertEquals(1, current.closes)
    }

    @Test fun commitReleasesOnlyTheOutgoingBroadcastAndRejectsStaleSelection() {
        val session = LiveMediaSession<Media>()
        val first = Media()
        val replaced = Media()
        val next = Media()
        session.stage("first", first)
        session.commit("first")
        session.stage("old", replaced)
        session.stage("next", next)
        assertEquals(1, replaced.closes)
        assertThrows(IllegalStateException::class.java) { session.commit("old") }
        assertEquals(0, first.closes)
        session.commit("next")
        assertEquals(1, first.closes)
        assertEquals(0, next.closes)
        session.close()
        session.close()
        assertEquals(1, next.closes)
    }

    @Test fun directSourcesAlsoCommitAndCloseThePreviousProxy() {
        val session = LiveMediaSession<Media>()
        val proxy = Media()
        session.stage("proxy", proxy)
        session.commit("proxy")
        session.stage("direct", null)
        assertEquals(0, proxy.closes)
        session.commit("direct")
        assertEquals(1, proxy.closes)
        session.close()
    }
}
