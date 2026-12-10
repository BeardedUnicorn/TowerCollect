fn main() {
  // The Google sign-in plugin is the app's own (src/google_signin.rs, and its Kotlin half in
  // gen/android): its commands are named here so a capability can allow it.
  tauri_build::try_build(
    tauri_build::Attributes::new().plugin(
      "google-signin",
      tauri_build::InlinedPlugin::new()
        .commands(&["sign_in", "push_token", "update_widgets", "opened_on", "widget_account", "allow_widget", "stop_widget", "leave_widget"])
        .default_permission(tauri_build::DefaultPermissionRule::AllowAllCommands),
    ),
  )
  .expect("failed to run tauri-build");
}
