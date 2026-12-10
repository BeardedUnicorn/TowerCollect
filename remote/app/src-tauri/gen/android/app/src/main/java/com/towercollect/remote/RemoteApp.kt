package com.towercollect.remote

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

/**
 * Sets Firebase up before anything else runs. The project's values are not built into the app
 * (there is no google-services plugin): the page hands them over the first time it asks for a
 * push token, and they are kept (GoogleSignInPlugin.pushToken). From then on a push can start
 * the app's process with no page open, and RemoteMessagingService finds Firebase ready.
 */
class RemoteApp : Application() {
    override fun onCreate() {
        super.onCreate()
        startFirebase(this)
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(ALERTS, "Alerts", NotificationManager.IMPORTANCE_DEFAULT)
            channel.description = "A battle ended, the capture stopped, or text recognition is failing."
            // The run's own is for looking at: it makes no sound, and can be turned off by itself.
            // (Not of low importance: Android leaves those off the lock screen unless asked not to.)
            val run = NotificationChannel(RunNotification.CHANNEL, "Live battle", NotificationManager.IMPORTANCE_DEFAULT)
            run.description = "The battle in hand while a run goes on: its wave and what it has earned."
            run.setSound(null, null)
            run.enableVibration(false)
            run.setShowBadge(false)
            getSystemService(NotificationManager::class.java)?.createNotificationChannels(listOf(channel, run))
        }
        WidgetPreview.keepFresh(this)
    }

    companion object {
        const val ALERTS = "alerts"

        /** Keeps the project's values for the next start of the process. */
        fun keepFirebase(context: Context, apiKey: String, appId: String, projectId: String, senderId: String) {
            WidgetStore.prefs(context).edit()
                .putString("fb_apiKey", apiKey).putString("fb_appId", appId)
                .putString("fb_projectId", projectId).putString("fb_senderId", senderId).apply()
        }

        /** Firebase from the values kept, if there are any and it is not up already. */
        fun startFirebase(context: Context): Boolean {
            try {
                if (FirebaseApp.getApps(context).isNotEmpty()) return true
                val prefs = WidgetStore.prefs(context)
                val apiKey = prefs.getString("fb_apiKey", null) ?: return false
                val appId = prefs.getString("fb_appId", null) ?: return false
                val options = FirebaseOptions.Builder()
                    .setApiKey(apiKey)
                    .setApplicationId(appId)
                    .setProjectId(prefs.getString("fb_projectId", null))
                    .setGcmSenderId(prefs.getString("fb_senderId", null))
                    .build()
                FirebaseApp.initializeApp(context.applicationContext, options)
                return true
            } catch (error: Exception) {
                return false
            }
        }
    }
}
