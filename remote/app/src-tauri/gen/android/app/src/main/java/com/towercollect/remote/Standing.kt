package com.towercollect.remote

import android.content.Context
import org.json.JSONObject
import kotlin.math.roundToInt

/**
 * How the run in hand stands, as a colour says it: worked out in one place, so that no widget
 * shows a run as well that another (or the app's Live screen) says is stuck.
 */
enum class Standing(val color: Int, val background: Int, val pill: Int) {
    LIVE(R.color.live, R.drawable.widget_background_live, R.drawable.widget_pill_live),
    PAUSED(R.color.paused, R.drawable.widget_background_paused, R.drawable.widget_pill_paused),

    /** Stuck: no new wave for a long while, or a tool that cannot read the game. */
    TROUBLE(R.color.bad, R.drawable.widget_background_bad, R.drawable.widget_pill_bad),

    /** No run, or one the Mac has not been heard of for too long to say. */
    IDLE(R.color.idle, R.drawable.widget_background_idle, R.drawable.widget_pill_idle);

    companion object {
        fun of(summary: JSONObject?, now: Long): Standing {
            val run = summary?.optJSONObject("run")
            return when {
                run == null || WidgetStore.isOld(summary, now) -> IDLE
                trouble(run) != null -> TROUBLE
                else -> when (WidgetStore.text(run, "state")) {
                    "capturing" -> LIVE
                    "paused" -> PAUSED
                    else -> IDLE
                }
            }
        }

        /** What is wrong with a run, in the app's words: null when nothing is. */
        fun trouble(run: JSONObject?): Int? = when (WidgetStore.text(run, "trouble")) {
            "reader" -> R.string.widget_reader
            "stalled" -> R.string.widget_stalled
            else -> null
        }

        /** How a run stands, in a word or two. */
        fun word(context: Context, run: JSONObject?): String = context.getString(trouble(run) ?: when (WidgetStore.text(run, "state")) {
            "capturing" -> R.string.widget_capturing
            "paused" -> R.string.widget_paused
            "starting" -> R.string.widget_starting
            "stopping" -> R.string.widget_stopping
            else -> R.string.widget_running
        })

        /** What a tier's hexagon says aloud. */
        fun tier(context: Context, tier: String, gauge: Float?): String =
            if (gauge == null) context.getString(R.string.widget_tier, tier) else context.getString(R.string.widget_tier_gauge, tier, (gauge * 100).roundToInt())

        /** How far a wave has come toward the best seen on its tier, 1 being all the way: null with none seen. */
        fun gauge(wave: Double?, best: Double?): Float? =
            if (wave == null || best == null || best <= 0) null else (wave / best).coerceIn(0.0, 1.0).toFloat()
    }
}
