package com.towercollect.remote

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/** The home-screen widget of the run in hand: its tier and wave, the coins the battle has earned. */
class RunWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val summary = WidgetStore.load(context)
        for (id in ids) manager.updateAppWidget(id, views(context, summary))
    }

    companion object {
        fun views(context: Context, summary: JSONObject?): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_run)
            val run = summary?.optJSONObject("run")
            val tier = WidgetStore.number(run, "tier")
            val wave = WidgetStore.number(run, "wave")
            if (run != null && (tier != null || wave != null)) {
                views.setViewVisibility(R.id.run_idle, View.GONE)
                views.setViewVisibility(R.id.run_tier, View.VISIBLE)
                views.setViewVisibility(R.id.run_wave, View.VISIBLE)
                views.setTextViewText(R.id.run_tier, tier?.let { "Tier ${it.toInt()}" } ?: "Tier –")
                views.setTextViewText(R.id.run_wave, wave?.let { "Wave ${String.format("%,d", it.toLong())}" } ?: "Wave –")
                val coins = WidgetStore.text(run, "coinsEarnedText")
                val rate = WidgetStore.number(run, "coinsPerHour")
                val paused = run.optString("state") == "paused"
                views.setTextViewText(R.id.run_coins, listOfNotNull(
                    coins?.let { "$it coins" }, rate?.let { WidgetStore.amount(it) + "/h" }, if (paused) "paused" else null,
                ).joinToString(" · ").ifEmpty { "no coins read yet" })
            } else {
                views.setViewVisibility(R.id.run_idle, View.VISIBLE)
                views.setViewVisibility(R.id.run_tier, View.GONE)
                views.setViewVisibility(R.id.run_wave, View.GONE)
                views.setTextViewText(R.id.run_idle, if (summary == null) "Open the app once to fill this in" else "No capture running")
                val today = summary?.optJSONObject("today")
                views.setTextViewText(R.id.run_coins, if (today == null) "" else WidgetStore.amount(WidgetStore.number(today, "coins")) + " coins today")
            }
            views.setTextViewText(R.id.run_as_of, WidgetStore.asOf(summary))
            views.setOnClickPendingIntent(R.id.widget_root, open(context, 1, null))
            return views
        }

        /** Opens the app; `tab` is passed on as an extra for the page to read. */
        fun open(context: Context, request: Int, tab: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (tab != null) intent.putExtra("tab", tab)
            return PendingIntent.getActivity(context, request, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
