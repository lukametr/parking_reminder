package com.lukacode.sosapp

import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import android.webkit.WebSettings
import androidx.core.location.LocationManagerCompat
import kotlin.system.exitProcess
import com.lukacode.sosapp.location.MonitorBridge
import com.lukacode.sosapp.location.ParkingMonitorService
import com.lukacode.sosapp.location.ParkingNotifier
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val minimizeChannel = "com.lukacode.sosapp/minimize"
    private val monitorChannel = "com.lukacode.sosapp/monitor"
    private val eventsChannel = "com.lukacode.sosapp/monitor_events"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ParkingNotifier.ensureChannels(this)
        maybeUnlockForPrompt(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        maybeUnlockForPrompt(intent)
    }

    override fun onResume() {
        super.onResume()
        ParkingMonitorService.appInForeground = true
        maybeRestartMonitorIfWanted()
    }

    override fun onPause() {
        ParkingMonitorService.appInForeground = false
        super.onPause()
    }

    override fun onStop() {
        // Only an alert may show over the keyguard; never the normal UI (banner ad).
        showOverLockScreen(false)
        super.onStop()
    }

    /** Android 8.0 has no setShowWhenLocked: without the window flags FSI leaves the screen dark. */
    private fun showOverLockScreen(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    /** After a blocked background FGS start, opening the UI is the allowed window. */
    private fun maybeRestartMonitorIfWanted() {
        val resume = intent?.getBooleanExtra(ParkingNotifier.EXTRA_RESUME_MONITOR, false) == true
        if (resume) {
            intent?.removeExtra(ParkingNotifier.EXTRA_RESUME_MONITOR)
        }
        if ((ParkingMonitorService.isWanted(this) || resume) && !ParkingMonitorService.isRunning) {
            ParkingMonitorService.start(this)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, minimizeChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveTaskToBack" -> {
                        moveTaskToBack(false)
                        result.success(null)
                    }
                    "getSDKVersion" -> result.success(Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, monitorChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncLots" -> {
                        val json = call.arguments as? String ?: "[]"
                        ParkingMonitorService.saveLotsAsync(this, json)
                        result.success(null)
                    }
                    "start" -> {
                        ParkingMonitorService.start(this)
                        result.success(null)
                    }
                    "stop" -> {
                        ParkingMonitorService.stop(this)
                        result.success(null)
                    }
                    "shutdownAndExit" -> {
                        ParkingMonitorService.shutdown(this)
                        result.success(null)
                        finishAndRemoveTask()
                        Process.killProcess(Process.myPid())
                        exitProcess(0)
                    }
                    "hasAlwaysLocation" -> result.success(
                        ParkingMonitorService.hasFine(this) &&
                            ParkingMonitorService.hasBackground(this),
                    )
                    "openLocationSettings" -> {
                        openAppDetails()
                        result.success(null)
                    }
                    "alertDeliveryStatus", "monitorHealth" -> result.success(monitorHealth())
                    "openFullScreenIntentSettings" -> {
                        openFullScreenIntentSettings()
                        result.success(null)
                    }
                    "openBatteryOptimizationSettings" -> {
                        openBatteryOptimizationSettings()
                        result.success(null)
                    }
                    "openBatterySaverSettings" -> {
                        openFirst(
                            Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS),
                            Intent(Intent.ACTION_POWER_USAGE_SUMMARY),
                        )
                        result.success(null)
                    }
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "openOemPowerSettings" -> {
                        result.success(openOemPowerSettings())
                    }
                    "ensureAlertChannels" -> {
                        ParkingNotifier.ensureChannels(this)
                        result.success(ParkingNotifier.CHANNEL_ALERTS)
                    }
                    "getSession" -> result.success(ParkingMonitorService.getSession(this))
                    "setSession" -> {
                        val args = call.arguments as? Map<*, *>
                        val lot = args?.get("lot") as? String
                        val lat = (args?.get("lat") as? Number)?.toDouble()
                        val lng = (args?.get("lng") as? Number)?.toDouble()
                        if (lot.isNullOrBlank() || lat == null || lng == null) {
                            result.error("bad_args", "lot/lat/lng required", null)
                        } else {
                            ParkingMonitorService.setSession(this, lot, lat, lng)
                            result.success(null)
                        }
                    }
                    "clearSession" -> {
                        ParkingMonitorService.clearSession(this)
                        result.success(null)
                    }
                    "declinePrompt" -> {
                        val args = call.arguments as? Map<*, *>
                        val lots = args?.get("lots") as? String ?: ""
                        val lat = (args?.get("lat") as? Number)?.toDouble() ?: 0.0
                        val lng = (args?.get("lng") as? Number)?.toDouble() ?: 0.0
                        ParkingMonitorService.decline(this, lots, lat, lng)
                        result.success(null)
                    }
                    "consumePendingPrompt" -> {
                        intent?.removeExtra("lots")
                        intent?.removeExtra("show_prompt")
                        result.success(ParkingMonitorService.consumePendingPrompt(this))
                    }
                    "drainPromptCount" -> result.success(ParkingMonitorService.drainPromptCount(this))
                    "warmUpWebView" -> result.success(warmUpWebView())
                    "unlockDevice" -> unlockDevice(result)
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    MonitorBridge.sink = events
                }

                override fun onCancel(arguments: Any?) {
                    MonitorBridge.sink = null
                }
            })
    }

    /**
     * Initializes WebView on the main thread before the Mobile Ads SDK touches it.
     * Old WebView builds (e.g. Chromium 69 on Android 8) initialize only on the UI
     * thread: when MobileAds.initialize does it from a worker thread while
     * BannerAd.load waits on the SDK lock on the UI thread, the app deadlocks
     * (white screen / ANR). False when WebView is missing or disabled; ads are
     * then skipped.
     */
    private fun warmUpWebView(): Boolean = try {
        WebSettings.getDefaultUserAgent(this)
        true
    } catch (e: Throwable) {
        Log.w("MainActivity", "WebView unavailable, ads disabled", e)
        false
    }

    private fun monitorHealth(): Map<String, Any?> {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val locationPowerSaveMode =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) pm.locationPowerSaveMode else 0
        return mapOf(
            "notificationsAllowed" to ParkingNotifier.notificationsAllowed(this),
            "canUseFullScreenIntent" to ParkingNotifier.canUseFullScreenIntent(this),
            "ignoringBatteryOptimizations" to ParkingNotifier.isIgnoringBatteryOptimizations(this),
            "screenInteractive" to ParkingNotifier.isScreenInteractive(this),
            "keyguardLocked" to ParkingNotifier.isKeyguardLocked(this),
            "alertChannelId" to ParkingNotifier.CHANNEL_ALERTS,
            "fgsRunning" to ParkingMonitorService.isRunning,
            "monitorWanted" to ParkingMonitorService.isWanted(this),
            "fineLocation" to ParkingMonitorService.hasFine(this),
            "backgroundLocation" to ParkingMonitorService.hasBackground(this),
            "activityRecognition" to ParkingMonitorService.hasActivityRecognition(this),
            "locationEnabled" to LocationManagerCompat.isLocationEnabled(lm),
            "powerSaveMode" to pm.isPowerSaveMode,
            // PowerManager.LOCATION_MODE_*: 0 no change, 1 GPS off screen-off, 2 all off
            // screen-off, 3 foreground only, 4 throttled screen-off.
            "locationPowerSaveMode" to locationPowerSaveMode,
            "manufacturer" to Build.MANUFACTURER.lowercase(),
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun maybeUnlockForPrompt(intent: Intent?) {
        if (intent == null) return
        val prompt = intent.getBooleanExtra("show_prompt", false) ||
            intent.getBooleanExtra("leave_lot", false)
        if (!prompt) return
        intent.removeExtra("leave_lot")
        showOverLockScreen(true)
        // Ask the keyguard to dismiss so the stay overlay is usable after FSI wake.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val kg = getSystemService(KeyguardManager::class.java)
                kg?.requestDismissKeyguard(this, null)
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Shows the PIN / fingerprint bouncer when the prompt is on top of the lock screen.
     * Another app started from a show-when-locked activity opens behind the keyguard,
     * so MSDA must be launched only after this reports true.
     */
    private fun unlockDevice(result: MethodChannel.Result) {
        val kg = getSystemService(KeyguardManager::class.java)
        if (kg == null || !kg.isKeyguardLocked || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(true)
            return
        }
        var answered = false
        fun answer(unlocked: Boolean) {
            if (answered) return
            answered = true
            result.success(unlocked)
        }
        try {
            kg.requestDismissKeyguard(
                this,
                object : KeyguardManager.KeyguardDismissCallback() {
                    override fun onDismissSucceeded() = answer(true)
                    override fun onDismissCancelled() = answer(false)
                    override fun onDismissError() = answer(false)
                },
            )
        } catch (e: Exception) {
            Log.w("MainActivity", "requestDismissKeyguard failed", e)
            answer(false)
        }
    }

    private fun openAppDetails() {
        startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
        )
    }

    /** Starts the first intent that resolves; app details as the last resort. */
    private fun openFirst(vararg intents: Intent): Boolean {
        for (i in intents) {
            try {
                startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: Exception) {
            }
        }
        try {
            openAppDetails()
        } catch (_: Exception) {
        }
        return false
    }

    private fun openNotificationSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            openFirst(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
            )
        } else {
            openAppDetails()
        }
    }

    private fun openFullScreenIntentSettings() {
        if (Build.VERSION.SDK_INT >= 34) {
            openFirst(
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT)
                    .setData(Uri.parse("package:$packageName")),
            )
        } else {
            openAppDetails()
        }
    }

    private fun openBatteryOptimizationSettings() {
        openFirst(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                .setData(Uri.parse("package:$packageName")),
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
        )
    }

    /**
     * OEM background-kill managers (MIUI autostart, EMUI/Honor launch manager,
     * ColorOS/Vivo startup, Samsung battery). Component names vary per firmware.
     * @return true when an OEM screen opened (false → app details shown instead).
     */
    private fun openOemPowerSettings(): Boolean {
        val m = Build.MANUFACTURER.lowercase()
        val candidates = when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") -> listOf(
                ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                ),
                ComponentName(
                    "com.miui.powerkeeper",
                    "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                ),
            )
            m.contains("huawei") -> listOf(
                ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
                ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.optimize.process.ProtectActivity",
                ),
            )
            m.contains("honor") -> listOf(
                ComponentName(
                    "com.hihonor.systemmanager",
                    "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
                ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
            )
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") -> listOf(
                ComponentName(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.permission.startup.StartupAppListActivity",
                ),
                ComponentName(
                    "com.oplus.battery",
                    "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity",
                ),
            )
            m.contains("vivo") || m.contains("iqoo") -> listOf(
                ComponentName(
                    "com.vivo.permissionmanager",
                    "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
                ),
                ComponentName(
                    "com.iqoo.secure",
                    "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
                ),
            )
            m.contains("samsung") -> listOf(
                ComponentName(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.battery.ui.BatteryActivity",
                ),
                ComponentName(
                    "com.samsung.android.sm_cn",
                    "com.samsung.android.sm.ui.battery.BatteryActivity",
                ),
            )
            else -> emptyList()
        }
        return openFirst(*candidates.map { Intent().setComponent(it) }.toTypedArray())
    }
}
