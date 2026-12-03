package com.rideros.rideros_ai

import android.content.Intent
import android.os.Bundle
import com.rideros.rideros_ai.widget.ShiftTimer
import com.rideros.rideros_ai.widget.ShiftWidgetProvider
import com.rideros.rideros_ai.widget.WidgetLinks
import com.rideros.rideros_ai.widget.WidgetStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // A recreated activity, or one opened again from Recents, carries the old intent.
        if (savedInstanceState == null) stopTimerFromWidget(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        stopTimerFromWidget(intent)
        super.onNewIntent(intent)
    }

    /**
     * The widget's "หยุด": stop at the tap, before Flutter starts, so a slow start does not add
     * time. The router then opens the save flow for the stopped timer.
     */
    private fun stopTimerFromWidget(intent: Intent?) {
        if (intent == null || !WidgetLinks.isStop(intent.data)) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val store = WidgetStore(this)
        val userId = store.userId ?: return
        val stopped = ShiftTimer.stop(store.timer(userId), System.currentTimeMillis()) ?: return
        store.setTimer(userId, stopped)
        ShiftWidgetProvider.refreshAll(this)
    }

    /** `rideros/widget`: the app's side of [WidgetStore] (lib/core/platform/widget_storage.dart). */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rideros/widget")
            .setMethodCallHandler { call, result ->
                val store = WidgetStore(this)
                when (call.method) {
                    "read" -> result.success(store.read(call.argument<String>("key")!!))
                    "write" -> {
                        store.write(call.argument<String>("key")!!, call.argument<String>("value"))
                        result.success(null)
                    }
                    "refresh" -> {
                        ShiftWidgetProvider.refreshAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
