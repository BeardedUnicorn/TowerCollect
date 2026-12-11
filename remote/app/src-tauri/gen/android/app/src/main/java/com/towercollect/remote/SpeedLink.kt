package com.towercollect.remote

import android.content.Context
import android.net.Uri
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.auth.GoogleAuthProvider
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit

/**
 * The speed widget's own line to the Mac. The page's sign-in lives in its WebView, which a widget
 * has none of, so the phone's side signs in to Firebase for itself, once, by the same Google
 * account (GoogleSignInPlugin). Which account that is, and where its data is, the page says.
 */
object SpeedLink {
    private const val UID = "link_uid"
    private const val DEVICE = "link_device"
    private const val DATABASE = "link_database"
    private const val POSSIBLE = "link_possible"
    private const val ALLOWED = "link_allowed"
    private const val EMULATOR = "link_emulator"
    private const val CLOCK = "link_clock"
    private var onEmulator = false

    /** The account the page last said it is signed in with: null once it has signed out. */
    fun account(context: Context): String? = WidgetStore.prefs(context).getString(UID, null)

    /** Whether the widget may send: what it is drawn by, with no need to start Firebase. */
    fun isAllowed(context: Context): Boolean = WidgetStore.prefs(context).getBoolean(ALLOWED, false)

    /** Whether the account is one that signs in with Google. */
    fun isPossible(context: Context): Boolean = WidgetStore.prefs(context).getBoolean(POSSIBLE, false)

    /** Keeps the account the page is signed in with. The phone's side may be signed in with that one alone. */
    fun keep(context: Context, uid: String, device: String, database: String, possible: Boolean, clock: Long, emulator: String?) {
        WidgetStore.prefs(context).edit().putString(UID, uid).putString(DEVICE, device).putString(DATABASE, database)
            .putBoolean(POSSIBLE, possible).putLong(CLOCK, clock).putString(EMULATOR, emulator).apply()
        val auth = auth(context)
        val signedIn = auth?.currentUser?.uid
        if (signedIn != null && signedIn != uid) auth.signOut()
        allow(context, signedIn == uid)
    }

    /** The widget may send no more: the phone's side signs out, and the page's sign-in stands. */
    fun stop(context: Context) {
        auth(context)?.signOut()
        SpeedAsk.save(context, null)
        allow(context, false)
    }

    /** Nobody is signed in on this phone any more. */
    fun forget(context: Context) {
        stop(context)
        WidgetStore.prefs(context).edit().remove(UID).remove(DEVICE).remove(DATABASE).remove(POSSIBLE).remove(ALLOWED).remove(CLOCK).remove(EMULATOR).apply()
        WidgetStore.refresh(context)
    }

    /** Signs the phone's side in, with a Google ID token of the account the page has. `done` is told why not, if not. */
    fun signIn(context: Context, idToken: String, done: (String?) -> Unit) {
        val uid = WidgetStore.prefs(context).getString(UID, null)
        val auth = auth(context)
        if (uid == null || auth == null) return done("The app is not signed in.")
        auth.signInWithCredential(GoogleAuthProvider.getCredential(idToken, null)).addOnCompleteListener(WidgetStore.work) { task ->
            val signedIn = if (task.isSuccessful) task.result?.user?.uid else null
            allow(context, signedIn == uid)
            if (signedIn != null && signedIn != uid) auth.signOut()
            done(when (signedIn) {
                uid -> null
                null -> task.exception?.message ?: "Google sign-in failed."
                else -> "That is another account than the one the app is signed in with."
            })
        }
    }

    private fun allow(context: Context, allowed: Boolean) {
        if (allowed == isAllowed(context)) return
        WidgetStore.prefs(context).edit().putBoolean(ALLOWED, allowed).apply()
        WidgetStore.refresh(context)
    }

    private fun auth(context: Context): FirebaseAuth? = try {
        if (!RemoteApp.startFirebase(context)) null else FirebaseAuth.getInstance().also { auth ->
            val emulator = WidgetStore.prefs(context).getString(EMULATOR, null)
            if (emulator != null && !onEmulator) auth.useEmulator(emulator, 9099)
            onEmulator = emulator != null
        }
    } catch (error: Exception) {
        Log.w("TowerCollect", "Firebase could not be started for the speed widget.", error)
        null
    }

    /** A command the database took, by its id: without one where it has not answered, and may have taken it or not. */
    class Sent(val id: String?)

    /**
     * Asks the Mac for a game speed: null when it was not sent. One request, tried once, and given
     * up within the ten seconds a widget's tap has: it is made now or not at all, and never kept
     * to be sent later.
     */
    fun send(context: Context, speed: Double): Sent? {
        val prefs = WidgetStore.prefs(context)
        val uid = prefs.getString(UID, null) ?: return null
        val database = prefs.getString(DATABASE, null) ?: return null
        val user = auth(context)?.currentUser?.takeIf { it.uid == uid }
        if (user == null) {
            allow(context, false)
            return null
        }
        try {
            val token = Tasks.await(user.getIdToken(false), 3, TimeUnit.SECONDS).token ?: return null
            val place = Uri.parse(database).buildUpon().path("users/$uid/commands.json").appendQueryParameter("auth", token).build()
            return post(URL(place.toString()), command(speed, prefs.getString(DEVICE, null), System.currentTimeMillis() + prefs.getLong(CLOCK, 0)))
        } catch (failed: ExecutionException) {
            // The account is gone, or its password was changed: it has to sign in again.
            if (failed.cause is FirebaseAuthInvalidUserException) allow(context, false)
            Log.w("TowerCollect", "The speed widget could not sign in: ${failed.cause?.javaClass?.simpleName}")
        } catch (failed: Exception) {
            // (Never the address: it has the sign-in's token in it.)
            Log.w("TowerCollect", "The speed widget could not reach the database: ${failed.javaClass.simpleName}")
        }
        return null
    }

    /**
     * A command as the database's rules take one (remote/protocol/protocol.ts): pending, and stamped
     * by the server. It says when it was tapped too, as the Mac does none that is over a minute old.
     */
    fun command(speed: Double, device: String?, askedAt: Long): JSONObject = JSONObject()
        .put("type", "setSpeed")
        .put("args", JSONObject().put("speed", speed))
        .put("createdAt", JSONObject().put(".sv", "timestamp"))
        .put("askedAt", askedAt)
        .put("state", "pending")
        .put("device", device)

    private fun post(to: URL, what: JSONObject): Sent? {
        val said = what.toString().toByteArray()
        val line = to.openConnection() as HttpURLConnection
        var sent = false
        try {
            line.requestMethod = "POST"
            line.connectTimeout = 2500
            line.readTimeout = 2500
            line.instanceFollowRedirects = false
            line.doOutput = true
            // On a line of its own, and of a length given: Android tries neither again by itself.
            line.setRequestProperty("Connection", "close")
            line.setFixedLengthStreamingMode(said.size)
            line.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            line.outputStream.use { it.write(said) }
            sent = true
            if (line.responseCode != 200) {
                Log.w("TowerCollect", "The database refused the speed widget: ${line.responseCode}")
                return null
            }
            return Sent(JSONObject(line.inputStream.bufferedReader().use { it.readText() }).getString("name"))
        } catch (silent: IOException) {
            if (!sent) throw silent
            return Sent(null)
        } finally {
            line.disconnect()
        }
    }
}
