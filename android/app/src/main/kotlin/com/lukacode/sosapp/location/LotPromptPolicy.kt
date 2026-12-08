package com.lukacode.sosapp.location

import android.content.SharedPreferences

/** Minimal persistent store so the policy can be unit-tested without Android. */
interface KeyValueStore {
    fun getLong(key: String, def: Long): Long
    fun getString(key: String): String?
    fun edit(block: Editor.() -> Unit)

    interface Editor {
        fun putLong(key: String, value: Long)
        fun putString(key: String, value: String)
        fun remove(key: String)
    }
}

class PrefsStore(private val prefs: SharedPreferences) : KeyValueStore {
    override fun getLong(key: String, def: Long): Long = prefs.getLong(key, def)
    override fun getString(key: String): String? = prefs.getString(key, null)
    override fun edit(block: KeyValueStore.Editor.() -> Unit) {
        val e = prefs.edit()
        object : KeyValueStore.Editor {
            override fun putLong(key: String, value: Long) {
                e.putLong(key, value)
            }

            override fun putString(key: String, value: String) {
                e.putString(key, value)
            }

            override fun remove(key: String) {
                e.remove(key)
            }
        }.block()
        e.apply()
    }
}

/**
 * Decline → 10-minute global cooldown; ignored (unanswered) prompt → 5-minute
 * cooldown. Either way the same lot stays silent until the user leaves it.
 */
class LotPromptPolicy(
    private val store: KeyValueStore,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    fun decline(lots: Collection<String>, lat: Double, lng: Double) =
        silence(lots, lat, lng, GLOBAL_COOLDOWN_MS)

    fun notePrompted(lots: Collection<String>, lat: Double, lng: Double) =
        silence(lots, lat, lng, IGNORED_COOLDOWN_MS)

    private fun silence(lots: Collection<String>, lat: Double, lng: Double, cooldownMs: Long) {
        val until = maxOf(store.getLong(PREF_SUPPRESS_UNTIL, 0L), clock() + cooldownMs)
        store.edit {
            putLong(PREF_SUPPRESS_UNTIL, until)
            putString(PREF_DECLINED_LOTS, lots.filter { it.isNotBlank() }.joinToString("\n"))
            putString(PREF_DECLINED_LAT, lat.toString())
            putString(PREF_DECLINED_LNG, lng.toString())
        }
    }

    fun noteFix(nearbyLots: List<String>, lat: Double, lng: Double) {
        val declined = declinedLots()
        if (declined.isEmpty()) return
        val stillAtLot = nearbyLots.any { declined.contains(it) }
        val dLat = store.getString(PREF_DECLINED_LAT)?.toDoubleOrNull()
        val dLng = store.getString(PREF_DECLINED_LNG)?.toDoubleOrNull()
        val dist = if (dLat == null || dLng == null) {
            Double.POSITIVE_INFINITY
        } else {
            LotIndex.haversineMeters(lat, lng, dLat, dLng)
        }
        if (!stillAtLot && dist > LEAVE_METERS) {
            store.edit {
                remove(PREF_DECLINED_LOTS)
                remove(PREF_DECLINED_LAT)
                remove(PREF_DECLINED_LNG)
            }
        }
    }

    /** Checked at prompt time; lat/lng is the parked point, not the walking phone. */
    fun canPrompt(lots: List<String>): Boolean {
        if (lots.isEmpty()) return false
        if (store.getLong(PREF_SUPPRESS_UNTIL, 0L) > clock()) return false
        val declined = declinedLots()
        return lots.none { declined.contains(it) }
    }

    private fun declinedLots(): Set<String> {
        val raw = store.getString(PREF_DECLINED_LOTS) ?: return emptySet()
        return raw.split('\n').map { it.trim() }.filter { it.isNotEmpty() }.toSet()
    }

    companion object {
        const val GLOBAL_COOLDOWN_MS = 10 * 60 * 1000L
        const val IGNORED_COOLDOWN_MS = 5 * 60 * 1000L
        const val LEAVE_METERS = 50.0
        const val PREF_SUPPRESS_UNTIL = "suppress_until"
        const val PREF_DECLINED_LOTS = "declined_lots"
        const val PREF_DECLINED_LAT = "declined_lat"
        const val PREF_DECLINED_LNG = "declined_lng"
        const val PREF_PENDING_PROMPT = "pending_prompt_v2"
        const val PREF_PENDING_LOTS_LEGACY = "pending_prompt_lots"
        const val PENDING_TTL_MS = 10 * 60 * 1000L
        const val DWELL_MS = DetectionConfig.DWELL_MS
    }
}
