package com.towercollect.remote

import android.Manifest
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * The Mac agent's pushes. Every one is data only, so it comes here whether the app is open,
 * in the background or closed:
 *   data.widget   a WidgetSummary as JSON: kept, and shown by the widgets and the run's notification
 *   data.title    an alert (with data.body): shown as a notification on the "alerts" channel
 */
class RemoteMessagingService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        receive(message.data, SpeedLink.account(this), save = { WidgetStore.save(this, it) }, alert = ::alert)
    }

    /** Kept for the page, which registers the token with the agent the next time it asks for it. */
    override fun onNewToken(token: String) {
        WidgetStore.prefs(this).edit().putString("token", token).apply()
    }

    private fun alert(title: String, body: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val open = PendingIntent.getActivity(
            this, 3, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(this, RemoteApp.ALERTS)
            .setSmallIcon(R.drawable.ic_stat_tower)
            .setColor(ContextCompat.getColor(this, R.color.info))
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        try {
            // One notification a title: a second "battle ended" replaces the first.
            NotificationManagerCompat.from(this).notify(title.hashCode(), notification)
        } catch (refused: SecurityException) {
            // Notifications were turned off between the check and the post.
        }
    }

    companion object {
        /**
         * What a push does: keeps its figures and shows its alert, while an account is signed in on
         * this phone. Signed out, nothing: a push still on its way, or a Mac that was never told,
         * would fill the widgets again (perhaps with another account's figures).
         */
        fun receive(data: Map<String, String>, account: String?, save: (String) -> Unit, alert: (String, String) -> Unit) {
            if (account.isNullOrEmpty()) return
            data["widget"]?.let(save)
            val title = data["title"]
            if (!title.isNullOrEmpty()) alert(title, data["body"] ?: "")
        }

        /** Nobody is signed in any more: the push token goes, and the next account is given a new one. */
        fun forgetToken(context: Context) {
            WidgetStore.prefs(context).edit().remove("token").apply()
            try {
                if (RemoteApp.startFirebase(context)) FirebaseMessaging.getInstance().deleteToken()
            } catch (error: Exception) {
                Log.w("TowerCollect", "The push token could not be deleted: ${error.javaClass.simpleName}")
            }
        }
    }
}
