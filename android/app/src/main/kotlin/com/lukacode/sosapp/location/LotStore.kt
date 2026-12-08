package com.lukacode.sosapp.location

import android.content.Context
import org.json.JSONArray
import java.io.File

object LotStore {
    private const val FILE = "parkings_cache.json"

    /**
     * Atomic replace (temp + rename) so a crash or a concurrent [load] never sees
     * half a file. An empty list never overwrites a non-empty cache.
     * Call off the main thread.
     * @return false when the write was skipped or failed.
     */
    @Synchronized
    fun saveJson(context: Context, json: String): Boolean {
        val parsed = parse(json)
        val target = File(context.filesDir, FILE)
        if (parsed.isEmpty() && target.exists() && load(context).isNotEmpty()) return false
        return try {
            val tmp = File(context.filesDir, "$FILE.tmp")
            tmp.writeText(json)
            if (!tmp.renameTo(target)) {
                target.delete()
                tmp.renameTo(target)
            } else {
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized
    fun load(context: Context): List<ParkingLotPoint> {
        val file = File(context.filesDir, FILE)
        if (!file.exists()) return emptyList()
        return try {
            parse(file.readText())
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun parse(json: String): List<ParkingLotPoint> {
        return try {
            val arr = JSONArray(json)
            val out = ArrayList<ParkingLotPoint>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val lot = ParkingLotPoint(
                    id = o.optString("id", o.optString("lotNumber")),
                    lotNumber = o.optString("lotNumber"),
                    lat = o.getDouble("lat"),
                    lng = o.getDouble("lng"),
                )
                if (isValid(lot)) out.add(lot)
            }
            out
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun isValid(lot: ParkingLotPoint): Boolean =
        lot.lotNumber.isNotBlank() && lot.lotNumber != "null" &&
            lot.lat.isFinite() && lot.lng.isFinite() &&
            lot.lat in -90.0..90.0 && lot.lng in -180.0..180.0 &&
            !(lot.lat == 0.0 && lot.lng == 0.0)
}
