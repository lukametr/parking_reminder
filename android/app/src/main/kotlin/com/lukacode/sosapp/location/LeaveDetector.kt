package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.DetectionConfig as C

/**
 * "Turn parking off" reminder: fires only when the car is driven away —
 * driving evidence (AR IN_VEHICLE and/or sustained speed ≥ [C.DRIVE_SPEED_MPS])
 * AND ≥ 2 good fixes more than [C.EXIT_BUFFER_METERS] from the parked point.
 * Walking away never fires. Driving that starts far from the lot (e.g. a taxi
 * taken [C.DRIVE_START_MAX_M]+ away) does not count as leaving the lot.
 * Pure logic: no Android types, unit-tested on the JVM.
 */
class LeaveDetector(
    private val parkLat: Double,
    private val parkLng: Double,
) {
    private var driving = false
    private var driveStartDistM: Double? = null
    private var fastFixes = 0
    private var farFixes = 0
    private var fired = false
    private val recent = ArrayDeque<Pair<Long, Double>>()

    val isDriving: Boolean get() = driving

    fun onMotion(motion: Motion, exitTransition: Boolean, nowMs: Long) {
        if (exitTransition) {
            stopDriving()
            return
        }
        when (motion) {
            Motion.VEHICLE -> startDriving(nowMs)
            Motion.FOOT -> stopDriving()
            else -> Unit
        }
    }

    /** @return true exactly once, when the leave reminder must be shown. */
    fun onFix(f: Fix): Boolean {
        if (fired) return false
        val acc = f.accuracyM ?: return false
        val dist = LotIndex.haversineMeters(f.lat, f.lng, parkLat, parkLng)
        if (acc <= 100.0) {
            recent.addLast(f.timeMs to dist)
            while (recent.isNotEmpty() && f.timeMs - recent.first().first > C.DRIVE_START_LOOKBACK_MS) {
                recent.removeFirst()
            }
        }
        if (acc > C.LEAVE_MAX_ACCURACY_M) return false
        val speed = f.speedMps
        if (speed != null) {
            if (speed >= C.DRIVE_SPEED_MPS) {
                fastFixes++
                if (fastFixes >= 3) startDriving(f.timeMs)
            } else if (speed < C.WALK_MAX_SPEED_MPS) {
                fastFixes = 0
            }
        }
        if (driving && driveStartDistM == null) driveStartDistM = minRecentDist(f.timeMs)
        val startOk = (driveStartDistM ?: Double.MAX_VALUE) <= C.DRIVE_START_MAX_M
        if (driving && startOk && dist > C.EXIT_BUFFER_METERS) {
            farFixes++
            if (farFixes >= 2) {
                fired = true
                return true
            }
        } else {
            farFixes = 0
        }
        return false
    }

    private fun startDriving(nowMs: Long) {
        if (driving) return
        driving = true
        driveStartDistM = minRecentDist(nowMs)
    }

    private fun stopDriving() {
        driving = false
        driveStartDistM = null
        fastFixes = 0
        farFixes = 0
    }

    private fun minRecentDist(nowMs: Long): Double? =
        recent.filter { nowMs - it.first <= C.DRIVE_START_LOOKBACK_MS }.minOfOrNull { it.second }
}
