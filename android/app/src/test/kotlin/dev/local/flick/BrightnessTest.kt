package dev.local.flick

import android.view.WindowManager
import org.junit.Assert.assertEquals
import org.junit.Test

class BrightnessTest {
    @Test
    fun aNegativeLevelHandsBackToTheSystem() {
        assertEquals(WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE, windowBrightness(-1.0), 0f)
    }

    @Test
    fun theBottomOfTheRangeNeverAsksForZero() {
        assertEquals(0.01f, windowBrightness(0.0), 0f)
        assertEquals(0.5f, windowBrightness(0.5), 0f)
        assertEquals(1f, windowBrightness(1.0), 0f)
        assertEquals(1f, windowBrightness(1.5), 0f)
    }

    @Test
    fun theSystemSettingScalesToItsDevicesMaximum() {
        assertEquals(0.5, systemBrightnessLevel(2048, 4096), 1e-9)
        assertEquals(0.2, systemBrightnessLevel(51, 255), 1e-9)
    }

    @Test
    fun aSystemValueOutsideTheScaleStaysInRange() {
        assertEquals(1.0, systemBrightnessLevel(4095, 255), 1e-9)
        assertEquals(0.0, systemBrightnessLevel(-1, 255), 1e-9)
        assertEquals(1.0, systemBrightnessLevel(10, 0), 1e-9)
    }
}
