package com.towercollect.remote

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.webkit.WebView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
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
        val option = GetGoogleIdOption.Builder()
            .setFilterByAuthorizedAccounts(false)
            .setAutoSelectEnabled(false)
            .setServerClientId(args.clientId)
            .build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val manager = CredentialManager.create(activity)
        CoroutineScope(Dispatchers.Main).launch {
            try {
                val credential = manager.getCredential(activity, request).credential
                if (credential is CustomCredential && credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                    val token = GoogleIdTokenCredential.createFrom(credential.data)
                    val result = JSObject()
                    result.put("idToken", token.idToken)
                    invoke.resolve(result)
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
     */
    @Command
    fun pushToken(invoke: Invoke) {
        val args = invoke.parseArgs(PushArgs::class.java)
        try {
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
            }
            // Kept, so that a push can start the app with no page open (RemoteApp).
            RemoteApp.keepFirebase(activity, args.apiKey, args.appId, args.projectId, args.senderId)
            if (FirebaseApp.getApps(activity).isEmpty()) {
                val options = FirebaseOptions.Builder()
                    .setApiKey(args.apiKey)
                    .setApplicationId(args.appId)
                    .setProjectId(args.projectId)
                    .setGcmSenderId(args.senderId)
                    .build()
                FirebaseApp.initializeApp(activity.applicationContext, options)
            }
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
     * The figures the home-screen widgets show, from the open page: kept, and both widgets drawn
     * again. (With the app closed the same figures come by push: RemoteMessagingService.)
     */
    @Command
    fun updateWidgets(invoke: Invoke) {
        val args = invoke.parseArgs(WidgetArgs::class.java)
        if (WidgetStore.save(activity, args.summary)) invoke.resolve() else invoke.reject("The summary for the widgets is not JSON.")
    }
}
