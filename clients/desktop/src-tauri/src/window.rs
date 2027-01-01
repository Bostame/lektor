//! Screen-adaptive window geometry, clipboard snapshots, and summon presentation helpers.

use crate::platform::{can_send_synthetic_keys, is_wayland_session, send_shortcut_combo};
use crate::AppState;
use serde::Serialize;
use std::sync::atomic::Ordering;
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter, Manager};

#[derive(Debug, Clone, Serialize)]
pub(crate) struct SummonPayload {
    pub(crate) pillar: Option<&'static str>,
    pub(crate) auto_run: bool,
    pub(crate) clipboard_text: Option<String>,
}

pub(crate) fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX))
}

/// Screen-adaptive HUD default geometry matching macOS (`AppState.swift`):
/// compact laptop (`<= 1520`) -> `584`, standard (`<= 2040`) -> `604`, large 27"–32" -> `640`.
fn adaptive_panel_metrics(logical_w: f64, logical_h: f64) -> (f64, f64) {
    let target_w: f64 = if logical_w <= 1520.0 {
        584.0
    } else if logical_w <= 2040.0 {
        604.0
    } else {
        640.0
    };
    let width = target_w
        .min((logical_w - 32.0).max(520.0))
        .clamp(520.0, 960.0);
    let max_h = (logical_h - 90.0).clamp(420.0, 820.0);
    (width, max_h)
}

pub(crate) fn monitor_adaptive_metrics(win: &tauri::WebviewWindow) -> (f64, f64) {
    let mon = win
        .current_monitor()
        .ok()
        .flatten()
        .or_else(|| win.primary_monitor().ok().flatten());
    mon.map_or((604.0, 740.0), |m| {
        let scale = m.scale_factor().max(0.5);
        let logical_w = f64::from(m.size().width) / scale;
        let logical_h = f64::from(m.size().height) / scale;
        adaptive_panel_metrics(logical_w, logical_h)
    })
}

/// Returns `true` when the clipboard text consists solely of `file://` URI(s)
/// (e.g., GNOME Screenshot `text/uri-list` or copied files from a file manager).
fn is_file_uri_clipboard(text: &str) -> bool {
    let mut saw_line = false;
    for line in text.lines().map(str::trim).filter(|l| !l.is_empty()) {
        saw_line = true;
        if !line
            .as_bytes()
            .get(..7)
            .is_some_and(|prefix| prefix.eq_ignore_ascii_case(b"file://"))
        {
            return false;
        }
    }
    saw_line
}

pub(crate) fn read_clipboard_snapshot(app: &AppHandle) -> Option<String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .read_text()
        .ok()
        .map(|s| s.trim().to_owned())
        .filter(|s| {
            !s.is_empty()
                && !is_file_uri_clipboard(s)
                && s.chars().count() <= lektor_core::MAX_AI_INPUT_CHARS
        })
}

pub(crate) fn summon_main_window(
    app: &AppHandle,
    pillar: Option<&'static str>,
    auto_run: bool,
    capture_selection: bool,
) {
    let Some(win) = app.get_webview_window("main") else {
        return;
    };
    let state = app.state::<AppState>();
    let visible = win.is_visible().unwrap_or(false);
    let focused = win.is_focused().unwrap_or(false);
    let modal_open = state.is_modal_open.load(Ordering::Relaxed);
    // Main summon (`Ctrl+Alt+L`) toggles closed only when already on HUD, visible & focused.
    // If Help/Settings is open, keep visible and switch straight back to HUD.
    if pillar.is_none() && visible && focused && !modal_open {
        let _ = win.hide();
        return;
    }

    let resolved_pillar = pillar.or(capture_selection.then_some("fix"));
    let ocr_enabled = state
        .settings
        .lock()
        .map_or(true, |s| s.clipboard_ocr_enabled);
    let should_capture = capture_selection
        && !focused
        && can_send_synthetic_keys()
        && !(ocr_enabled && crate::platform::has_clipboard_image(app));

    if should_capture {
        let app_clone = app.clone();
        let before_clip = read_clipboard_snapshot(app);
        std::thread::spawn(move || {
            // Brief pause lets user's Ctrl+Alt / Alt+Shift keystroke settle before synthetic Ctrl+C
            std::thread::sleep(std::time::Duration::from_millis(75));
            send_shortcut_combo('c');
            std::thread::sleep(std::time::Duration::from_millis(95));
            let after_clip = read_clipboard_snapshot(&app_clone);
            let captured = match (before_clip, after_clip) {
                (Some(prev), Some(next)) if prev == next => Some(next),
                (_, next) => next,
            };
            present_and_emit_summon(&app_clone, resolved_pillar, auto_run, captured);
        });
    } else {
        let clip = read_clipboard_snapshot(app);
        present_and_emit_summon(app, resolved_pillar, auto_run, clip);
    }
}

