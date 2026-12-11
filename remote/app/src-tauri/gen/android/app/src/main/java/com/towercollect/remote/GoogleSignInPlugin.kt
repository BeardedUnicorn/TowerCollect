package com.towercollect.remote

import android.Manifest
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.webkit.WebView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessaging
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.NoCredentialException
import app.tauri.annotation.Command
import app.tauri.annotation.InvokeArg
import app.tauri.annotation.TauriPlugin
import app.tauri.plugin.Invoke
import app.tauri.plugin.JSObject
import app.tauri.plugin.Plugin
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

@InvokeArg
class SignInArgs {
    /** The Firebase project's web OAuth client: the token is made out to it. */
    lateinit var clientId: String
}

@InvokeArg
class PushArgs {
    /** The Firebase project's Android app, as google-services.json has it. */
    lateinit var apiKey: String
    lateinit var appId: String
    lateinit var projectId: String
    lateinit var senderId: String
}

@InvokeArg
class WidgetAccountArgs {
    /** The account the page is signed in with, this phone's name in its data, and where that is. */
    lateinit var uid: String
    lateinit var device: String
    lateinit var database: String
    /** Whether the account signs in with Google. */
    var google = false
    /** How far the database's clock is ahead of the phone's (milliseconds). */
    var clock = 0L
    /** Where the Firebase emulator is, in a build for trying things out on it. */
    var emulator: String? = null
    lateinit var firebase: PushArgs
}

@InvokeArg
class AllowWidgetArgs {
    lateinit var clientId: String
    /** A token already in hand (the emulator's, which has no account picker). */
    var token: String? = null
}

@InvokeArg
class WidgetArgs {
    /** A WidgetSummary (remote/protocol/protocol.ts) as JSON. */
    lateinit var summary: String
}

/**
 * Asks the phone's account picker for a Google ID token. Google refuses its sign-in pages to a
 * WebView, so the page cannot do this itself; it hands the token to Firebase
 * (`signInWithCredential`). The Rust half is src-tauri/src/google_signin.rs.
 */
@TauriPlugin
class GoogleSignInPlugin(private val activity: Activity) : Plugin(activity) {
    private var page: WebView? = null

    /** The token the page was last signed in with, until the speed widget has been signed in with it too. */
    private var fresh: String? = null

    override fun load(webView: WebView) {
        page = webView
    }

    /**
     * A widget tapped with the app already open (MainActivity has kept which screen it asks
     * for): the page is told to ask. A page not yet there asks by itself when it starts.
     */
    override fun onNewIntent(intent: Intent) {
        if (intent.hasExtra("tab")) page?.post { page?.evaluateJavascript("window.dispatchEvent(new Event('towercollect-opened'))", null) }
    }

    /** The screen the app was opened on by a widget, once: null when it was opened any other way. */
    @Command
    fun openedOn(invoke: Invoke) {
        val result = JSObject()
        result.put("tab", OpenedOn.take())
        invoke.resolve(result)
    }

    @Command
    fun signIn(invoke: Invoke) {
        val args = invoke.parseArgs(SignInArgs::class.java)
        withToken(invoke, args.clientId, known = false) { token ->
            fresh = token
            val result = JSObject()
            result.put("idToken", token)
            invoke.resolve(result)
        }
    }

    /**
     * Asks for a Google ID token: `known`, of an account that has signed in here before, where there
     * is one. Never by itself: with auto-select on, Google signs in a moment after it has shown its
     * sheet, and somebody who goes to cancel finds they are signed in (2026-12-10).
     */
    private fun withToken(invoke: Invoke, clientId: String, known: Boolean, use: (String) -> Unit) {
        val manager = CredentialManager.create(activity)
        suspend fun ask(known: Boolean) = manager.getCredential(activity, GetCredentialRequest.Builder().addCredentialOption(
            GetGoogleIdOption.Builder()
                .setFilterByAuthorizedAccounts(known)
                .setAutoSelectEnabled(false)
                .setServerClientId(clientId)
                .build(),
        ).build()).credential
        CoroutineScope(Dispatchers.Main).launch {
            try {
                val credential = try {
                    ask(known)
                } catch (none: NoCredentialException) {
                    if (known) ask(false) else throw none
                }
                if (credential is CustomCredential && credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                    use(GoogleIdTokenCredential.createFrom(credential.data).idToken)
                } else {
                    invoke.reject("The account picker gave something other than a Google account.")
                }
            } catch (cancelled: GetCredentialCancellationException) {
                invoke.reject("cancelled")
            } catch (error: Exception) {
                invoke.reject(error.message ?: "Google sign-in failed.")
            }
        }
    }

