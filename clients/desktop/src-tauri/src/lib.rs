#![forbid(unsafe_code)]

//! Hardened Tauri v2 backend for the Lektor Windows & Linux desktop app.

pub mod client;
pub mod secrets;
pub mod settings;

use client::{
    check_latest_release, detect_local_ai, fetch_gateway_providers, run_rewrite_streaming,
    test_provider_connection, DiscoveredLocalRuntime, GatewayProviderInfo, RewriteInput,
    RewriteOutput,
};
use lektor_core::{
    apply_all_auto_fixes, check_local, is_newer_version, supported_languages, LanguageCode,
    LanguageMeta, LocalHint, ReleaseInfo,
};
use secrets::{has_secret, save_secret, SecretSlot};
use serde::Serialize;
use settings::{load_settings, save_settings, DesktopSettings, SettingsSnapshot};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State};

const LOCALE_EN_JSON: &str = include_str!("../../../../locales/en.json");
const LOCALE_DE_JSON: &str = include_str!("../../../../locales/de.json");

struct AppState {
    settings: Mutex<DesktopSettings>,
    gateway_providers: Mutex<Vec<GatewayProviderInfo>>,
    secret_presence: Mutex<HashMap<String, bool>>,
    config_path: PathBuf,
    is_pinned: AtomicBool,
    is_modal_open: AtomicBool,
    last_summon_ms: AtomicU64,
}

#[derive(Debug, Clone, Serialize)]
struct SummonPayload {
    pillar: &'static str,
    auto_run: bool,
    clipboard_text: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
struct StreamDeltaPayload<'a> {
    request_id: u64,
    chunk: &'a str,
}

fn is_wayland_session() -> bool {
    std::env::var("XDG_SESSION_TYPE").is_ok_and(|v| v.eq_ignore_ascii_case("wayland"))
        || std::env::var("WAYLAND_DISPLAY").is_ok_and(|v| !v.trim().is_empty())
}

fn can_send_synthetic_keys() -> bool {
    #[cfg(target_os = "linux")]
    {
        !is_wayland_session() && std::env::var("DISPLAY").is_ok_and(|v| !v.trim().is_empty())
    }
    #[cfg(not(target_os = "linux"))]
    {
        !is_wayland_session()
    }
}

fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX))
}

