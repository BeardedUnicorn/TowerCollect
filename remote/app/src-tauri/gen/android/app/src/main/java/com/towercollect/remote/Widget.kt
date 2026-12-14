package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.util.Log
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * The home-screen widgets: where each is declared, and how it is drawn. `whole` is for every size
 * it is drawn differently at; without it, the views are for its usual size alone.
 */
enum class Widget(private val provider: Class<out AppWidgetProvider>, private val drawn: (Context, JSONObject?, Long, Boolean, Steering?) -> RemoteViews) {
    RUN(RunWidgetProvider::class.java, { context, summary, now, whole, _ -> RunWidgetProvider.views(context, summary, now, whole) }),
    STATS(StatsWidgetProvider::class.java, { context, summary, now, whole, _ -> StatsWidgetProvider.views(context, summary, now, whole) }),
    BATTLES(BattlesWidgetProvider::class.java, { context, summary, now, whole, _ -> BattlesWidgetProvider.views(context, summary, now, whole) }),
    SPEED(SpeedWidgetProvider::class.java, { context, summary, now, whole, steering -> SpeedWidgetProvider.views(context, summary, now, whole, steering ?: Steering.load(context, summary, now)) });

    fun name(context: Context) = ComponentName(context, provider)

    /** (`steering` is how the speed widget stands, where that is made up too.) */
    fun draw(context: Context, summary: JSONObject?, now: Long, whole: Boolean = true, steering: Steering? = null): RemoteViews {
        WidgetStore.clock(context)
        return drawn(context, summary, now, whole, steering)
    }

    /** Draws the widgets of this kind that are on a home screen, from what is kept. */
    fun refresh(context: Context, manager: AppWidgetManager) {
        val ids = manager.getAppWidgetIds(name(context))
        if (ids.isNotEmpty()) put(context, manager, ids)
    }

    fun put(context: Context, manager: AppWidgetManager, ids: IntArray) =
        give(context, WidgetStore.load(context), System.currentTimeMillis()) { views -> for (id in ids) manager.updateAppWidget(id, views) }

    /**
     * Gives Android this widget's views. From Android 17 an update is refused whose pictures are
     * too many bytes for the screen (IllegalArgumentException): the widget is then given for its
     * usual size alone, which is a small part of that.
     */
    fun give(context: Context, summary: JSONObject?, now: Long, to: (RemoteViews) -> Unit) {
        try {
            to(draw(context, summary, now))
        } catch (refused: IllegalArgumentException) {
            Log.w("TowerCollect", "The $name widget was refused: it is drawn for one size.", refused)
            try {
                to(draw(context, summary, now, whole = false))
            } catch (again: IllegalArgumentException) {
                Log.w("TowerCollect", "The $name widget was refused again, and stays as it was.", again)
            }
        }
    }

    companion object {
        /** A widget by its name ("run"), or null for none of them. */
        fun named(name: String?): Widget? = entries.firstOrNull { it.name.equals(name, ignoreCase = true) }
    }
}
