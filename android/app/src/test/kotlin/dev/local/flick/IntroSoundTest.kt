package dev.local.flick

import android.app.NotificationManager
import android.media.AudioManager
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class IntroSoundTest {
    private val normal = AudioManager.RINGER_MODE_NORMAL
    private val dndOff = NotificationManager.INTERRUPTION_FILTER_ALL

    @Test fun foregroundCuePlaysOnlyWhileItIsStillInSync() {
        assertTrue(introSoundAllowed(normal, dndOff, false, true, 0))
        assertTrue(introSoundAllowed(normal, dndOff, false, true, 120))
        assertFalse(introSoundAllowed(normal, dndOff, false, true, 121))
        assertFalse(introSoundAllowed(normal, dndOff, false, true, -1))
    }

    @Test fun quietDevicesBackgroundAndOtherAudioSuppressTheCue() {
        for (ringer in listOf(AudioManager.RINGER_MODE_SILENT, AudioManager.RINGER_MODE_VIBRATE)) {
            assertFalse(introSoundAllowed(ringer, dndOff, false, true, 0))
        }
        for (filter in listOf(
            NotificationManager.INTERRUPTION_FILTER_NONE, NotificationManager.INTERRUPTION_FILTER_PRIORITY,
            NotificationManager.INTERRUPTION_FILTER_ALARMS, NotificationManager.INTERRUPTION_FILTER_UNKNOWN
        )) {
            assertFalse(introSoundAllowed(normal, filter, false, true, 0))
        }
        assertFalse(introSoundAllowed(normal, dndOff, true, true, 0))
        assertFalse(introSoundAllowed(normal, dndOff, false, false, 0))
    }
}