fn format_gateway_provider_label(p: &GatewayProviderInfo) -> String {
    let base = if p.label.trim().is_empty() {
        p.id.trim()
    } else {
        p.label.trim()
    };
    let model = p.model.trim();
    if model.is_empty()
        || base
            .to_ascii_lowercase()
            .contains(&model.to_ascii_lowercase())
    {
        base.to_owned()
    } else {
        format!("{base} ({model})")
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct EngineOption {
    pub id: String,
    pub label: String,
    pub translate_only: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct LocalCheckOutput {
    pub hints: Vec<LocalHint>,
    pub fixed_text: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct PlatformInfo {
    pub os: &'static str,
    pub is_wayland: bool,
    pub version: &'static str,
    pub shortcut_prefix: &'static str,
}

#[derive(Debug, Clone, Serialize)]
pub struct UpdateCheckOutput {
    pub current_version: &'static str,
    pub update_available: bool,
    pub release: Option<ReleaseInfo>,
}

#[tauri::command]
fn lektor_platform_info() -> PlatformInfo {
    let shortcut_prefix = if cfg!(target_os = "linux") {
        "Alt+Shift"
    } else {
        "Ctrl+Alt"
    };
    PlatformInfo {
        os: std::env::consts::OS,
        is_wayland: is_wayland_session(),
        version: env!("CARGO_PKG_VERSION"),
        shortcut_prefix,
    }
}

#[tauri::command]
fn lektor_list_languages() -> &'static [LanguageMeta] {
    supported_languages()
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_check_local(
    state: State<'_, AppState>,
    text: &str,
    language: LanguageCode,
) -> Result<LocalCheckOutput, String> {
    let terms = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .protected_terms
        .clone();
    let hints = check_local(text, language, &terms);
    let fixed_text = apply_all_auto_fixes(text, &hints);
    Ok(LocalCheckOutput { hints, fixed_text })
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_get_settings(state: State<'_, AppState>) -> Result<SettingsSnapshot, String> {
    let current = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let has_keys = state
        .secret_presence
        .lock()
        .map_err(|_| "Secret cache lock poisoned.".to_owned())?
        .clone();
    Ok(SettingsSnapshot {
        settings: current,
        has_keys,
    })
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_save_settings(
    state: State<'_, AppState>,
    next_settings: DesktopSettings,
) -> Result<DesktopSettings, String> {
    let clean = next_settings.sanitized();
    save_settings(&state.config_path, &clean)?;
    let mut guard = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?;
    *guard = clean.clone();
    Ok(clean)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_save_secret(state: State<'_, AppState>, slot: &str, value: &str) -> Result<bool, String> {
    let parsed =
        SecretSlot::from_str_id(slot).ok_or_else(|| "Unsupported secret slot.".to_owned())?;
    save_secret(parsed, value)?;
    let present = !value.trim().is_empty() && has_secret(parsed);
    if let Ok(mut guard) = state.secret_presence.lock() {
        guard.insert(parsed.id().to_owned(), present);
    }
    Ok(present)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
async fn lektor_fetch_gateway_providers(
    state: State<'_, AppState>,
    draft_url: Option<String>,
    draft_key: Option<String>,
) -> Result<Vec<GatewayProviderInfo>, String> {
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let list =
        fetch_gateway_providers(&snapshot, draft_url.as_deref(), draft_key.as_deref()).await?;
    if let Ok(mut guard) = state.gateway_providers.lock() {
        guard.clone_from(&list);
    }
    Ok(list)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_list_available_engines(state: State<'_, AppState>) -> Result<Vec<EngineOption>, String> {
    let s = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let gw_providers = state
        .gateway_providers
        .lock()
        .map_err(|_| "Gateway providers lock poisoned.".to_owned())?
        .clone();

    let mut list = vec![EngineOption {
        id: "offline".to_owned(),
        label: "Offline Only (0 ms)".to_owned(),
        translate_only: false,
    }];
    if !s.local_base_url.trim().is_empty() && !s.local_model.trim().is_empty() {
        list.push(EngineOption {
            id: "local".to_owned(),
            label: format!("Local ({})", s.local_model.trim()),
            translate_only: false,
        });
    }
    if !s.gateway_url.trim().is_empty() {
        if gw_providers.is_empty() {
            list.push(EngineOption {
                id: "gateway".to_owned(),
                label: "Self-Hosted Gateway".to_owned(),
                translate_only: false,
            });
        } else {
            let mut seen_ids = std::collections::HashSet::new();
            for p in gw_providers {
                if !seen_ids.insert(p.id.clone()) {
                    continue;
                }
                list.push(EngineOption {
                    id: format!("gateway:{}", p.id),
                    label: format_gateway_provider_label(&p),
                    translate_only: p.translate_only,
                });
            }
        }
    }
    let keys_map = state
        .secret_presence
        .lock()
        .map_err(|_| "Secret cache lock poisoned.".to_owned())?
        .clone();
    let key_present = |slot: SecretSlot| keys_map.get(slot.id()).copied().unwrap_or(false);

    if key_present(SecretSlot::Gemini) {
        list.push(EngineOption {
            id: "gemini".to_owned(),
            label: format!("Gemini ({})", s.gemini_model.trim()),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::Claude) {
        list.push(EngineOption {
            id: "claude".to_owned(),
            label: format!("Claude ({})", s.claude_model.trim()),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::OpenAI) {
        list.push(EngineOption {
            id: "openai".to_owned(),
            label: format!("OpenAI ({})", s.openai_model.trim()),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::Mistral) {
        list.push(EngineOption {
            id: "mistral".to_owned(),
            label: format!("Mistral ({})", s.mistral_model.trim()),
            translate_only: false,
        });
    }
    if !s.custom_base_url.trim().is_empty() {
        list.push(EngineOption {
            id: "custom".to_owned(),
            label: format!("Custom ({})", s.custom_model.trim()),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::DeepL) {
        list.push(EngineOption {
            id: "deepl".to_owned(),
            label: "DeepL API".to_owned(),
            translate_only: true,
        });
    }
    Ok(list)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_resize_window(app: AppHandle, height: f64) {
    if let Some(win) = app.get_webview_window("main") {
        let clamped_h = height.clamp(300.0, 740.0);
        let _ = win.set_size(tauri::LogicalSize::new(588.0, clamped_h));
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_set_pinned(app: AppHandle, state: State<'_, AppState>, pinned: bool) -> bool {
    state.is_pinned.store(pinned, Ordering::Relaxed);
    let snapshot = state.settings.lock().ok().map(|mut guard| {
        guard.is_pinned = pinned;
        guard.clone()
    });
    if let Some(cfg) = snapshot {
        let _ = save_settings(&state.config_path, &cfg);
    }
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.set_always_on_top(pinned);
    }
    pinned
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_set_modal_open(state: State<'_, AppState>, open: bool) {
    state.is_modal_open.store(open, Ordering::Relaxed);
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_quit(app: AppHandle) {
    app.exit(0);
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_read_clipboard(app: AppHandle) -> Result<String, String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .read_text()
        .map_err(|_| "Clipboard is empty or contains non-text data.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_write_clipboard(app: AppHandle, text: &str) -> Result<(), String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .write_text(text)
        .map_err(|_| "Failed to copy text to clipboard.".to_owned())
}

#[tauri::command]
fn lektor_open_external_url(url: &str) -> Result<(), String> {
    // Strict allowlist of official Lektor URLs only (zero arbitrary shell/URL execution)
    const ALLOWED_URLS: &[&str] = &[
        "https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo",
        "https://addons.mozilla.org/en-US/firefox/addon/lektor/",
        "https://github.com/Bostame/lektor/releases/latest",
        "https://bostame.github.io/lektor/",
    ];
    let trimmed = url.trim();
    if !ALLOWED_URLS.contains(&trimmed) {
        return Err("URL is not in the Lektor allowlist.".to_owned());
    }
    #[cfg(target_os = "windows")]
    let spawned = std::process::Command::new("cmd")
        .args(["/C", "start", "", trimmed])
        .spawn();
    #[cfg(target_os = "macos")]
    let spawned = std::process::Command::new("open").arg(trimmed).spawn();
    #[cfg(target_os = "linux")]
    let spawned = std::process::Command::new("xdg-open").arg(trimmed).spawn();
    spawned
        .map(|_| ())
        .map_err(|_| "Could not open link in default browser.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_apply_result(app: AppHandle, text: &str) -> Result<(), String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .write_text(text)
        .map_err(|_| "Failed to copy text to clipboard.".to_owned())?;
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.hide();
    }
    // On Windows and Linux X11, paste directly back into the previously focused app.
    // On Wayland, compositors block synthetic input so users paste with Ctrl+V.
    if can_send_synthetic_keys() {
        std::thread::spawn(|| {
            std::thread::sleep(std::time::Duration::from_millis(90));
            send_shortcut_combo('v');
        });
    }
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
async fn lektor_rewrite(
    app: AppHandle,
    state: State<'_, AppState>,
    input: RewriteInput,
    request_id: Option<u64>,
) -> Result<RewriteOutput, String> {
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let app_for_stream = app.clone();
    let req_id = request_id.unwrap_or(0);
    run_rewrite_streaming(&snapshot, &input, move |chunk| {
        if let Some(win) = app_for_stream.get_webview_window("main") {
            let _ = win.emit(
                "lektor:stream_delta",
                StreamDeltaPayload {
                    request_id: req_id,
                    chunk,
                },
            );
        }
    })
    .await
}

#[tauri::command]
async fn lektor_detect_local_ai() -> Vec<DiscoveredLocalRuntime> {
    detect_local_ai().await
}

#[tauri::command]
fn lektor_get_locale(code: &str) -> Result<serde_json::Value, String> {
    let raw = if code.eq_ignore_ascii_case("de") {
        LOCALE_DE_JSON
    } else {
        LOCALE_EN_JSON
    };
    serde_json::from_str(raw).map_err(|_| "Invalid embedded locale catalog.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
async fn lektor_test_provider(
    state: State<'_, AppState>,
    engine: String,
    draft_url: Option<String>,
    draft_key: Option<String>,
) -> Result<String, String> {
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    test_provider_connection(
        &snapshot,
        &engine,
        draft_url.as_deref(),
        draft_key.as_deref(),
    )
    .await
}

#[tauri::command]
async fn lektor_check_updates() -> Result<UpdateCheckOutput, String> {
    let current = env!("CARGO_PKG_VERSION");
    let release = check_latest_release().await?;
    let update_available = release
        .as_ref()
        .is_some_and(|r| is_newer_version(&r.version, current));
    Ok(UpdateCheckOutput {
        current_version: current,
        update_available,
        release,
    })
}

fn send_shortcut_combo(ch: char) {
    use enigo::{Direction, Enigo, Key, Keyboard as _, Settings};
    let Ok(mut enigo) = Enigo::new(&Settings::default()) else {
        return;
    };
    // Ensure modifiers from Ctrl+Alt+L/R/T (including German AltGr) are released before Ctrl+C / Ctrl+V
    let _ = enigo.key(Key::Alt, Direction::Release);
    let _ = enigo.key(Key::Control, Direction::Release);
    std::thread::sleep(std::time::Duration::from_millis(25));
    let _ = enigo.key(Key::Control, Direction::Press);
    let _ = enigo.key(Key::Unicode(ch), Direction::Click);
    let _ = enigo.key(Key::Control, Direction::Release);
}

fn read_clipboard_snapshot(app: &AppHandle) -> Option<String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .read_text()
        .ok()
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty() && s.chars().count() <= lektor_core::MAX_AI_INPUT_CHARS)
}

fn summon_main_window(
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

    let should_capture = capture_selection && !focused && can_send_synthetic_keys();

    if should_capture {
        let app_clone = app.clone();
        std::thread::spawn(move || {
            // Brief pause lets user's Ctrl+Alt+L/R/T keystroke settle before synthetic Ctrl+C
            std::thread::sleep(std::time::Duration::from_millis(75));
            send_shortcut_combo('c');
            std::thread::sleep(std::time::Duration::from_millis(95));
            present_and_emit_summon(&app_clone, pillar, auto_run);
        });
    } else {
        present_and_emit_summon(app, pillar, auto_run);
    }
}

fn present_and_emit_summon(app: &AppHandle, pillar: Option<&'static str>, auto_run: bool) {
    if let Some(win) = app.get_webview_window("main") {
        let state = app.state::<AppState>();
        state
            .last_summon_ms
            .store(now_epoch_ms(), Ordering::Relaxed);
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
        let clipboard_text = read_clipboard_snapshot(app);
        let _ = win.emit(
            "lektor:summon",
            SummonPayload {
                pillar: pillar.unwrap_or("fix"),
                auto_run,
                clipboard_text,
            },
        );
    }
}

fn setup_tray_and_shortcuts(app: &tauri::App) -> Result<(), tauri::Error> {
    let open_item = MenuItem::with_id(app, "open", "Open Lektor", true, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, "quit", "Quit Lektor", true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&open_item, &quit_item])?;

    if let Some(icon) = app.default_window_icon().cloned() {
        let _ = TrayIconBuilder::new()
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
            .build(app);
    }

    #[cfg(desktop)]
    {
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
        for (shortcut, pillar, auto_run) in bindings {
            let handle = app.handle().clone();
            let _ = app
                .global_shortcut()
                .on_shortcut(shortcut, move |_, _, ev| {
                    if ev.state == ShortcutState::Pressed {
                        summon_main_window(&handle, pillar, auto_run, true);
                    }
                });
        }
    }
    Ok(())
}

/// Boots the hardened Tauri v2 desktop runtime.
pub fn run() -> Result<(), tauri::Error> {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            summon_main_window(app, None, false, false);
        }))
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .setup(|app| {
            let config_dir = app
                .path()
                .app_config_dir()
                .unwrap_or_else(|_| PathBuf::from("."));
            let config_path = config_dir.join("settings.json");
            let loaded = load_settings(&config_path);
            let initial_pinned = loaded.is_pinned;
            let mut initial_secrets = HashMap::new();
            for slot in SecretSlot::all() {
                initial_secrets.insert(slot.id().to_owned(), has_secret(slot));
            }

            app.manage(AppState {
                settings: Mutex::new(loaded),
                gateway_providers: Mutex::new(Vec::new()),
                secret_presence: Mutex::new(initial_secrets),
                config_path,
                is_pinned: AtomicBool::new(initial_pinned),
                is_modal_open: AtomicBool::new(false),
                last_summon_ms: AtomicU64::new(0),
            });

            setup_tray_and_shortcuts(app)?;

            if let Some(win) = app.get_webview_window("main") {
                let _ = win.set_always_on_top(initial_pinned);
                let _ = win.show();
                let _ = win.set_focus();
            }

            Ok(())
        })
        .on_window_event(|window, event| match event {
            tauri::WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                let _ = window.hide();
            }
            tauri::WindowEvent::Focused(false) => {
                let state = window.state::<AppState>();
                let since_summon =
                    now_epoch_ms().saturating_sub(state.last_summon_ms.load(Ordering::Relaxed));
                if !state.is_pinned.load(Ordering::Relaxed)
                    && !state.is_modal_open.load(Ordering::Relaxed)
                    && since_summon > 600
                {
                    let _ = window.hide();
                }
            }
            _ => {}
        })
        .invoke_handler(tauri::generate_handler![
            lektor_platform_info,
            lektor_list_languages,
            lektor_fetch_gateway_providers,
            lektor_list_available_engines,
            lektor_get_locale,
            lektor_check_local,
            lektor_get_settings,
            lektor_save_settings,
            lektor_save_secret,
            lektor_test_provider,
            lektor_resize_window,
            lektor_set_pinned,
            lektor_set_modal_open,
            lektor_quit,
            lektor_read_clipboard,
            lektor_write_clipboard,
            lektor_open_external_url,
            lektor_apply_result,
            lektor_rewrite,
            lektor_detect_local_ai,
            lektor_check_updates,
        ])
        .run(tauri::generate_context!())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gateway_provider_label_always_includes_distinct_model_name() {
        let p1 = GatewayProviderInfo {
            id: "self-hosted".to_owned(),
            label: "Self-Hosted AI".to_owned(),
            model: "qwen3:4b-instruct".to_owned(),
            is_default: true,
            translate_only: false,
        };
        assert_eq!(
            format_gateway_provider_label(&p1),
            "Self-Hosted AI (qwen3:4b-instruct)"
        );

        let p2 = GatewayProviderInfo {
            id: "deepl".to_owned(),
            label: "DeepL API".to_owned(),
            model: String::new(),
            is_default: false,
            translate_only: true,
        };
        assert_eq!(format_gateway_provider_label(&p2), "DeepL API");
    }
}
