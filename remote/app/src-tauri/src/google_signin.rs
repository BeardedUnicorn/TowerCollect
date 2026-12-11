// Google sign-in on Android.
//
// Google refuses its sign-in pages to an embedded WebView, so the phone's own account picker
// (Credential Manager) is asked for a Google ID token by the Kotlin half
// (gen/android/app/src/main/java/com/towercollect/remote/GoogleSignInPlugin.kt), and the page
// hands that token to Firebase. In a browser the page signs in with a pop-up and never calls this.

use tauri::{
  plugin::{Builder, TauriPlugin},
  AppHandle, Runtime,
};

#[cfg(target_os = "android")]
struct GoogleSignIn<R: Runtime>(tauri::plugin::PluginHandle<R>);

/// Asks the Kotlin half for something, and waits for its answer without holding a thread: the
/// account picker can stay open for as long as the player looks at it, and a push token may
/// never come. `elsewhere` is what is said off Android, where there is no Kotlin half.
async fn ask<R: Runtime>(app: AppHandle<R>, what: &str, with: serde_json::Value, elsewhere: &str) -> Result<serde_json::Value, String> {
  #[cfg(target_os = "android")]
  {
    use tauri::Manager;
    let _ = elsewhere;
    let plugin = app.state::<GoogleSignIn<R>>();
    plugin
      .0
      .run_mobile_plugin_async::<serde_json::Value>(what, with)
      .await
      .map_err(|error| error.to_string())
  }
  #[cfg(not(target_os = "android"))]
  {
    let _ = (app, what, with);
    Err(elsewhere.into())
  }
}

/// The Google ID token of the account the player picks: `{ "idToken": "…" }`.
#[tauri::command]
async fn sign_in<R: Runtime>(app: AppHandle<R>, client_id: String) -> Result<serde_json::Value, String> {
  ask(
    app,
    "signIn",
    serde_json::json!({ "clientId": client_id }),
    "Google sign-in through the phone's account picker is only on Android",
  )
  .await
}

/// The phone's push token, for the Mac agent's notifications: `{ "token": "…" }`. The values
/// are the Firebase project's Android app, as google-services.json has them.
#[tauri::command]
async fn push_token<R: Runtime>(app: AppHandle<R>, api_key: String, app_id: String, project_id: String, sender_id: String) -> Result<serde_json::Value, String> {
  ask(
    app,
    "pushToken",
    serde_json::json!({ "apiKey": api_key, "appId": app_id, "projectId": project_id, "senderId": sender_id }),
    "push notifications are only on Android",
  )
  .await
}

/// The figures the home-screen widgets show (a WidgetSummary as JSON), from the open page.
#[tauri::command]
async fn update_widgets<R: Runtime>(app: AppHandle<R>, summary: String) -> Result<(), String> {
  ask(app, "updateWidgets", serde_json::json!({ "summary": summary }), "home-screen widgets are only on Android").await.map(|_| ())
}

/// The screen a home-screen widget opened the app on, once: `{ "tab": "history" }`, or a null
/// tab when it was opened any other way.
#[tauri::command]
async fn opened_on<R: Runtime>(app: AppHandle<R>) -> Result<serde_json::Value, String> {
  #[cfg(target_os = "android")]
  {
    ask(app, "openedOn", serde_json::json!({}), "").await
  }
  #[cfg(not(target_os = "android"))]
  {
    let _ = app;
    Ok(serde_json::json!({ "tab": null }))
  }
}

/// Asks the Kotlin half for something of the speed widget's (GoogleSignInPlugin.kt).
async fn of_speed_widget<R: Runtime>(app: AppHandle<R>, what: &str, with: serde_json::Value) -> Result<serde_json::Value, String> {
  ask(app, what, with, "home-screen widgets are only on Android").await
}

/// The account the page is signed in with, for the speed widget (WidgetAccountArgs): how the widget
/// stands, `{ "placed": true, "allowed": false, "possible": true }`.
#[tauri::command]
async fn widget_account<R: Runtime>(app: AppHandle<R>, account: serde_json::Value) -> Result<serde_json::Value, String> {
  of_speed_widget(app, "widgetAccount", account).await
}

/// Lets the speed widget send a speed: the phone's own side signs in, by the account picker.
#[tauri::command]
async fn allow_widget<R: Runtime>(app: AppHandle<R>, client_id: String, token: Option<String>) -> Result<serde_json::Value, String> {
  of_speed_widget(app, "allowWidget", serde_json::json!({ "clientId": client_id, "token": token })).await
}

/// The speed widget is to send nothing any more, until it is let again.
#[tauri::command]
async fn stop_widget<R: Runtime>(app: AppHandle<R>) -> Result<serde_json::Value, String> {
  of_speed_widget(app, "stopWidget", serde_json::json!({})).await
}

/// Nobody is signed in on this phone any more: the speed widget sends nothing, and the phone's
/// push token is deleted.
#[tauri::command]
async fn leave_widget<R: Runtime>(app: AppHandle<R>) -> Result<(), String> {
  of_speed_widget(app, "leaveWidget", serde_json::json!({})).await.map(|_| ())
}

pub fn init<R: Runtime>() -> TauriPlugin<R> {
  Builder::new("google-signin")
    .invoke_handler(tauri::generate_handler![sign_in, push_token, update_widgets, opened_on, widget_account, allow_widget, stop_widget, leave_widget])
    .setup(|_app, _api| {
      #[cfg(target_os = "android")]
      {
        use tauri::Manager;
        let handle = _api.register_android_plugin("com.towercollect.remote", "GoogleSignInPlugin")?;
        _app.manage(GoogleSignIn(handle));
      }
      Ok(())
    })
    .build()
}
