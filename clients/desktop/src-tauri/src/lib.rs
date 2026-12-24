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
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager, State};

const LOCALE_EN_JSON: &str = include_str!("../../../../locales/en.json");
const LOCALE_DE_JSON: &str = include_str!("../../../../locales/de.json");

struct AppState {
    settings: Mutex<DesktopSettings>,
    gateway_providers: Mutex<Vec<GatewayProviderInfo>>,
    config_path: PathBuf,
    is_pinned: AtomicBool,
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
}

#[derive(Debug, Clone, Serialize)]
pub struct UpdateCheckOutput {
    pub current_version: &'static str,
    pub update_available: bool,
    pub release: Option<ReleaseInfo>,
}

#[tauri::command]
fn lektor_platform_info() -> PlatformInfo {
    let is_wayland =
        std::env::var("XDG_SESSION_TYPE").is_ok_and(|v| v.eq_ignore_ascii_case("wayland"));
    PlatformInfo {
        os: std::env::consts::OS,
        is_wayland,
        version: env!("CARGO_PKG_VERSION"),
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
    let mut has_keys = HashMap::new();
    for slot in SecretSlot::all() {
        has_keys.insert(slot.id().to_owned(), has_secret(slot));
    }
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
fn lektor_save_secret(slot: &str, value: &str) -> Result<bool, String> {
    let parsed =
        SecretSlot::from_str_id(slot).ok_or_else(|| "Unsupported secret slot.".to_owned())?;
    save_secret(parsed, value)?;
    Ok(has_secret(parsed))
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
            for p in gw_providers {
                let display = if p.label.trim().is_empty() {
                    if p.model.trim().is_empty() {
                        p.id.clone()
                    } else {
                        format!("{} ({})", p.id, p.model.trim())
                    }
                } else {
                    p.label.clone()
                };
                list.push(EngineOption {
                    id: format!("gateway:{}", p.id),
                    label: display,
                    translate_only: p.translate_only,
                });
            }
        }
    }
    if has_secret(SecretSlot::Gemini) {
        list.push(EngineOption {
            id: "gemini".to_owned(),
            label: format!("Gemini ({})", s.gemini_model.trim()),
            translate_only: false,
        });
    }
    if has_secret(SecretSlot::Claude) {
        list.push(EngineOption {
            id: "claude".to_owned(),
            label: format!("Claude ({})", s.claude_model.trim()),
            translate_only: false,
        });
    }
    if has_secret(SecretSlot::OpenAI) {
        list.push(EngineOption {
            id: "openai".to_owned(),
            label: format!("OpenAI ({})", s.openai_model.trim()),
            translate_only: false,
        });
    }
    if has_secret(SecretSlot::Mistral) {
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
    if has_secret(SecretSlot::DeepL) {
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
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.set_always_on_top(pinned);
    }
    pinned
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_quit(app: AppHandle) {
    app.exit(0);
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
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
async fn lektor_rewrite(
    app: AppHandle,
    state: State<'_, AppState>,
    input: RewriteInput,
) -> Result<RewriteOutput, String> {
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let app_for_stream = app.clone();
    run_rewrite_streaming(&snapshot, &input, move |chunk| {
        if let Some(win) = app_for_stream.get_webview_window("main") {
            let _ = win.emit("lektor:stream_delta", chunk);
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

fn summon_main_window(app: &AppHandle, pillar: Option<&str>) {
    if let Some(win) = app.get_webview_window("main") {
        if pillar.is_none() && win.is_visible().unwrap_or(false) {
            let _ = win.hide();
            return;
        }
        let _ = win.show();
        let _ = win.set_focus();
        if let Some(p) = pillar {
            let _ = win.emit("lektor:summon", p);
        }
    }
}

/// Boots the hardened Tauri v2 desktop runtime.
pub fn run() -> Result<(), tauri::Error> {
    tauri::Builder::default()
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .setup(|app| {
            let config_dir = app
                .path()
                .app_config_dir()
                .unwrap_or_else(|_| PathBuf::from("."));
            let config_path = config_dir.join("settings.json");
            let loaded = load_settings(&config_path);

            app.manage(AppState {
                settings: Mutex::new(loaded),
                gateway_providers: Mutex::new(Vec::new()),
                config_path,
                is_pinned: AtomicBool::new(true),
            });

            // Build system tray menu (Open / Quit)
            let open_item = MenuItem::with_id(app, "open", "Open Lektor", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "Quit Lektor", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open_item, &quit_item])?;

            if let Some(icon) = app.default_window_icon().cloned() {
                let _ = TrayIconBuilder::new()
                    .icon(icon)
                    .menu(&menu)
                    .tooltip("Lektor — Private Writing Assistant")
                    .on_menu_event(|app_handle, event| match event.id.as_ref() {
                        "open" => summon_main_window(app_handle, None),
                        "quit" => app_handle.exit(0),
                        _ => {}
                    })
                    .build(app);
            }

            // Register global shortcuts cleanly (non-fatal on Wayland compositors)
            #[cfg(desktop)]
            {
                use tauri_plugin_global_shortcut::GlobalShortcutExt as _;
                for (shortcut, pillar) in [
                    ("Ctrl+Alt+L", None),
                    ("Ctrl+Alt+R", Some("rewrite")),
                    ("Ctrl+Alt+T", Some("translate")),
                ] {
                    let handle = app.handle().clone();
                    let _ = app.global_shortcut().on_shortcut(shortcut, move |_, _, _| {
                        summon_main_window(&handle, pillar);
                    });
                }
            }

            // Show main window immediately on launch (opens centered Onboarding on first run)
            if let Some(win) = app.get_webview_window("main") {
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
                if !state.is_pinned.load(Ordering::Relaxed) {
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
            lektor_quit,
            lektor_apply_result,
            lektor_rewrite,
            lektor_detect_local_ai,
            lektor_check_updates,
        ])
        .run(tauri::generate_context!())
}
