package com.lukacode.sosapp.location

/**
 * Adaptive GPS: FAST (high accuracy, few seconds) while moving or while a stop is
 * being evaluated; SPARSE (still GPS, ~10 s: balanced/network fixes carry no speed and are too coarse to notice driving off) after the phone has
 * been still for [STILL_TO_SPARSE_MS]. Any motion evidence returns to FAST at once.
 * Pure logic: no Android types, unit-tested on the JVM.
 */
class GpsModePolicy {
    enum class Mode { FAST, SPARSE }

    var mode: Mode = Mode.FAST
        private set
    private var stillSinceMs: Long? = null
    private var anchorLat = 0.0
    private var anchorLng = 0.0
    private var hasAnchor = false

    fun onMotion(motion: Motion, nowMs: Long): Mode {
        if (motion == Motion.STILL) {
            if (stillSinceMs == null) stillSinceMs = nowMs
            evaluate(nowMs)
        } else if (motion != Motion.UNKNOWN) {
            goFast()
        }
        return mode
    }

    /** @param busy true while a dwell / exit wait / leave check needs dense fixes. */
    fun onFix(f: Fix, busy: Boolean): Mode {
        if (busy) {
            goFast()
            return mode
        }
        val speed = f.speedMps
        if (speed != null && speed >= MOVING_SPEED_MPS) {
            goFast()
            return mode
        }
        val acc = f.accuracyM
        if (acc != null && acc <= ANCHOR_MAX_ACCURACY_M) {
            if (!hasAnchor) {
                setAnchor(f)
                if (stillSinceMs == null) stillSinceMs = f.timeMs
            } else if (LotIndex.haversineMeters(f.lat, f.lng, anchorLat, anchorLng) > MOVE_M) {
                goFast()
                setAnchor(f)
                stillSinceMs = f.timeMs
                return mode
            } else if (stillSinceMs == null) {
                stillSinceMs = f.timeMs
            }
        }
        evaluate(f.timeMs)
        return mode
    }

    private fun evaluate(nowMs: Long) {
        val since = stillSinceMs ?: return
        if (nowMs - since >= STILL_TO_SPARSE_MS) mode = Mode.SPARSE
    }

    private fun goFast() {
        mode = Mode.FAST
        stillSinceMs = null
        hasAnchor = false
    }

    private fun setAnchor(f: Fix) {
        anchorLat = f.lat
        anchorLng = f.lng
        hasAnchor = true
    }

    companion object {
        const val FAST_INTERVAL_MS = 3_000L
        const val FAST_MIN_INTERVAL_MS = 2_000L
        const val SPARSE_INTERVAL_MS = 10_000L
        const val SPARSE_MIN_INTERVAL_MS = 5_000L
        const val STILL_TO_SPARSE_MS = 2 * 60_000L
        const val MOVING_SPEED_MPS = 1.0
        const val MOVE_M = 40.0
        const val ANCHOR_MAX_ACCURACY_M = 50.0
    }
}
