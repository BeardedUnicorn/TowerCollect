// The Mac app's own side: the agent found, or started, and the window kept with the menu bar.
//
// The agent (remote/agent) runs the captures and serves the window on 127.0.0.1, writing where to
// ui.json (its port and a token). The page asks here where that is (`mac_link_place`): ui.json is
// read and the port tried; with no agent there, one is started, as `pnpm agent` would be, from the
// TowerCollect folder (~/code/TowerCollect, or the `repo` in mac-app.json beside ui.json, or
// TOWER_REPO). It is started as a process of this app's, so a capture it starts has this app's
// Screen Recording and Accessibility grants; and it is left running when the app quits (a capture
// goes on with it), to be found again the next time. The menu bar's item can stop it.
//
// Closing the window hides it: the app, the agent and the capture go on, and the Dock or the menu
// bar shows it again. The first time, a notification says so.
//
// The menus are the Mac's own. The menu bar has the screens (View), the run (Run) and the keys
// (Help), so what the window does by a key can be found without knowing the key; the menu bar's
// item has how the run stands and the same few things to do, without the window. What a menu
// item asks is said to the page (`mac-menu`, the item's id), which does it as its own button would.

use std::fs::{self, OpenOptions};
use std::net::{SocketAddr, TcpStream};
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager, Runtime, State};
use tauri_plugin_notification::NotificationExt;

/// What ui.json holds (remote/protocol: MacLinkPlace).
#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Place {
  port: u16,
  token: String,
  pub(crate) pid: u32,
  v: u32,
}

/// The agent this app started, and when: one is not started again within half a minute.
#[derive(Default)]
pub struct Agent {
  started: Mutex<Option<(Child, Instant)>>,
}

pub(crate) fn home() -> PathBuf {
  std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"))
}

/// The most the agent's output kept by this app grows to before it is set aside, in bytes.
const AGENT_LOG_MOST: u64 = 5 << 20;

/// Where the agent keeps its files: its log, ui.json, the socket.
pub(crate) fn support() -> PathBuf {
  std::env::var_os("TOWER_REMOTE_SUPPORT").map(PathBuf::from).unwrap_or_else(|| home().join("Library/Application Support/towercollect"))
}

/// The TowerCollect folder the agent is run from.
pub(crate) fn repo() -> PathBuf {
  if let Some(given) = std::env::var_os("TOWER_REPO") {
    return PathBuf::from(given);
  }
  #[derive(Deserialize)]
  struct Settings {
    repo: Option<String>,
  }
  if let Ok(text) = fs::read_to_string(support().join("mac-app.json")) {
    if let Ok(Settings { repo: Some(repo) }) = serde_json::from_str::<Settings>(&text) {
      return PathBuf::from(repo.replacen('~', &home().to_string_lossy(), 1));
    }
  }
  home().join("code/TowerCollect")
}

/// The PATH a login shell has: an app started from the Finder has only the system's, and the
/// agent and ./capture need node, pnpm's tools and Go.
pub(crate) fn login_path() -> String {
  let found = Command::new("/bin/zsh").args(["-lc", "printf %s \"$PATH\""]).output().ok().filter(|out| out.status.success()).map(|out| String::from_utf8_lossy(&out.stdout).into_owned());
  found.filter(|path| !path.is_empty()).unwrap_or_else(|| "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin".to_string())
}

pub(crate) fn node(path: &str) -> Option<PathBuf> {
  if let Some(given) = std::env::var_os("TOWER_NODE") {
    return Some(PathBuf::from(given));
  }
  path.split(':').map(|dir| PathBuf::from(dir).join("node")).find(|candidate| candidate.is_file())
}

/// ui.json, when its agent answers on its port.
pub(crate) fn place() -> Option<Place> {
  let text = fs::read_to_string(support().join("ui.json")).ok()?;
  let place: Place = serde_json::from_str(&text).ok()?;
  let address = SocketAddr::from(([127, 0, 0, 1], place.port));
  TcpStream::connect_timeout(&address, Duration::from_millis(300)).ok()?;
  Some(place)
}

