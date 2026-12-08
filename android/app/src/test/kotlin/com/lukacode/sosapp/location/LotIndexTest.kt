package com.lukacode.sosapp.location

import org.junit.Assert.assertEquals
import org.junit.Test

class LotIndexTest {
    @Test
    fun nearbyIsSortedByDistance() {
        val index = LotIndex(
            listOf(TestGeo.lot("C", 7.0), TestGeo.lot("A", 1.0), TestGeo.lot("B", -4.0)),
        )
        val (lat, lng) = TestGeo.at(0.0)
        assertEquals(listOf("A", "B", "C"), index.nearby(lat, lng, 8.0).map { it.lotNumber })
    }

    @Test
    fun largeRadiusFindsLotsEastWestAtTbilisiLatitude() {
        val index = LotIndex(listOf(TestGeo.lot("E", 290.0), TestGeo.lot("W", -290.0)))
        val (lat, lng) = TestGeo.at(0.0)
        assertEquals(setOf("E", "W"), index.nearby(lat, lng, 300.0).map { it.lotNumber }.toSet())
    }

    @Test
    fun haversineMatchesLocalMetres() {
        val (lat1, lng1) = TestGeo.at(0.0)
        val (lat2, lng2) = TestGeo.at(30.0, 40.0)
        assertEquals(50.0, LotIndex.haversineMeters(lat1, lng1, lat2, lng2), 0.2)
    }
}
