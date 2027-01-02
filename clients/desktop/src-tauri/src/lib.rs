#![forbid(unsafe_code)]

//! Hardened Tauri v2 backend for the Lektor Windows & Linux desktop app.

pub mod client;
mod commands;
mod platform;
pub mod secrets;
pub mod settings;
mod window;

pub use commands::{
    EngineOption, LocalCheckOutput, LocalePackMeta, PlatformInfo, UpdateCheckOutput,
};

use client::GatewayProviderInfo;
use platform::{is_wayland_session, parse_summon_args, setup_tray_and_shortcuts};
use secrets::{has_secret, SecretSlot};
use settings::{load_settings, DesktopSettings};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Mutex;
use tauri::{Emitter, Manager};
use window::{
    monitor_adaptive_metrics, now_epoch_ms, read_clipboard_snapshot, summon_main_window,
    SummonPayload,
};

pub(crate) struct AppState {
    pub(crate) settings: Mutex<DesktopSettings>,
    pub(crate) gateway_providers: Mutex<Vec<GatewayProviderInfo>>,
    pub(crate) secret_presence: Mutex<HashMap<String, bool>>,
    pub(crate) initial_summon: Mutex<Option<SummonPayload>>,
    pub(crate) pending_wayland_summon: Mutex<Option<(SummonPayload, u64)>>,
    pub(crate) active_rewrite_abort: Mutex<Option<(u64, tokio::task::AbortHandle)>>,
    pub(crate) active_pull_abort: Mutex<Option<(u64, tokio::task::AbortHandle)>>,
    pub(crate) next_pull_id: AtomicU64,
    pub(crate) config_path: PathBuf,
    pub(crate) is_pinned: AtomicBool,
    pub(crate) is_modal_open: AtomicBool,
    pub(crate) has_tray: AtomicBool,
    pub(crate) shortcuts_registered: AtomicBool,
    pub(crate) last_summon_ms: AtomicU64,
    pub(crate) last_auto_width: AtomicU64,
    #[cfg(target_os = "linux")]
    pub(crate) resize_gen: AtomicU64,
}

