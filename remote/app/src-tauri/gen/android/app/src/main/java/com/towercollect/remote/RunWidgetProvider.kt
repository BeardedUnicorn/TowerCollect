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

/** The home-screen widget of the run in hand: its tier and wave, the coins the battle has earned. */
class RunWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        Widget.RUN.put(context, manager, ids)
    }

    /** A layout, the sizes (sp) of what is drawn in it, and what there is room to say. */
    private class Shape(val layout: Int, val hexagon: Float, val wave: Float, val coins: Float, val rate: Boolean = true, val best: Boolean = false)

    companion object {
        private val sizes = listOf(
            110 to 40, 140 to 40, 232 to 40,
            110 to 78, 140 to 78, 180 to 78, 200 to 78, 232 to 78, 264 to 78, 340 to 78,
            110 to 150, 180 to 150, 200 to 150, 264 to 150,
            200 to 260, 264 to 260,
        )

        fun views(context: Context, summary: JSONObject?, now: Long, whole: Boolean): RemoteViews {
            val art = WidgetArt(context)
            return WidgetArt.sized(sizes, usual = 232 to 78, whole) { width, height ->
                val run = summary?.optJSONObject("run")
                val views =
                    if (run != null && (WidgetStore.number(run, "tier") != null || WidgetStore.number(run, "wave") != null)) {
                        running(context, art, summary, run, now, shape((width / art.scale).toInt(), height), width)
                    } else {
                        idle(context, art, summary, run, now, (width / art.scale).toInt(), height, width)
                    }
                views.setOnClickPendingIntent(android.R.id.background, open(context, 1, "live"))
                views
            }
        }

        /** For a size (dp): the width as it is for text no larger than usual. */
        private fun shape(width: Int, height: Int) = when {
            height < 78 -> when {
                width < 140 -> Shape(R.layout.widget_run_narrow, hexagon = 34f, wave = 19f, coins = 0f)
                width < 232 -> Shape(R.layout.widget_run_narrow, hexagon = 38f, wave = 22f, coins = 0f)
                else -> Shape(R.layout.widget_run, hexagon = 40f, wave = 23f, coins = 16f)
            }
            height >= 260 && width >= 200 -> Shape(R.layout.widget_run_tall, hexagon = 88f, wave = 56f, coins = 24f, best = true)
            height >= 150 && width >= 200 -> Shape(R.layout.widget_run_tall, hexagon = 70f, wave = 46f, coins = 20f, best = true)
            width < 100 -> Shape(R.layout.widget_run_narrow, hexagon = 28f, wave = 19f, coins = 13f, rate = false)
            width < 140 -> Shape(R.layout.widget_run_narrow, hexagon = 38f, wave = 22f, coins = 14f, rate = false)
            height >= 150 -> Shape(R.layout.widget_run_narrow, hexagon = 56f, wave = 32f, coins = 18f, rate = false)
            width < 200 -> Shape(R.layout.widget_run_narrow, hexagon = 48f, wave = 27f, coins = 15f, rate = false)
            width < 232 -> Shape(R.layout.widget_run_narrow, hexagon = 52f, wave = 30f, coins = 15f)
            width < 264 -> Shape(R.layout.widget_run, hexagon = 52f, wave = 30f, coins = 16f)
            width < 340 -> Shape(R.layout.widget_run, hexagon = 58f, wave = 34f, coins = 18f)
            else -> Shape(R.layout.widget_run, hexagon = 58f, wave = 34f, coins = 20f, best = true)
        }

        private fun running(context: Context, art: WidgetArt, summary: JSONObject, run: JSONObject, now: Long, shape: Shape, full: Int): RemoteViews {
            val views = RemoteViews(context.packageName, shape.layout)
            val old = WidgetStore.isOld(summary, now)
            val look = Standing.of(summary, now)
            val gauge = Standing.gauge(WidgetStore.number(run, "wave"), WidgetStore.number(run, "best"))
            val asOf = WidgetStore.asOf(summary, now)
            val tall = shape.layout == R.layout.widget_run_tall

            views.setInt(android.R.id.background, "setBackgroundResource", look.background)
            // A tournament's tier as the game writes it ("5+").
            val tier = WidgetStore.text(run, "tierLabel") ?: WidgetStore.number(run, "tier")?.toInt()?.toString() ?: "–"
            show(views, R.id.run_tier, art.hexagon(tier, shape.hexagon, look.color, gauge), Standing.tier(context, tier, gauge))
            val newBest = gauge == 1f && look == Standing.LIVE
            // What the wave is, as fully as there is room to say: the last is said in the least.
            val labels = when {
                tall || asOf.isEmpty() -> listOf(context.getString(if (newBest) R.string.widget_best else R.string.widget_wave))
                look == Standing.TROUBLE -> listOf(context.getString(Standing.trouble(run) ?: R.string.widget_wave), asOf)
                !WidgetStore.isRecent(summary, now) -> WidgetStore.day(summary).let { listOf(context.getString(R.string.widget_wave_on, it), it) }
                look == Standing.PAUSED -> listOf(context.getString(R.string.widget_paused_at, asOf), context.getString(R.string.widget_paused), asOf)
                newBest -> listOf(context.getString(R.string.widget_best_at, asOf), context.getString(R.string.widget_best), asOf)
                else -> listOf(context.getString(R.string.widget_wave_at, asOf), asOf)
            }
            // What the hexagon's edge is a measure of.
            val best = WidgetStore.number(run, "best")?.takeIf { shape.best && gauge != 1f }?.let { context.getString(R.string.widget_of_best, WidgetStore.count(it)) }
            val coloured = newBest || !tall && (look == Standing.TROUBLE || look == Standing.PAUSED)
            views.setTextColor(R.id.run_label, ContextCompat.getColor(context, if (coloured) look.color else R.color.muted))
            val wave = WidgetStore.number(run, "wave")?.let { WidgetStore.count(it) } ?: "–"
            show(views, R.id.run_wave, art.figure(wave, shape.wave, R.color.text), context.getString(R.string.widget_wave_figure, wave))

            val coins = WidgetStore.text(run, "coinsEarnedText")
            val rate = WidgetStore.number(run, "coinsPerHour")?.let { WidgetStore.amount(it) }
            val drawn = coins?.takeIf { shape.coins > 0 }?.let { art.figure(it, shape.coins, R.color.coins) }
            val note = when {
                coins == null && rate == null -> context.getString(R.string.widget_no_coins)
                rate != null && (shape.rate || coins == null) -> context.getString(R.string.widget_rate, rate)
                else -> null
            }
            // The label has what the rest of its row leaves it (widget_run.xml and the others).
            val room = full - shape.hexagon * art.scale - when (shape.layout) {
                R.layout.widget_run -> 30 + 12 + 8 + maxOf(drawn?.let { art.width(it) } ?: 0f, note?.let { art.width(it, 12f) } ?: 0f)
                R.layout.widget_run_tall -> 32f + 16f
                else -> 24f + 10f
            }
            val (label, size) = art.fitting(room, if (best == null) labels else listOf("${labels[0]} · $best") + labels)
            views.setTextViewText(R.id.run_label, label)
            art.size(views, size, R.id.run_label)
            // What the narrowest has no room for at a size to be read is left out.
            visible(views, R.id.run_label, art.width(label, size) <= room)
            val earned = drawn?.takeIf { shape.layout != R.layout.widget_run_narrow || shape.coins * room / art.width(it) >= WidgetArt.LEAST }
            if (tall) {
                art.size(views, 12f, R.id.run_state, R.id.run_as_of, R.id.run_coins_label, R.id.run_rate_label)
                show(views, R.id.run_coins, art.figure(coins ?: "–", shape.coins, if (coins == null) R.color.idle else R.color.coins), coins ?: context.getString(R.string.widget_no_coins))
                show(views, R.id.run_rate_figure, art.figure(rate ?: "–", shape.coins, if (rate == null) R.color.idle else R.color.coins), rate ?: "–")
                views.setInt(R.id.run_pill, "setBackgroundResource", look.pill)
                val color = ContextCompat.getColor(context, look.color)
                views.setInt(R.id.run_dot, "setColorFilter", color)
                views.setTextColor(R.id.run_state, color)
                views.setTextViewText(R.id.run_state, if (old) context.getString(R.string.widget_out_of_date) else Standing.word(context, run))
                views.setTextViewText(R.id.run_as_of, asOf)
            } else {
                visible(views, R.id.run_earned, shape.coins > 0)
                visible(views, R.id.run_coins, earned != null)
                // (What the gold figure is, where it has a line over it to itself: since 2026-12-21.)
                if (shape.layout == R.layout.widget_run) {
                    visible(views, R.id.run_earned_label, earned != null && shape.hexagon >= 52f && art.scale <= WidgetArt.ROOMY)
                    art.size(views, 12f, R.id.run_earned_label)
                }
                visible(views, R.id.run_rate, note != null)
                if (earned != null) show(views, R.id.run_coins, earned, context.getString(R.string.widget_coins_figure, coins))
                views.setTextViewText(R.id.run_rate, note ?: "")
                art.size(views, 12f, R.id.run_rate)
            }
            return views
        }

        /** No run, or one the tool has not found the tier or the wave of yet; or no figures at all. */
        private fun idle(context: Context, art: WidgetArt, summary: JSONObject?, run: JSONObject?, now: Long, width: Int, height: Int, full: Int): RemoteViews {
            val narrow = width < 200
            val short = height < 78
            val tall = height >= 150 && !narrow
            val views = empty(context, art, width, height, when {
                summary == null -> context.getString(R.string.widget_unfilled)
                run != null && !WidgetStore.isOld(summary, now) -> Standing.word(context, run)
                else -> context.getString(R.string.widget_idle)
            }, alone = summary == null)
            art.size(views, 12f, R.id.run_today)
            val coins = WidgetStore.number(summary?.optJSONObject("today"), "coins")?.let { WidgetStore.amount(it) }
            val told = coins != null && !(short && narrow)
            visible(views, R.id.run_earned, told)
            visible(views, R.id.run_today, !narrow)
            visible(views, R.id.run_today_below, told && narrow && (width >= 110 || height >= 150))
            if (coins != null && told) {
                show(views, R.id.run_coins, art.figure(coins, if (tall) 20f else 16f, R.color.coins), context.getString(R.string.widget_coins_figure, coins))
                val asOf = WidgetStore.asOf(summary, now)
                val notes = when {
                    asOf.isEmpty() -> listOf(context.getString(R.string.widget_today))
                    WidgetStore.isToday(summary, now) -> listOf(context.getString(R.string.widget_today_at, asOf), context.getString(R.string.widget_today_alone))
                    else -> WidgetStore.day(summary).let { listOf(context.getString(R.string.widget_on_day, it), it) }
                }
                views.setTextViewText(R.id.run_today, notes[0])
                // Under the coins it has the width beside the hexagon, which `empty` has not at the smallest.
                val (note, size) = art.fitting(full - 28 - 12 - (if (width < 140) 0f else (if (height < 150) 42f else 54f) * art.scale), notes)
                views.setTextViewText(R.id.run_today_below, note)
                art.size(views, size, R.id.run_today_below)
            }
            return views
        }

        /** Any of the widgets with nothing to show, and why (`alone`, with nothing under that). `width` is as it is for text no larger than usual. */
        fun empty(context: Context, art: WidgetArt, width: Int, height: Int, why: String, alone: Boolean = true): RemoteViews {
            val narrow = width < 200
            val short = height < 78
            val tall = height >= 150 && (!narrow || alone && width >= 140)
            val views = RemoteViews(context.packageName, if (tall) R.layout.widget_run_idle_tall else R.layout.widget_run_idle)
            visible(views, R.id.run_tier, width >= 140 && !(short && narrow))
            views.setImageViewBitmap(R.id.run_tier, art.hexagon(null, when {
                tall -> if (narrow) 60f else 72f
                short -> 38f
                narrow && height < 150 -> 42f
                else -> 54f
            }, R.color.idle))
            art.size(views, if (narrow) 13f else if (tall) 16f else 14f, R.id.run_idle)
            if (!tall) views.setInt(R.id.run_idle, "setMaxLines", if (narrow) 4 else 2)
            views.setTextViewText(R.id.run_idle, why)
            visible(views, R.id.run_earned, false)
            visible(views, R.id.run_today_below, false)
            return views
        }

        /**
         * Said both ways, here and for all else that differs between sizes: the launcher may
         * fill in views it has already, from another size, as the widget is resized.
         */
        fun visible(views: RemoteViews, id: Int, shown: Boolean) = views.setViewVisibility(id, if (shown) View.VISIBLE else View.GONE)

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