    /**
     * The phone's push token, for the Mac agent to send a notification to (a battle ended, the
     * capture stopped). Android 13 and later ask the player once whether notifications may be
     * shown; the token is given either way, and a notification refused is simply not shown.
     * (Asked once in the app's life, not each time the page asks for the token: the page does on
     * every connection, and a no is to be left a no. The phone's settings can say yes later.)
     */
    @Command
    fun pushToken(invoke: Invoke) {
        val args = invoke.parseArgs(PushArgs::class.java)
        try {
            val prefs = WidgetStore.prefs(activity)
            if (Build.VERSION.SDK_INT >= 33 && !prefs.getBoolean(ASKED_NOTIFICATIONS, false) &&
                ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                prefs.edit().putBoolean(ASKED_NOTIFICATIONS, true).apply()
                ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
            }
            // Kept, so that a push can start the app with no page open (RemoteApp).
            startFirebase(args)
            FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                if (task.isSuccessful && task.result != null) {
                    val result = JSObject()
                    result.put("token", task.result)
                    invoke.resolve(result)
                } else {
                    invoke.reject(task.exception?.message ?: "The phone gave no push token.")
                }
            }
        } catch (error: Exception) {
            invoke.reject(error.message ?: "The phone gave no push token.")
        }
    }

    /**
     * The figures the home-screen widgets show, from the open page: kept, and all of them drawn
     * again, off the main thread. (With the app closed the same figures come by push: RemoteMessagingService.)
     */
    @Command
    fun updateWidgets(invoke: Invoke) {
        val args = invoke.parseArgs(WidgetArgs::class.java)
        WidgetStore.work.execute {
            if (WidgetStore.save(activity, args.summary)) invoke.resolve() else invoke.reject("The summary for the widgets is not JSON.")
        }
    }

    private fun startFirebase(args: PushArgs) {
        RemoteApp.keepFirebase(activity, args.apiKey, args.appId, args.projectId, args.senderId)
        RemoteApp.startFirebase(activity)
    }

    /**
     * The account the page is signed in with, for the speed widget: told where to send a speed, and
     * signed in with the token the page was, where that is fresh. Says how the widget stands.
     */
    @Command
    fun widgetAccount(invoke: Invoke) {
        val args = invoke.parseArgs(WidgetAccountArgs::class.java)
        val token = fresh
        fresh = null
        // (Off the main thread: a change in whether the widget may send draws every widget again.)
        WidgetStore.work.execute {
            startFirebase(args.firebase)
            SpeedLink.keep(activity, args.uid, args.device, args.database, args.google, args.clock, args.emulator)
            if (token == null || !args.google || SpeedLink.isAllowed(activity)) invoke.resolve(speedWidget())
            else SpeedLink.signIn(activity, token) { invoke.resolve(speedWidget()) }
        }
    }

    /** Lets the speed widget send a speed, by the account picker. */
    @Command
    fun allowWidget(invoke: Invoke) {
        val args = invoke.parseArgs(AllowWidgetArgs::class.java)
        fun signIn(token: String) = SpeedLink.signIn(activity, token) { why -> if (why == null) invoke.resolve(speedWidget()) else invoke.reject(why) }
        val token = args.token
        if (token != null) signIn(token) else withToken(invoke, args.clientId, known = true) { signIn(it) }
    }

    /** The speed widget is to send nothing any more, until it is let again. */
    @Command
    fun stopWidget(invoke: Invoke) {
        WidgetStore.work.execute {
            SpeedLink.stop(activity)
            invoke.resolve(speedWidget())
        }
    }

    /** The page has signed out: so has the speed widget, and no push is to come to this phone. */
    @Command
    fun leaveWidget(invoke: Invoke) {
        fresh = null
        WidgetStore.work.execute {
            SpeedLink.forget(activity)
            RemoteMessagingService.forgetToken(activity)
            invoke.resolve()
        }
    }

    private companion object {
        const val ASKED_NOTIFICATIONS = "asked_notifications"
    }

    private fun speedWidget() = JSObject().apply {
        put("placed", AppWidgetManager.getInstance(activity).getAppWidgetIds(Widget.SPEED.name(activity)).isNotEmpty())
        put("allowed", SpeedLink.isAllowed(activity))
        put("possible", SpeedLink.isPossible(activity))
    }
}
