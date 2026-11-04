package dev.local.flick

/** Called under the bridge lock; identity checks reject work from removed slots. */
internal class LiveMediaSessions<T : AutoCloseable> : AutoCloseable {
    class Slot<T : AutoCloseable> {
        val media = LiveMediaSession<T>()
        var generation = 0
    }
    private val slots = mutableMapOf<String, Slot<T>>()
    fun existing(id: String): Slot<T> = checkNotNull(slots[id]) { "Live selection expired" }
    fun get(id: String): Slot<T> = slots[id] ?: run {
        require(id.length in 1..80 && id.all { it.isLetterOrDigit() || it == '-' })
        check(slots.size < 6) { "At most six live sessions are supported" }
        Slot<T>().also { slots[id] = it }
    }
    fun current(id: String, slot: Slot<T>, generation: Int) = slots[id] === slot && slot.generation == generation
    fun cancel(id: String) { slots[id]?.let { it.generation++; it.media.cancel() } }
    fun stop(id: String) { slots.remove(id)?.media?.close() }
    override fun close() { slots.values.forEach { it.media.close() }; slots.clear() }
}

/** A checked replacement remains separate until the player confirms it still wants the switch. */
internal class LiveMediaSession<T : AutoCloseable> : AutoCloseable {
    private var active: T? = null
    private var pending: T? = null
    private var pendingKey: String? = null

    fun stage(key: String, candidate: T?) {
        cancel()
        pendingKey = key
        pending = candidate
    }

    fun commit(key: String) {
        check(pendingKey == key) { "Live selection expired" }
        active?.close()
        active = pending
        pending = null
        pendingKey = null
    }

    fun cancel() {
        pending?.close()
        pending = null
        pendingKey = null
    }

    override fun close() {
        cancel()
        active?.close()
        active = null
    }
}
