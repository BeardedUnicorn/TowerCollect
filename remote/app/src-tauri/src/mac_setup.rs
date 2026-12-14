// The Mac app's setup screen: what a capture needs from macOS, checked from here, and the ways to
// grant it.
//
// macOS gives a process the privacy grants of the app responsible for it. The agent this app
// starts, and the captures the agent starts, are this app's while it runs, so what this process is
// granted is what they get: Screen Recording (the game's window filmed), Accessibility (clicks in
// the game), and the game's container (its export, tool_export.json, is another app's data: Full
// Disk Access, or App Data). An agent started otherwise (by `pnpm agent` in a terminal), or by a
// TowerCollect that has since quit, is responsible for itself, and its captures have none of them
// whatever System Settings says for TowerCollect (2026-12-12: the agent left running by a Mac app
// that was rebuilt and opened again). So the agent, and a capture running, are checked too.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::OnceLock;
use std::time::SystemTime;

use serde::Serialize;
use tauri::{AppHandle, Runtime, State};

use crate::mac::{home, login_path, node, place, repo, Agent};

/// What the setup screen shows (src/mac/permissions.ts: SetupState).
#[derive(Serialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct SetupState {
  screen_recording: bool,
  accessibility: bool,
  /// "ok" (read), "refused" (there, and macOS refuses it), "missing" (no export found).
  game_data: &'static str,
  export_path: Option<String>,
  export_age_seconds: Option<u64>,
  game_installed: bool,
  game_running: bool,
  /// "here" (this app is responsible for it), "elsewhere", "none" (no agent), "unknown".
  agent: &'static str,
  agent_pid: Option<u32>,
  /// The program responsible for an agent that is not this app's ("node", "Terminal").
  agent_by: Option<String>,
  /// The same for the capture running, when the page names one.
  capture: &'static str,
  repo: String,
  repo_ok: bool,
  node: bool,
  swift: bool,
  bundle_id: String,
}

#[cfg(target_os = "macos")]
mod sys {
  use std::ffi::c_void;

  #[link(name = "CoreGraphics", kind = "framework")]
  extern "C" {
    pub fn CGPreflightScreenCaptureAccess() -> bool;
    pub fn CGRequestScreenCaptureAccess() -> bool;
  }

  #[link(name = "ApplicationServices", kind = "framework")]
  extern "C" {
    pub fn AXIsProcessTrusted() -> bool;
    pub fn AXIsProcessTrustedWithOptions(options: *const c_void) -> bool;
    pub static kAXTrustedCheckOptionPrompt: *const c_void;
  }

  extern "C" {
    /// libSystem's: the process macOS holds responsible for a process (its grants are that one's).
    pub fn responsibility_get_pid_responsible_for_pid(pid: i32) -> i32;
    pub fn proc_pidpath(pid: i32, buffer: *mut c_void, size: u32) -> i32;
  }
}

#[cfg(target_os = "macos")]
fn screen_recording() -> bool {
  unsafe { sys::CGPreflightScreenCaptureAccess() }
}
#[cfg(not(target_os = "macos"))]
fn screen_recording() -> bool {
  true
}

#[cfg(target_os = "macos")]
fn accessibility() -> bool {
  unsafe { sys::AXIsProcessTrusted() }
}
#[cfg(not(target_os = "macos"))]
fn accessibility() -> bool {
  true
}

/// The path of a process's program, or None when it is gone.
#[cfg(target_os = "macos")]
fn program_of(pid: i32) -> Option<PathBuf> {
  let mut buffer = vec![0u8; 4096];
  let length = unsafe { sys::proc_pidpath(pid, buffer.as_mut_ptr().cast(), buffer.len() as u32) };
  (length > 0).then(|| PathBuf::from(String::from_utf8_lossy(&buffer[..length as usize]).into_owned()))
}

/// Whether this app is responsible for a process: "here", "elsewhere" (with what is), or "unknown".
#[cfg(target_os = "macos")]
fn responsibility(pid: u32) -> (&'static str, Option<String>) {
  let responsible = unsafe { sys::responsibility_get_pid_responsible_for_pid(pid as i32) };
  if responsible <= 0 {
    return ("unknown", None);
  }
  if responsible as u32 == std::process::id() {
    return ("here", None);
  }
  // Another copy of this app (a TowerCollect still open elsewhere) is not this one, but its
  // grants are the same identity's: said by its name.
  let program = program_of(responsible);
  let name = program.as_deref().map(app_name);
  ("elsewhere", name)
}
#[cfg(not(target_os = "macos"))]
fn responsibility(_pid: u32) -> (&'static str, Option<String>) {
  ("unknown", None)
}

