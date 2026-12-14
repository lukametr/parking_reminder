package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.DetectionConfig as C

/**
 * Decides when the driver has really parked on a paid lot:
 *  1. real driving shortly before (AR IN_VEHICLE or speed ≥ [C.DRIVE_SPEED_MPS]),
 *  2. ≥ [C.DWELL_MS] nearly stopped within [C.MATCH_RADIUS_M] of one lot (cluster-tolerant),
 *  3. then the driver leaves the vehicle: AR IN_VEHICLE exit / ON_FOOT, OR walking
 *     ≥ [C.WALK_AWAY_M] away from the stop at walking speed (always on: AR is late or
 *     silent on many phones), OR the car stays parked on the lot for [C.PARKED_NO_EXIT_MS].
 * Red lights / jams satisfy (1)+(2) but not (3); a later drive-off cancels the stop.
 * Pure logic: no Android types, unit-tested on the JVM.
 */
class StayDetector(
    private val nearestLot: (lat: Double, lng: Double, radiusM: Double) -> ParkingLotPoint?,
) {
    data class Prompt(val lot: ParkingLotPoint, val lat: Double, val lng: Double)

    data class Candidate(
        val lot: ParkingLotPoint,
        val lat: Double,
        val lng: Double,
        val stopStartMs: Long,
        val readyMs: Long,
    )

    private class Dwell(val anchor: ParkingLotPoint, val sinceMs: Long) {
        var lastHitMs = sinceMs
        var sumLat = 0.0
        var sumLng = 0.0
        var n = 0
        var promoted = false
        val hits = LinkedHashMap<String, Pair<ParkingLotPoint, Int>>()

        fun add(f: Fix, lot: ParkingLotPoint?) {
            lastHitMs = f.timeMs
            sumLat += f.lat
            sumLng += f.lng
            n++
            if (lot != null) {
                val prev = hits[lot.id]?.second ?: 0
                hits[lot.id] = lot to prev + 1
            }
        }

        fun bestLot(): ParkingLotPoint = hits.values.maxByOrNull { it.second }?.first ?: anchor
    }

    private var dwell: Dwell? = null
    var candidate: Candidate? = null
        private set
    private var exitSignalMs: Long? = null
    private var lastDrivingMs: Long? = null
    private var onFootSinceMs: Long? = null
    private var walkAwayCount = 0

    /** False when ACTIVITY_RECOGNITION is not granted → GPS walk-away fallback. */
    var arPermitted: Boolean = true

    val isBusy: Boolean get() = dwell != null || candidate != null

    fun reset() {
        dwell = null
        candidate = null
        exitSignalMs = null
        walkAwayCount = 0
    }

    /**
     * @param exitTransition true for an Activity Transition "IN_VEHICLE EXIT" event.
     */
    fun onMotion(motion: Motion, exitTransition: Boolean, nowMs: Long): Prompt? {
        if (exitTransition) {
            lastDrivingMs = nowMs
            exitSignalMs = nowMs
        } else {
            when (motion) {
                Motion.VEHICLE -> {
                    lastDrivingMs = nowMs
                    onFootSinceMs = null
                    exitSignalMs = null
                }
                // Repeated ON_FOOT updates while already walking must not re-arm the exit.
                Motion.FOOT -> if (onFootSinceMs == null) {
                    onFootSinceMs = nowMs
                    exitSignalMs = nowMs
                }
                else -> Unit
            }
        }
        return maybePrompt(nowMs)
    }

    fun onFix(f: Fix): Prompt? {
        val now = f.timeMs
        val acc = f.accuracyM
        if (acc == null || acc > C.STAY_MAX_ACCURACY_M) {
            expireDwell(now)
            return maybePrompt(now)
        }
        val speed = f.speedMps
        if (speed != null && speed >= C.DRIVE_SPEED_MPS) {
            lastDrivingMs = now
            onFootSinceMs = null
            dwell = null
            candidate = null
            exitSignalMs = null
            walkAwayCount = 0
            return null
        }
        if (speed != null && speed >= C.STOP_SPEED_MPS) {
            dwell = null
            return maybePrompt(now)
        }
        checkWalkAway(f)
        val d = dwell
        if (d == null) {
            // Unknown speed cannot prove a stop.
            if (speed == null) return maybePrompt(now)
            val lot = nearestLot(f.lat, f.lng, C.MATCH_RADIUS_M) ?: return maybePrompt(now)
            dwell = Dwell(lot, now).also { it.add(f, lot) }
        } else {
            val lot = nearestLot(f.lat, f.lng, C.MATCH_RADIUS_M)
            val inHold = LotIndex.haversineMeters(f.lat, f.lng, d.anchor.lat, d.anchor.lng) <=
                C.HOLD_RADIUS_M ||
                (lot != null &&
                    LotIndex.haversineMeters(lot.lat, lot.lng, d.anchor.lat, d.anchor.lng) <=
                    C.CLUSTER_RADIUS_M)
            if (inHold) {
                d.add(f, lot)
                // Still parked on the same lot long after the stop: no red light lasts
                // this long, so treat it as parked even without an AR exit event.
                val c = candidate
                if (c != null && c.stopStartMs == d.sinceMs && now - d.sinceMs >= C.PARKED_NO_EXIT_MS) {
                    exitSignalMs = now
                }
            } else {
                expireDwell(now)
            }
        }
        dwell?.let { promoteIfReady(it, now) }
        return maybePrompt(now)
    }

    private fun expireDwell(now: Long) {
        val d = dwell ?: return
        if (now - d.lastHitMs > C.MAX_MISS_MS) dwell = null
    }

    private fun promoteIfReady(d: Dwell, now: Long) {
        if (d.promoted || now - d.sinceMs < C.DWELL_MS) return
        d.promoted = true
        val drove = lastDrivingMs
        if (drove == null || d.sinceMs - drove > C.DRIVING_BEFORE_STOP_MS) return
        candidate = Candidate(
            lot = d.bestLot(),
            lat = d.sumLat / d.n,
            lng = d.sumLng / d.n,
            stopStartMs = d.sinceMs,
            readyMs = now,
        )
        walkAwayCount = 0
    }

    /**
     * GPS "walked away from the car" exit. Runs whether or not AR is granted:
     * the AR exit/ON_FOOT events arrive minutes late or never on many phones,
     * which left 1.1.17 without any stay prompt in the field.
     */
    private fun checkWalkAway(f: Fix) {
        val c = candidate ?: return
        val speed = f.speedMps
        if (speed != null && speed > C.WALK_MAX_SPEED_MPS) {
            walkAwayCount = 0
            return
        }
        val dist = LotIndex.haversineMeters(f.lat, f.lng, c.lat, c.lng)
        if (dist >= C.WALK_AWAY_M) {
            walkAwayCount++
            if (walkAwayCount >= 2) exitSignalMs = f.timeMs
        } else {
            walkAwayCount = 0
        }
    }

    private fun maybePrompt(now: Long): Prompt? {
        val c = candidate ?: return null
        if (now - c.readyMs > C.CANDIDATE_TTL_MS) {
            candidate = null
            return null
        }
        val exit = exitSignalMs ?: return null
        if (exit < c.stopStartMs - C.EXIT_LEAD_MS) return null
        candidate = null
        exitSignalMs = null
        walkAwayCount = 0
        return Prompt(c.lot, c.lat, c.lng)
    }
}
