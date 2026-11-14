package dev.local.flick

import java.io.ByteArrayInputStream
import org.junit.Assert.*
import org.junit.Test

class BackupFilesTest {
    @Test fun readsUpToTheLimitAndRefusesMore() {
        val bytes = ByteArray(200_000) { (it % 251).toByte() }
        assertArrayEquals(bytes, readBounded(ByteArrayInputStream(bytes), bytes.size))
        assertNull(readBounded(ByteArrayInputStream(bytes), bytes.size - 1))
        assertArrayEquals(ByteArray(0), readBounded(ByteArrayInputStream(ByteArray(0)), 10))
    }
}
