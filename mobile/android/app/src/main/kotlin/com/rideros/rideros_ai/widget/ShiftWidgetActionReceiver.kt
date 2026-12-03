package com.rideros.rideros_ai.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * "เริ่มงาน" on the widget: starts the timer at the moment of the tap without opening the
 * app. Not exported, so only the widget's own PendingIntent can reach it.
 */
class ShiftWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_START) return
        val store = WidgetStore(context)
        val userId = store.userId
        if (userId != null) {
            ShiftTimer.start(store.timer(userId), System.currentTimeMillis())
                ?.let { store.setTimer(userId, it) }
        }
        ShiftWidgetProvider.refreshAll(context)
    }

    companion object {
        const val ACTION_START = "com.rideros.rideros_ai.widget.START"
    }
}
