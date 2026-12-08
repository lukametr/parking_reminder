package com.lukacode.sosapp.location

import com.lukacode.sosapp.location.TestGeo.fix
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Test

class LeaveDetectorTest {
    private lateinit var d: LeaveDetector
    private var fired = 0

    @Before
    fun setUp() {
        val (lat, lng) = TestGeo.at(0.0)
        d = LeaveDetector(lat, lng)
        fired = 0
    }

    private fun feed(f: Fix) {
        if (d.onFix(f)) fired++
    }

    private fun walk(fromM: Double, toM: Double, t0: Double, speed: Double = 1.4): Double {
        var x = fromM
        var t = t0
        while (x < toM) {
            feed(fix(east = x, tSec = t, speed = speed, acc = 8.0))
            x += speed * 5
            t += 5
        }
        return t
    }

    private fun drive(fromM: Double, toM: Double, t0: Double): Double {
        var x = fromM
        var t = t0
        while (x < toM) {
            feed(fix(east = x, tSec = t, speed = 12.0, acc = 6.0))
            x += 36
            t += 3
        }
        return t
    }

    @Test
    fun `walking 400 m away never fires`() {
        feed(fix(east = 0.0, tSec = 0.0))
        walk(0.0, 400.0, 1.0)
        assertEquals(0, fired)
    }

    @Test
    fun `running or jogging away never fires`() {
        feed(fix(east = 0.0, tSec = 0.0))
        walk(0.0, 400.0, 1.0, speed = 3.5)
        assertEquals(0, fired)
    }

    @Test
    fun `driving away past 200 m fires exactly once`() {
        feed(fix(east = 0.0, tSec = 0.0))
        drive(0.0, 1000.0, 10.0)
        assertEquals(1, fired)
    }

    @Test
    fun `activity recognition vehicle plus distance fires`() {
        feed(fix(east = 0.0, tSec = 0.0, speed = null))
        d.onMotion(Motion.VEHICLE, false, 5_000)
        feed(fix(east = 150.0, tSec = 20.0, speed = null, acc = 10.0))
        feed(fix(east = 220.0, tSec = 25.0, speed = null, acc = 10.0))
        assertEquals(0, fired)
        feed(fix(east = 260.0, tSec = 28.0, speed = null, acc = 10.0))
        assertEquals(1, fired)
    }

    @Test
    fun `bad accuracy jump while parked does not fire`() {
        feed(fix(east = 0.0, tSec = 0.0))
        d.onMotion(Motion.VEHICLE, false, 1_000)
        feed(fix(east = 400.0, tSec = 5.0, speed = 0.0, acc = 250.0))
        feed(fix(east = 380.0, tSec = 8.0, speed = 0.0, acc = 180.0))
        assertEquals(0, fired)
    }

    @Test
    fun `a single far fix is not enough`() {
        feed(fix(east = 0.0, tSec = 0.0))
        d.onMotion(Motion.VEHICLE, false, 1_000)
        feed(fix(east = 250.0, tSec = 5.0, speed = 9.0, acc = 20.0))
        feed(fix(east = 10.0, tSec = 8.0, speed = 9.0, acc = 10.0))
        assertEquals(0, fired)
    }

    @Test
    fun `walking away then a taxi far from the lot does not fire`() {
        feed(fix(east = 0.0, tSec = 0.0))
        var t = walk(0.0, 600.0, 1.0)
        // Waits for the taxi longer than the 5-minute look-back window.
        repeat(80) {
            feed(fix(east = 600.0, tSec = t, speed = 0.0, acc = 10.0))
            t += 5
        }
        d.onMotion(Motion.VEHICLE, false, (t * 1000).toLong())
        drive(600.0, 2000.0, t)
        assertEquals(0, fired)
    }

    @Test
    fun `walk back to the car then drive away fires`() {
        feed(fix(east = 0.0, tSec = 0.0))
        var t = walk(0.0, 300.0, 1.0)
        d.onMotion(Motion.FOOT, false, (t * 1000).toLong())
        // Walk back.
        var x = 300.0
        while (x > 0) {
            feed(fix(east = x, tSec = t, speed = 1.4, acc = 8.0))
            x -= 7
            t += 5
        }
        drive(0.0, 800.0, t)
        assertEquals(1, fired)
    }

    @Test
    fun `leaving the vehicle cancels driving state`() {
        feed(fix(east = 0.0, tSec = 0.0))
        d.onMotion(Motion.VEHICLE, false, 1_000)
        d.onMotion(Motion.VEHICLE, true, 2_000)
        assertFalse(d.isDriving)
        walk(0.0, 400.0, 3.0)
        assertEquals(0, fired)
    }
}
