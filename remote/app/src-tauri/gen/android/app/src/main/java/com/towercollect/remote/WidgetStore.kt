package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * What the widgets show, kept on the phone: the last WidgetSummary the Mac agent sent
 * (remote/protocol/protocol.ts), as the JSON it came as. A push writes it with the app closed
 * (RemoteMessagingService); the open app writes it as it changes (the plugin's updateWidgets).
 * The same file keeps the Firebase options a closed app needs to be woken by a push (RemoteApp).
 */
object WidgetStore {
    private const val FILE = "towercollect"
    private const val SUMMARY = "widget"

    fun prefs(context: Context): SharedPreferences = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** Keeps a summary, if it is one, and draws both widgets again. False for text that is not JSON. */
    fun save(context: Context, json: String): Boolean {
        try {
            JSONObject(json)
        } catch (error: Exception) {
            return false
        }
        prefs(context).edit().putString(SUMMARY, json).apply()
        refresh(context)
        return true
    }

    fun load(context: Context): JSONObject? {
        val json = prefs(context).getString(SUMMARY, null) ?: return null
        return try {
            JSONObject(json)
        } catch (error: Exception) {
            null
        }
    }

    /** Draws every placed widget of both kinds from what is kept. */
    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val summary = load(context)
        val runs = manager.getAppWidgetIds(ComponentName(context, RunWidgetProvider::class.java))
        if (runs.isNotEmpty()) manager.updateAppWidget(runs, RunWidgetProvider.views(context, summary))
        val stats = manager.getAppWidgetIds(ComponentName(context, StatsWidgetProvider::class.java))
        if (stats.isNotEmpty()) manager.updateAppWidget(stats, StatsWidgetProvider.views(context, summary))
    }

    /** A number that JSON may hold as null or not at all. */
    fun number(from: JSONObject?, key: String): Double? =
        if (from == null || from.isNull(key)) null else from.optDouble(key).takeIf { !it.isNaN() }

    fun text(from: JSONObject?, key: String): String? =
        if (from == null || from.isNull(key)) null else from.optString(key).takeIf { it.isNotEmpty() }

    private val suffixes = arrayOf("", "K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D")

    /**
     * An amount as the game writes it: 544820000 is "544.82M". Under a thousand, a whole number.
     * `brief` is for where there is no room for that: three figures of it, "545M", "31.1K".
     */
    fun amount(value: Double?, brief: Boolean = false): String {
        if (value == null || value.isNaN() || value.isInfinite()) return "–"
        val sign = if (value < 0) "-" else ""
        var rest = Math.abs(value)
        if (rest < 1000) return sign + Math.round(rest).toString()
        var step = 0
        while (rest >= 1000 && step < suffixes.size - 1) {
            rest /= 1000
            step += 1
        }
        // 999.995K would be written "1000.00K": it is the next step's 1.00.
        if (rest >= 999.995 && step < suffixes.size - 1) {
            rest /= 1000
            step += 1
        }
        val places = if (!brief || rest < 9.995) 2 else if (rest < 99.95) 1 else 0
        return sign + String.format(Locale.US, "%.${places}f", rest) + suffixes[step]
    }

    /** What was gained, as the app's History writes it: "+35", and a plain "0" for nothing. */
    fun gained(value: Double?, brief: Boolean = false): String {
        if (value == null || value.isNaN() || value <= 0) return "0"
        return "+" + amount(value, brief)
    }

    /** A length of time, as the app's History writes it: "3h 12m", "41h 05m", "12m", and "0m" for none. */
    fun duration(milliseconds: Double?): String {
        if (milliseconds == null || milliseconds.isNaN() || milliseconds <= 0) return "0m"
        val minutes = Math.round(milliseconds / 60000.0)
        val hours = minutes / 60
        return if (hours > 0) String.format(Locale.US, "%dh %02dm", hours, minutes % 60) else "${minutes}m"
    }

    /** As `duration`, where there is no room for the minutes of more than an hour: "41h", "12m". */
    fun hours(milliseconds: Double?): String {
        val minutes = Math.round((milliseconds ?: 0.0).takeIf { it > 0 }?.div(60000.0) ?: 0.0)
        return if (minutes >= 60) "${minutes / 60}h" else duration(milliseconds)
    }

    /** When the summary was made: the hour and minute, and the day too when they do not say which. */
    fun asOf(summary: JSONObject?, now: Long): String =
        at(summary)?.let { SimpleDateFormat(if (isRecent(summary, now)) "HH:mm" else "MMM d HH:mm", Locale.getDefault()).format(it) } ?: ""

    /** Told by its hour alone: today's, or last night's just after midnight. */
    fun isRecent(summary: JSONObject?, now: Long): Boolean {
        val then = at(summary) ?: return false
        return isToday(summary, now) || now - then.time < 6 * 60 * 60_000L
    }

    /** The day the summary was made. */
    fun day(summary: JSONObject?): String = at(summary)?.let { SimpleDateFormat("MMM d", Locale.getDefault()).format(it) } ?: ""

    fun isToday(summary: JSONObject?, now: Long): Boolean {
        val then = at(summary) ?: return false
        val day = SimpleDateFormat("yyyyMMdd", Locale.US)
        return day.format(then) == day.format(Date(now))
    }

    /** Too old to say how the run stands now: the Mac sends it about once a minute while a run goes on. */
    fun isOld(summary: JSONObject?, now: Long): Boolean {
        val then = at(summary) ?: return true
        return now - then.time > OLD
    }

    private const val OLD = 15 * 60_000L

    private fun at(summary: JSONObject?): Date? = number(summary, "at")?.let { Date(it.toLong()) }
}
