package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import org.json.JSONObject

/** The home-screen widget of what was earned today and in the last seven days. */
class StatsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val summary = WidgetStore.load(context)
        for (id in ids) manager.updateAppWidget(id, views(context, summary))
    }

    companion object {
        fun views(context: Context, summary: JSONObject?): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_stats)
            val today = summary?.optJSONObject("today")
            val week = summary?.optJSONObject("week")
            fun fill(totals: JSONObject?, coins: Int, cells: Int, gems: Int, time: Int) {
                views.setTextViewText(coins, if (totals == null) "–" else WidgetStore.amount(WidgetStore.number(totals, "coins")))
                views.setTextViewText(cells, if (totals == null) "–" else WidgetStore.amount(WidgetStore.number(totals, "cells")))
                views.setTextViewText(gems, if (totals == null) "–" else WidgetStore.amount(WidgetStore.number(totals, "gems")))
                views.setTextViewText(time, if (totals == null) "–" else WidgetStore.duration(WidgetStore.number(totals, "capturedMs")))
            }
            fill(today, R.id.stats_today_coins, R.id.stats_today_cells, R.id.stats_today_gems, R.id.stats_today_time)
            fill(week, R.id.stats_week_coins, R.id.stats_week_cells, R.id.stats_week_gems, R.id.stats_week_time)
            views.setTextViewText(R.id.stats_as_of, WidgetStore.asOf(summary))
            views.setOnClickPendingIntent(R.id.widget_root, RunWidgetProvider.open(context, 2, "history"))
            return views
        }
    }
}
