package com.towercollect.remote

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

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

    /**
     * Where the widgets are drawn from the open app: every size of every one is drawn, which is
     * too slow for the main thread. One at a time, so that summaries are kept in the order they came.
     */
    val work: ExecutorService = Executors.newSingleThreadExecutor()

    /**
     * Keeps a summary, if it is one, and shows it wherever it is shown. False for text that is not
     * JSON. (One at a time: a push and the open page can both bring one at once.)
     */
    @Synchronized
    fun save(context: Context, json: String): Boolean {
        val came = read(json) ?: return false
        val kept = load(context)
        if (!isNewer(kept, came) || isSame(kept, came)) return true
        prefs(context).edit().putString(SUMMARY, json).apply()
        refresh(context)
        return true
    }

    /**
     * The summary kept, come again: the page hears it each time it connects, and a push may bring
     * what the page already had. It is made at one time, so that tells it. (Signing out is never this.)
     */
    fun isSame(kept: JSONObject?, came: JSONObject): Boolean {
        val then = number(kept, "at") ?: return false
        return number(came, "at") == then
    }

    /** The summary kept: null when there is none, or the phone is signed out (which leaves an empty one). */
    fun load(context: Context): JSONObject? = read(prefs(context).getString(SUMMARY, null))?.takeIf { it.length() > 0 }

    private fun read(json: String?): JSONObject? = try {
        json?.let { JSONObject(it) }
    } catch (error: Exception) {
        null
    }

    /**
     * Whether a summary is to take the place of the one kept. A push held back while the phone
     * slept can come after a newer one, and says what was. (An empty one is the phone signing out.)
     */
    fun isNewer(kept: JSONObject?, came: JSONObject): Boolean {
        val then = number(kept, "at") ?: return true
        return came.length() == 0 || (number(came, "at") ?: return true) >= then
    }

    /** Shows what is kept in every place it is shown: the widgets on a home screen, and the run's notification. */
    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (widget in Widget.entries) widget.refresh(context, manager)
        val summary = load(context)
        RunNotification.show(context, summary)
        lookAgain(context, summary)
    }

    /**
     * With a run going, shows it again once its figures are too old to go by: nothing else would,
     * with a Mac that sends no more. (An alarm that wakes nothing, and may be some minutes late.)
     */
    private fun lookAgain(context: Context, summary: JSONObject?) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val look = PendingIntent.getBroadcast(context, 6, Intent(context, RefreshReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val then = if (summary?.optJSONObject("run") == null) null else at(summary)?.let { it.time + OLD + 60_000L }
        if (then == null || then <= System.currentTimeMillis()) alarms.cancel(look) else alarms.setWindow(AlarmManager.RTC, then, 10 * 60_000L, look)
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
        // 999.995K would be written "1000.00K", and 999.5K brief "1000K": it is the next step's 1.00.
        if (rest >= (if (brief) 999.5 else 999.995) && step < suffixes.size - 1) {
            rest /= 1000
            step += 1
        }
        val places = if (!brief || rest < 9.995) 2 else if (rest < 99.95) 1 else 0
        return sign + String.format(Locale.US, "%.${places}f", rest) + suffixes[step]
    }

    /** An amount the game wrote ("544.82M"), in three figures at most ("545M"): as it was, when it cannot be read. */
    fun brief(amount: String): String {
        val (number, suffix) = Regex("^(\\d+\\.?\\d*)([A-Za-z]?)$").find(amount)?.destructured ?: return amount
        val value = number.toDoubleOrNull()?.takeIf { it < 999.5 } ?: return amount
        return String.format(Locale.US, "%.${if (value < 9.995) 2 else if (value < 99.95) 1 else 0}f", value) + suffix
    }

    /** A whole number with its thousands marked: a wave. */
    fun count(value: Double): String = String.format(Locale.US, "%,d", value.toLong())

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

    /**
     * Whether the phone tells the time on twelve hours. The widgets and the notification tell it
     * as the phone does (the app's own pages do): whatever draws them says which first (`clock`).
     */
    @Volatile var twelveHour = false

    fun clock(context: Context) { twelveHour = !android.text.format.DateFormat.is24HourFormat(context) }

    private fun hour(): String = if (twelveHour) "h:mm a" else "HH:mm"

    /** When the summary was made: the hour and minute, and the day too when they do not say which. */
    fun asOf(summary: JSONObject?, now: Long): String =
        at(summary)?.let { SimpleDateFormat(if (isRecent(summary, now)) hour() else "MMM d ${hour()}", Locale.getDefault()).format(it) } ?: ""

    /** Told by its hour alone: today's, or last night's just after midnight. */
    fun isRecent(summary: JSONObject?, now: Long): Boolean {
        val then = at(summary) ?: return false
        return isToday(summary, now) || now - then.time < 6 * 60 * 60_000L
    }

    /** The day the summary was made. */
    fun day(summary: JSONObject?): String = at(summary)?.let { SimpleDateFormat("MMM d", Locale.getDefault()).format(it) } ?: ""

    fun isToday(summary: JSONObject?, now: Long): Boolean = at(summary)?.let { sameDay(it.time, now) } ?: false

    private fun sameDay(one: Long, other: Long): Boolean {
        val day = SimpleDateFormat("yyyyMMdd", Locale.US)
        return day.format(Date(one)) == day.format(Date(other))
    }

    /** When something was, in few words: "22:52" today, "Tue 22:52" in the last days ("Tue" where it is to be brief), "Dec 3" before them. */
    fun moment(then: Long, now: Long, brief: Boolean = false): String = SimpleDateFormat(when {
        sameDay(then, now) -> hour()
        now - then < 6 * 24 * 60 * 60_000L -> if (brief) "EEE" else "EEE ${hour()}"
        else -> "MMM d"
    }, Locale.getDefault()).format(Date(then))

    /** Too old to say how the run stands now: the Mac sends it about once a minute while a run goes on. */
    fun isOld(summary: JSONObject?, now: Long): Boolean {
        val then = at(summary) ?: return true
        return now - then.time > OLD
    }

    private const val OLD = 15 * 60_000L

    private fun at(summary: JSONObject?): Date? = number(summary, "at")?.let { Date(it.toLong()) }
}

/** Told by Android when the figures have gone old, or when the run's notification is swiped away. */
class RefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val swiped = intent.getStringExtra(RunNotification.SWIPED)
        if (swiped != null) RunNotification.swiped(context, swiped) else WidgetStore.refresh(context)
    }
}