/// "Terminal" for /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal, "node" for a bare program.
fn app_name(program: &Path) -> String {
  let text = program.to_string_lossy();
  if let Some(at) = text.find(".app/") {
    let bundle = &text[..at];
    return bundle.rsplit('/').next().unwrap_or(bundle).to_string();
  }
  program.file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_else(|| text.into_owned())
}

/// The game's export: under ~/Library/Containers, the container whose metadata names the game
/// first, the most recently written next (as the tool finds it: findGameExport, Upgrades.swift).
fn find_export() -> Option<(PathBuf, SystemTime)> {
  let containers = home().join("Library/Containers");
  let mut found: Vec<(bool, SystemTime, PathBuf)> = Vec::new();
  for entry in fs::read_dir(&containers).ok()?.flatten() {
    let path = entry.path().join("Data/Documents/tool_export.json");
    let Ok(modified) = fs::metadata(&path).and_then(|meta| meta.modified()) else { continue };
    let metadata = fs::read(entry.path().join(".com.apple.containermanagerd.metadata.plist")).unwrap_or_default();
    let is_game = metadata.windows(GAME.len()).any(|window| window == GAME.as_bytes());
    found.push((is_game, modified, path));
  }
  found.sort_by(|a, b| (b.0, b.1).cmp(&(a.0, a.1)));
  found.into_iter().next().map(|(_, at, path)| (path, at))
}

const GAME: &str = "com.TechTreeGames.TheTower";

/// Whether the export can be read by this app. Opening it is what macOS asks about (or refuses).
fn game_data() -> (&'static str, Option<String>, Option<u64>) {
  let Some((path, at)) = find_export() else { return ("missing", None, None) };
  let age = SystemTime::now().duration_since(at).ok().map(|age| age.as_secs());
  let shown = Some(path.to_string_lossy().into_owned());
  match fs::File::open(&path) {
    Ok(_) => ("ok", shown, age),
    Err(problem) if problem.kind() == std::io::ErrorKind::PermissionDenied => ("refused", shown, age),
    Err(_) => ("missing", shown, age),
  }
}

fn game_installed() -> bool {
  if Path::new("/Applications/The Tower.app").is_dir() {
    return true;
  }
  Command::new("/usr/bin/mdfind")
    .arg(format!("kMDItemCFBundleIdentifier == '{GAME}'"))
    .output()
    .map(|out| !out.stdout.is_empty())
    .unwrap_or(false)
}

fn game_running() -> bool {
  Command::new("/usr/bin/pgrep").args(["-f", "/The Tower.app/Contents/MacOS/"]).stdout(Stdio::null()).status().map(|status| status.success()).unwrap_or(false)
}

/// Whether a program is on the login shell's PATH (the agent and ./capture are run with it).
fn on_path(path: &str, program: &str) -> bool {
  path.split(':').any(|dir| PathBuf::from(dir).join(program).is_file())
}

/// Everything the setup screen shows. `capture_pid`: the capture the agent says is running.
/// (Off the main thread: it starts a few small programs.)
#[tauri::command]
pub async fn mac_setup<R: Runtime>(app: AppHandle<R>, capture_pid: Option<u32>) -> Result<SetupState, String> {
  let (game_data, export_path, export_age_seconds) = game_data();
  let found = place();
  let (agent, agent_by) = match &found {
    Some(place) => responsibility(place.pid),
    None => ("none", None),
  };
  let capture = capture_pid.map(|pid| responsibility(pid).0).unwrap_or("none");
  let folder = repo();
  let path = LOGIN_PATH.get_or_init(login_path);
  Ok(SetupState {
    screen_recording: screen_recording(),
    accessibility: accessibility(),
    game_data,
    export_path,
    export_age_seconds,
    game_installed: game_installed(),
    game_running: game_running(),
    agent,
    agent_pid: found.map(|place| place.pid),
    agent_by,
    capture,
    repo: folder.to_string_lossy().into_owned(),
    repo_ok: folder.join("remote/agent/src/main.ts").is_file() && folder.join("node_modules/tsx/dist/cli.mjs").is_file(),
    node: node(path).is_some(),
    swift: on_path(path, "swift"),
    bundle_id: app.config().identifier.clone(),
  })
}

