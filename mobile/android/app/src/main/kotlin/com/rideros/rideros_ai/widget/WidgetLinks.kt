package com.rideros.rideros_ai.widget

import android.net.Uri

/**
 * Links the widget opens the app with. They go to MainActivity as explicit intents (there is
 * no intent-filter for them) and Flutter's deep linking hands them to the router, which maps
 * them in `lib/app/router.dart` (`widgetLinkLocation`).
 */
object WidgetLinks {
    /** Stops the timer at the tap (MainActivity), then opens the save flow. */
    const val STOP = "rideros://widget/stop"

    /** Opens the save flow for a timer already stopped. */
    const val SAVE_TIMER = "rideros://widget/save-timer"

    /** Opens the income form over Home. */
    const val INCOME = "rideros://widget/income"

    fun isStop(uri: Uri?): Boolean =
        uri != null && uri.scheme == "rideros" && uri.host == "widget" && uri.path == "/stop"
}
