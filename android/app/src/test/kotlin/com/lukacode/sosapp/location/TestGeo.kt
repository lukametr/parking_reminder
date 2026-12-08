package com.lukacode.sosapp.location

import kotlin.math.cos

object TestGeo {
    const val BASE_LAT = 41.7000
    const val BASE_LNG = 44.8000

    /** Point [east] / [north] metres from the base point. */
    fun at(east: Double, north: Double = 0.0): Pair<Double, Double> {
        val dLat = north / 111_320.0
        val dLng = east / (111_320.0 * cos(Math.toRadians(BASE_LAT)))
        return (BASE_LAT + dLat) to (BASE_LNG + dLng)
    }

    fun lot(id: String, east: Double, north: Double = 0.0): ParkingLotPoint {
        val (lat, lng) = at(east, north)
        return ParkingLotPoint(id, id, lat, lng)
    }

    fun fix(
        east: Double,
        north: Double = 0.0,
        tSec: Double,
        speed: Double? = 0.0,
        acc: Double? = 5.0,
    ): Fix {
        val (lat, lng) = at(east, north)
        return Fix(lat, lng, acc, speed, (tSec * 1000).toLong())
    }
}
