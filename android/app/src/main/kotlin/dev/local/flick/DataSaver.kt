package dev.local.flick

import android.net.TrafficStats

/** libtorrent's `upload_rate_limit` in bytes/s. 0 means unlimited there, so only metered gets a cap. */
internal fun torrentUploadLimit(metered: Boolean): Int = if (metered) 1024 else 0

/**
 * Mobile bytes used since [baseline] (the same sum taken at attach). -1 when the device cannot count
 * ([TrafficStats.UNSUPPORTED] in any input); never negative otherwise, as the counters can reset.
 */
internal fun mobileDataDelta(rx: Long, tx: Long, baseline: Long): Long {
    val unsupported = TrafficStats.UNSUPPORTED.toLong()
    if (rx == unsupported || tx == unsupported || baseline == unsupported) return -1
    return maxOf(0L, rx + tx - baseline)
}
