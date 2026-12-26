package dev.local.flick

import android.media.AudioManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AudioFocusTest {
    @Test fun changesMapToTheEventsDartHandles() {
        assertEquals("gained", focusEvent(AudioManager.AUDIOFOCUS_GAIN))
        assertEquals("lost", focusEvent(AudioManager.AUDIOFOCUS_LOSS))
        assertEquals("lostTransient", focusEvent(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT))
        assertNull(focusEvent(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK))
    }
}