impl Agent {
  /// Starts the agent unless this app started one in the last half minute that is still running.
  fn start(&self) -> Result<(), String> {
    let mut started = self.started.lock().map_err(|_| "the agent's lock is poisoned".to_string())?;
    if let Some((child, at)) = started.as_mut() {
      let running = matches!(child.try_wait(), Ok(None));
      if running || at.elapsed() < Duration::from_secs(30) {
        return Ok(());
      }
    }
    let repo = repo();
    let path = login_path();
    let node = node(&path).ok_or_else(|| "node was not found (set TOWER_NODE, or install it with Homebrew)".to_string())?;
    let tsx = repo.join("node_modules/tsx/dist/cli.mjs");
    let main = repo.join("remote/agent/src/main.ts");
    if !main.is_file() || !tsx.is_file() {
      return Err(format!("the agent is not in {} (pnpm install there, or name the folder in mac-app.json)", repo.display()));
    }
    let _ = fs::create_dir_all(support());
    // What the agent prints goes here for good, start after start: past five megabytes the file
    // is set aside as agent-app.log.1 (the one before it let go), as the agent's own log is.
    let log_path = support().join("agent-app.log");
    if fs::metadata(&log_path).map(|file| file.len() > AGENT_LOG_MOST).unwrap_or(false) {
      let _ = fs::rename(&log_path, support().join("agent-app.log.1"));
    }
    let log = OpenOptions::new().create(true).append(true).open(&log_path).map_err(|problem| problem.to_string())?;
    let child = Command::new(node)
      .arg(tsx)
      .arg(main)
      .current_dir(&repo)
      .env("PATH", path)
      .stdin(Stdio::null())
      .stdout(log.try_clone().map_err(|problem| problem.to_string())?)
      .stderr(log)
      // Its own group: what is sent to this app is not sent to it, and it outlives the app.
      .process_group(0)
      .spawn()
      .map_err(|problem| problem.to_string())?;
    *started = Some((child, Instant::now()));
    Ok(())
  }
}

impl Agent {
  /// Stops the agent ui.json names (a capture it started goes on), and starts one of this app's:
  /// its captures then have this app's privacy grants (mac_setup.rs).
  pub(crate) fn restart(&self) -> Result<(), String> {
    stop_agent();
    let gone = Instant::now();
    while place().is_some() && gone.elapsed() < Duration::from_secs(8) {
      std::thread::sleep(Duration::from_millis(200));
    }
    if let Ok(mut started) = self.started.lock() {
      if let Some((child, _)) = started.as_mut() {
        let _ = child.kill();
        let _ = child.wait();
      }
      *started = None;
    }
    self.start()
  }
}

/// Where the agent listens, or null while there is none; with none, one is started. (Off the main
/// thread: a start asks a login shell for its PATH, and the window stood still meanwhile.)
#[tauri::command(async)]
fn mac_link_place(agent: State<'_, Agent>) -> Result<Option<Place>, String> {
  if let Some(found) = place() {
    return Ok(Some(found));
  }
  agent.start()?;
  Ok(None)
}

/// The menus' items that change with the run: what the menu bar's item says, and what can be
/// asked of the run just now.
pub struct Menus<R: Runtime> {
  status: MenuItem<R>,
  pauses: [MenuItem<R>; 2],
  resumes: [MenuItem<R>; 2],
  back: MenuItem<R>,
}

/// The menu bar item's title (how the run stands, in a few words), and with it how the menus
/// stand: the line at the top of the item's menu, and whether the run can be paused, carried on,
/// or gone back to from another run.
#[tauri::command]
fn mac_tray<R: Runtime>(app: AppHandle<R>, text: String, line: Option<String>, running: Option<bool>, paused: Option<bool>, away: Option<bool>) {
  if let Some(tray) = app.tray_by_id("main") {
    let _ = tray.set_title(Some(text));
  }
  if let Some(menus) = app.try_state::<Menus<R>>() {
    if let Some(line) = line {
      let _ = menus.status.set_text(line);
    }
    let (running, paused) = (running.unwrap_or(false), paused.unwrap_or(false));
    for item in &menus.pauses {
      let _ = item.set_enabled(running && !paused);
    }
    for item in &menus.resumes {
      let _ = item.set_enabled(paused);
    }
    let _ = menus.back.set_enabled(away.unwrap_or(false));
  }
}

/// An alert in the Notification Center, under TowerCollect's own name: a battle ended, the capture
/// stopped, the reader is failing. A click on it brings the app forward, and so its window.
#[tauri::command]
fn mac_notify<R: Runtime>(app: AppHandle<R>, title: String, body: String) {
  notify(&app, &title, &body);
}

