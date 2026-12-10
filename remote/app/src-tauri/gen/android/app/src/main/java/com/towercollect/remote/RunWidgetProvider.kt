package com.towercollect.remote

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.util.Locale

/** The home-screen widget of the run in hand: its tier and wave, the coins the battle has earned. */
class RunWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = views(context, WidgetStore.load(context))
        for (id in ids) manager.updateAppWidget(id, views)
    }

    /** How the widget looks for a run's state: the colour of its hexagon, its border, its pill. */
    private enum class Look(val color: Int, val background: Int, val pill: Int) {
        LIVE(R.color.live, R.drawable.widget_background_live, R.drawable.widget_pill_live),
        PAUSED(R.color.paused, R.drawable.widget_background_paused, R.drawable.widget_pill_paused),
        IDLE(R.color.idle, R.drawable.widget_background_idle, R.drawable.widget_pill_idle),
    }

    /** A layout, the sizes (sp) of what is drawn in it, and what there is room to say. */
    private class Shape(val layout: Int, val hexagon: Float, val wave: Float, val coins: Float, val rate: Boolean = true, val label: Boolean = true)

    companion object {
        private val sizes = listOf(
            110 to 40, 140 to 40, 232 to 40,
            110 to 78, 140 to 78, 180 to 78, 200 to 78, 232 to 78, 264 to 78,
            110 to 150, 200 to 150, 264 to 150,
            200 to 260, 264 to 260,
        )

        fun views(context: Context, summary: JSONObject?, now: Long = System.currentTimeMillis()): RemoteViews {
            val art = WidgetArt(context)
            return WidgetArt.sized(sizes, usual = 232 to 78) { width, height ->
                val run = summary?.optJSONObject("run")
                val views =
                    if (run != null && (WidgetStore.number(run, "tier") != null || WidgetStore.number(run, "wave") != null)) {
                        running(context, art, summary, run, now, shape((width / art.scale).toInt(), height))
                    } else {
                        idle(context, art, summary, run, now, (width / art.scale).toInt(), height)
                    }
                views.setOnClickPendingIntent(android.R.id.background, open(context, 1, "live"))
                views
            }
        }

        /** For a size (dp): the width as it is for text no larger than usual. */
        private fun shape(width: Int, height: Int) = when {
            height < 78 -> when {
                width < 140 -> Shape(R.layout.widget_run_narrow, hexagon = 34f, wave = 19f, coins = 0f, label = false)
                width < 232 -> Shape(R.layout.widget_run_narrow, hexagon = 38f, wave = 22f, coins = 0f)
                else -> Shape(R.layout.widget_run, hexagon = 40f, wave = 23f, coins = 16f)
            }
            height >= 260 && width >= 200 -> Shape(R.layout.widget_run_tall, hexagon = 88f, wave = 56f, coins = 24f)
            height >= 150 && width >= 200 -> Shape(R.layout.widget_run_tall, hexagon = 70f, wave = 46f, coins = 20f)
            height >= 150 -> Shape(R.layout.widget_run_narrow, hexagon = 56f, wave = 32f, coins = 18f, rate = false)
            width < 140 -> Shape(R.layout.widget_run_narrow, hexagon = 38f, wave = 22f, coins = 14f, rate = false, label = false)
            width < 200 -> Shape(R.layout.widget_run_narrow, hexagon = 48f, wave = 27f, coins = 15f, rate = false)
            width < 232 -> Shape(R.layout.widget_run_narrow, hexagon = 52f, wave = 30f, coins = 15f)
            width < 264 -> Shape(R.layout.widget_run, hexagon = 52f, wave = 30f, coins = 16f)
            else -> Shape(R.layout.widget_run, hexagon = 58f, wave = 34f, coins = 18f)
        }

        private fun running(context: Context, art: WidgetArt, summary: JSONObject, run: JSONObject, now: Long, shape: Shape): RemoteViews {
            val views = RemoteViews(context.packageName, shape.layout)
            val old = WidgetStore.isOld(summary, now)
            val state = WidgetStore.text(run, "state")
            val look = when {
                old -> Look.IDLE
                state == "capturing" -> Look.LIVE
                state == "paused" -> Look.PAUSED
                else -> Look.IDLE
            }
            val asOf = WidgetStore.asOf(summary, now)
            val tall = shape.layout == R.layout.widget_run_tall

            views.setInt(android.R.id.background, "setBackgroundResource", look.background)
            val tier = WidgetStore.number(run, "tier")?.toInt()?.toString() ?: "–"
            show(views, R.id.run_tier, art.hexagon(tier, shape.hexagon, look.color), context.getString(R.string.widget_tier, tier))
            views.setTextViewText(R.id.run_label, when {
                tall || asOf.isEmpty() -> context.getString(R.string.widget_wave)
                !WidgetStore.isRecent(summary, now) -> WidgetStore.day(summary).let { if (shape.label) context.getString(R.string.widget_wave_on, it) else it }
                !shape.label -> asOf
                look == Look.PAUSED -> context.getString(R.string.widget_paused_at, asOf)
                else -> context.getString(R.string.widget_wave_at, asOf)
            })
            val wave = WidgetStore.number(run, "wave")?.let { String.format(Locale.US, "%,d", it.toLong()) } ?: "–"
            show(views, R.id.run_wave, art.figure(wave, shape.wave, R.color.text), context.getString(R.string.widget_wave_figure, wave))

            val coins = WidgetStore.text(run, "coinsEarnedText")
            val rate = WidgetStore.number(run, "coinsPerHour")?.let { WidgetStore.amount(it) }
            if (tall) {
                art.size(views, 12f, R.id.run_label, R.id.run_state, R.id.run_as_of, R.id.run_coins_label, R.id.run_rate_label)
                show(views, R.id.run_coins, art.figure(coins ?: "–", shape.coins, if (coins == null) R.color.idle else R.color.coins), coins ?: context.getString(R.string.widget_no_coins))
                show(views, R.id.run_rate_figure, art.figure(rate ?: "–", shape.coins, if (rate == null) R.color.idle else R.color.coins), rate ?: "–")
                views.setInt(R.id.run_pill, "setBackgroundResource", look.pill)
                val color = ContextCompat.getColor(context, look.color)
                views.setInt(R.id.run_dot, "setColorFilter", color)
                views.setTextColor(R.id.run_state, color)
                views.setTextViewText(R.id.run_state, if (old) context.getString(R.string.widget_out_of_date) else word(context, state))
                views.setTextViewText(R.id.run_as_of, asOf)
            } else {
                val note = when {
                    coins == null && rate == null -> context.getString(R.string.widget_no_coins)
                    rate != null && (shape.rate || coins == null) -> context.getString(R.string.widget_rate, rate)
                    else -> null
                }
                visible(views, R.id.run_earned, shape.coins > 0)
                visible(views, R.id.run_coins, coins != null && shape.coins > 0)
                visible(views, R.id.run_rate, note != null)
                if (coins != null && shape.coins > 0) show(views, R.id.run_coins, art.figure(coins, shape.coins, R.color.coins), context.getString(R.string.widget_coins_figure, coins))
                views.setTextViewText(R.id.run_rate, note ?: "")
                art.size(views, 12f, R.id.run_rate)
            }
            return views
        }

        /** No run, or one the tool has not found the tier or the wave of yet; or no figures at all. */
        private fun idle(context: Context, art: WidgetArt, summary: JSONObject?, run: JSONObject?, now: Long, width: Int, height: Int): RemoteViews {
            val narrow = width < 200
            val short = height < 78
            val tall = height >= 150 && !narrow
            val views = RemoteViews(context.packageName, if (tall) R.layout.widget_run_idle_tall else R.layout.widget_run_idle)
            visible(views, R.id.run_tier, width >= 140 && !(short && narrow))
            views.setImageViewBitmap(R.id.run_tier, art.hexagon(null, when {
                tall -> 72f
                short -> 38f
                narrow && height < 150 -> 42f
                else -> 54f
            }, R.color.idle))
            art.size(views, if (tall) 16f else if (narrow) 12f else 14f, R.id.run_idle)
            if (!tall) views.setInt(R.id.run_idle, "setMaxLines", if (narrow) 4 else 2)
            art.size(views, 12f, R.id.run_today)
            views.setTextViewText(R.id.run_idle, when {
                summary == null -> context.getString(R.string.widget_unfilled)
                run != null && !WidgetStore.isOld(summary, now) -> word(context, WidgetStore.text(run, "state"))
                else -> context.getString(R.string.widget_idle)
            })
            val coins = WidgetStore.number(summary?.optJSONObject("today"), "coins")?.let { WidgetStore.amount(it) }
            val told = coins != null && !(short && narrow)
            visible(views, R.id.run_earned, told)
            visible(views, R.id.run_today, !narrow)
            visible(views, R.id.run_today_below, told && narrow)
            if (coins != null && told) {
                show(views, R.id.run_coins, art.figure(coins, if (tall) 20f else 16f, R.color.coins), context.getString(R.string.widget_coins_figure, coins))
                val asOf = WidgetStore.asOf(summary, now)
                val note = when {
                    asOf.isEmpty() -> context.getString(R.string.widget_today)
                    WidgetStore.isToday(summary, now) -> context.getString(R.string.widget_today_at, asOf)
                    else -> context.getString(R.string.widget_on_day, WidgetStore.day(summary))
                }
                views.setTextViewText(R.id.run_today, note)
                views.setTextViewText(R.id.run_today_below, note)
            }
            return views
        }

        private fun word(context: Context, state: String?) = context.getString(when (state) {
            "capturing" -> R.string.widget_capturing
            "paused" -> R.string.widget_paused
            "starting" -> R.string.widget_starting
            "stopping" -> R.string.widget_stopping
            else -> R.string.widget_running
        })

        /**
         * Said both ways, here and for all else that differs between sizes: the launcher may
         * fill in views it has already, from another size, as the widget is resized.
         */
        private fun visible(views: RemoteViews, id: Int, shown: Boolean) = views.setViewVisibility(id, if (shown) View.VISIBLE else View.GONE)

        /** A drawn figure, and what it says aloud. */
        fun show(views: RemoteViews, id: Int, picture: Bitmap, says: String) {
            views.setImageViewBitmap(id, picture)
            views.setContentDescription(id, says)
        }

        /** Opens the app on a screen: `tab` is an extra the page asks for (GoogleSignInPlugin.openedOn). */
        fun open(context: Context, request: Int, tab: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (tab != null) intent.putExtra("tab", tab)
            return PendingIntent.getActivity(context, request, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
