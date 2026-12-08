package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.GpsModePolicy.Mode
import com.lukacode.sosapp.location.TestGeo.fix
import org.junit.Assert.assertEquals
import org.junit.Test

class GpsModePolicyTest {
    @Test
    fun `stationary for two minutes switches to sparse`() {
        val p = GpsModePolicy()
        var t = 0.0
        while (t < 119) {
            assertEquals(Mode.FAST, p.onFix(fix(east = 0.0, tSec = t, speed = 0.1), busy = false))
            t += 3
        }
        assertEquals(Mode.SPARSE, p.onFix(fix(east = 1.0, tSec = 121.0, speed = 0.1), busy = false))
    }

    @Test
    fun `movement returns to fast immediately`() {
        val p = GpsModePolicy()
        p.onMotion(Motion.STILL, 0)
        p.onFix(fix(east = 0.0, tSec = 200.0, speed = 0.0), busy = false)
        assertEquals(Mode.SPARSE, p.mode)
        assertEquals(Mode.FAST, p.onFix(fix(east = 0.0, tSec = 230.0, speed = 3.0), busy = false))
    }

    @Test
    fun `displacement with unknown speed returns to fast`() {
        val p = GpsModePolicy()
        p.onMotion(Motion.STILL, 0)
        p.onFix(fix(east = 0.0, tSec = 200.0, speed = null, acc = 20.0), busy = false)
        assertEquals(Mode.SPARSE, p.mode)
        assertEquals(
            Mode.FAST,
            p.onFix(fix(east = 80.0, tSec = 230.0, speed = null, acc = 20.0), busy = false),
        )
    }

    @Test
    fun `activity other than still returns to fast`() {
        val p = GpsModePolicy()
        p.onMotion(Motion.STILL, 0)
        p.onMotion(Motion.STILL, 200_000)
        assertEquals(Mode.SPARSE, p.mode)
        assertEquals(Mode.FAST, p.onMotion(Motion.VEHICLE, 210_000))
    }

    @Test
    fun `busy detector keeps fast even when still`() {
        val p = GpsModePolicy()
        p.onMotion(Motion.STILL, 0)
        assertEquals(Mode.FAST, p.onFix(fix(east = 0.0, tSec = 300.0, speed = 0.0), busy = true))
    }
}
