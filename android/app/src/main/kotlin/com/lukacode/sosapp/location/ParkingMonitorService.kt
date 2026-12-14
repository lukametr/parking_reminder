package com.lukacode.sosapp.location

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.ForegroundServiceStartNotAllowedException
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionRequest
import com.google.android.gms.location.DetectedActivity
import com.google.android.gms.location.Granularity
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * Fused Location + Activity Recognition foreground service.
 * Stay prompt: [StayDetector] (drive → 10 s stop on lot → leave vehicle).
 * Leave reminder: [LeaveDetector] (drive away > 200 m). GPS cadence: [GpsModePolicy].
 */
class ParkingMonitorService : Service() {
    private val fused by lazy { LocationServices.getFusedLocationProviderClient(this) }
    private val activityClient by lazy { ActivityRecognition.getClient(this) }

    private var index: LotIndex = LotIndex(emptyList())
    private val stay = StayDetector { lat, lng, r -> index.nearby(lat, lng, r).firstOrNull() }
    private var leave: LeaveDetector? = null
    private val gps = GpsModePolicy()
    private val fixFilter = FixFilter()
    private var appliedMode: GpsModePolicy.Mode? = null
    private var lastModeChangeMs = 0L
    private val promptPolicy by lazy { LotPromptPolicy(PrefsStore(prefs())) }
    private val handler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var promoted = false
    private var initialized = false

