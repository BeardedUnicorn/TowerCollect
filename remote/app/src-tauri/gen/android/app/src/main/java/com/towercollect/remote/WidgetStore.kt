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
        for (id in manager.getAppWidgetIds(ComponentName(context, RunWidgetProvider::class.java))) {
            manager.updateAppWidget(id, RunWidgetProvider.views(context, summary))
        }
        for (id in manager.getAppWidgetIds(ComponentName(context, StatsWidgetProvider::class.java))) {
            manager.updateAppWidget(id, StatsWidgetProvider.views(context, summary))
        }
    }

    /** A number that JSON may hold as null or not at all. */
    fun number(from: JSONObject?, key: String): Double? =
        if (from == null || from.isNull(key)) null else from.optDouble(key).takeIf { !it.isNaN() }

    fun text(from: JSONObject?, key: String): String? =
        if (from == null || from.isNull(key)) null else from.optString(key).takeIf { it.isNotEmpty() }

    private val suffixes = arrayOf("", "K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D")

    /** An amount as the game writes it: 544820000 is "544.82M". Under a thousand, a whole number. */
    fun amount(value: Double?): String {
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
        return sign + String.format(Locale.US, "%.2f", rest) + suffixes[step]
    }

    /** What was gained, as the app's History writes it: "+35", and a plain "0" for nothing. */
    fun gained(value: Double?): String {
        if (value == null || value.isNaN() || value <= 0) return "0"
        return "+" + amount(value)
    }

    /** A length of time, as the app's History writes it: "3h 12m", "41h 05m", "12m", and "0m" for none. */
    fun duration(milliseconds: Double?): String {
        if (milliseconds == null || milliseconds.isNaN() || milliseconds <= 0) return "0m"
        val minutes = Math.round(milliseconds / 60000.0)
        val hours = minutes / 60
        return if (hours > 0) String.format(Locale.US, "%dh %02dm", hours, minutes % 60) else "${minutes}m"
    }

    /** When the summary was made: the hour and minute today, the day too when it is older. */
    fun asOf(summary: JSONObject?): String {
        val at = number(summary, "at") ?: return ""
        val then = Date(at.toLong())
        val sameDay = SimpleDateFormat("yyyyMMdd", Locale.US).let { it.format(then) == it.format(Date()) }
        return SimpleDateFormat(if (sameDay) "HH:mm" else "MMM d HH:mm", Locale.getDefault()).format(then)
    }
}
