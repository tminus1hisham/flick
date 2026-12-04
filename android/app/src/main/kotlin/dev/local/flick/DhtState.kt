package dev.local.flick

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** The DHT routing table kept between launches, so the first torrent doesn't bootstrap from nothing. */
object DhtState {
    /** The file's contents as [parse] reads them. Missing -> null; unreadable or rejected by [parse] -> deleted, null. */
    fun <T : Any> load(file: File, parse: (ByteArray) -> T): T? {
        if (!file.exists()) return null
        return runCatching { parse(file.readBytes()) }.getOrElse { file.delete(); null }
    }

    /** Temp file then rename, so a crash mid-write never leaves a torn file. */
    fun save(file: File, bytes: ByteArray) {
        val tmp = File(file.path + ".tmp")
        runCatching {
            tmp.writeBytes(bytes)
            Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        }.onFailure { tmp.delete() }
    }
}
