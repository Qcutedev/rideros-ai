package com.rideros.rideros_ai.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale
import java.util.TimeZone

class ShiftTimerTest {
    /** 2026-11-19T02:12:05.123Z */
    private val start = 1_795_054_325_123L

    @Test
    fun `reads what the app writes, micro- or milliseconds`() {
        assertEquals(ShiftTimer.Running(start), ShiftTimer.decode("2026-11-19T02:12:05.123456Z|"))
        assertEquals(ShiftTimer.Running(start), ShiftTimer.decode("2026-11-19T02:12:05.123Z|"))
        assertEquals(
            ShiftTimer.Stopped(start, start + 3_600_000L),
            ShiftTimer.decode("2026-11-19T02:12:05.123Z|2026-11-19T03:12:05.123Z"),
        )
        assertEquals(ShiftTimer.Running(start - 123), ShiftTimer.decode("2026-11-19T02:12:05Z|"))
        assertEquals(ShiftTimer.Running(start), ShiftTimer.decode("2026-11-19T09:12:05.123+07:00|"))
    }

    @Test
    fun `anything unreadable is idle, an unreadable stop keeps it running (as in the app)`() {
        assertEquals(ShiftTimer.Idle, ShiftTimer.decode(null))
        assertEquals(ShiftTimer.Idle, ShiftTimer.decode(""))
        assertEquals(ShiftTimer.Idle, ShiftTimer.decode("garbage"))
        assertEquals(ShiftTimer.Idle, ShiftTimer.decode("a|b|c"))
        assertEquals(ShiftTimer.Idle, ShiftTimer.decode("2026-13-40T99:12:05Z|"))
        assertEquals(ShiftTimer.Running(start), ShiftTimer.decode("2026-11-19T02:12:05.123Z|later"))
    }

    @Test
    fun `writes the app's format and reads it back`() {
        assertNull(ShiftTimer.encode(ShiftTimer.Idle))
        assertEquals("2026-11-19T02:12:05.123Z|", ShiftTimer.encode(ShiftTimer.Running(start)))
        val stopped = ShiftTimer.Stopped(start, start + 90_000L)
        assertEquals("2026-11-19T02:12:05.123Z|2026-11-19T02:13:35.123Z", ShiftTimer.encode(stopped))
        assertEquals(stopped, ShiftTimer.decode(ShiftTimer.encode(stopped)))
    }

    @Test
    fun `a Thai phone locale still writes Gregorian years and Latin digits`() {
        val locale = Locale.getDefault()
        val zone = TimeZone.getDefault()
        try {
            Locale.setDefault(Locale.forLanguageTag("th-TH-u-nu-thai"))
            TimeZone.setDefault(TimeZone.getTimeZone("Asia/Bangkok"))
            assertEquals("2026-11-19T02:12:05.123Z", ShiftTimer.formatIso(start))
            assertEquals(start, ShiftTimer.parseIso("2026-11-19T02:12:05.123Z"))
        } finally {
            Locale.setDefault(locale)
            TimeZone.setDefault(zone)
        }
    }

    @Test
    fun `start only when idle, stop only when running`() {
        val now = start + 60_000L
        assertEquals(ShiftTimer.Running(now), ShiftTimer.start(ShiftTimer.Idle, now))
        assertNull(ShiftTimer.start(ShiftTimer.Running(start), now))
        assertNull(ShiftTimer.start(ShiftTimer.Stopped(start, now), now))
        assertEquals(ShiftTimer.Stopped(start, now), ShiftTimer.stop(ShiftTimer.Running(start), now))
        assertNull(ShiftTimer.stop(ShiftTimer.Idle, now))
        assertNull(ShiftTimer.stop(ShiftTimer.Stopped(start, now), now))
    }

    @Test
    fun `chronometer base counts from the start, a future start shows zero`() {
        assertEquals(500_000L - 90_000L, ShiftTimer.chronometerBase(start, start + 90_000L, 500_000L))
        assertEquals(500_000L, ShiftTimer.chronometerBase(start, start - 5_000L, 500_000L))
    }

    @Test
    fun `whole minutes between, never negative`() {
        assertEquals(0L, ShiftTimer.minutesBetween(start, start + 59_999L))
        assertEquals(148L, ShiftTimer.minutesBetween(start, start + 148 * 60_000L + 5_000L))
        assertEquals(0L, ShiftTimer.minutesBetween(start, start - 60_000L))
    }
}
