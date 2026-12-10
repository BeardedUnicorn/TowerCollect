package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import kotlin.math.roundToInt

/** The home-screen widget of what was earned today and in the last seven days. */
class StatsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        Widget.STATS.put(context, manager, ids)
    }

    companion object {
        private val sizes = listOf(110, 165, 260).flatMap { height -> listOf(180, 220, 262).map { width -> width to height } }

        fun views(context: Context, summary: JSONObject?, now: Long, whole: Boolean): RemoteViews {
            val art = WidgetArt(context)
            return WidgetArt.sized(sizes, usual = 220 to 165, whole) { full, height ->
                // As wide as it is for text no larger than usual.
                val width = (full / art.scale).toInt()
                if (summary == null) return@sized RunWidgetProvider.empty(context, art, width, height, context.getString(R.string.widget_unfilled)).apply {
                    setOnClickPendingIntent(android.R.id.background, RunWidgetProvider.open(context, 2, "history"))
                }
                val views = RemoteViews(context.packageName, R.layout.widget_stats)
                val small = height < 165
                val asOf = WidgetStore.asOf(summary, now)
                views.setViewVisibility(R.id.stats_header, if (small) View.GONE else View.VISIBLE)
                views.setTextViewText(R.id.stats_title, context.getString(R.string.widget_earned))
                art.size(views, if (width < 220) 13f else 15f, R.id.stats_title)
                art.size(views, 12f, R.id.stats_as_of)
                views.setTextViewText(R.id.stats_as_of, asOf)
                pad(context, views, android.R.id.background, if (small) 8 else if (width < 220) 10 else 12)

                // Figures from before today were not earned today: that tile says the day instead.
                val isToday = asOf.isEmpty() || WidgetStore.isToday(summary, now)
                val today = if (isToday) context.getString(R.string.widget_today) else WidgetStore.day(summary)
                // Today is set against yesterday, where the Mac says what that came to.
                val before = if (isToday && width >= 220) WidgetStore.number(summary.optJSONObject("yesterday"), "coins") else null
                views.removeAllViews(R.id.stats_tiles)
                for ((name, totals, note) in listOf(
                    Triple(today, summary.optJSONObject("today"), before?.let { context.getString(R.string.widget_yesterday, WidgetStore.amount(it, brief = true)) }),
                    Triple(context.getString(R.string.widget_week), summary.optJSONObject("week"), null),
                )) views.addView(R.id.stats_tiles, tile(context, art, name, totals, note ?: battles(context, totals), width, height))
                views.setOnClickPendingIntent(android.R.id.background, RunWidgetProvider.open(context, 2, "history"))
                views
            }
        }

        private fun battles(context: Context, totals: JSONObject?): String? =
            WidgetStore.number(totals, "battles")?.toInt()?.let { context.resources.getQuantityString(R.plurals.widget_battles, it, it) }

        private fun tile(context: Context, art: WidgetArt, name: String, totals: JSONObject?, note: String?, width: Int, height: Int): RemoteViews {
            val narrow = width < 220
            val brief = width < 262
            val small = height < 165
            val large = height >= 260
            val stacked = large || (narrow && !small)
            val views = RemoteViews(context.packageName, if (stacked) R.layout.widget_stats_tile_tall else R.layout.widget_stats_tile)
            pad(context, views, R.id.tile, if (narrow || small) 8 else if (brief) 10 else 12)

            art.size(views, if (narrow) 11f else 12f, R.id.tile_name, R.id.tile_time, R.id.tile_note, R.id.tile_cells_label, R.id.tile_gems_label)
            views.setTextViewText(R.id.tile_name, name)
            val captured = WidgetStore.number(totals, "capturedMs")
            views.setTextViewText(R.id.tile_time, if (captured == null || width < 170) "" else if (brief) WidgetStore.hours(captured) else WidgetStore.duration(captured))

            views.setTextViewText(R.id.tile_note, note ?: "")
            RunWidgetProvider.visible(views, R.id.tile_note, note != null && !small)

            fun show(id: Int, says: Int, key: String, sp: Float, color: Int, write: (Double) -> String) {
                val value = WidgetStore.number(totals, key)
                val text = value?.let(write) ?: "–"
                RunWidgetProvider.show(views, id, art.figure(text, sp, if (value == null) R.color.idle else color), context.getString(says, text))
            }
            val figures = if (large) 20f else if (narrow && small) 12f else if (small) 14f else 15f
            show(R.id.tile_coins, R.string.widget_coins_figure, "coins", if (large) 30f else if (small) 20f else if (narrow) 23f else 27f, R.color.coins) { WidgetStore.amount(it, narrow) }
            show(R.id.tile_cells, R.string.widget_cells_figure, "cells", figures, R.color.text) { WidgetStore.amount(it, brief) }
            show(R.id.tile_gems, R.string.widget_gems_figure, "gems", figures, R.color.gems) { WidgetStore.gained(it, brief) }
            return views
        }

        private fun pad(context: Context, views: RemoteViews, id: Int, dp: Int) {
            val padding = (dp * context.resources.displayMetrics.density).roundToInt()
            views.setViewPadding(id, padding, padding, padding, padding)
        }
    }
}
