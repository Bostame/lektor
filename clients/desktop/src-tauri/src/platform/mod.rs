//! Platform-specific integration: autostart, Wayland/GNOME shortcuts, tray, CLI summon & synthetic input.

mod autostart;
mod gnome;
mod ocr;
mod tray;

pub(crate) use autostart::apply_launch_at_login;
#[cfg(target_os = "windows")]
pub(crate) use autostart::resolve_windows_system_exe;
pub(crate) use gnome::{
    are_gnome_shortcuts_installed, can_configure_gnome_shortcuts, configure_gnome_shortcuts,
};
pub(crate) use ocr::{
    clipboard_image_fingerprint, extract_clipboard_text, has_clipboard_image, is_ocr_available,
};
pub(crate) use tray::setup_tray_and_shortcuts;

pub(crate) fn is_wayland_session() -> bool {
    std::env::var("XDG_SESSION_TYPE").is_ok_and(|v| v.eq_ignore_ascii_case("wayland"))
        || std::env::var("WAYLAND_DISPLAY").is_ok_and(|v| !v.trim().is_empty())
}

pub(crate) fn can_send_synthetic_keys() -> bool {
    #[cfg(target_os = "linux")]
    {
        !is_wayland_session() && std::env::var("DISPLAY").is_ok_and(|v| !v.trim().is_empty())
    }
    #[cfg(not(target_os = "linux"))]
    {
        !is_wayland_session()
    }
}

pub(crate) fn parse_summon_args(args: &[String]) -> Option<(Option<&'static str>, bool)> {
    let mut iter = args.iter().skip(1);
    while let Some(arg) = iter.next() {
        if arg == "--toggle" {
            return Some((None, false));
        }
        let mode = if arg == "--summon" {
            iter.next().map(String::as_str)
        } else {
            arg.strip_prefix("--summon=")
        };
        if let Some(m) = mode {
            return match m.trim().to_ascii_lowercase().as_str() {
                "fix" => Some((Some("fix"), false)),
                "rewrite" => Some((Some("rewrite"), true)),
                "translate" => Some((Some("translate"), true)),
                "toggle" => Some((None, false)),
                _ => None,
            };
        }
    }
    None
}

fn shell_quote_cli_path(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.bytes().any(|b| b < 0x20 || b == 0x7f) {
        return None;
    }
    let is_plain_safe = trimmed
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'/' | b'-' | b'_' | b'.' | b'+' | b':'));
    if is_plain_safe {
        Some(trimmed.to_owned())
    } else {
        Some(format!("'{}'", trimmed.replace('\'', "'\\''")))
    }
}

pub(crate) fn resolve_cli_command() -> String {
    if std::env::var("FLATPAK_ID").is_ok_and(|v| !v.trim().is_empty()) {
        return "flatpak run io.github.bostame.lektor".to_owned();
    }
    if let Ok(appimage) = std::env::var("APPIMAGE") {
        let trimmed = appimage.trim();
        if !trimmed.is_empty() && std::path::Path::new(trimmed).is_file() {
            if let Some(quoted) = shell_quote_cli_path(trimmed) {
                return quoted;
            }
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(s) = exe.to_str() {
            if s != "/usr/bin/lektor-desktop" && s != "/usr/local/bin/lektor-desktop" {
                if let Some(quoted) = shell_quote_cli_path(s) {
                    return quoted;
                }
            }
        }
    }
    "lektor-desktop".to_owned()
}

pub(crate) fn send_shortcut_combo(ch: char) {
    use enigo::{Direction, Enigo, Key, Keyboard as _, Settings};
    let Ok(mut enigo) = Enigo::new(&Settings::default()) else {
        return;
    };
    // Release both left and right global-hotkey modifiers (Windows Ctrl+Alt/AltGr, Linux Alt+Shift)
    let _ = enigo.key(Key::Shift, Direction::Release);
    let _ = enigo.key(Key::RShift, Direction::Release);
    let _ = enigo.key(Key::Alt, Direction::Release);
    let _ = enigo.key(Key::Control, Direction::Release);
    let _ = enigo.key(Key::RControl, Direction::Release);
    let _ = enigo.key(Key::Meta, Direction::Release);
    std::thread::sleep(std::time::Duration::from_millis(25));
    let _ = enigo.key(Key::Control, Direction::Press);
    #[cfg(target_os = "windows")]
    let target_key = match ch.to_ascii_lowercase() {
        'c' => Key::C,
        'v' => Key::V,
        _ => Key::Unicode(ch),
    };
    #[cfg(not(target_os = "windows"))]
    let target_key = Key::Unicode(ch);
    let _ = enigo.key(target_key, Direction::Click);
    let _ = enigo.key(Key::Control, Direction::Release);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_summon_args_handles_cli_flags_for_wayland_shortcuts() {
        let s = |vals: &[&str]| vals.iter().map(|v| (*v).to_owned()).collect::<Vec<_>>();
        assert_eq!(
            parse_summon_args(&s(&["lektor-desktop", "--summon", "fix"])),
            Some((Some("fix"), false))
        );
        assert_eq!(
            parse_summon_args(&s(&["lektor-desktop", "--summon=rewrite"])),
            Some((Some("rewrite"), true))
        );
        assert_eq!(
            parse_summon_args(&s(&["lektor-desktop", "--summon", "TRANSLATE"])),
            Some((Some("translate"), true))
        );
        assert_eq!(
            parse_summon_args(&s(&["lektor-desktop", "--toggle"])),
            Some((None, false))
        );
        assert_eq!(
            parse_summon_args(&s(&["lektor-desktop", "--autostart"])),
            None
        );
    }
}
