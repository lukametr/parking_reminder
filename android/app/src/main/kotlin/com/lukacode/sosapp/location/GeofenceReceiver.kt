package com.lukacode.sosapp.location

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Kept only so geofences registered by builds ≤ 1.1.16 resolve to a no-op until
 * [ParkingMonitorService] removes them; lot geofences are no longer used.
 */
class GeofenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Unit
}
