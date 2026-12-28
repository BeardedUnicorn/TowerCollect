package com.towercollect.remote

import android.content.Context
import org.json.JSONObject

/**
 * A game speed asked for on the speed widget: picked with its − and +, then sent to the Mac by
 * Set, and heard of again. Nothing but Set sends anything.
 */
data class SpeedAsk(val speed: Double, val step: Step, val at: Long, val run: String?, val id: String? = null) {
    enum class Step {
        /** On the phone alone, until Set is tapped. */
        PICKED,
        SENDING,
        /** With the Mac, which has yet to say what became of it. (With no id, the database has not said it took it.) */
        SENT,
        /** The database was not reached: the Mac never heard of it. */
        UNSENT,
        /** The Mac could not do it, or has not answered. */
        REFUSED,
    }

    /** Until when it stands as it does. */
    val until: Long get() = at + when (step) {
        Step.SENDING -> 20_000L
        Step.SENT -> 90_000L
        else -> PICKED_FOR
    }

    companion object {
        /** A speed picked longer ago than this is not set: a tap must never come long after what it was meant for. */
        const val PICKED_FOR = 60_000L

        /**
         * The speeds there are to pick, as the app's Live screen has them: by halves, and one past the fastest the
         * game goes by halves (x6.0, with the speed perk), which asks for its top. The top is no half (x6.1 on
         * 2026-12-27): asked for more than it has, the game gives the most it has.
         */
        private const val LEAST = 0.5
        const val MOST = 6.5
        private const val BY = 0.5

        /** The speed the run keeps to, where it can be told another: null otherwise, and when the Mac has not been heard of for too long. */
        fun changeable(summary: JSONObject?, now: Long): Double? {
            val run = summary?.optJSONObject("run") ?: return null
            if (WidgetStore.isOld(summary, now) || !run.optBoolean("driving")) return null
            return WidgetStore.number(run, "speed").takeIf { WidgetStore.text(run, "state") in listOf("capturing", "paused", "starting") }
        }

        /**
         * The next half up or down from a speed, or null past the last. A speed that is no half is the game's top
         * (x6.1 with the speed perk): down from it is the half under it, x6.0, and there is nothing over it. (A half
         * further and rounded until 2026-12-27: down from x6.1 was x5.5, and up x6.5.)
         */
        fun next(speed: Double, up: Boolean): Double? {
            val halves = speed / BY
            if (up && Math.abs(halves - Math.rint(halves)) > 0.02) return null
            val next = if (up) Math.rint(halves) * BY + BY else Math.ceil(halves - 0.02) * BY - BY
            return next.takeIf { it in LEAST..MOST }
        }

        /** Whether a speed picked asks for the game's top: more than it has by halves. */
        fun isTop(speed: Double) = speed > MOST - 0.01

        /** What is asked for after a tap of − or +: null when that comes back to the speed there is. */
        fun pressed(ask: SpeedAsk?, up: Boolean, summary: JSONObject?, now: Long): SpeedAsk? {
            val speed = changeable(summary, now) ?: return null
            if (ask?.step == Step.SENDING) return ask
            val from = if (ask?.step == Step.PICKED || ask?.step == Step.SENT) ask.speed else speed
            val next = next(from, up) ?: return ask
            return if (next == speed) null else SpeedAsk(next, Step.PICKED, now, run(summary))
        }

        /** Whether Set may send it: picked within the minute, on the run that is still going. */
        fun maySend(ask: SpeedAsk?, summary: JSONObject?, now: Long): Boolean = settled(ask, summary, now)?.step == Step.PICKED

        /** How one stands now, by what has been heard from the Mac and how long ago it was: null when it is over. */
        fun settled(ask: SpeedAsk?, summary: JSONObject?, now: Long): SpeedAsk? {
            val speed = changeable(summary, now)
            if (ask == null || speed == null || ask.run != run(summary) || now < ask.at) return null
            val late = now > ask.until
            return when (ask.step) {
                Step.PICKED -> ask.takeIf { !late && ask.speed != speed }
                Step.SENDING -> if (late) ask.copy(step = Step.UNSENT, at = now) else ask
                Step.SENT -> {
                    val said = summary?.optJSONObject("asked")?.takeIf { ask.id != null && WidgetStore.text(it, "id") == ask.id }
                    when {
                        speed == ask.speed || said?.optBoolean("done") == true -> null
                        said != null || late -> ask.copy(step = Step.REFUSED, at = now)
                        else -> ask
                    }
                }
                Step.UNSENT, Step.REFUSED -> ask.takeIf { !late }
            }
        }

        private fun run(summary: JSONObject?) = WidgetStore.text(summary?.optJSONObject("run"), "key")

        private const val KEPT = "speed_ask"

        // The one kept is read and written again from more than one thread (a tap, Set's sending,
        // the widgets drawn off the main thread): each of these does it whole, under the companion's lock.

        /** The one kept, as it stands now. */
        @Synchronized
        fun load(context: Context, summary: JSONObject?, now: Long): SpeedAsk? {
            val kept = read(WidgetStore.prefs(context).getString(KEPT, null)) ?: return null
            return settled(kept, summary, now).also { if (it != kept) save(context, it) }
        }

        @Synchronized
        fun save(context: Context, ask: SpeedAsk?) {
            WidgetStore.prefs(context).edit().putString(KEPT, ask?.json()).apply()
        }

        /** The one kept, changed: what `change` makes of it as it stands now, kept and given back. */
        @Synchronized
        fun update(context: Context, summary: JSONObject?, now: Long, change: (SpeedAsk?) -> SpeedAsk?): SpeedAsk? {
            val next = change(load(context, summary, now))
            save(context, next)
            return next
        }

        /** Puts `with` in the place of `was`, if that is still the one kept: false when it has gone meanwhile (signed out). */
        @Synchronized
        fun replace(context: Context, was: SpeedAsk, with: SpeedAsk?): Boolean {
            if (read(WidgetStore.prefs(context).getString(KEPT, null)) != was) return false
            save(context, with)
            return true
        }

        fun read(json: String?): SpeedAsk? = try {
            json?.let { JSONObject(it) }?.let { SpeedAsk(it.getDouble("speed"), Step.valueOf(it.getString("step")), it.getLong("at"), WidgetStore.text(it, "run"), WidgetStore.text(it, "id")) }
        } catch (unreadable: Exception) {
            null
        }
    }

    private fun json(): String = JSONObject().put("speed", speed).put("step", step.name).put("at", at).put("run", run).put("id", id).toString()
}

/** Whether the speed widget may send a speed: the phone's own side is signed in for it, or could be. */
class Steering(val allowed: Boolean, val possible: Boolean, val ask: SpeedAsk?) {
    companion object {
        fun load(context: Context, summary: JSONObject?, now: Long) = Steering(SpeedLink.isAllowed(context), SpeedLink.isPossible(context), SpeedAsk.load(context, summary, now))

        /** For a picture of the widget: at work, with nothing asked for. */
        val sample = Steering(allowed = true, possible = true, ask = null)
    }
}
