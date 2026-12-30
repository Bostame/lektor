//! System tray setup (with safe Linux `libappindicator` probe) and global hotkey registration.

#[cfg(desktop)]
use super::{are_gnome_shortcuts_installed, is_wayland_session};
use crate::window::summon_main_window;
#[cfg(target_os = "linux")]
use std::path::PathBuf;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};

/// Probes standard Linux dynamic-linker directories for `libayatana-appindicator3` or
/// `libappindicator3` before touching `TrayIconBuilder`.
///
/// `libappindicator-sys` calls `panic!()` (which aborts under `panic = "abort"`) if neither
/// shared library can be `dlopen`ed — e.g. inside Flatpak's `org.gnome.Platform` sandbox or
/// minimal Fedora/Arch installations. Checking first in pure safe Rust keeps Lektor launching
/// cleanly without a tray icon (`has_tray = false`).
#[cfg(target_os = "linux")]
fn linux_appindicator_available() -> bool {
    const LIB_NAMES: &[&str] = &[
        "libayatana-appindicator3.so.1",
        "libappindicator3.so.1",
        "libayatana-appindicator3.so",
        "libappindicator3.so",
    ];
    let mut dirs: Vec<PathBuf> = Vec::new();
    if let Some(ld_path) = std::env::var_os("LD_LIBRARY_PATH") {
        dirs.extend(std::env::split_paths(&ld_path));
    }
    dirs.extend(
        [
            "/app/lib",
            "/app/lib64",
            "/usr/lib/x86_64-linux-gnu",
            "/usr/lib/aarch64-linux-gnu",
            "/usr/lib64",
            "/usr/lib",
            "/lib/x86_64-linux-gnu",
            "/lib/aarch64-linux-gnu",
            "/lib64",
            "/lib",
        ]
        .into_iter()
        .map(PathBuf::from),
    );
    dirs.iter()
        .any(|dir| LIB_NAMES.iter().any(|name| dir.join(name).exists()))
}

#[cfg(not(target_os = "linux"))]
const fn linux_appindicator_available() -> bool {
    true
}

pub(crate) fn setup_tray_and_shortcuts(app: &tauri::App) -> Result<(bool, bool), tauri::Error> {
    let open_item = MenuItem::with_id(app, "open", "Open Lektor", true, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, "quit", "Quit Lektor", true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&open_item, &quit_item])?;

    let mut tray_ok = false;
    if let Some(icon) = app
        .default_window_icon()
        .cloned()
        .filter(|_| linux_appindicator_available())
    {
        tray_ok = TrayIconBuilder::new()
            .icon(icon)
            .menu(&menu)
            .show_menu_on_left_click(false)
            .tooltip("Lektor — Private Writing Assistant")
            .on_tray_icon_event(|tray, event| {
                if let TrayIconEvent::Click {
                    button: MouseButton::Left,
                    button_state: MouseButtonState::Up,
                    ..
                } = event
                {
                    summon_main_window(tray.app_handle(), None, false, false);
                }
            })
            .on_menu_event(|app_handle, event| match event.id.as_ref() {
                "open" => summon_main_window(app_handle, None, false, false),
                "quit" => app_handle.exit(0),
                _ => {}
            })
            .build(app)
            .is_ok();
    }

    #[cfg(desktop)]
    let shortcuts_ok = if is_wayland_session() {
        // Wayland compositors isolate XWayland XGrabKey; use GNOME Custom Shortcuts / CLI summon instead.
        are_gnome_shortcuts_installed()
    } else {
        use tauri_plugin_global_shortcut::{GlobalShortcutExt as _, ShortcutState};
        // Linux GNOME/Ubuntu reserves Ctrl+Alt+L (Lock Screen) and Ctrl+Alt+T (Terminal),
        // so use non-colliding Alt+Shift+L/R/T on Linux (matching Lektor's Browser Extension).
        let bindings: [(&str, Option<&'static str>, bool); 3] = if cfg!(target_os = "linux") {
            [
                ("Alt+Shift+L", None, false),
                ("Alt+Shift+R", Some("rewrite"), true),
                ("Alt+Shift+T", Some("translate"), true),
            ]
        } else {
            [
                ("Ctrl+Alt+L", None, false),
                ("Ctrl+Alt+R", Some("rewrite"), true),
                ("Ctrl+Alt+T", Some("translate"), true),
            ]
        };
        let mut ok_count = 0usize;
        for (shortcut, pillar, auto_run) in bindings {
            let handle = app.handle().clone();
            if app
                .global_shortcut()
                .on_shortcut(shortcut, move |_, _, ev| {
                    if ev.state == ShortcutState::Pressed {
                        summon_main_window(&handle, pillar, auto_run, true);
                    }
                })
                .is_ok()
            {
                ok_count += 1;
            }
        }
        ok_count > 0
    };
    #[cfg(not(desktop))]
    let shortcuts_ok = false;
    Ok((tray_ok, shortcuts_ok))
}
