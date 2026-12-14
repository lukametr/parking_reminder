package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.TestGeo.fix
import com.lukacode.sosapp.location.TestGeo.lot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

class StayDetectorTest {
    private val lotA = lot("A1", 0.0)
    private val lotB = lot("B2", 6.0)
    private val index = LotIndex(listOf(lotA, lotB, lot("FAR", 500.0)))
    private lateinit var d: StayDetector
    private val prompts = ArrayList<StayDetector.Prompt>()

    @Before
    fun setUp() {
        d = StayDetector { lat, lng, r -> index.nearby(lat, lng, r).firstOrNull() }
        prompts.clear()
    }

    private fun feed(f: Fix) {
        d.onFix(f)?.let { prompts.add(it) }
    }

    private fun motion(m: Motion, tSec: Double, exit: Boolean = false) {
        d.onMotion(m, exit, (tSec * 1000).toLong())?.let { prompts.add(it) }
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
    fun `parks after driving and leaves vehicle - prompts the nearest lot`() {
        driveIn(100.0)
        stopOnLot(100.0, 15)
        assertEquals(0, prompts.size)
        motion(Motion.VEHICLE, 118.0, exit = true)
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].lot.lotNumber)
    }

    @Test
    fun `red light on a lot - long stop then drive off - never prompts`() {
        driveIn(100.0)
        stopOnLot(100.0, 60)
        feed(fix(east = 20.0, north = -4.0, tSec = 165.0, speed = 8.0))
        motion(Motion.FOOT, 200.0)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `stop shorter than dwell does not prompt even if user walks`() {
        driveIn(100.0)
        stopOnLot(100.0, 6)
        motion(Motion.FOOT, 107.0)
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
        motion(Motion.FOOT, 131.0)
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
        motion(Motion.FOOT, 131.0)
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
        motion(Motion.FOOT, 131.0)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `jitter between adjacent lots and a short dropout keep the dwell`() {
        driveIn(100.0)
        val xs = listOf(1.0, 4.0, 1.5, 30.0, 2.0, 0.5, 3.5)
        xs.forEachIndexed { i, x ->
            feed(fix(east = x, north = -3.0, tSec = 100.0 + i * 2, speed = 0.3))
        }
        motion(Motion.FOOT, 114.0)
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].lot.lotNumber)
    }

    @Test
    fun `exit signal during the dwell prompts once the dwell completes`() {
        driveIn(100.0)
        stopOnLot(100.0, 3)
        motion(Motion.VEHICLE, 104.0, exit = true)
        assertEquals(0, prompts.size)
        stopOnLot(106.0, 6)
        assertEquals(1, prompts.size)
    }

    @Test
    fun `without activity recognition walking away from the car prompts`() {
        d.arPermitted = false
        driveIn(100.0)
        stopOnLot(100.0, 12)
        feed(fix(east = 1.0, north = 30.0, tSec = 140.0, speed = 1.3))
        assertEquals(0, prompts.size)
        feed(fix(east = 1.0, north = 40.0, tSec = 147.0, speed = 1.3))
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].lot.lotNumber)
    }

    @Test
    fun `with activity recognition but no AR exit event GPS walk-away still prompts`() {
        // Field bug 1.1.17: AR kept reporting IN_VEHICLE / sent no exit, so no prompt ever came.
        driveIn(100.0)
        motion(Motion.VEHICLE, 95.0)
        stopOnLot(100.0, 12)
        motion(Motion.VEHICLE, 125.0)
        feed(fix(east = 1.0, north = 30.0, tSec = 140.0, speed = 1.3))
        assertEquals(0, prompts.size)
        feed(fix(east = 1.0, north = 40.0, tSec = 147.0, speed = 1.3))
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].lot.lotNumber)
    }

    @Test
    fun `staying parked on the lot for two minutes prompts without any exit signal`() {
        driveIn(100.0)
        motion(Motion.VEHICLE, 99.0)
        stopOnLot(100.0, 110)
        assertEquals(0, prompts.size)
        stopOnLot(211.0, 12)
        assertEquals(1, prompts.size)
        assertEquals("A1", prompts[0].lot.lotNumber)
    }

    @Test
    fun `driver who searched for a spot for several minutes still gets the prompt`() {
        driveIn(100.0)
        // Crawling at 2 m/s for 6 minutes looking for a free spot.
        var t = 100.0
        while (t < 460) {
            feed(fix(east = 1.0 - (460 - t) * 2, north = -4.0, tSec = t, speed = 2.0))
            t += 3
        }
        stopOnLot(460.0, 12)
        motion(Motion.FOOT, 480.0)
        assertEquals(1, prompts.size)
    }

    @Test
    fun `repeated on-foot updates while already walking do not re-arm the exit`() {
        driveIn(100.0)
        motion(Motion.FOOT, 101.0)
        // Driver parked off-lot and walks; pauses 15 s next to a lot within 3 min.
        stopOnLot(150.0, 15)
        motion(Motion.FOOT, 170.0)
        motion(Motion.FOOT, 200.0)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `candidate expires after its ttl`() {
        driveIn(100.0)
        stopOnLot(100.0, 12)
        motion(Motion.STILL, 100.0 + 16 * 60)
        motion(Motion.FOOT, 100.0 + 16 * 60 + 1)
        assertEquals(0, prompts.size)
    }

    @Test
    fun `prompt carries the parked point, not the walking phone`() {
        driveIn(100.0)
        stopOnLot(100.0, 12)
        feed(fix(east = 1.0, north = 10.0, tSec = 120.0, speed = 1.2))
        motion(Motion.FOOT, 125.0)
        val p = prompts.single()
        val (lat, lng) = TestGeo.at(1.0, -3.0)
        assertEquals(0.0, LotIndex.haversineMeters(p.lat, p.lng, lat, lng), 1.0)
        assertNotNull(p)
    }

    @Test
    fun `reset clears pending state`() {
        driveIn(100.0)
        stopOnLot(100.0, 12)
        d.reset()
        motion(Motion.FOOT, 120.0)
        assertNull(prompts.firstOrNull())
    }
}
