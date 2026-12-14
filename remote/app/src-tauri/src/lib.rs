mod google_signin;
#[cfg(desktop)]
mod mac;
#[cfg(desktop)]
mod mac_setup;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
  let builder = tauri::Builder::default()
    .plugin(google_signin::init())
    .setup(|app| {
      if cfg!(debug_assertions) {
        app.handle().plugin(
          tauri_plugin_log::Builder::default()
            .level(log::LevelFilter::Info)
            .build(),
        )?;
      }
      // The Mac app: the agent found or started, the menu bar item, the window kept (mac.rs).
      #[cfg(desktop)]
      mac::setup(app)?;
      Ok(())
    });
  // (The alerts of the Mac app, under its own name: mac.rs.)
  #[cfg(desktop)]
  let builder = builder.plugin(tauri_plugin_notification::init()).invoke_handler(mac::commands());
  let app = builder.build(tauri::generate_context!()).expect("error while building tauri application");
  app.run(|_handle, _event| {
    #[cfg(desktop)]
    mac::reopened(_handle, &_event);
  });
}
