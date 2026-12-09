package com.towercollect.remote

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Locale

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
                views.setTextViewText(R.id.run_tier, context.getString(R.string.widget_tier, tier?.toInt()?.toString() ?: "–"))
                views.setTextViewText(R.id.run_wave, context.getString(R.string.widget_wave, wave?.let { String.format(Locale.US, "%,d", it.toLong()) } ?: "–"))
                val coins = WidgetStore.text(run, "coinsEarnedText")
                val rate = WidgetStore.number(run, "coinsPerHour")
                views.setViewVisibility(R.id.run_state, if (run.optString("state") == "paused") View.VISIBLE else View.GONE)
                views.setTextViewText(R.id.run_coins, listOfNotNull(
                    coins?.let { context.getString(R.string.widget_coins_earned, it) },
                    rate?.let { context.getString(R.string.widget_coins_per_hour, WidgetStore.amount(it)) },
                ).joinToString(" · ").ifEmpty { context.getString(R.string.widget_no_coins) })
            } else {
                views.setViewVisibility(R.id.run_idle, View.VISIBLE)
                views.setViewVisibility(R.id.run_tier, View.GONE)
                views.setViewVisibility(R.id.run_wave, View.GONE)
                views.setViewVisibility(R.id.run_state, View.GONE)
                views.setTextViewText(R.id.run_idle, context.getString(if (summary == null) R.string.widget_unfilled else R.string.widget_idle))
                val today = summary?.optJSONObject("today")
                views.setTextViewText(R.id.run_coins, if (today == null) "" else context.getString(R.string.widget_coins_today, WidgetStore.amount(WidgetStore.number(today, "coins"))))
            }
            views.setTextViewText(R.id.run_as_of, WidgetStore.asOf(summary))
            views.setOnClickPendingIntent(R.id.widget_root, open(context, 1, "live"))
            return views
        }

        /** Opens the app on a screen: `tab` is an extra the page asks for (GoogleSignInPlugin.openedOn). */
        fun open(context: Context, request: Int, tab: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (tab != null) intent.putExtra("tab", tab)
            return PendingIntent.getActivity(context, request, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
