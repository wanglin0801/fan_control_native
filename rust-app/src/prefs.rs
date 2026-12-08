//! Tiny preference persistence (theme & language), stored as plain
//! `key=value` lines in `~/Library/Application Support/FanControl/prefs.txt`.

use std::fs;
use std::path::PathBuf;

use crate::l10n::Lang;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ThemePref {
    System,
    Dark,
    Light,
}

impl ThemePref {
    pub fn next(self) -> Self {
        match self {
            ThemePref::System => ThemePref::Dark,
            ThemePref::Dark => ThemePref::Light,
            ThemePref::Light => ThemePref::System,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            ThemePref::System => "AUTO",
            ThemePref::Dark => "DARK",
            ThemePref::Light => "LIGHT",
        }
    }

    fn parse(s: &str) -> Option<Self> {
        match s {
            "system" => Some(ThemePref::System),
            "dark" => Some(ThemePref::Dark),
            "light" => Some(ThemePref::Light),
            _ => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            ThemePref::System => "system",
            ThemePref::Dark => "dark",
            ThemePref::Light => "light",
        }
    }
}

/// Detect the macOS appearance ("Dark" when dark mode is active).
pub fn system_prefers_dark() -> bool {
    matches!(
        std::process::Command::new("/usr/bin/defaults")
            .args(["read", "-g", "AppleInterfaceStyle"])
            .output(),
        Ok(out) if String::from_utf8_lossy(&out.stdout).trim() == "Dark"
    )
}

fn prefs_path() -> Option<PathBuf> {
    let home = std::env::var("HOME").ok()?;
    Some([
        home.as_str(),
        "Library",
        "Application Support",
        "FanControl",
        "prefs.txt",
    ]
    .iter()
    .collect())
}

pub fn load() -> (ThemePref, Option<Lang>) {
    let mut theme = ThemePref::System;
    let mut lang: Option<Lang> = None;
    if let Some(path) = prefs_path() {
        if let Ok(content) = fs::read_to_string(path) {
            for line in content.lines() {
                let Some((k, v)) = line.split_once('=') else { continue };
                match (k.trim(), v.trim()) {
                    ("theme", v) => {
                        if let Some(t) = ThemePref::parse(v) {
                            theme = t;
                        }
                    }
                    ("lang", "zh") => lang = Some(Lang::Zh),
                    ("lang", "en") => lang = Some(Lang::En),
                    _ => {}
                }
            }
        }
    }
    (theme, lang)
}

pub fn save(theme: ThemePref, lang: Option<Lang>) {
    let Some(path) = prefs_path() else { return };
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let lang_str = match lang {
        Some(Lang::Zh) => "zh",
        Some(Lang::En) => "en",
        None => "system",
    };
    let content = format!("theme={}\nlang={}\n", theme.as_str(), lang_str);
    let _ = fs::write(path, content);
}
