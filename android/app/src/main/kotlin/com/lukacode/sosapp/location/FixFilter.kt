package com.lukacode.sosapp.location

/**
 * Rejects location fixes that must never drive lot matching: stale cached
 * fixes (older devices / Play services replay a last-known location when a
 * request starts), mock locations, fixes without a real accuracy, and
 * teleport jumps. Pure Kotlin so it is unit-testable.
 */
class FixFilter {

    enum class Verdict { OK, STALE, MOCK, NO_ACCURACY, JUMP }

    /**
     * @param fixTimeMs fix time on the elapsedRealtime clock, or null when the
     *   provider did not report it (then the fix is timed at [nowMs]).
     */
    data class Raw(
        val lat: Double,
        val lng: Double,
        val accuracyM: Double?,
        val speedMps: Double?,
        val fixTimeMs: Long?,
        val nowMs: Long,
        val isMock: Boolean,
    )

    private var last: Fix? = null
    private var jumpRejects = 0

    var lastVerdict: Verdict = Verdict.OK
        private set

    fun accept(r: Raw): Fix? {
        val v = judge(r)
        lastVerdict = v
        if (v != Verdict.OK) return null
        val timeMs = r.fixTimeMs ?: r.nowMs
        val f = Fix(
            lat = r.lat,
            lng = r.lng,
            accuracyM = r.accuracyM,
            speedMps = r.speedMps?.takeIf { it >= 0.0 && it.isFinite() }
                ?: derivedSpeed(r, timeMs),
            timeMs = timeMs,
        )
        last = f
        jumpRejects = 0
        return f
    }

    /**
     * Many older providers omit speed. Estimate it from the previous accepted
     * fix, discounting half of both accuracy radii so GPS jitter while parked
     * does not read as movement. Null when there is no recent fix to compare.
     */
    private fun derivedSpeed(r: Raw, timeMs: Long): Double? {
        val prev = last ?: return null
        val dtMs = timeMs - prev.timeMs
        if (dtMs <= 0L || dtMs > DERIVE_MAX_GAP_MS) return null
        val d = LotIndex.haversineMeters(prev.lat, prev.lng, r.lat, r.lng)
        val jitter = 0.5 * ((r.accuracyM ?: 0.0) + (prev.accuracyM ?: 0.0))
        return (d - jitter).coerceAtLeast(0.0) / (dtMs / 1000.0)
    }

    fun reset() {
        last = null
        jumpRejects = 0
    }

    private fun judge(r: Raw): Verdict {
        if (r.isMock) return Verdict.MOCK
        val acc = r.accuracyM
        // 0 or missing accuracy is what old/broken providers report; it would
        // otherwise look like a perfect fix.
        if (acc == null || !acc.isFinite() || acc <= 0.0) return Verdict.NO_ACCURACY
        val t = r.fixTimeMs
        if (t != null && r.nowMs - t > MAX_AGE_MS) return Verdict.STALE
        val prev = last ?: return Verdict.OK
        val time = t ?: r.nowMs
        // Replayed or duplicate fix.
        if (time <= prev.timeMs) return Verdict.STALE
        val dt = (time - prev.timeMs) / 1000.0
        val d = LotIndex.haversineMeters(prev.lat, prev.lng, r.lat, r.lng)
        // Both accuracy radii may legitimately explain part of the distance.
        val slack = acc + (prev.accuracyM ?: 0.0)
        if ((d - slack) / dt > MAX_SPEED_MPS) {
            // A real relocation (e.g. the first good GPS fix after a bad one)
            // must not lock the filter forever.
            if (++jumpRejects >= JUMP_RESET_AFTER) {
                last = null
                jumpRejects = 0
                return Verdict.OK
            }
            return Verdict.JUMP
        }
        return Verdict.OK
    }

    companion object {
        const val MAX_AGE_MS = 20_000L
        const val MAX_SPEED_MPS = 70.0
        const val JUMP_RESET_AFTER = 3
        const val DERIVE_MAX_GAP_MS = 15_000L
    }
}
