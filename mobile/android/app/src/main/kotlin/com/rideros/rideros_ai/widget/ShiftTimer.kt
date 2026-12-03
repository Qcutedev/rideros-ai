package com.rideros.rideros_ai.widget

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

/**
 * The Home "start work" timer as the widget reads and writes it. Same text as the app's
 * `lib/features/profit/data/shift_timer_store.dart`: `"<start>|<stop>"`, both UTC ISO-8601,
 * stop empty while running, no entry when idle. Pure Kotlin so it runs in JVM unit tests.
 */
sealed class ShiftTimer {
    object Idle : ShiftTimer()

    data class Running(val startMs: Long) : ShiftTimer()

    data class Stopped(val startMs: Long, val stopMs: Long) : ShiftTimer()

    companion object {
        /** Anything unreadable counts as idle, as in the app. */
        fun decode(value: String?): ShiftTimer {
            if (value == null) return Idle
            val parts = value.split('|')
            if (parts.size != 2) return Idle
            val start = parseIso(parts[0]) ?: return Idle
            if (parts[1].isEmpty()) return Running(start)
            val stop = parseIso(parts[1]) ?: return Running(start)
            return Stopped(start, stop)
        }

        fun encode(timer: ShiftTimer): String? = when (timer) {
            Idle -> null
            is Running -> "${formatIso(timer.startMs)}|"
            is Stopped -> "${formatIso(timer.startMs)}|${formatIso(timer.stopMs)}"
        }

        /** Start when idle; `null` = leave the timer alone. */
        fun start(current: ShiftTimer, nowMs: Long): ShiftTimer? =
            if (current is Idle) Running(nowMs) else null

        /** Stop when running; `null` = leave the timer alone. */
        fun stop(current: ShiftTimer, nowMs: Long): ShiftTimer? =
            if (current is Running) Stopped(current.startMs, nowMs) else null

        /**
         * `Chronometer` base (on the `elapsedRealtime` clock) that shows the time since
         * [startMs]. A start in the future (clock moved back) shows zero, never a negative time.
         */
        fun chronometerBase(startMs: Long, nowWallMs: Long, nowElapsedMs: Long): Long =
            nowElapsedMs - maxOf(0L, nowWallMs - startMs)

        /** Whole minutes, never negative. */
        fun minutesBetween(startMs: Long, stopMs: Long): Long =
            maxOf(0L, stopMs - startMs) / 60_000L

        private val ISO = Regex(
            """^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}:\d{2})$""",
        )

        /** Dart's `toIso8601String()` of a UTC time (micro- or milliseconds), or an offset. */
        fun parseIso(text: String): Long? {
            val m = ISO.matchEntire(text) ?: return null
            val g = m.groupValues
            val calendar = utcCalendar().apply {
                clear()
                isLenient = false
                set(g[1].toInt(), g[2].toInt() - 1, g[3].toInt(), g[4].toInt(), g[5].toInt(), g[6].toInt())
            }
            val base = try {
                calendar.timeInMillis
            } catch (_: IllegalArgumentException) {
                return null
            }
            val millis = if (g[7].isEmpty()) 0L else g[7].padEnd(3, '0').substring(0, 3).toLong()
            val offsetMs = if (g[8] == "Z") 0L else {
                val sign = if (g[8][0] == '-') -1 else 1
                sign * (g[8].substring(1, 3).toLong() * 60 + g[8].substring(4, 6).toLong()) * 60_000L
            }
            return base + millis - offsetMs
        }

        /** `2026-11-19T02:12:05.123Z`: what Dart's `DateTime.tryParse` reads back. */
        fun formatIso(ms: Long): String {
            val c = utcCalendar().apply { timeInMillis = ms }
            return String.format(
                Locale.US,
                "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
                c.get(Calendar.YEAR),
                c.get(Calendar.MONTH) + 1,
                c.get(Calendar.DAY_OF_MONTH),
                c.get(Calendar.HOUR_OF_DAY),
                c.get(Calendar.MINUTE),
                c.get(Calendar.SECOND),
                c.get(Calendar.MILLISECOND),
            )
        }

        /** Gregorian whatever the phone's locale: a Thai locale would give Buddhist years. */
        private fun utcCalendar(): Calendar =
            GregorianCalendar(TimeZone.getTimeZone("UTC"), Locale.US)
    }
}
