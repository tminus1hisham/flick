package dev.local.flick

internal fun torrentRecoveryAllowed(streaming: Boolean, paused: Boolean, networkWaiting: Boolean,
    playbackWaiting: Boolean, done: Boolean, failed: Boolean): Boolean =
    !done && !failed && (streaming || (!paused && !networkWaiting && !playbackWaiting))

/** Connectivity callbacks repeat; only a newly usable default network needs new sockets. */
internal class NetworkRecovery {
    private var initialized = false
    private var usable: String? = null

    fun changed(network: String?, online: Boolean): Boolean {
        val next = network.takeIf { online }
        val recover = initialized && next != null && next != usable
        initialized = true
        usable = next
        return recover
    }
}