fn notify<R: Runtime>(app: &AppHandle<R>, title: &str, body: &str) {
  let _ = app.notification().builder().title(title).body(body).show();
}

fn show<R: Runtime>(app: &AppHandle<R>) {
  if let Some(window) = app.get_webview_window("main") {
    let _ = window.show();
    let _ = window.unminimize();
    let _ = window.set_focus();
  }
}

/// The agent asked to leave (it stops a capture it started only on Ctrl-C, so a capture goes on).
pub(crate) fn stop_agent() {
  // Only an agent that answers on the port ui.json names: a ui.json left by one that ended badly
  // names a process number that may be another program's by now.
  if let Some(found) = place() {
    let _ = Command::new("/bin/kill").args(["-TERM", &found.pid.to_string()]).status();
  }
}

pub fn commands<R: Runtime>() -> impl Fn(tauri::ipc::Invoke<R>) -> bool + Send + Sync + 'static {
  tauri::generate_handler![
    mac_link_place,
    mac_tray,
    mac_notify,
    crate::mac_setup::mac_setup,
    crate::mac_setup::mac_setup_ask,
    crate::mac_setup::mac_setup_open,
    crate::mac_setup::mac_setup_reset,
    crate::mac_setup::mac_setup_relaunch,
    crate::mac_setup::mac_setup_restart_agent
  ]
}

/// What a menu item asks, by its id. The agent's and the app's own are done here; the rest is the
/// page's to do, and the window is brought forward for what is looked at there.
fn menu_event<R: Runtime>(app: &AppHandle<R>, id: &str) {
  match id {
    "show" => show(app),
    "quit" => app.exit(0),
    "stop" => {
      stop_agent();
      app.exit(0);
    }
    _ if id.starts_with("screen-") || id.starts_with("text-") || id.starts_with("run-") || id.starts_with("help-") => {
      if id.starts_with("screen-") || id.starts_with("help-") || id == "run-start" || id == "run-back" {
        show(app);
      }
      let _ = app.emit("mac-menu", id);
    }
    _ => {}
  }
}

/// The menu bar: the app's own menu, Edit (a field's cut and paste), View (the screens, and the
/// size of the text), Run, Window and Help.
fn menu_bar<R: Runtime>(app: &tauri::App<R>) -> tauri::Result<(Menu<R>, MenuItem<R>, MenuItem<R>, MenuItem<R>)> {
  let item = |id: &str, text: &str, key: Option<&str>| MenuItem::with_id(app, id, text, true, key);
  let line = || PredefinedMenuItem::separator(app);
  let own = Submenu::with_items(
    app,
    "TowerCollect",
    true,
    &[
      &PredefinedMenuItem::about(app, None, None)?,
      &line()?,
      &PredefinedMenuItem::hide(app, None)?,
      &PredefinedMenuItem::hide_others(app, None)?,
      &PredefinedMenuItem::show_all(app, None)?,
      &line()?,
      &PredefinedMenuItem::quit(app, None)?,
    ],
  )?;
  let edit = Submenu::with_items(
    app,
    "Edit",
    true,
    &[
      &PredefinedMenuItem::undo(app, None)?,
      &PredefinedMenuItem::redo(app, None)?,
      &line()?,
      &PredefinedMenuItem::cut(app, None)?,
      &PredefinedMenuItem::copy(app, None)?,
      &PredefinedMenuItem::paste(app, None)?,
      &PredefinedMenuItem::select_all(app, None)?,
    ],
  )?;
  let view = Submenu::with_items(
    app,
    "View",
    true,
    &[
      &item("screen-dashboard", "Dashboard", Some("CmdOrCtrl+1"))?,
      &item("screen-start", "Start", Some("CmdOrCtrl+2"))?,
      &item("screen-history", "History", Some("CmdOrCtrl+3"))?,
      &item("screen-upcoming", "Upcoming", Some("CmdOrCtrl+4"))?,
      &item("screen-performance", "Performance", Some("CmdOrCtrl+5"))?,
      &item("screen-agent", "Agent", Some("CmdOrCtrl+6"))?,
      &item("screen-setup", "Setup", Some("CmdOrCtrl+7"))?,
      &line()?,
      &item("text-larger", "Larger Text", Some("CmdOrCtrl+="))?,
      &item("text-smaller", "Smaller Text", Some("CmdOrCtrl+-"))?,
      &item("text-actual", "Actual Size", Some("CmdOrCtrl+0"))?,
      &line()?,
      &PredefinedMenuItem::fullscreen(app, None)?,
    ],
  )?;
  let pause = item("run-pause", "Pause", None)?;
  let resume = item("run-resume", "Resume", None)?;
  let back = item("run-back", "Back to the Capture", None)?;
  pause.set_enabled(false)?;
  resume.set_enabled(false)?;
  back.set_enabled(false)?;
  let run = Submenu::with_items(app, "Run", true, &[&pause, &resume, &line()?, &item("run-start", "Start a Run…", Some("CmdOrCtrl+N"))?, &back])?;
  let window = Submenu::with_items(
    app,
    "Window",
    true,
    &[&PredefinedMenuItem::minimize(app, None)?, &PredefinedMenuItem::maximize(app, None)?, &line()?, &PredefinedMenuItem::close_window(app, None)?],
  )?;
  let help = Submenu::with_items(app, "Help", true, &[&item("help-keys", "Keys", Some("CmdOrCtrl+/"))?])?;
  Ok((Menu::with_items(app, &[&own, &edit, &view, &run, &window, &help])?, pause, resume, back))
}

