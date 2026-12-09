package com.towercollect.remote

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge

/**
 * The screen a home-screen widget opened the app on ("history"), kept until the page takes it
 * (GoogleSignInPlugin.openedOn). It is kept here, by the activity, because a tap can arrive
 * before the page or its plugin is there to hear of it: when the app is started by the tap.
 */
object OpenedOn {
    @Volatile private var tab: String? = null

    /** Keeps the screen an intent asks for. One brought back from the recents list asks for none: its tap was acted on before. */
    fun keep(intent: Intent?) {
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        intent.getStringExtra("tab")?.let { tab = it }
    }

    /** The screen asked for, once. */
    fun take(): String? {
        val asked = tab
        tab = null
        return asked
    }
}

class MainActivity : TauriActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    // The page is dark whatever the phone's theme: the status and navigation bars' icons are
    // the light ones in both, so the clock and the battery can be read over it.
    enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
    super.onCreate(savedInstanceState)
    // Made anew, not put back as it was: the intent is the tap that started it. (An activity
    // put back after its process was ended has its first intent again, and hears of a new tap
    // in onNewIntent.)
    if (savedInstanceState == null) OpenedOn.keep(intent)
  }

  override fun onNewIntent(intent: Intent) {
    // Kept first: the plugins are told next, and tell the page to ask.
    OpenedOn.keep(intent)
    super.onNewIntent(intent)
  }
}
