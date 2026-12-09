package com.towercollect.remote

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Debug builds only (src/debug): feeds the widgets a summary from adb, to see them drawn with
 * no agent and no push.
 *   adb shell am broadcast -n com.towercollect.remote/.DebugWidgetReceiver --es summary '<json>'
 * With no summary it only draws them again from what is kept.
 */
class DebugWidgetReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val summary = intent.getStringExtra("summary")
        if (summary != null) WidgetStore.save(context, summary) else WidgetStore.refresh(context)
    }
}
