package com.lukacode.sosapp.location

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

class FixFilterTest {
    private lateinit var f: FixFilter

    @Before
    fun setUp() {
        f = FixFilter()
    }

    private fun raw(
        east: Double,
        north: Double = 0.0,
        tSec: Double,
        nowSec: Double = tSec,
        acc: Double? = 5.0,
        speed: Double? = 0.0,
        mock: Boolean = false,
        hasTime: Boolean = true,
    ): FixFilter.Raw {
        val (lat, lng) = TestGeo.at(east, north)
        return FixFilter.Raw(
            lat, lng, acc, speed,
            fixTimeMs = if (hasTime) (tSec * 1000).toLong() else null,
            nowMs = (nowSec * 1000).toLong(),
            isMock = mock,
        )
    }

    @Test
    fun freshGoodFixPasses() {
        val fix = f.accept(raw(0.0, tSec = 100.0, nowSec = 101.0))
        assertNotNull(fix)
        assertEquals(100_000L, fix!!.timeMs)
    }

    @Test
    fun staleLastKnownFixIsRejected() {
        assertNull(f.accept(raw(0.0, tSec = 100.0, nowSec = 400.0)))
        assertEquals(FixFilter.Verdict.STALE, f.lastVerdict)
    }

    @Test
    fun mockFixIsRejected() {
        assertNull(f.accept(raw(0.0, tSec = 1.0, mock = true)))
        assertEquals(FixFilter.Verdict.MOCK, f.lastVerdict)
    }

    @Test
    fun missingOrZeroAccuracyIsRejected() {
        assertNull(f.accept(raw(0.0, tSec = 1.0, acc = null)))
        assertNull(f.accept(raw(0.0, tSec = 2.0, acc = 0.0)))
        assertEquals(FixFilter.Verdict.NO_ACCURACY, f.lastVerdict)
    }

    @Test
    fun negativeSpeedBecomesUnknown() {
        assertNull(f.accept(raw(0.0, tSec = 1.0, speed = -1.0))!!.speedMps)
    }

    @Test
    fun missingSpeedIsDerivedFromThePreviousFix() {
        assertNull(f.accept(raw(0.0, tSec = 0.0, speed = null))!!.speedMps)
        val parked = f.accept(raw(3.0, tSec = 2.0, acc = 6.0, speed = null))!!.speedMps!!
        assertEquals(0.0, parked, 1e-9)
        val driving = f.accept(raw(39.0, tSec = 5.0, acc = 6.0, speed = null))!!.speedMps!!
        assertEquals(10.0, driving, 0.2)
        // 10 s still-mode cadence: a 25 s gap still yields a usable speed …
        assertNotNull(f.accept(raw(40.0, tSec = 30.0, speed = null))!!.speedMps)
        // … but a gap longer than DERIVE_MAX_GAP_MS does not.
        assertNull(f.accept(raw(41.0, tSec = 120.0, speed = null))!!.speedMps)
    }

    @Test
    fun teleportJumpIsRejectedButDrivingIsNot() {
        assertNotNull(f.accept(raw(0.0, tSec = 0.0)))
        assertNotNull(f.accept(raw(45.0, tSec = 3.0, speed = 15.0)))
        assertNull(f.accept(raw(2_000.0, tSec = 6.0)))
        assertEquals(FixFilter.Verdict.JUMP, f.lastVerdict)
        assertNotNull(f.accept(raw(90.0, tSec = 6.0, speed = 15.0)))
    }

    @Test
    fun realRelocationIsAcceptedAfterRepeatedJumps() {
        f.accept(raw(0.0, tSec = 0.0))
        assertNull(f.accept(raw(5_000.0, tSec = 1.0)))
        assertNull(f.accept(raw(5_000.0, tSec = 2.0)))
        assertNotNull(f.accept(raw(5_000.0, tSec = 3.0)))
    }

    @Test
    fun replayedOlderFixIsRejected() {
        f.accept(raw(0.0, tSec = 10.0))
        assertNull(f.accept(raw(0.0, tSec = 9.0, nowSec = 11.0)))
        assertNull(f.accept(raw(0.0, tSec = 10.0, nowSec = 11.0)))
    }

    @Test
    fun missingFixTimeUsesReceiptTime() {
        assertEquals(
            50_000L,
            f.accept(raw(0.0, tSec = 0.0, nowSec = 50.0, hasTime = false))!!.timeMs,
        )
    }

    /**
     * The old-phone wrong-lot case: a 60 m network fix (or one with no
     * accuracy) next to a lot must not start a stay, while real GPS still does.
     */
    @Test
    fun coarseFixNearLotNeverPrompts() {
        val lots = listOf(TestGeo.lot("RIGHT", 0.0), TestGeo.lot("WRONG", 120.0))
        val index = LotIndex(lots)
        val stay = StayDetector { lat, lng, r -> index.nearby(lat, lng, r).firstOrNull() }
        var t = 0.0
        while (t < 30.0) {
            f.accept(raw(-300.0 + t * 10, tSec = t, speed = 10.0))?.let { stay.onFix(it) }
            t += 3.0
        }
        while (t < 60.0) {
            for (acc in listOf(60.0, null)) {
                f.accept(raw(121.0, tSec = t, acc = acc, speed = null))?.let { stay.onFix(it) }
            }
            t += 3.0
        }
        assertNull(stay.onMotion(Motion.VEHICLE, true, (t * 1000).toLong()))
    }
}
