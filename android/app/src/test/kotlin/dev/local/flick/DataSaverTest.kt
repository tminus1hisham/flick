package dev.local.flick

import org.junit.Assert.assertEquals
import org.junit.Test

class DataSaverTest {
    @Test fun uploadLimitMeteredIs1024() = assertEquals(1024, torrentUploadLimit(true))
    @Test fun uploadLimitUnmeteredIsUnlimited() = assertEquals(0, torrentUploadLimit(false))
    @Test fun mobileDataDeltaSubtractsBaseline() = assertEquals(450L, mobileDataDelta(300, 400, 250))
    @Test fun mobileDataUnsupportedIsMinusOne() {
        assertEquals(-1L, mobileDataDelta(-1, 5, 0))
        assertEquals(-1L, mobileDataDelta(5, -1, 0))
        assertEquals(-1L, mobileDataDelta(5, 5, -1))
    }
    @Test fun mobileDataNegativeClampsToZero() = assertEquals(0L, mobileDataDelta(10, 10, 100))
}