fn present_and_emit_summon(
    app: &AppHandle,
    pillar: Option<&'static str>,
    auto_run: bool,
    clipboard_text: Option<String>,
) {
    if let Some(win) = app.get_webview_window("main") {
        let state = app.state::<AppState>();
        let now = now_epoch_ms();
        state.last_summon_ms.store(now, Ordering::Relaxed);
        let was_visible = win.is_visible().unwrap_or(false);
        let was_focused = win.is_focused().unwrap_or(false);
        let has_clip = clipboard_text.is_some();
        let defer_wayland = is_wayland_session() && !has_clip && !was_focused;
        let payload = SummonPayload {
            pillar,
            auto_run,
            clipboard_text,
        };
        // Arm `pending_wayland_summon` BEFORE show/set_focus so `WindowEvent::Focused(true)`
        // can never race ahead of storing the deferred Wayland clipboard summon.
        if defer_wayland {
            if let Ok(mut pending) = state.pending_wayland_summon.lock() {
                *pending = Some((payload.clone(), now));
            }
        }
        // On Wayland, re-mapping an unfocused visible window via hide+show creates a fresh
        // xdg_toplevel surface so GNOME Mutter brings Lektor forward instead of leaving it behind.
        if is_wayland_session() && was_visible && !was_focused {
            let _ = win.hide();
        }
        #[cfg(target_os = "linux")]
        let _ = win.set_max_size(None::<tauri::LogicalSize<f64>>);
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
        if defer_wayland {
            let _ = win.emit(
                "lektor:summon",
                SummonPayload {
                    pillar,
                    auto_run: false,
                    clipboard_text: None,
                },
            );
        } else {
            let _ = win.emit("lektor:summon", payload);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adaptive_panel_metrics_match_macos_breakpoints() {
        let (w_laptop, h_laptop) = adaptive_panel_metrics(1440.0, 900.0);
        assert!((w_laptop - 584.0).abs() < f64::EPSILON);
        assert!((h_laptop - 810.0).abs() < f64::EPSILON);

        let (w_std, h_std) = adaptive_panel_metrics(1920.0, 1080.0);
        assert!((w_std - 604.0).abs() < f64::EPSILON);
        assert!((h_std - 820.0).abs() < f64::EPSILON);

        let (w_large, h_large) = adaptive_panel_metrics(2560.0, 1440.0);
        assert!((w_large - 640.0).abs() < f64::EPSILON);
        assert!((h_large - 820.0).abs() < f64::EPSILON);
    }

    #[test]
    fn file_uri_clipboard_filters_screenshots_only() {
        assert!(is_file_uri_clipboard(
            "file:///home/user/Pictures/Screenshots/Screenshot%20from%202026-12-31.png"
        ));
        assert!(is_file_uri_clipboard(
            "file:///tmp/a.png\nFILE:///tmp/b.png"
        ));
        assert!(!is_file_uri_clipboard(""));
        assert!(!is_file_uri_clipboard(
            "Open file:///tmp/a.txt in your editor."
        ));
        assert!(!is_file_uri_clipboard("Yesterday I goed to the store."));
        // Multi-byte UTF-8 around byte index 7 must never panic.
        assert!(!is_file_uri_clipboard("Übung für äöü"));
        assert!(!is_file_uri_clipboard("আমি আজকে অফিসে যাচ্ছি।"));
    }
}
