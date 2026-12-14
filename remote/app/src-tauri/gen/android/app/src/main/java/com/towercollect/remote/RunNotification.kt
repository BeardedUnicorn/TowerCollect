package com.towercollect.remote

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject

/**
 * The battle in hand, as a notification that stays while the run goes on: the wave, and what it
 * has earned. From Android 17 it is a Live Update (on the lock screen, and its wave in the status
 * bar); before that an ordinary silent one. It has no buttons: nothing here reaches the game.
 *
 * One swiped away stays away until the next battle.
 */
object RunNotification {
    const val CHANNEL = "battle"

    /** An intent's extra: the battle whose notification was swiped away. */
    const val SWIPED = "swiped"

    private const val TAG = "run"
    private const val DISMISSED = "dismissed"

    /** Tells a battle from any other. (An older agent says only its number.) */
    fun battle(run: JSONObject): String = WidgetStore.text(run, "key") ?: "#${run.optInt("battle")}"

    /** Whether there is a battle to show, and it has not been swiped away. */
    fun isWanted(run: JSONObject?, dismissed: String?): Boolean = run != null && WidgetStore.number(run, "wave") != null && battle(run) != dismissed

    fun show(context: Context, summary: JSONObject?, now: Long = System.currentTimeMillis()) {
        WidgetStore.clock(context)
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val run = summary?.optJSONObject("run")
        if (run == null || !isWanted(run, WidgetStore.prefs(context).getString(DISMISSED, null))) return manager.cancel(TAG, 1)
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        try {
            manager.notify(TAG, 1, if (Build.VERSION.SDK_INT >= 37) live(context, summary, run, now) else ordinary(context, summary, run, now))
        } catch (refused: SecurityException) {
            // Notifications were turned off between the check and the post.
        }
    }

    /**
     * Whether it stays, and cannot be swiped away: while the Mac is heard from. A Mac that dies
     * mid-run sends nothing more, and a notification that stayed would stay until the app ran again.
     */
    fun isOngoing(summary: JSONObject?, now: Long): Boolean = !WidgetStore.isOld(summary, now)

    /** Swiped away: not shown again for this battle. */
    fun swiped(context: Context, battle: String) = WidgetStore.prefs(context).edit().putString(DISMISSED, battle).apply()

    /** How the run stands when that is not well, and where it is: "Paused · Tier 7 · best seen 3,600". */
    private fun title(context: Context, summary: JSONObject, run: JSONObject, now: Long): String {
        if (WidgetStore.isOld(summary, now)) return context.getString(R.string.run_last_heard, WidgetStore.asOf(summary, now))
        val standing = Standing.of(summary, now)
        val best = WidgetStore.number(run, "best")
        return listOfNotNull(
            if (standing == Standing.LIVE) null else Standing.word(context, run),
            WidgetStore.text(run, "league")?.let { context.getString(R.string.run_league, it) }
                ?: (WidgetStore.text(run, "tierLabel") ?: WidgetStore.number(run, "tier")?.toInt()?.toString())?.let { context.getString(R.string.widget_tier, it) },
            when {
                best == null -> null
                Standing.gauge(WidgetStore.number(run, "wave"), best) == 1f -> context.getString(R.string.run_new_best)
                else -> context.getString(R.string.run_best_seen, WidgetStore.count(best))
            },
        ).joinToString(" · ")
    }

    private fun rate(run: JSONObject): String? = WidgetStore.number(run, "coinsPerHour")?.let { WidgetStore.amount(it) }

    private fun open(context: Context) = RunWidgetProvider.open(context, 4, "live")

    private fun swipe(context: Context, run: JSONObject): PendingIntent = PendingIntent.getBroadcast(
        context, 7, Intent(context, RefreshReceiver::class.java).putExtra(SWIPED, battle(run)), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** When the figures are from. */
    private fun at(summary: JSONObject, now: Long): Long = WidgetStore.number(summary, "at")?.toLong() ?: now

    /** Android 17's own way of showing figures that change: up to three, the first of them in the status bar. */
    @RequiresApi(37)
    private fun live(context: Context, summary: JSONObject, run: JSONObject, now: Long): Notification {
        val standing = Standing.of(summary, now)
        val figures = Notification.MetricStyle()
        figures.addMetric(Notification.Metric(
            Notification.Metric.FixedInt(WidgetStore.number(run, "wave")?.toInt() ?: 0), context.getString(R.string.widget_wave),
            when (standing) {
                Standing.LIVE -> Notification.SEMANTIC_STYLE_SAFE
                Standing.PAUSED -> Notification.SEMANTIC_STYLE_CAUTION
                Standing.TROUBLE -> Notification.SEMANTIC_STYLE_DANGER
                Standing.IDLE -> Notification.SEMANTIC_STYLE_UNSPECIFIED
            },
        ))
        WidgetStore.text(run, "coinsEarnedText")?.let { figures.addMetric(Notification.Metric(Notification.Metric.FixedText(it), context.getString(R.string.run_coins))) }
        rate(run)?.let { figures.addMetric(Notification.Metric(Notification.Metric.FixedText(it), context.getString(R.string.run_per_hour))) }
        return Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_tower)
            .setColor(ContextCompat.getColor(context, standing.color))
            .setContentTitle(title(context, summary, run, now))
            .setStyle(figures)
            // When the figures are from. (A Live Update's own time is told only now and then.)
            .setSubText(WidgetStore.asOf(summary, now).takeIf { !WidgetStore.isOld(summary, now) })
            .setRequestPromotedOngoing(isOngoing(summary, now))
            .setOngoing(isOngoing(summary, now))
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open(context))
            .setDeleteIntent(swipe(context, run))
            .build()
    }

    private fun ordinary(context: Context, summary: JSONObject, run: JSONObject, now: Long): Notification {
        val facts = listOfNotNull(
            WidgetStore.number(run, "wave")?.let { context.getString(R.string.widget_wave_figure, WidgetStore.count(it)) },
            WidgetStore.text(run, "coinsEarnedText")?.let { context.getString(R.string.widget_coins_figure, it) },
            rate(run)?.let { context.getString(R.string.widget_rate, it) },
        ).joinToString(" · ")
        return NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_tower)
            .setColor(ContextCompat.getColor(context, Standing.of(summary, now).color))
            .setContentTitle(title(context, summary, run, now))
            .setContentText(facts)
            .setOngoing(isOngoing(summary, now))
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setWhen(at(summary, now))
            .setShowWhen(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(open(context))
            .setDeleteIntent(swipe(context, run))
            .build()
    }
}
