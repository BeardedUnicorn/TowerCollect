package com.towercollect.remote

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.Context
import android.os.Build
import android.util.Log
import org.json.JSONObject
import java.util.Calendar

/**
 * The widgets as the phone's widget picker shows them: drawn by the widgets' own code, with
 * figures made up for it. (Android before 15 shows a picture of the same: previewImage in
 * widget_run_info.xml and the others.)
 */
object WidgetPreview {
    /** When it is: 14:32 today, so that the run looks live whenever it is drawn. */
    fun now(): Long = Calendar.getInstance().apply {
        set(Calendar.HOUR_OF_DAY, 14)
        set(Calendar.MINUTE, 32)
    }.timeInMillis

    fun sample(at: Long) = JSONObject(
        """{"run": {"state": "capturing", "tier": 7, "wave": 1383, "battle": 1, "coinsEarnedText": "544.82M", "coinsPerHour": 446510000, "best": 2127, "speed": 5.0, "driving": true},
            "today": {"coins": 1920000000, "cells": 4210, "gems": 35, "capturedMs": 11520000, "battles": 2},
            "yesterday": {"coins": 1480000000, "cells": 3650, "gems": 28, "capturedMs": 20640000, "battles": 3},
            "week": {"coins": 14600000000, "cells": 31070, "gems": 212, "capturedMs": 147900000, "battles": 9},
            "battles": [
                {"tier": 7, "wave": 1383, "coins": "544.82M", "best": 2127, "began": ${at - 4_380_000}},
                {"tier": 7, "wave": 2127, "coins": "1.38B", "perHour": "402.11M", "best": 2127, "at": ${at - 20_000_000}, "ms": 12360000},
                {"tier": 8, "wave": 891, "coins": "612.07M", "perHour": "388.40M", "best": 1204, "at": ${at - 70_000_000}, "ms": 5680000},
                {"tier": 7, "wave": 1946, "coins": "1.21B", "perHour": "391.76M", "best": 2127, "at": ${at - 90_000_000}, "ms": 11120000},
                {"tier": 8, "wave": 1204, "coins": "834.55M", "perHour": "405.90M", "best": 1204, "at": ${at - 150_000_000}, "ms": 7400000}]}""",
    ).put("at", at)

    /** Gives the picker the previews, once for each version installed: Android takes only a few an hour. */
    fun keepFresh(context: Context) {
        if (Build.VERSION.SDK_INT < 35) return
        try {
            val installed = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
            val prefs = WidgetStore.prefs(context)
            if (prefs.getLong(GIVEN, 0) == installed) return
            val manager = AppWidgetManager.getInstance(context)
            val now = now()
            val home = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
            val given = Widget.entries.map { manager.setWidgetPreview(it.name(context), home, it.draw(context, sample(now), now, steering = Steering.sample)) }
            if (given.all { it }) prefs.edit().putLong(GIVEN, installed).apply()
        } catch (error: Exception) {
            // A preview is a nicety: the app starts without it.
            Log.w("TowerCollect", "The widget picker's previews were not set.", error)
        }
    }

    private const val GIVEN = "previews"
}