/// Boots the hardened Tauri v2 desktop runtime.
#[allow(clippy::too_many_lines)]
pub fn run() -> Result<(), tauri::Error> {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, args, _cwd| {
            if let Some((pillar, auto_run)) = parse_summon_args(&args) {
                summon_main_window(app, pillar, auto_run, true);
            } else {
                summon_main_window(app, None, false, false);
            }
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
            let initial_onboarded = loaded.onboarding_completed;
            let initial_ocr_enabled = loaded.clipboard_ocr_enabled;
            let startup_args: Vec<String> = std::env::args().collect();
            let launched_autostart = startup_args.iter().any(|a| a == "--autostart");
            let startup_summon = parse_summon_args(&startup_args);
            let boot_clip = read_clipboard_snapshot(app.handle());
            let mut pending_boot_wayland = None;
            let initial_summon = startup_summon.map(|(pillar, auto_run)| {
                let pillar = pillar.or(Some("fix"));
                if is_wayland_session() && boot_clip.is_none() {
                    pending_boot_wayland = Some((
                        SummonPayload {
                            pillar,
                            auto_run,
                            clipboard_text: None,
                        },
                        now_epoch_ms(),
                    ));
                    SummonPayload {
                        pillar,
                        auto_run: false,
                        clipboard_text: None,
                    }
                } else {
                    SummonPayload {
                        pillar,
                        auto_run,
                        clipboard_text: boot_clip.clone(),
                    }
                }
            });

            app.manage(AppState {
                settings: Mutex::new(loaded),
                gateway_providers: Mutex::new(Vec::new()),
                secret_presence: Mutex::new(HashMap::new()),
                initial_summon: Mutex::new(initial_summon),
                pending_wayland_summon: Mutex::new(pending_boot_wayland),
                active_rewrite_abort: Mutex::new(None),
                active_pull_abort: Mutex::new(None),
                next_pull_id: AtomicU64::new(1),
                config_path,
                is_pinned: AtomicBool::new(initial_pinned),
                is_modal_open: AtomicBool::new(false),
                has_tray: AtomicBool::new(false),
                shortcuts_registered: AtomicBool::new(false),
                last_summon_ms: AtomicU64::new(now_epoch_ms()),
                last_auto_width: AtomicU64::new(604.0_f64.to_bits()),
                #[cfg(target_os = "linux")]
                resize_gen: AtomicU64::new(0),
            });

            let (tray_ok, shortcuts_ok) = setup_tray_and_shortcuts(app)?;
            {
                let state = app.state::<AppState>();
                state.has_tray.store(tray_ok, Ordering::Relaxed);
                state
                    .shortcuts_registered
                    .store(shortcuts_ok, Ordering::Relaxed);
            }

            // Populate OS keyring presence off the GUI thread so Linux Secret Service
            // never blocks window startup.
            let handle_for_secrets = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                let map = tokio::task::spawn_blocking(|| {
                    let mut m = HashMap::new();
                    for slot in SecretSlot::all() {
                        m.insert(slot.id().to_owned(), has_secret(slot));
                    }
                    m
                })
                .await
                .unwrap_or_default();
                let state = handle_for_secrets.state::<AppState>();
                if let Ok(mut guard) = state.secret_presence.lock() {
                    *guard = map;
                }
                if let Some(win) = handle_for_secrets.get_webview_window("main") {
                    let _ = win.emit("lektor:secrets_ready", ());
                }
                // Pre-warm offline Harper FST dictionary & regexes (and OS OCR availability when enabled)
                // off the GUI thread.
                let _ = tokio::task::spawn_blocking(move || {
                    let _ = lektor_core::check_local("warmup", lektor_core::LanguageCode::En, &[]);
                    if initial_ocr_enabled {
                        let _ = crate::platform::is_ocr_available();
                    }
                })
                .await;
            });

            let start_hidden =
                launched_autostart && startup_summon.is_none() && initial_onboarded && tray_ok;
            if let Some(win) = app.get_webview_window("main") {
                let (adaptive_w, _) = monitor_adaptive_metrics(&win);
                {
                    let state = app.state::<AppState>();
                    state
                        .last_auto_width
                        .store(adaptive_w.to_bits(), Ordering::Relaxed);
                }
                let _ = win.set_min_size(Some(tauri::LogicalSize::new(520.0, 270.0)));
                let _ = win.set_size(tauri::LogicalSize::new(adaptive_w, 420.0));
                let _ = win.center();
                let _ = win.set_always_on_top(initial_pinned);
                if !start_hidden {
                    let _ = win.show();
                    let _ = win.set_focus();
                }
            }

            Ok(())
        })
        .on_window_event(|window, event| match event {
            tauri::WindowEvent::CloseRequested { api, .. } => {
                let state = window.state::<AppState>();
                if state.has_tray.load(Ordering::Relaxed) {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
            tauri::WindowEvent::Focused(true) => {
                if is_wayland_session() {
                    let state = window.state::<AppState>();
                    let pending = state
                        .pending_wayland_summon
                        .lock()
                        .ok()
                        .and_then(|mut g| g.take());
                    if let Some((mut payload, ts)) = pending {
                        if now_epoch_ms().saturating_sub(ts) <= 3500 {
                            payload.clipboard_text = read_clipboard_snapshot(window.app_handle());
                            let _ = window.emit("lektor:summon", payload);
                        }
                    }
                }
            }
            tauri::WindowEvent::Focused(false) => {
                let state = window.state::<AppState>();
                let since_summon =
                    now_epoch_ms().saturating_sub(state.last_summon_ms.load(Ordering::Relaxed));
                let grace_ms = if is_wayland_session() { 1200 } else { 600 };
                if !state.is_pinned.load(Ordering::Relaxed)
                    && !state.is_modal_open.load(Ordering::Relaxed)
                    && since_summon > grace_ms
                {
                    let _ = window.hide();
                }
            }
            _ => {}
        })
        .invoke_handler(tauri::generate_handler![
            commands::lektor_platform_info,
            commands::lektor_configure_gnome_shortcuts,
            commands::lektor_list_languages,
            commands::lektor_fetch_gateway_providers,
            commands::lektor_list_available_engines,
            commands::lektor_list_locales,
            commands::lektor_get_locale,
            commands::lektor_check_local,
            commands::lektor_get_settings,
            commands::lektor_save_settings,
            commands::lektor_take_initial_summon,
            commands::lektor_save_secret,
            commands::lektor_test_provider,
            commands::lektor_resize_window,
            commands::lektor_set_pinned,
            commands::lektor_set_modal_open,
            commands::lektor_quit,
            commands::lektor_read_clipboard,
            commands::lektor_has_clipboard_image,
            commands::lektor_extract_clipboard_text,
            commands::lektor_write_clipboard,
            commands::lektor_open_external_url,
            commands::lektor_apply_result,
            commands::lektor_cancel_rewrite,
            commands::lektor_rewrite,
            commands::lektor_detect_local_ai,
            commands::lektor_ollama_status,
            commands::lektor_pull_ollama_model,
            commands::lektor_cancel_ollama_pull,
            commands::lektor_check_updates,
        ])
        .run(tauri::generate_context!())
}
