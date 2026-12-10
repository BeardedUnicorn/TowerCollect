package com.towercollect.remote

import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

/**
 * Debug builds only (src/debug): feeds the widgets a summary from adb, to see them drawn with
 * no agent and no push.
 *   adb shell am broadcast -n com.towercollect.remote/.DebugWidgetReceiver --es summary '<json>'
 * With no summary it only draws them again from what is kept.
 *
 * `--es draw run --es sizes 277x96,181x96` (or `stats`, `battles`, `speed`) draws that widget at those sizes (dp) from
 * the summary given, or from the picker's made-up one, and changes no placed widget. The
 * pictures are files/widgets/run-277x96.png, to be read with `run-as`.
 *
 * `--es pin run` (or `stats`, `battles`, `speed`) asks the launcher to put that widget on the home screen,
 * with the app in front: the launcher then asks, and its Add is to be pressed.
 *
 * The speed widget is drawn as one that may change the speed: `--es steer unset` is for one yet to be
 * let, `never` for an account that cannot, and `'{"speed":6,"step":"PICKED","at":0}'` for a speed asked for.
 *
 * `--es over run` gives those placed more picture than Android 17 takes, to see them drawn all the same.
 *
 * (Whoever sends must hold the DUMP permission, as adb does: no other app on the phone can.)
 */
class DebugWidgetReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pin = intent.getStringExtra("pin")
        if (pin != null) {
            val manager = AppWidgetManager.getInstance(context)
            val widget = Widget.named(pin) ?: return
            try {
                if (Build.VERSION.SDK_INT >= 26 && manager.isRequestPinAppWidgetSupported) manager.requestPinAppWidget(widget.name(context), null, null)
            } catch (refused: IllegalStateException) {
                // The app is not in front: the launcher takes a pin only from one that is.
            }
            return
        }
        val over = Widget.named(intent.getStringExtra("over"))
        if (over != null) {
            val manager = AppWidgetManager.getInstance(context)
            val heavy = RemoteViews(context.packageName, R.layout.widget_run)
            heavy.setImageViewBitmap(R.id.run_tier, Bitmap.createBitmap(3000, 3000, Bitmap.Config.ARGB_8888))
            var first = true
            over.give(context, WidgetStore.load(context), System.currentTimeMillis()) { views ->
                val given = if (first) heavy else views
                first = false
                manager.updateAppWidget(manager.getAppWidgetIds(over.name(context)), given)
            }
            return
        }
        val summary = intent.getStringExtra("summary")
        val draw = intent.getStringExtra("draw")
        if (draw != null) {
            draw(context, draw, summary, intent.getStringExtra("sizes") ?: "277x96", intent.getStringExtra("name") ?: draw, steering(intent.getStringExtra("steer")))
            return
        }
        if (summary != null) WidgetStore.save(context, summary) else WidgetStore.refresh(context)
    }

    private fun steering(asked: String?) = when (asked) {
        null -> Steering.sample
        "unset" -> Steering(allowed = false, possible = true, ask = null)
        "never" -> Steering(allowed = false, possible = false, ask = null)
        else -> Steering(allowed = true, possible = true, ask = SpeedAsk.read(asked))
    }

    /** A widget as a launcher would show it, at any size: the view that shows one, with no launcher. */
    private fun draw(context: Context, kind: String, summary: String?, sizes: String, name: String, steering: Steering) {
        val manager = AppWidgetManager.getInstance(context)
        val widget = Widget.named(kind) ?: return
        val info = manager.getInstalledProvidersForPackage(context.packageName, null).first { it.provider == widget.name(context) }
        val now = if (summary == null) WidgetPreview.now() else System.currentTimeMillis()
        val figures = if (summary == "none") null else summary?.let { JSONObject(it) } ?: WidgetPreview.sample(now)
        val views = widget.draw(context, figures, now, steering = steering)
        val density = context.resources.displayMetrics.density
        val folder = File(context.filesDir, "widgets").apply { mkdirs() }
        for (size in sizes.split(",")) {
            val (width, height) = size.split("x").map { (it.toInt() * density).toInt() }
            val host = AppWidgetHostView(context)
            host.setAppWidget(0, info)
            host.setPadding(0, 0, 0, 0)
            host.updateAppWidget(views)
            // Twice: the first says how large it is, and the second lays out what it then shows.
            repeat(2) {
                host.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                host.layout(0, 0, width, height)
            }
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            host.draw(Canvas(bitmap))
            File(folder, "$name-$size.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }
}
