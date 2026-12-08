package com.lukacode.sosapp.location

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.google.android.gms.location.ActivityRecognitionResult
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionResult
import com.google.android.gms.location.DetectedActivity

/** Activity Recognition updates + transitions → [ParkingMonitorService]. */
class ActivityUpdatesReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!ParkingMonitorService.isWanted(context)) {
            // Monitoring was switched off; make sure nothing keeps waking us up.
            ParkingMonitorService.unregisterActivity(context)
            return
        }
        val events = ArrayList<Pair<Motion, Boolean>>()
        if (ActivityTransitionResult.hasResult(intent)) {
            ActivityTransitionResult.extractResult(intent)?.transitionEvents?.forEach { e ->
                val exit = e.transitionType == ActivityTransition.ACTIVITY_TRANSITION_EXIT
                if (exit) {
                    if (e.activityType == DetectedActivity.IN_VEHICLE) events.add(Motion.VEHICLE to true)
                } else {
                    events.add(motionOf(e.activityType) to false)
                }
            }
        } else if (ActivityRecognitionResult.hasResult(intent)) {
            val probable = ActivityRecognitionResult.extractResult(intent)?.mostProbableActivity
            if (probable != null && probable.confidence >= MIN_CONFIDENCE) {
                val m = motionOf(probable.type)
                if (m != Motion.UNKNOWN) events.add(m to false)
            }
        }
        for ((motion, exit) in events) {
            ParkingMonitorService.startFromSystem(
                context,
                Intent()
                    .setAction(ParkingMonitorService.ACTION_MOTION)
                    .putExtra(ParkingMonitorService.EXTRA_MOTION, motion.name)
                    .putExtra(ParkingMonitorService.EXTRA_EXIT_TRANSITION, exit),
            )
        }
    }

    companion object {
        const val ACTION_TRANSITION = "com.lukacode.sosapp.AR_TRANSITION"
        private const val MIN_CONFIDENCE = 70

        fun motionOf(type: Int): Motion = when (type) {
            DetectedActivity.IN_VEHICLE -> Motion.VEHICLE
            DetectedActivity.ON_FOOT, DetectedActivity.WALKING, DetectedActivity.RUNNING -> Motion.FOOT
            DetectedActivity.STILL -> Motion.STILL
            DetectedActivity.ON_BICYCLE -> Motion.BICYCLE
            else -> Motion.UNKNOWN
        }
    }
}
