package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.TestGeo.fix
import com.lukacode.sosapp.location.TestGeo.lot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** LM 2026-12-14: the prompt (with the lot number) comes ~10 s after the car stops on a lot. */
class StayDetectorTest {
    private val lotA = lot("A1", 0.0)
    private val lotB = lot("B2", 6.0)
    private val index = LotIndex(listOf(lotA, lotB, lot("FAR", 500.0)))
    private lateinit var d: StayDetector
    private val prompts = ArrayList<Pair<Double, StayDetector.Prompt>>()

    @Before
    fun setUp() {
        d = StayDetector { lat, lng, r -> index.nearby(lat, lng, r).firstOrNull() }
        prompts.clear()
    }

    private fun feed(f: Fix) {
        d.onFix(f)?.let { prompts.add(f.timeMs / 1000.0 to it) }
    }

    private fun motion(m: Motion, tSec: Double, exit: Boolean = false) {
        d.onMotion(m, exit, (tSec * 1000).toLong())?.let { prompts.add(tSec to it) }
    }

    /** Drive along the lane 4 m from the curb, 10 m/s, arriving at x=1 at [tEnd]. */
    private fun driveIn(tEnd: Double) {
        var t = tEnd - 30
        while (t < tEnd) {
            feed(fix(east = 1 - (tEnd - t) * 10, north = -4.0, tSec = t, speed = 10.0))
            t += 3
        }
    }

    private fun stopOnLot(t0: Double, seconds: Int, north: Double = -3.0) {
        var t = t0
        while (t <= t0 + seconds) {
            feed(fix(east = 1.0, north = north, tSec = t, speed = 0.2))
            t += 3
        }
    }

    @Test
    fun `car stops on a lot - prompt with the lot number about 10 s later, no exit needed`() {
        driveIn(100.0)
        stopOnLot(100.0, 15)
        assertEquals(1, prompts.size)
        val (at, p) = prompts.single()
        assertEquals("A1", p.lot.lotNumber)
        assertTrue("prompt at ${at}s", at - 100.0 in 10.0..13.0)
    }

    @Test
    fun `AR never reports leaving the car - still prompts (1_1_17 field bug)`() {
        driveIn(100.0)
        motion(Motion.VEHICLE, 99.0)
        stopOnLot(100.0, 5)
        motion(Motion.VEHICLE, 106.0)
        stopOnLot(108.0, 6)
        assertEquals(1, prompts.size)
    }

    @Test
    fun `one prompt per stop even if the car stays longer`() {
        driveIn(100.0)
        stopOnLot(100.0, 300)
        assertEquals(1, prompts.size)
    }

    @Test
    fun `stop shorter than dwell does not prompt`() {
        driveIn(100.0)
        stopOnLot(100.0, 6)
        feed(fix(east = 30.0, north = -4.0, tSec = 110.0, speed = 8.0))
        motion(Motion.FOOT, 112.0)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `no driving before the stop - pedestrian or indoor jitter - no prompt`() {
        stopOnLot(100.0, 60)
        motion(Motion.FOOT, 170.0)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `bad accuracy fixes cannot start a dwell`() {
        driveIn(100.0)
        var t = 100.0
        while (t <= 130) {
            feed(fix(east = 1.0, north = -3.0, tSec = t, speed = 0.0, acc = 35.0))
            t += 3
        }
        assertEquals(0, prompts.size)
    }

    @Test
    fun `missing accuracy is treated as bad`() {
        driveIn(100.0)
        var t = 100.0
        while (t <= 130) {
            feed(fix(east = 1.0, north = -3.0, tSec = t, speed = 0.0, acc = null))
            t += 3
        }
        assertEquals(0, prompts.size)
    }

    @Test
    fun `unknown speed cannot start a dwell`() {
        driveIn(100.0)
        var t = 100.0
        while (t <= 130) {
            feed(fix(east = 1.0, north = -3.0, tSec = t, speed = null))
            t += 3
        }
        assertEquals(0, prompts.size)
    }

    @Test
    fun `jitter between adjacent lots and a short dropout keep the dwell`() {
        driveIn(100.0)
        val xs = listOf(1.0, 4.0, 1.5, 30.0, 2.0, 0.5, 3.5)
        xs.forEachIndexed { i, x ->
            feed(fix(east = x, north = -3.0, tSec = 100.0 + i * 2, speed = 0.3))
        }
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].second.lot.lotNumber)
    }

    @Test
    fun `driver who searched for a spot for several minutes still gets the prompt`() {
        driveIn(100.0)
        var t = 100.0
        while (t < 460) {
            feed(fix(east = 1.0 - (460 - t) * 2, north = -4.0, tSec = t, speed = 2.0))
            t += 3
        }
        stopOnLot(460.0, 12)
        assertEquals(1, prompts.size)
    }

    @Test
    fun `prompt carries the averaged parked point`() {
        driveIn(100.0)
        stopOnLot(100.0, 12)
        val p = prompts.single().second
        val (lat, lng) = TestGeo.at(1.0, -3.0)
        assertEquals(0.0, LotIndex.haversineMeters(p.lat, p.lng, lat, lng), 1.0)
    }

    @Test
    fun `reset during the dwell cancels the prompt`() {
        driveIn(100.0)
        stopOnLot(100.0, 6)
        d.reset()
        stopOnLot(109.0, 3)
        assertEquals(0, prompts.size)
    }
}