/// The login shell's PATH, asked once (a shell is started to ask it).
static LOGIN_PATH: OnceLock<String> = OnceLock::new();

/// Asks macOS for a grant, as it asks: "screen" adds this app to Screen Recording and asks the
/// first time; "accessibility" asks to open its settings; "data" opens the export, which is what
/// macOS asks about for another app's data.
// (Off the main thread: it can wait on macOS, and the window stood still meanwhile.)
#[tauri::command(async)]
pub fn mac_setup_ask(what: String) {
  #[cfg(target_os = "macos")]
  match what.as_str() {
    "screen" => {
      unsafe { sys::CGRequestScreenCaptureAccess() };
    }
    "accessibility" => {
      use core_foundation::base::TCFType;
      use core_foundation::boolean::CFBoolean;
      use core_foundation::dictionary::CFDictionary;
      use core_foundation::string::CFString;
      let key = unsafe { CFString::wrap_under_get_rule(sys::kAXTrustedCheckOptionPrompt.cast()) };
      let options = CFDictionary::from_CFType_pairs(&[(key, CFBoolean::true_value())]);
      unsafe { sys::AXIsProcessTrustedWithOptions(options.as_concrete_TypeRef().cast()) };
    }
    "data" => {
      let _ = game_data();
    }
    _ => {}
  }
  #[cfg(not(target_os = "macos"))]
  let _ = what;
}

/// Opens System Settings at a pane: "screen", "accessibility", "disk" (Full Disk Access).
#[tauri::command]
pub fn mac_setup_open(pane: String) {
  let anchor = match pane.as_str() {
    "screen" => "Privacy_ScreenCapture",
    "accessibility" => "Privacy_Accessibility",
    "disk" => "Privacy_AllFiles",
    _ => "Privacy",
  };
  let _ = Command::new("/usr/bin/open").arg(format!("x-apple.systempreferences:com.apple.preference.security?{anchor}")).spawn();
}

/// Clears this app's entries in Screen Recording, Accessibility and the file grants, for the
/// player to turn on again: an entry left by an older build (signed otherwise) can show as on
/// and count for nothing. Only this app's: `tccutil reset <service> <bundle id>`.
// (Off the main thread: it can wait on macOS, and the window stood still meanwhile.)
#[tauri::command(async)]
pub fn mac_setup_reset<R: Runtime>(app: AppHandle<R>) -> Result<String, String> {
  let id = app.config().identifier.clone();
  let mut cleared = Vec::new();
  for service in ["ScreenCapture", "Accessibility", "SystemPolicyAllFiles", "SystemPolicyAppData"] {
    let ok = Command::new("/usr/bin/tccutil").args(["reset", service, &id]).stdout(Stdio::null()).stderr(Stdio::null()).status().map(|status| status.success()).unwrap_or(false);
    if ok {
      cleared.push(service);
    }
  }
  if cleared.is_empty() {
    Err("macOS cleared nothing".to_string())
  } else {
    Ok(cleared.join(", "))
  }
}

/// Opens this app again: Screen Recording counts from the next start.
#[tauri::command]
pub fn mac_setup_relaunch<R: Runtime>(app: AppHandle<R>) {
  app.restart();
}

/// Stops the agent that is not this app's and starts one that is (a capture running goes on).
#[tauri::command]
pub async fn mac_setup_restart_agent(agent: State<'_, Agent>) -> Result<(), String> {
  agent.restart()
}

#[cfg(test)]
mod tests {
  use super::*;

  #[test]
  fn an_apps_name_is_its_bundles() {
    assert_eq!(app_name(Path::new("/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")), "Terminal");
    assert_eq!(app_name(Path::new("/opt/homebrew/Cellar/node/26.15.0/bin/node")), "node");
  }

  /// The checks against this Mac as it is (they only read): each answers, and says what it found.
  #[test]
  fn the_checks_answer_on_this_mac() {
    let (data, path, age) = game_data();
    let (whose, by) = responsibility(std::process::id());
    eprintln!("screen {} accessibility {} data {data} {path:?} age {age:?} installed {} running {} self {whose} {by:?}", screen_recording(), accessibility(), game_installed(), game_running());
    assert!(["ok", "refused", "missing"].contains(&data));
    assert!(["here", "elsewhere", "unknown"].contains(&whose));
  }
}
