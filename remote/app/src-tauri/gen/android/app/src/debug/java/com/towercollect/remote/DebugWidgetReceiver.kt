package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Debug builds only (src/debug): feeds the widgets a summary from adb, to see them drawn with
 * no agent and no push.
 *   adb shell am broadcast -n com.towercollect.remote/.DebugWidgetReceiver --es summary '<json>'
 * With no summary it only draws them again from what is kept.
 *
 * `--es pin run` (or `stats`) asks the launcher to put that widget on the home screen, with the
 * app in front: the launcher then asks, and its Add is to be pressed.
 */
class DebugWidgetReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pin = intent.getStringExtra("pin")
        if (pin != null) {
            val manager = AppWidgetManager.getInstance(context)
            val provider = if (pin == "stats") StatsWidgetProvider::class.java else RunWidgetProvider::class.java
            try {
                if (Build.VERSION.SDK_INT >= 26 && manager.isRequestPinAppWidgetSupported) manager.requestPinAppWidget(ComponentName(context, provider), null, null)
            } catch (refused: IllegalStateException) {
                // The app is not in front: the launcher takes a pin only from one that is.
            }
            return
        }
        val summary = intent.getStringExtra("summary")
        if (summary != null) WidgetStore.save(context, summary) else WidgetStore.refresh(context)
    }
}
