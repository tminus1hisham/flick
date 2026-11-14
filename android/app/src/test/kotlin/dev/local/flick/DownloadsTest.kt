package dev.local.flick

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DownloadsTest {
    @Test fun deletionDuringRecheckRequiresAnotherCompleteCheck() {
        val recheck = DownloadRecheck()
        recheck.request()
        assertTrue(recheck.blocksCompletion)
        assertFalse(recheck.begin(checking = true))
        assertTrue(recheck.begin(checking = false))
        recheck.request()
        assertFalse(recheck.begin(checking = false))
        recheck.complete()
        assertTrue(recheck.blocksCompletion)
        assertTrue(recheck.begin(checking = false))
        assertTrue(recheck.blocksCompletion)
        recheck.complete()
        assertFalse(recheck.blocksCompletion)
        assertFalse(recheck.begin(checking = false))
    }

    @Test fun backgroundNetworkWaitKeepsTheServiceButUserPauseDoesNot() {
        assertTrue(downloadServiceActive("downloading"))
        assertTrue(downloadServiceActive("waiting"))
        assertFalse(downloadServiceActive("paused"))
        assertFalse(downloadServiceActive("done"))
        assertFalse(downloadServiceActive("error"))
    }

    @Test fun networkPolicyRejectsMeteredAndMissingNetworks() {
        assertTrue(downloadNetworkAllowed(false, true, false))
        assertTrue(downloadNetworkAllowed(true, true, true))
        assertFalse(downloadNetworkAllowed(true, true, false))
        assertFalse(downloadNetworkAllowed(true, false, true))
        assertFalse(downloadNetworkAllowed(false, false, false))
    }

    @Test fun capacityAllowsUnknownAndExactFitsButRejectsKnownShortfalls() {
        assertTrue(downloadFits(-1, 0))
        assertTrue(downloadFits(0, 0))
        assertTrue(downloadFits(100, 100))
        assertFalse(downloadFits(101, 100))
    }

    @Test fun sweepNeverLeavesTheStreamingRoot() {
        val base = Files.createTempDirectory("flick").toFile()
        try {
            val root = File(base, "cache/flick-torrents").apply { mkdirs() }
            val s1 = File(root, "s1").apply { mkdir() }
            val s2 = File(root, "s2").apply { mkdir() }
            val downloads = File(base, "files/downloads").apply { mkdirs() }
            val mine = File(downloads, "aaaa").apply { mkdir() }
            File(downloads, "bbbb").mkdir()
            assertEquals(setOf(s2), leftovers(root, s1).toSet())
            // The first add of a process is a download: other downloads are not leftovers.
            assertEquals(setOf(s1, s2), leftovers(root, mine).toSet())
            assertEquals(emptyList<File>(), leftovers(File(base, "missing"), mine))
        } finally {
            base.deleteRecursively()
        }
    }

    @Test fun restoredSelectionWaitsForMetadataAndIsValidatedWhenItArrives() {
        assertTrue(validDownloadFile(3, null))
        assertTrue(validDownloadFile(3, 4))
        assertFalse(validDownloadFile(3, 3))
        assertFalse(validDownloadFile(-1, null))
        assertFalse(validDownloadFile(0, 0))
    }

    @Test fun pinningAnotherFileKeepsTheEarlierOnesWanted() {
        assertEquals(listOf(1, 2), wantedFiles(null, linkedSetOf(1, 2), held = false))
        // The played file comes first and is not repeated when it is also pinned.
        assertEquals(listOf(2, 1), wantedFiles(2, linkedSetOf(1, 2), held = false))
        // A paused or waiting torrent downloads only what is playing.
        assertEquals(listOf(3), wantedFiles(3, linkedSetOf(1, 2), held = true))
        assertEquals(emptyList<Int>(), wantedFiles(null, linkedSetOf(1, 2), held = true))
        // After one file's delete, only the rest stay wanted.
        assertEquals(listOf(2), wantedFiles(null, linkedSetOf(1, 2) - 1, held = false))
    }

    @Test fun wantedPiecesCoverTheUnionOfRanges() {
        assertEquals(listOf(false, true, true, false, true, false),
            wantedPieces(6, listOf(1..2, 4..4)).toList())
        assertEquals(List(3) { false }, wantedPieces(3, emptyList()).toList())
    }

    @Test fun oneFileFinishingDoesNotFinishItsTorrent() {
        assertFalse(torrentComplete(setOf(1, 2), setOf(1)))
        assertTrue(torrentComplete(setOf(1, 2), setOf(1, 2)))
        assertTrue(torrentComplete(setOf(3), setOf(3)))
        assertFalse(torrentComplete(emptySet(), emptySet()))
    }

    @Test fun isUnderIsStrict() {
        val root = File("/data/files/downloads")
        assertTrue(isUnder(File(root, "abc"), root))
        assertFalse(isUnder(root, root))
        assertFalse(isUnder(File("/data/files/downloads2/abc"), root))
        assertFalse(isUnder(File("/data/cache/flick-torrents/s1"), root))
    }
}
