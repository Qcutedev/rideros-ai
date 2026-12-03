package com.rideros.rideros_ai.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.rideros.rideros_ai.MainActivity
import com.rideros.rideros_ai.R
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The home-screen "start work" widget. Four faces: signed out, idle, running (a Chronometer the
 * system ticks without the app) and stopped but not saved. It only reads [WidgetStore]; every
 * change (app, widget button, clock change, boot) ends in [refreshAll].
 */
class ShiftWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        manager.updateAppWidget(ids, render(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            // The start time on the face and the Chronometer base depend on the clock.
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> refreshAll(context)
        }
    }

    companion object {
        private const val REQUEST_OPEN = 0
        private const val REQUEST_START = 1
        private const val REQUEST_STOP = 2
        private const val REQUEST_SAVE = 3
        private const val REQUEST_INCOME = 4

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ShiftWidgetProvider::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, render(context))
        }

        private fun render(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.shift_widget)
            views.setOnClickPendingIntent(android.R.id.background, openApp(context, null, REQUEST_OPEN))
            val store = WidgetStore(context)
            val userId = store.userId
            views.setViewVisibility(R.id.widget_signed_out, if (userId == null) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_content, if (userId == null) View.GONE else View.VISIBLE)
            if (userId == null) return views

            views.setOnClickPendingIntent(R.id.widget_income, openApp(context, WidgetLinks.INCOME, REQUEST_INCOME))
            when (val timer = store.timer(userId)) {
                ShiftTimer.Idle -> {
                    views.setTextViewText(R.id.widget_title, context.getString(R.string.widget_idle_title))
                    show(views, dot = false, started = null, elapsed = null)
                    views.setTextViewText(R.id.widget_body, context.getString(R.string.widget_idle_body))
                    views.setTextViewText(R.id.widget_primary, context.getString(R.string.widget_start))
                    views.setOnClickPendingIntent(R.id.widget_primary, startTimer(context))
                }
                is ShiftTimer.Running -> {
                    views.setTextViewText(R.id.widget_title, context.getString(R.string.widget_running_title))
                    val started = context.getString(R.string.widget_started_at, time(timer.startMs))
                    val base = ShiftTimer.chronometerBase(
                        timer.startMs,
                        System.currentTimeMillis(),
                        SystemClock.elapsedRealtime(),
                    )
                    show(views, dot = true, started = started, elapsed = base)
                    views.setTextViewText(R.id.widget_primary, context.getString(R.string.widget_stop))
                    views.setOnClickPendingIntent(R.id.widget_primary, openApp(context, WidgetLinks.STOP, REQUEST_STOP))
                }
                is ShiftTimer.Stopped -> {
                    views.setTextViewText(R.id.widget_title, context.getString(R.string.widget_stopped_title))
                    show(views, dot = false, started = null, elapsed = null)
                    views.setTextViewText(
                        R.id.widget_body,
                        context.getString(
                            R.string.widget_stopped_range,
                            duration(context, ShiftTimer.minutesBetween(timer.startMs, timer.stopMs)),
                            time(timer.startMs),
                            time(timer.stopMs),
                        ),
                    )
                    views.setTextViewText(R.id.widget_primary, context.getString(R.string.widget_save))
                    views.setOnClickPendingIntent(
                        R.id.widget_primary,
                        openApp(context, WidgetLinks.SAVE_TIMER, REQUEST_SAVE),
                    )
                }
            }
            return views
        }

        /** Running: dot, start time and clock. Otherwise the body line instead of the clock. */
        private fun show(views: RemoteViews, dot: Boolean, started: String?, elapsed: Long?) {
            views.setViewVisibility(R.id.widget_dot, if (dot) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_started, if (started == null) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.widget_started, started ?: "")
            views.setViewVisibility(R.id.widget_elapsed, if (elapsed == null) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.widget_body, if (elapsed == null) View.VISIBLE else View.GONE)
            views.setChronometer(R.id.widget_elapsed, elapsed ?: SystemClock.elapsedRealtime(), null, elapsed != null)
        }

        /** Device time, 24-hour, as in the app. */
        private fun time(ms: Long): String = SimpleDateFormat("HH:mm", Locale.US).format(Date(ms))

        /** "2 ชม. 5 นาที", "45 นาที", "3 ชม." like the app's durationLabel. */
        private fun duration(context: Context, minutes: Long): String {
            val hours = minutes / 60
            val rest = minutes % 60
            return when {
                hours == 0L -> context.getString(R.string.widget_minutes, rest)
                rest == 0L -> context.getString(R.string.widget_hours, hours)
                else -> context.getString(R.string.widget_hours_minutes, hours, rest)
            }
        }

        private fun startTimer(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            REQUEST_START,
            Intent(context, ShiftWidgetActionReceiver::class.java)
                .setAction(ShiftWidgetActionReceiver.ACTION_START),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** MainActivity with [link] (explicit intent), or as the launcher opens it. */
        private fun openApp(context: Context, link: String?, requestCode: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                if (link == null) {
                    action = Intent.ACTION_MAIN
                    addCategory(Intent.CATEGORY_LAUNCHER)
                } else {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse(link)
                }
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
    }
}
