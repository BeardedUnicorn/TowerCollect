package com.towercollect.remote

import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.util.Locale
import kotlin.concurrent.thread

/**
 * The home-screen widget of the game speed. Its − and + change a number on the phone and nothing
 * else; a Set then appears, away from both, and that alone asks the Mac for it (SpeedAsk).
 */
class SpeedWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = Widget.SPEED.put(context, manager, ids)

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            LESS -> press(context, up = false)
            MORE -> press(context, up = true)
            SET -> set(context)
            LOOK -> redraw(context)
            else -> super.onReceive(context, intent)
        }
    }

    private fun press(context: Context, up: Boolean) {
        val now = System.currentTimeMillis()
        val summary = WidgetStore.load(context)
        if (!isLocked(context) && SpeedLink.isAllowed(context)) remind(context, SpeedAsk.update(context, summary, now) { SpeedAsk.pressed(it, up, summary, now) })
        redraw(context)
    }

    private fun set(context: Context) {
        val now = System.currentTimeMillis()
        val summary = WidgetStore.load(context)
        if (isLocked(context)) return redraw(context)
        // Said before it is sent, in the same breath as it is read: a second tap finds nothing to send.
        var ask: SpeedAsk? = null
        val sending = SpeedAsk.update(context, summary, now) { kept ->
            if (kept == null || !SpeedAsk.maySend(kept, summary, now)) kept else kept.copy(step = SpeedAsk.Step.SENDING, at = now).also { ask = kept }
        }
        val picked = ask
        if (picked == null || sending == null) return redraw(context)
        remind(context, sending)
        redraw(context)
        val pending = goAsync()
        thread {
            try {
                val sent = SpeedLink.send(context, picked.speed)
                val after = picked.copy(step = if (sent == null) SpeedAsk.Step.UNSENT else SpeedAsk.Step.SENT, at = System.currentTimeMillis(), id = sent?.id)
                // (Not where the phone signed out meanwhile.)
                if (SpeedAsk.replace(context, sending, after)) remind(context, after)
                redraw(context)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val LESS = "com.towercollect.remote.SPEED_LESS"
        private const val MORE = "com.towercollect.remote.SPEED_MORE"
        private const val SET = "com.towercollect.remote.SPEED_SET"
        private const val LOOK = "com.towercollect.remote.SPEED_LOOK"

        /** (A 4 by 1 widget is about 373 by 96 on a large phone, and a 3 by 1 about 277.) */
        private val sizes = listOf(
            110 to 40, 180 to 40, 110 to 78, 180 to 78,
            232 to 60, 264 to 60, 320 to 60, 232 to 78, 264 to 78, 320 to 78,
            180 to 150, 232 to 150, 320 to 150, 180 to 200, 232 to 200, 320 to 200,
        )

        fun text(speed: Double): String = String.format(Locale.US, "x%.1f", speed)

        /**
         * A speed picked or asked for, as the widget writes it: "top" for the one past x6.0, as the app's Live screen
         * has it (since 2026-12-27; it read x6.5, a speed the game does not have).
         */
        private fun asked(context: Context, speed: Double): String = if (SpeedAsk.isTop(speed)) context.getString(R.string.widget_speed_top) else text(speed)

        /** Behind a lock, whoever holds the phone may not be its owner. */
        private fun isLocked(context: Context) = context.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked == true

        private fun redraw(context: Context) = Widget.SPEED.refresh(context, AppWidgetManager.getInstance(context))

        /** Has the widget drawn again when the time of what is asked for is up. */
        private fun remind(context: Context, ask: SpeedAsk?) {
            val alarms = context.getSystemService(AlarmManager::class.java) ?: return
            val look = tap(context, LOOK)
            if (ask == null) alarms.cancel(look) else alarms.set(AlarmManager.RTC, ask.until + 500, look)
        }

        private fun tap(context: Context, action: String): PendingIntent = PendingIntent.getBroadcast(
            context, 7, Intent(context, SpeedWidgetProvider::class.java).setAction(action).addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        fun views(context: Context, summary: JSONObject?, now: Long, whole: Boolean, steering: Steering): RemoteViews {
            val art = WidgetArt(context)
            val run = summary?.optJSONObject("run")
            val speed = WidgetStore.number(run, "speed")
            // A speed it has yet to be let change: the app's own page has that.
            val setUp = steering.possible && !steering.allowed && SpeedAsk.changeable(summary, now) != null
            // (While one is on its way a tap does nothing: it is the second of a double tap on Set.)
            val open = if (steering.ask?.step == SpeedAsk.Step.SENDING) tap(context, LOOK) else RunWidgetProvider.open(context, if (setUp) 9 else 8, if (setUp) "speed" else "live")
            return WidgetArt.sized(sizes, usual = 264 to 78, whole) { full, height ->
                val width = (full / art.scale).toInt()
                val alone = full < 232 && height < 150 || full < 180 || height < 60 || !steering.possible
                val views = when {
                    run == null || speed == null -> RunWidgetProvider.empty(context, art, width, height, when {
                        summary == null -> context.getString(R.string.widget_unfilled)
                        run != null && !WidgetStore.isOld(summary, now) -> Standing.word(context, run)
                        else -> context.getString(R.string.widget_idle)
                    })
                    // (An account with no Google sign-in can change nothing from here.)
                    alone -> small(context, art, summary, speed, now, width, height)
                    else -> large(context, art, summary, run, speed, now, width, height, steering, open)
                }
                views.setOnClickPendingIntent(android.R.id.background, if (alone) RunWidgetProvider.open(context, 8, "live") else open)
                views
            }
        }

        /** The speed alone, where there is no room to change it. */
        private fun small(context: Context, art: WidgetArt, summary: JSONObject?, speed: Double, now: Long, width: Int, height: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_speed_small)
            val old = WidgetStore.isOld(summary, now)
            views.setInt(android.R.id.background, "setBackgroundResource", Standing.of(summary, now).background)
            val big = if (height < 60) 22f else if (width < 160) 30f else if (height < 150) 36f else 52f
            RunWidgetProvider.show(views, R.id.speed_figure, art.figure(text(speed), big, if (old) R.color.idle else R.color.text), says(context, text(speed)))
            RunWidgetProvider.visible(views, R.id.speed_title, height >= 60)
            views.setTextViewText(R.id.speed_title, if (old) context.getString(R.string.run_last_heard, WidgetStore.asOf(summary, now)) else context.getString(R.string.widget_speed_name))
            art.size(views, 12f, R.id.speed_title)
            return views
        }

        /** The speed and its two buttons. */
        private fun large(context: Context, art: WidgetArt, summary: JSONObject?, run: JSONObject, speed: Double, now: Long, width: Int, height: Int, steering: Steering, open: PendingIntent): RemoteViews {
            val tall = height >= 150
            val roomy = width >= 320
            val views = RemoteViews(context.packageName, if (tall) R.layout.widget_speed_tall else R.layout.widget_speed)
            val old = WidgetStore.isOld(summary, now)
            val standing = Standing.of(summary, now)
            val ask = steering.ask
            val picked = ask?.takeIf { it.step == SpeedAsk.Step.PICKED }
            val changeable = steering.allowed && SpeedAsk.changeable(summary, now) != null
            views.setInt(android.R.id.background, "setBackgroundResource", standing.background)

            val figure = picked?.let { asked(context, it.speed) } ?: text(speed)
            val size = if (tall) (if (height >= 200 && width >= 232) 44f else if (width < 232) 25f else 36f) else if (roomy) 30f else if (width >= 264) 27f else 22f
            RunWidgetProvider.show(views, R.id.speed_figure, art.figure(figure, size, if (old) R.color.idle else R.color.text),
                if (picked == null) says(context, figure) else context.getString(R.string.widget_speed_picked, figure, text(speed)))

            // What it is next to what was picked, or what became of that: under the figure, or once it
            // is sent in the place of a Set that has that room.
            val note = when (ask?.step) {
                SpeedAsk.Step.PICKED -> context.getString(R.string.widget_speed_now, text(speed))
                SpeedAsk.Step.SENDING, SpeedAsk.Step.SENT -> context.getString(R.string.widget_speed_asked, asked(context, ask.speed))
                SpeedAsk.Step.UNSENT -> context.getString(R.string.widget_speed_unsent)
                SpeedAsk.Step.REFUSED -> context.getString(R.string.widget_speed_refused)
                null -> null
            }
            val failed = ask?.step == SpeedAsk.Step.UNSENT || ask?.step == SpeedAsk.Step.REFUSED
            val brief = if (tall) width < 232 else !roomy
            val below = if (tall && picked == null) note else null
            // (Between the buttons of a narrow tall one there is no room for it: the title says it.)
            val above = if (tall && brief && picked != null) note else null
            RunWidgetProvider.visible(views, R.id.speed_note, note != null && below == null && above == null)
            views.setTextViewText(R.id.speed_note, note ?: "")
            views.setTextColor(R.id.speed_note, ContextCompat.getColor(context, if (failed) R.color.bad else R.color.muted))

            val from = picked?.speed ?: ask?.takeIf { it.step == SpeedAsk.Step.SENT }?.speed ?: speed
            val still = !changeable || ask?.step == SpeedAsk.Step.SENDING
            key(context, views, R.id.speed_less, LESS.takeIf { !still && SpeedAsk.next(from, up = false) != null }, open)
            key(context, views, R.id.speed_more, MORE.takeIf { !still && SpeedAsk.next(from, up = true) != null }, open)

            // Beside it: what this is and how the run stands; or why its speed cannot be changed (in
            // the place of Set, where that has room).
            val why = when {
                old -> context.getString(R.string.run_last_heard, WidgetStore.asOf(summary, now))
                !run.optBoolean("driving") -> context.getString(R.string.widget_speed_watching)
                !steering.allowed && steering.possible -> context.getString(R.string.widget_speed_set_up)
                else -> null
            }
            val where = listOfNotNull(
                WidgetStore.number(run, "tier")?.let { context.getString(R.string.widget_tier, it.toInt().toString()) },
                WidgetStore.number(run, "wave")?.let { WidgetStore.count(it) },
            ).joinToString(" · ")
            val stands = if (standing == Standing.LIVE || standing == Standing.IDLE) where else Standing.word(context, run)
            val title = context.getString(R.string.widget_speed_name)
            val setUp = why == context.getString(R.string.widget_speed_set_up)
            val because = ContextCompat.getColor(context, if (setUp) R.color.info else R.color.muted)
            val instead = why != null && brief && (!tall || old)
            views.setTextViewText(R.id.speed_title, if (instead) why else above?.replaceFirstChar { it.uppercase() } ?: title)
            // (A row's title is set as the other widgets' labels are; a tall one's is its heading.)
            views.setTextColor(R.id.speed_title, if (instead) because else ContextCompat.getColor(context, if (tall) R.color.text else R.color.muted))
            val under = if (tall) stands.takeIf { !old } ?: "" else why ?: stands
            views.setTextViewText(R.id.speed_where, under)
            views.setTextColor(R.id.speed_where, if (why != null && !tall) because else ContextCompat.getColor(context, standing.color))
            RunWidgetProvider.visible(views, R.id.speed_where, !brief && under.isNotEmpty())

            val set = if (picked == null) context.getString(R.string.widget_speed_set) else if (tall) context.getString(R.string.widget_speed_set_to, asked(context, picked.speed)) else context.getString(R.string.widget_speed_set)
            val says = if (picked != null) set else below?.replaceFirstChar { it.uppercase() } ?: why?.takeIf { tall && !instead } ?: set
            views.setTextViewText(R.id.speed_set, says)
            views.setContentDescription(R.id.speed_set, if (picked == null) says else context.getString(R.string.widget_speed_set_says, asked(context, picked.speed)))
            views.setTextColor(R.id.speed_set, if (picked == null && why != null && !instead) because else ContextCompat.getColor(context, if (picked != null) R.color.ink else if (failed) R.color.bad else if (below != null) R.color.muted else R.color.idle))
            views.setInt(R.id.speed_set, "setBackgroundResource", if (picked != null) R.drawable.widget_set else R.drawable.widget_set_off)
            if (tall) {
                // It keeps its place, so that nothing moves as it comes.
                RunWidgetProvider.visible(views, R.id.speed_set, true)
            } else {
                RunWidgetProvider.visible(views, R.id.speed_set, picked != null)
                RunWidgetProvider.visible(views, R.id.speed_told, picked == null)
            }
            views.setOnClickPendingIntent(R.id.speed_set, if (picked != null) tap(context, SET) else open)
            art.size(views, if (tall) 14f else 12f, R.id.speed_title)
            art.size(views, 12f, R.id.speed_where, R.id.speed_note)
            art.size(views, if (picked != null) 16f else 14f, R.id.speed_set)
            return views
        }

        /** One of the two round buttons. One with nothing to do is faint, and a tap on it opens the app like one beside it. */
        private fun key(context: Context, views: RemoteViews, id: Int, action: String?, open: PendingIntent) {
            views.setInt(id, "setBackgroundResource", if (action != null) R.drawable.widget_key else R.drawable.widget_key_off)
            views.setInt(id, "setImageAlpha", if (action != null) 255 else 90)
            views.setOnClickPendingIntent(id, if (action != null) tap(context, action) else open)
        }

        private fun says(context: Context, figure: String) = context.getString(R.string.widget_speed_figure, figure)
    }
}
