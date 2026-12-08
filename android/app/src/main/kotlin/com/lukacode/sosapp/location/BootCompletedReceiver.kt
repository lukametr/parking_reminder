package com.lukacode.sosapp.location

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Re-arms monitoring after reboot / app update when the user had it on. */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        ParkingMonitorService.startFromSystem(context)
    }
}
