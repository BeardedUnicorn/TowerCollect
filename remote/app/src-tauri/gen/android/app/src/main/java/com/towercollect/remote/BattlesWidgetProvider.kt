package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import org.json.JSONObject

/**
 * The home-screen widget of the last battles: a row to each, the one in hand before the rest. A
 * row's hexagon is a gauge of how near its wave came to the best seen on its tier.
 */
class BattlesWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = Widget.BATTLES.put(context, manager, ids)

    companion object {
        private val heights = listOf(78, 110, 160, 214, 268, 322)
        private val sizes = listOf(180, 264).flatMap { width -> heights.map { width to it } } + listOf(160, 214, 268, 322).map { 340 to it }

        /** How tall a row is at its least (dp), and what the widget keeps clear above and below them all. */
        private const val ROW = 48
        private const val CLEAR = 16

        fun views(context: Context, summary: JSONObject?, now: Long, whole: Boolean): RemoteViews {
            val art = WidgetArt(context)
            val said = summary?.optJSONArray("battles")
            val battles = (0 until (said?.length() ?: 0)).mapNotNull { said?.optJSONObject(it) }
            return WidgetArt.sized(sizes, usual = 264 to 160, whole) { full, height ->
                val width = (full / art.scale).toInt()
                val room = ((height / art.scale - CLEAR) / ROW).toInt().coerceIn(1, 6)
                val views = when {
                    battles.isEmpty() -> RunWidgetProvider.empty(context, art, width, height, context.getString(if (summary == null) R.string.widget_unfilled else R.string.widget_no_battles))
                    room == 1 -> one(context, art, summary, battles[0], now, width)
                    else -> list(context, art, summary, battles.take(room), room, now, width)
                }
                views.setOnClickPendingIntent(android.R.id.background, RunWidgetProvider.open(context, 5, "history"))
                views
            }
        }

        /** A row to each battle. Fewer of them than there is room for stand at the top. */
        private fun list(context: Context, art: WidgetArt, summary: JSONObject?, battles: List<JSONObject>, room: Int, now: Long, width: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_battles)
            views.removeAllViews(R.id.battles_rows)
            val narrow = width < 264
            for ((index, battle) in battles.withIndex()) {
                val row = RemoteViews(context.packageName, R.layout.widget_battle)
                fill(context, art, row, summary, battle, now, width, hexagon = if (narrow) 31f else 36f, wave = if (narrow) 18f else 21f, coins = if (narrow) 14f else 17f)
                val density = context.resources.displayMetrics.density
                row.setViewPadding(R.id.battle_told, ((if (narrow) 10 else 14) * density).toInt(), 0, (6 * density).toInt(), 0)
                RunWidgetProvider.visible(row, R.id.battle_line, index > 0)
                views.addView(R.id.battles_rows, row)
            }
            repeat(room - battles.size) { views.addView(R.id.battles_rows, RemoteViews(context.packageName, R.layout.widget_battle_none)) }
            return views
        }

        /** The last battle alone, where there is room for no more. */
        private fun one(context: Context, art: WidgetArt, summary: JSONObject?, battle: JSONObject, now: Long, width: Int): RemoteViews {
            val narrow = width < 264
            val views = RemoteViews(context.packageName, if (narrow) R.layout.widget_battles_one_narrow else R.layout.widget_battles_one)
            if (!narrow) {
                RunWidgetProvider.visible(views, R.id.battle_earned_label, WidgetStore.text(battle, "coins") != null && art.scale <= WidgetArt.ROOMY)
                art.size(views, 12f, R.id.battle_earned_label)
            }
            fill(context, art, views, summary, battle, now, width, hexagon = if (narrow) 46f else 52f, wave = if (narrow) 25f else 30f, coins = if (narrow) 14f else 18f, level = false)
            return views
        }

        private fun fill(context: Context, art: WidgetArt, views: RemoteViews, summary: JSONObject?, battle: JSONObject, now: Long, width: Int, hexagon: Float, wave: Float, coins: Float, level: Boolean = true) {
            val began = WidgetStore.number(battle, "began")
            val going = began != null
            val narrow = width < 264
            val standing = Standing.of(summary, now)
            val reached = WidgetStore.number(battle, "wave")
            val gauge = Standing.gauge(reached, WidgetStore.number(battle, "best"))
            // A tournament's tier as the game writes it ("5+").
            val tier = WidgetStore.text(battle, "tierLabel") ?: WidgetStore.number(battle, "tier")?.toInt()?.toString() ?: "–"
            val figure = reached?.let { WidgetStore.count(it) } ?: "–"
            RunWidgetProvider.show(views, R.id.battle_tier, art.hexagon(tier, hexagon, if (going) standing.color else R.color.text, gauge), Standing.tier(context, tier, gauge))
            RunWidgetProvider.show(views, R.id.battle_wave, art.figure(figure, wave, R.color.text), context.getString(R.string.widget_wave_figure, figure))

            val told = WidgetStore.number(summary, "at")?.toLong() ?: now
            val lasted = if (going) told - began!!.toLong() else WidgetStore.number(battle, "ms")?.toLong()
            val length = lasted?.let { WidgetStore.duration(it.toDouble()) }
            val note = when {
                !going -> WidgetStore.number(battle, "at")?.let { WidgetStore.moment(it.toLong(), now, brief = narrow) }
                standing == Standing.IDLE -> if (narrow) WidgetStore.moment(told, now, brief = true) else context.getString(R.string.run_last_heard, WidgetStore.asOf(summary, now))
                standing == Standing.LIVE -> context.getString(R.string.widget_going)
                else -> Standing.word(context, summary?.optJSONObject("run"))
            }
            // In a narrow row the length goes under the coins, in the place of the coins an hour.
            val under = narrow && level
            views.setTextViewText(R.id.battle_note, listOfNotNull(
                note, length.takeIf { !under && !(going && standing == Standing.IDLE) },
                context.getString(R.string.widget_row_best).takeIf { gauge == 1f && width >= 340 },
            ).joinToString(" · "))
            views.setTextColor(R.id.battle_note, ContextCompat.getColor(context, if (going && standing != Standing.IDLE) standing.color else R.color.muted))

            val earned = WidgetStore.text(battle, "coins")?.let { if (narrow && it.length > 6) WidgetStore.brief(it) else it }
            RunWidgetProvider.visible(views, R.id.battle_coins, earned != null)
            if (earned != null) RunWidgetProvider.show(views, R.id.battle_coins, art.figure(earned, coins, R.color.coins, line = if (level) wave else coins), context.getString(R.string.widget_coins_figure, earned))
            val rate = if (going) WidgetStore.number(summary?.optJSONObject("run"), "coinsPerHour")?.let { WidgetStore.amount(it) } else WidgetStore.text(battle, "perHour")
            val small = if (under) length else if (narrow) null else rate?.let { context.getString(if (level && width >= 340) R.string.widget_earned_rate else R.string.widget_rate, it) }
            views.setTextViewText(R.id.battle_rate, small ?: "")
            RunWidgetProvider.visible(views, R.id.battle_rate, small != null)
            art.size(views, 12f, R.id.battle_note, R.id.battle_rate)
        }
    }
}
