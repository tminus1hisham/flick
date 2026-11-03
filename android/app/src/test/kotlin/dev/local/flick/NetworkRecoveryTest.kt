package dev.local.flick

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NetworkRecoveryTest {
    @Test fun recoveryDoesNotWakePausedRestrictedOrCompletedDownloads() {
        assertTrue(torrentRecoveryAllowed(false, false, false, false, false, false))
        assertFalse(torrentRecoveryAllowed(false, true, false, false, false, false))
        assertFalse(torrentRecoveryAllowed(false, false, true, false, false, false))
        assertFalse(torrentRecoveryAllowed(false, false, false, true, false, false))
        assertFalse(torrentRecoveryAllowed(false, false, false, false, true, false))
        assertFalse(torrentRecoveryAllowed(false, false, false, false, false, true))
        assertTrue(torrentRecoveryAllowed(true, true, true, true, false, false))
    }
    @Test fun repeatedCallbacksDoNotReopenSockets() {
        val recovery = NetworkRecovery()
        assertFalse(recovery.changed("wifi", true))
        assertFalse(recovery.changed("wifi", true))
        assertTrue(recovery.changed("ethernet", true))
        assertFalse(recovery.changed("ethernet", true))
    }

    @Test fun onlyValidatedRecoveryTriggersReconnect() {
        val recovery = NetworkRecovery()
        assertFalse(recovery.changed(null, false))
        assertFalse(recovery.changed("wifi", false))
        assertTrue(recovery.changed("wifi", true))
        assertFalse(recovery.changed(null, false))
        assertTrue(recovery.changed("wifi", true))
    }
}
