//! Privileged control channel used by the GUI.
//!
//! Fan writes require root. The GUI talks to a tiny helper daemon over a
//! UNIX domain socket; if the daemon is not running it is launched via
//! `osascript ... with administrator privileges` (same trust model as before).

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::time::Duration;

pub const SOCKET_PATH: &str = "/tmp/com.fancontrol.smc.sock";

/// Path of the helper binary relative to the GUI binary:
/// inside `FanControl.app/Contents/Helpers/` when packaged, otherwise the
/// build directory when running from `cargo run`.
pub fn helper_path() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let bundled = exe
        .parent()
        .and_then(Path::parent)
        .map(|p| p.join("Helpers/fan-control-helper"));
    if let Some(p) = bundled {
        if p.exists() {
            return Some(p);
        }
    }
    let sibling = exe.parent().map(|p| p.join("fan-control-helper"));
    if let Some(p) = sibling {
        if p.exists() {
            return Some(p);
        }
    }
    None
}

/// Send a command line to the daemon; `None` means the daemon is unreachable.
fn send_to_daemon(command: &str) -> Option<bool> {
    let mut stream = UnixStream::connect(SOCKET_PATH).ok()?;
    stream.set_read_timeout(Some(Duration::from_secs(30))).ok()?;
    stream.set_write_timeout(Some(Duration::from_secs(5))).ok()?;
    stream.write_all(format!("{command}\n").as_bytes()).ok()?;
    let mut buf = [0u8; 64];
    let n = stream.read(&mut buf).ok()?;
    if n == 0 {
        return Some(false);
    }
    let reply = String::from_utf8_lossy(&buf[..n]).trim().to_string();
    Some(reply == "OK")
}

/// Launch the helper daemon with administrator privileges via osascript.
fn launch_daemon() -> bool {
    let Some(helper) = helper_path() else {
        eprintln!("[control] helper binary not found");
        return false;
    };
    let escaped = helper.to_string_lossy().replace('"', "\\\"");
    let script =
        format!("do shell script \"\\\"{escaped}\\\" daemon >/dev/null 2>&1 &\" with administrator privileges");
    match std::process::Command::new("/usr/bin/osascript")
        .arg("-e")
        .arg(&script)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .status()
    {
        Ok(status) => status.success(),
        Err(err) => {
            eprintln!("[control] osascript launch failed: {err}");
            false
        }
    }
}

/// Send a control command, launching the daemon on demand and retrying.
fn run_helper_command(command: &str) -> bool {
    if let Some(result) = send_to_daemon(command) {
        return result;
    }
    if !launch_daemon() {
        return false;
    }
    for _ in 0..50 {
        if let Some(result) = send_to_daemon(command) {
            return result;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    false
}

pub fn set_fan_speed(fan_id: usize, rpm: f64) -> bool {
    run_helper_command(&format!("setfan {fan_id} {}", rpm as f32))
}

pub fn set_fan_auto(fan_id: usize) -> bool {
    run_helper_command(&format!("setauto {fan_id}"))
}

// MARK: Launch at login (System Events login items)

fn login_item_script(enabled: bool, app_path: &str, app_name: &str) -> String {
    let escaped_path = app_path.replace('"', "\\\"");
    if enabled {
        format!(
            "tell application \"System Events\" to make login item at end with properties {{path:\"{escaped_path}\", hidden:false}}"
        )
    } else {
        format!(
            "tell application \"System Events\" to delete login item \"{app_name}\""
        )
    }
}

pub fn login_item_enabled(app_name: &str) -> bool {
    let script =
        "tell application \"System Events\" to get the name of every login item".to_string();
    match std::process::Command::new("/usr/bin/osascript")
        .arg("-e")
        .arg(&script)
        .output()
    {
        Ok(out) => {
            let names = String::from_utf8_lossy(&out.stdout);
            names.contains(app_name)
        }
        Err(_) => false,
    }
}

pub fn set_login_item(enabled: bool, app_name: &str) -> bool {
    // Resolve the .app bundle when packaged; fall back to the raw binary.
    let app_path = std::env::current_exe()
        .ok()
        .and_then(|exe| {
            exe.ancestors().find_map(|p| {
                if p.extension().and_then(|e| e.to_str()) == Some("app") {
                    Some(p.to_path_buf())
                } else {
                    None
                }
            })
        })
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or_default();
    let script = login_item_script(enabled, &app_path, app_name);
    matches!(
        std::process::Command::new("/usr/bin/osascript")
            .arg("-e")
            .arg(&script)
            .status(),
        Ok(s) if s.success()
    )
}
