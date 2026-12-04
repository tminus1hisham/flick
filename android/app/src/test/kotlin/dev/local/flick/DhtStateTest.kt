package dev.local.flick

import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DhtStateTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun savesAtomicallyAndLoadsBack() {
        val f = File(tmp.root, "torrent-dht.dat")
        DhtState.save(f, byteArrayOf(1, 2, 3))
        DhtState.save(f, byteArrayOf(4, 5)) // replaces
        assertArrayEquals(byteArrayOf(4, 5), DhtState.load(f) { it })
        assertFalse(File(f.path + ".tmp").exists())
    }

    @Test fun missingFileIsNull() {
        assertNull(DhtState.load(File(tmp.root, "none.dat")) { it })
    }

    @Test fun corruptFileIsDeletedAndNull() {
        val f = tmp.newFile("bad.dat").also { it.writeBytes(byteArrayOf(9)) }
        assertNull(DhtState.load(f) { throw IllegalArgumentException("bdecode") })
        assertFalse(f.exists())
    }
}