/// The menus, the menu bar item, and the window that hides when it is closed.
pub fn setup<R: Runtime>(app: &tauri::App<R>) -> tauri::Result<()> {
  app.manage(Agent::default());
  let (bar, pause, resume, back) = menu_bar(app)?;
  app.set_menu(bar)?;

  // The menu bar's item: how the run stands, and the same few things to do without the window.
  let status = MenuItem::with_id(app, "status", "No capture running", false, None::<&str>)?;
  let tray_pause = MenuItem::with_id(app, "run-pause", "Pause", false, None::<&str>)?;
  let tray_resume = MenuItem::with_id(app, "run-resume", "Resume", false, None::<&str>)?;
  let start = MenuItem::with_id(app, "run-start", "Start a Run…", true, None::<&str>)?;
  let open = MenuItem::with_id(app, "show", "Show TowerCollect", true, None::<&str>)?;
  let leave = MenuItem::with_id(app, "quit", "Quit (the agent and a capture go on)", true, None::<&str>)?;
  let stop = MenuItem::with_id(app, "stop", "Stop the agent and quit", true, None::<&str>)?;
  let menu = Menu::with_items(
    app,
    &[&status, &PredefinedMenuItem::separator(app)?, &tray_pause, &tray_resume, &start, &PredefinedMenuItem::separator(app)?, &open, &PredefinedMenuItem::separator(app)?, &leave, &stop],
  )?;
  // A mark of one colour, which the menu bar draws in its own (light or dark).
  TrayIconBuilder::with_id("main")
    .menu(&menu)
    .icon_templated(tauri::include_image!("icons/tray-template.png"))
    .title("TowerCollect")
    .tooltip("TowerCollect")
    .build(app)?;
  app.manage(Menus { status, pauses: [pause, tray_pause], resumes: [resume, tray_resume], back });
  // (Every menu's items come here: the menu bar's and the menu bar item's.)
  app.on_menu_event(|app, event| menu_event(app, event.id.as_ref()));

  if let Some(window) = app.get_webview_window("main") {
    let hidden = window.clone();
    let handle = app.handle().clone();
    window.on_window_event(move |event| {
      if let tauri::WindowEvent::CloseRequested { api, .. } = event {
        api.prevent_close();
        let _ = hidden.hide();
        // Said once, the first time: nothing has stopped, and where the window is to be found.
        let said = support().join("closed-once");
        if !said.exists() {
          let _ = fs::create_dir_all(support());
          let _ = fs::write(&said, "");
          notify(&handle, "TowerCollect is still running", "The run goes on with the window closed. The menu bar's item, or the Dock, shows it again.");
        }
      }
    });
  }
  Ok(())
}

/// The Dock icon clicked with the window hidden shows it again.
pub fn reopened<R: Runtime>(app: &AppHandle<R>, event: &tauri::RunEvent) {
  #[cfg(target_os = "macos")]
  if let tauri::RunEvent::Reopen { .. } = event {
    show(app);
  }
  #[cfg(not(target_os = "macos"))]
  let _ = (app, event);
}
