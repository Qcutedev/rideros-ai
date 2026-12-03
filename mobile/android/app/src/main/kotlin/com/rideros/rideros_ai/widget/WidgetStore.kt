package com.rideros.rideros_ai.widget

import android.content.Context

/**
 * The one place the Home timer is kept, shared by the app (through the `rideros/widget`
 * channel in MainActivity) and the home-screen widget, so neither holds a stale copy.
 */
class WidgetStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    fun read(key: String): String? = prefs.getString(key, null)

    /** `null` removes the key. */
    fun write(key: String, value: String?) {
        prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply()
    }

    /** The rider the widget works for; `null` while signed out. Set by the app. */
    val userId: String? get() = read(USER_ID)

    fun timer(userId: String): ShiftTimer = ShiftTimer.decode(read(timerKey(userId)))

    fun setTimer(userId: String, timer: ShiftTimer) = write(timerKey(userId), ShiftTimer.encode(timer))

    companion object {
        const val FILE = "rideros_widget"
        const val USER_ID = "widget.user_id"

        /** Same key as the app's timer store. */
        fun timerKey(userId: String) = "shift_timer.$userId"
    }
}