    private val locationCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            for (loc in result.locations) onLocation(loc)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        instance = this
        // Promote within the FGS start window BEFORE any I/O or Play Services work.
        ParkingNotifier.ensureChannels(this)
        if (!startAsForeground()) {
            isRunning = false
            instance = null
            ParkingNotifier.showResumeMonitoring(applicationContext)
            stopSelf()
            return
        }
        promoted = true
        ensureInitialized()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                teardownAndStopForeground()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_RELOAD_LOTS -> reloadLots()
            ACTION_MOTION -> {
                val motion = intent.getStringExtra(EXTRA_MOTION)
                    ?.let { runCatching { Motion.valueOf(it) }.getOrNull() }
                if (motion != null) {
                    onMotionEvent(motion, intent.getBooleanExtra(EXTRA_EXIT_TRANSITION, false))
                }
            }
        }
        if (!promoted) {
            ParkingNotifier.ensureChannels(this)
            if (!startAsForeground()) {
                isRunning = false
                instance = null
                ParkingNotifier.showResumeMonitoring(applicationContext)
                stopSelf()
                return START_NOT_STICKY
            }
            promoted = true
            ensureInitialized()
        } else if (!startAsForeground()) {
            Log.w(TAG, "startForeground refresh denied; continuing with existing FGS state")
        }
        return START_STICKY
    }

    override fun onDestroy() {
        teardownAndStopForeground()
        isRunning = false
        if (instance === this) instance = null
        promoted = false
        initialized = false
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun ensureInitialized() {
        if (initialized) return
        initialized = true
        reloadSession()
        ioExecutor.execute {
            val lots = LotStore.load(this)
            handler.post {
                index = LotIndex(lots)
                Log.i(TAG, "initialized lots=${index.size} fine=${hasFine(this)}")
                startActivityUpdates()
                removeLegacyGeofences()
                appliedMode = null
                applyMode(GpsModePolicy.Mode.FAST)
            }
        }
    }

    fun reloadLots() {
        ioExecutor.execute {
            val lots = LotStore.load(this)
            handler.post {
                if (lots.isNotEmpty() || index.size == 0) index = LotIndex(lots)
                Log.i(TAG, "reload lots n=${index.size}")
            }
        }
    }

    fun reloadSession() {
        val p = prefs()
        val lot = p.getString(PREF_ACTIVE_LOT, null)
        val lat = p.getString(PREF_PARK_LAT, null)?.toDoubleOrNull()
        val lng = p.getString(PREF_PARK_LNG, null)?.toDoubleOrNull()
        leave = if (lot != null && lat != null && lng != null) LeaveDetector(lat, lng) else null
        if (leave != null) stay.reset()
    }

    private fun teardownAndStopForeground() {
        try {
            fused.removeLocationUpdates(locationCallback)
        } catch (_: Exception) {
        }
        unregisterActivity(this)
        appliedMode = null
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
        try {
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                .cancel(ParkingNotifier.MONITOR_ID)
        } catch (_: Exception) {
        }
    }

    /**
     * @return true if the service is now in the foreground (or already was).
     * Never throws [ForegroundServiceStartNotAllowedException] out of process.
     */
    private fun startAsForeground(): Boolean {
        val n = ParkingNotifier.monitorNotification(
            this,
            "აპი ამოწმებს თბილისის ფასიან პარკირების ლოტებს",
        )
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    ParkingNotifier.MONITOR_ID,
                    n,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                )
            } else {
                startForeground(ParkingNotifier.MONITOR_ID, n)
            }
            true
        } catch (e: Exception) {
            Log.e(TAG, "startForeground failed (notAllowed=${isStartNotAllowed(e)})", e)
            recordNonFatal(e)
            false
        }
    }

    private fun applyMode(mode: GpsModePolicy.Mode) {
        if (!hasFine(this)) {
            Log.w(TAG, "no ACCESS_FINE_LOCATION — cannot request GPS")
            return
        }
        if (mode == appliedMode) return
        val now = SystemClock.elapsedRealtime()
        if (mode == GpsModePolicy.Mode.SPARSE && now - lastModeChangeMs < 30_000L) return
        val request = if (mode == GpsModePolicy.Mode.FAST) {
            LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, GpsModePolicy.FAST_INTERVAL_MS)
                .setMinUpdateIntervalMillis(GpsModePolicy.FAST_MIN_INTERVAL_MS)
        } else {
            LocationRequest.Builder(
                Priority.PRIORITY_HIGH_ACCURACY,
                GpsModePolicy.SPARSE_INTERVAL_MS,
            ).setMinUpdateIntervalMillis(GpsModePolicy.SPARSE_MIN_INTERVAL_MS)
        }.setMinUpdateDistanceMeters(0f)
            .setWaitForAccurateLocation(false)
            .setGranularity(Granularity.GRANULARITY_FINE)
            .build()
        try {
            // Re-requesting with the same callback replaces the request without a gap.
            fused.requestLocationUpdates(request, locationCallback, mainLooper)
            appliedMode = mode
            lastModeChangeMs = now
            Log.i(TAG, "gps mode=$mode")
        } catch (e: SecurityException) {
            Log.e(TAG, "requestLocationUpdates denied", e)
        }
    }

    private fun toRaw(loc: Location): FixFilter.Raw {
        val nanos = loc.elapsedRealtimeNanos
        @Suppress("DEPRECATION")
        val mock = if (Build.VERSION.SDK_INT >= 31) loc.isMock else loc.isFromMockProvider
        return FixFilter.Raw(
            lat = loc.latitude,
            lng = loc.longitude,
            accuracyM = if (loc.hasAccuracy()) loc.accuracy.toDouble() else null,
            speedMps = if (loc.hasSpeed()) loc.speed.toDouble() else null,
            // Some old providers report 0; then only the receipt time is known.
            fixTimeMs = if (nanos > 0L) nanos / 1_000_000L else null,
            nowMs = SystemClock.elapsedRealtime(),
            isMock = mock,
        )
    }

    private fun onLocation(loc: Location) {
        val fix = fixFilter.accept(toRaw(loc))
        if (fix == null) {
            Log.i(
                TAG,
                "fix rejected ${fixFilter.lastVerdict} provider=${loc.provider} " +
                    "acc=${if (loc.hasAccuracy()) loc.accuracy else -1f}",
            )
            return
        }
        val acc = fix.accuracyM
        if (acc != null && acc <= DetectionConfig.STAY_MAX_ACCURACY_M) {
            val near = index.nearby(fix.lat, fix.lng, DetectionConfig.MATCH_RADIUS_M)
                .map { it.lotNumber }
            promptPolicy.noteFix(near, fix.lat, fix.lng)
        }
        val l = leave
        if (l != null && l.onFix(fix)) onLeft()
        stay.onFix(fix)?.let { handleStayDuringSession(it) }
        applyMode(gps.onFix(fix, busy = stay.isBusy || leave?.isDriving == true))
        Log.i(
            TAG,
            "fix acc=${acc?.let { "%.0f".format(it) }} speed=${fix.speedMps?.let { "%.1f".format(it) }} " +
                "cand=${stay.candidate?.lot?.lotNumber} session=${leave != null} " +
                "mode=$appliedMode index=${index.size}",
        )
    }

    fun onMotionEvent(motion: Motion, exitTransition: Boolean) {
        val now = SystemClock.elapsedRealtime()
        stay.arPermitted = hasActivityRecognition(this)
        Log.i(TAG, "motion=$motion exit=$exitTransition")
        leave?.onMotion(motion, exitTransition, now)
        stay.onMotion(motion, exitTransition, now)?.let { handleStayDuringSession(it) }
        applyMode(gps.onMotion(motion, now))
    }

    /**
     * Stay detection keeps running during a session. A new stop on a lot far from the
     * session's parked point proves the car was driven away, even if the leave detector
     * missed it (no AR, GPS gaps): close the old session with its reminder, then prompt.
     * A stop near the session's own lot is the same parking and is ignored.
     */
    private fun handleStayDuringSession(p: StayDetector.Prompt) {
        if (leave == null) {
            handlePrompt(p)
            return
        }
        val parkLat = prefs().getString(PREF_PARK_LAT, null)?.toDoubleOrNull()
        val parkLng = prefs().getString(PREF_PARK_LNG, null)?.toDoubleOrNull()
        val far = parkLat == null || parkLng == null ||
            LotIndex.haversineMeters(p.lat, p.lng, parkLat, parkLng) > DetectionConfig.EXIT_BUFFER_METERS
        if (!far) return
        Log.i(TAG, "new stop far from session — closing stale session")
        onLeft()
        handlePrompt(p)
    }

    private fun handlePrompt(p: StayDetector.Prompt) {
        val lots = listOf(p.lot.lotNumber)
        if (!promptPolicy.canPrompt(lots)) {
            Log.i(TAG, "prompt suppressed cooldown/same-lot lots=$lots")
            return
        }
        promptPolicy.notePrompted(lots, p.lat, p.lng)
        val joined = lots.joinToString(" ან ")
        val p0 = prefs()
        p0.edit()
            .putString(
                LotPromptPolicy.PREF_PENDING_PROMPT,
                JSONObject()
                    .put("lots", joined)
                    .put("lat", p.lat)
                    .put("lng", p.lng)
                    .put("ts", System.currentTimeMillis())
                    .toString(),
            )
            .putInt(PREF_PROMPT_COUNT, p0.getInt(PREF_PROMPT_COUNT, 0) + 1)
            .apply()
        Log.i(TAG, "PROMPT lots=$joined")
        MonitorBridge.emit(
            JSONObject()
                .put("type", "prompt")
                .put("lots", JSONArray(lots))
                .put("lat", p.lat)
                .put("lng", p.lng),
        )
        ParkingNotifier.showStayPrompt(
            this,
            "ფასიანი პარკირების ლოტი",
            "ლოტი $joined — გსურთ დარჩეთ და ოფიციალურ აპში ჩართოთ პარკირება?",
            joined,
        )
    }

    private fun onLeft() {
        val lot = prefs().getString(PREF_ACTIVE_LOT, null) ?: return
        ParkingNotifier.showLeaveAlert(
            this,
            "დატოვეთ პარკირების ლოტი",
            "$lot — გამორთეთ პარკირება ოფიციალურ აპში (MSDA / ge.msda.parking).",
        )
        clearSessionPrefs(this)
        leave = null
        stay.reset()
        Log.i(TAG, "LEFT lot=$lot")
        MonitorBridge.emit(
            JSONObject()
                .put("type", "left")
                .put("lots", JSONArray(listOf(lot))),
        )
    }

    private fun startActivityUpdates() {
        stay.arPermitted = hasActivityRecognition(this)
        if (!stay.arPermitted) return
        try {
            val transitions = listOf(
                DetectedActivity.IN_VEHICLE to ActivityTransition.ACTIVITY_TRANSITION_ENTER,
                DetectedActivity.IN_VEHICLE to ActivityTransition.ACTIVITY_TRANSITION_EXIT,
                DetectedActivity.ON_FOOT to ActivityTransition.ACTIVITY_TRANSITION_ENTER,
                DetectedActivity.WALKING to ActivityTransition.ACTIVITY_TRANSITION_ENTER,
                DetectedActivity.STILL to ActivityTransition.ACTIVITY_TRANSITION_ENTER,
            ).map { (type, kind) ->
                ActivityTransition.Builder()
                    .setActivityType(type)
                    .setActivityTransition(kind)
                    .build()
            }
            activityClient.requestActivityTransitionUpdates(
                ActivityTransitionRequest(transitions),
                transitionPendingIntent(this),
            )
            activityClient.requestActivityUpdates(AR_UPDATE_INTERVAL_MS, activityPendingIntent(this))
        } catch (e: SecurityException) {
            Log.w(TAG, "activity recognition denied", e)
        }
    }

    /** Geofences were removed in favour of AR transitions; drop ones left by old builds. */
    private fun removeLegacyGeofences() {
        try {
            val pi = PendingIntent.getBroadcast(
                this,
                REQ_GEOFENCE,
                Intent(this, GeofenceReceiver::class.java),
                PendingIntent.FLAG_NO_CREATE or immutableFlag(),
            ) ?: return
            LocationServices.getGeofencingClient(this).removeGeofences(pi)
            pi.cancel()
        } catch (_: Exception) {
        }
    }

    private fun prefs() = getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    companion object {
        const val ACTION_STOP = "com.lukacode.sosapp.STOP"
        const val ACTION_MOTION = "com.lukacode.sosapp.MOTION"
        const val ACTION_RELOAD_LOTS = "com.lukacode.sosapp.RELOAD_LOTS"
        const val EXTRA_MOTION = "motion"
        const val EXTRA_EXIT_TRANSITION = "exit_transition"
        @Volatile
        var appInForeground = false
        @Volatile
        var isRunning = false
        @Volatile
        var instance: ParkingMonitorService? = null
        private const val TAG = "ParkingMon"
        const val STOP_SPEED_MPS = DetectionConfig.STOP_SPEED_MPS
        const val MATCH_RADIUS_M = DetectionConfig.MATCH_RADIUS_M
        const val EXIT_BUFFER_METERS = 200.0
        const val PREFS = "parking_monitor"
        const val PREF_WANTED = "monitor_wanted"
        const val PREF_ACTIVE_LOT = "active_lot"
        const val PREF_PARK_LAT = "park_lat"
        const val PREF_PARK_LNG = "park_lng"
        const val PREF_LEFT_NOTIFIED = "left_notified"
        const val PREF_PROMPT_COUNT = "prompt_count_unreported"
        private const val AR_UPDATE_INTERVAL_MS = 30_000L
        private const val REQ_ACTIVITY = 21
        private const val REQ_GEOFENCE = 22
        private const val REQ_TRANSITION = 23

        private val main = Handler(Looper.getMainLooper())

        private fun prefs(context: Context) =
            context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun isWanted(context: Context): Boolean = prefs(context).getBoolean(PREF_WANTED, false)

        /**
         * User / UI initiated start. Marks monitoring as wanted. Requires location
         * permission; when Android forbids a background FGS start, falls back to a
         * silent "tap to resume" notification instead of crashing.
         */
        fun start(context: Context) {
            val app = context.applicationContext
            prefs(app).edit().putBoolean(PREF_WANTED, true).apply()
            if (isRunning) return
            if (!hasFine(app)) {
                Log.w(TAG, "start skipped — no location permission")
                return
            }
            if (!canStartForegroundService(app)) {
                Log.w(TAG, "FGS start skipped — app not eligible; showing resume notification")
                ParkingNotifier.showResumeMonitoring(app)
                return
            }
            launch(app, Intent(app, ParkingMonitorService::class.java))
        }

        /**
         * Boot / activity-transition wake. Never flips [PREF_WANTED] — a user who
         * switched monitoring off stays off. Boot and AR-transition broadcasts are
         * Android 12+ exemptions, so the FGS start is attempted directly.
         */
        fun startFromSystem(context: Context, extras: Intent? = null) {
            val app = context.applicationContext
            if (!isWanted(app)) return
            val running = instance
            if (running != null) {
                if (extras?.action == ACTION_MOTION) {
                    main.post { app.deliverMotion(running, extras) }
                }
                return
            }
            if (!hasFine(app) || !hasBackground(app)) {
                Log.w(TAG, "system start skipped — background location not granted")
                ParkingNotifier.showResumeMonitoring(app)
                return
            }
            launch(app, (extras ?: Intent()).setClass(app, ParkingMonitorService::class.java))
        }

        private fun Context.deliverMotion(svc: ParkingMonitorService, i: Intent) {
            val m = i.getStringExtra(EXTRA_MOTION)?.let { runCatching { Motion.valueOf(it) }.getOrNull() }
                ?: return
            svc.onMotionEvent(m, i.getBooleanExtra(EXTRA_EXIT_TRANSITION, false))
        }

        private fun launch(app: Context, i: Intent) {
            try {
                ContextCompat.startForegroundService(app, i)
            } catch (e: Exception) {
                Log.e(TAG, "startForegroundService failed (notAllowed=${isStartNotAllowed(e)})", e)
                recordNonFatal(e)
                ParkingNotifier.showResumeMonitoring(app)
            }
        }

        fun stop(context: Context) {
            val app = context.applicationContext
            prefs(app).edit().putBoolean(PREF_WANTED, false).apply()
            unregisterActivity(app)
            instance?.let { svc ->
                svc.teardownAndStopForeground()
                svc.stopSelf()
            }
            try {
                app.stopService(Intent(app, ParkingMonitorService::class.java))
            } catch (_: Exception) {
            }
            try {
                val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(ParkingNotifier.MONITOR_ID)
                nm.cancel(ParkingNotifier.RESUME_ID)
            } catch (_: Exception) {
            }
        }

        /** Synchronous: safe to kill the process right after this returns. */
        fun shutdown(context: Context) {
            clearSessionPrefs(context)
            stop(context)
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(ParkingNotifier.MONITOR_ID)
                nm.cancel(ParkingNotifier.ALERT_ID)
                nm.cancel(ParkingNotifier.REMINDER_ID)
                nm.cancel(ParkingNotifier.RESUME_ID)
            } catch (_: Exception) {
            }
        }

        fun setSession(context: Context, lot: String, lat: Double, lng: Double) {
            prefs(context).edit()
                .putString(PREF_ACTIVE_LOT, lot)
                .putString(PREF_PARK_LAT, lat.toString())
                .putString(PREF_PARK_LNG, lng.toString())
                .putBoolean(PREF_LEFT_NOTIFIED, false)
                .remove(LotPromptPolicy.PREF_PENDING_PROMPT)
                .apply()
            main.post { instance?.reloadSession() }
        }

        fun clearSession(context: Context) {
            clearSessionPrefs(context)
            main.post { instance?.reloadSession() }
        }

        private fun clearSessionPrefs(context: Context) {
            prefs(context).edit()
                .remove(PREF_ACTIVE_LOT)
                .remove(PREF_PARK_LAT)
                .remove(PREF_PARK_LNG)
                .putBoolean(PREF_LEFT_NOTIFIED, false)
                .apply()
        }

        /** Active session as stored natively (the single source of truth), or null. */
        fun getSession(context: Context): Map<String, Any>? {
            val p = prefs(context)
            val lot = p.getString(PREF_ACTIVE_LOT, null) ?: return null
            val lat = p.getString(PREF_PARK_LAT, null)?.toDoubleOrNull() ?: return null
            val lng = p.getString(PREF_PARK_LNG, null)?.toDoubleOrNull() ?: return null
            return mapOf("lot" to lot, "lat" to lat, "lng" to lng)
        }

        fun decline(context: Context, lots: String, lat: Double, lng: Double) {
            val list = lots.split(" ან ", ",", "\n").map { it.trim() }.filter { it.isNotEmpty() }
            LotPromptPolicy(PrefsStore(prefs(context))).decline(list, lat, lng)
            prefs(context).edit().remove(LotPromptPolicy.PREF_PENDING_PROMPT).apply()
        }

        /** Pending stay prompt (lots/lat/lng) if younger than [LotPromptPolicy.PENDING_TTL_MS]. */
        fun consumePendingPrompt(context: Context): Map<String, Any>? {
            val p = prefs(context)
            val raw = p.getString(LotPromptPolicy.PREF_PENDING_PROMPT, null)
            p.edit()
                .remove(LotPromptPolicy.PREF_PENDING_PROMPT)
                .remove(LotPromptPolicy.PREF_PENDING_LOTS_LEGACY)
                .apply()
            if (raw.isNullOrBlank()) return null
            return try {
                val o = JSONObject(raw)
                val age = System.currentTimeMillis() - o.optLong("ts", 0L)
                if (age < 0 || age > LotPromptPolicy.PENDING_TTL_MS) return null
                val lots = o.optString("lots")
                if (lots.isBlank()) return null
                mapOf("lots" to lots, "lat" to o.optDouble("lat"), "lng" to o.optDouble("lng"))
            } catch (_: Exception) {
                null
            }
        }

        fun drainPromptCount(context: Context): Int {
            val p = prefs(context)
            val n = p.getInt(PREF_PROMPT_COUNT, 0)
            if (n > 0) p.edit().putInt(PREF_PROMPT_COUNT, 0).apply()
            return n
        }

        fun saveLotsAsync(context: Context, json: String) {
            val app = context.applicationContext
            Thread {
                val saved = LotStore.saveJson(app, json)
                Log.i(TAG, "lots cache saved=$saved")
                if (saved) main.post { instance?.reloadLots() }
            }.start()
        }

        /** True when Android is likely to allow startForegroundService / startForeground. */
        fun canStartForegroundService(context: Context): Boolean {
            if (appInForeground) return true
            if (isRunning) return true
            return try {
                val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val proc = am.runningAppProcesses?.firstOrNull { it.pid == Process.myPid() }
                val importance = proc?.importance ?: ActivityManager.RunningAppProcessInfo.IMPORTANCE_GONE
                importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            } catch (_: Exception) {
                false
            }
        }

        fun hasFine(context: Context): Boolean = ActivityCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED

        fun hasBackground(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
            return ActivityCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_BACKGROUND_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED
        }

        fun hasActivityRecognition(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
            return ActivityCompat.checkSelfPermission(
                context,
                Manifest.permission.ACTIVITY_RECOGNITION,
            ) == PackageManager.PERMISSION_GRANTED
        }

        /** Play Services must add the result extras → the PendingIntent has to be mutable on S+. */
        private fun mutableFlags(): Int {
            var flags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) flags = flags or PendingIntent.FLAG_MUTABLE
            return flags
        }

        private fun immutableFlag(): Int =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

        fun activityPendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            REQ_ACTIVITY,
            Intent(context, ActivityUpdatesReceiver::class.java),
            mutableFlags(),
        )

        fun transitionPendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            REQ_TRANSITION,
            Intent(context, ActivityUpdatesReceiver::class.java)
                .setAction(ActivityUpdatesReceiver.ACTION_TRANSITION),
            mutableFlags(),
        )

        /**
         * Removes AR registrations and cancels their PendingIntents. Cancelling is
         * synchronous, so no broadcast can wake the app after a shutdown even if
         * the process is killed before Play Services processes the removal.
         */
        @SuppressLint("MissingPermission") // SecurityException is caught below.
        fun unregisterActivity(context: Context) {
            val client = ActivityRecognition.getClient(context)
            val updates = activityPendingIntent(context)
            val transitions = transitionPendingIntent(context)
            try {
                client.removeActivityUpdates(updates)
            } catch (_: Exception) {
            }
            try {
                client.removeActivityTransitionUpdates(transitions)
            } catch (_: Exception) {
            }
            updates.cancel()
            transitions.cancel()
        }

        fun isStartNotAllowed(e: Throwable): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                e is ForegroundServiceStartNotAllowedException
            ) {
                return true
            }
            var cur: Throwable? = e
            while (cur != null) {
                if (cur.javaClass.name.contains("ForegroundServiceStartNotAllowed")) return true
                cur = cur.cause
            }
            return false
        }

        fun recordNonFatal(t: Throwable) {
            try {
                val clazz = Class.forName("com.google.firebase.crashlytics.FirebaseCrashlytics")
                val instance = clazz.getMethod("getInstance").invoke(null)
                clazz.getMethod("recordException", Throwable::class.java).invoke(instance, t)
            } catch (_: Exception) {
            }
        }
    }
}
