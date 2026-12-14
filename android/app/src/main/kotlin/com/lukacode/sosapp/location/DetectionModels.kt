package com.lukacode.sosapp.location

/** Coarse motion state from Activity Recognition (updates or transitions). */
enum class Motion { VEHICLE, FOOT, STILL, BICYCLE, UNKNOWN }

/**
 * One location sample, already converted from [android.location.Location].
 * [accuracyM] / [speedMps] are null when the provider did not report them —
 * null speed means "unknown", never "stopped".
 * [timeMs] is monotonic (elapsedRealtime) so wall-clock changes cannot skew timers.
 */
data class Fix(
    val lat: Double,
    val lng: Double,
    val accuracyM: Double?,
    val speedMps: Double?,
    val timeMs: Long,
)

object DetectionConfig {
    /** Stay match: nearest lot only, inside this radius (DECISIONS: 5–8 m). */
    const val MATCH_RADIUS_M = 8.0
    /** Once a dwell started, fixes this close to the anchor lot keep it alive. */
    const val HOLD_RADIUS_M = 12.0
    /** Neighbouring lots this close to the anchor count as the same stop. */
    const val CLUSTER_RADIUS_M = 15.0
    /** Fixes worse than this cannot start / extend a stay dwell. */
    const val STAY_MAX_ACCURACY_M = 30.0
    /** Fixes worse than this are ignored by leave detection. */
    const val LEAVE_MAX_ACCURACY_M = 50.0
    const val STOP_SPEED_MPS = 2.8
    /** Sustained speed above this is treated as driving (≈18 km/h). */
    const val DRIVE_SPEED_MPS = 5.0
    const val DWELL_MS = 10_000L
    /** Short GPS dropouts inside a dwell are tolerated for this long. */
    const val MAX_MISS_MS = 6_000L
    /** A completed stop waits this long for the "left the vehicle" signal. */
    const val CANDIDATE_TTL_MS = 15 * 60_000L
    /** Exit signal may arrive slightly before the GPS stop settles. */
    const val EXIT_LEAD_MS = 30_000L
    /** The stop must follow real driving (AR vehicle or speed) within this window. */
    const val DRIVING_BEFORE_STOP_MS = 10 * 60_000L
    /** Parked on the same lot this long counts as parked even with no AR exit event. */
    const val PARKED_NO_EXIT_MS = 2 * 60_000L
    /** GPS "walked away from the car" exit (always on, AR or not). */
    const val WALK_AWAY_M = 25.0
    const val WALK_MAX_SPEED_MPS = 2.5
    const val EXIT_BUFFER_METERS = 200.0
    /** Driving must begin this close to the parked point to count as leaving the lot. */
    const val DRIVE_START_MAX_M = 300.0
    const val DRIVE_START_LOOKBACK_MS = 5 * 60_000L
}
