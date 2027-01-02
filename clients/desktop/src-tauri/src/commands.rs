//! Tauri IPC command handlers invoked by the pure-DOM `WebView` (`clients/desktop/ui/`).

use crate::client::{
    check_latest_release, check_ollama_status, detect_local_ai, fetch_gateway_providers,
    pull_ollama_model, run_rewrite_streaming, test_provider_connection, DiscoveredLocalRuntime,
    GatewayProviderInfo, OllamaStatus, ProviderTestOutput, RewriteInput, RewriteOutput,
};
use crate::platform::{
    apply_launch_at_login, are_gnome_shortcuts_installed, can_configure_gnome_shortcuts,
    can_send_synthetic_keys, configure_gnome_shortcuts, is_wayland_session, resolve_cli_command,
    send_shortcut_combo,
};
use crate::secrets::{save_secret, SecretSlot};
use crate::settings::{save_settings, DesktopSettings, SettingsSnapshot};
use crate::window::{monitor_adaptive_metrics, SummonPayload};
use crate::AppState;
use lektor_core::{
    apply_all_auto_fixes, check_local, is_newer_version, supported_languages, LanguageCode,
    LanguageMeta, LocalHint, ReleaseInfo,
};
use serde::Serialize;
use std::sync::atomic::Ordering;
use tauri::{AppHandle, Emitter, Manager, State};

include!(concat!(env!("OUT_DIR"), "/embedded_locales.rs"));

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct LocalePackMeta {
    pub code: String,
    pub label: String,
}

fn normalize_locale_code(raw: &str) -> String {
    raw.trim()
        .to_ascii_lowercase()
        .split(['-', '_'])
        .next()
        .unwrap_or("en")
        .to_owned()
}

fn lookup_embedded_locale(code: &str) -> &'static str {
    let primary = normalize_locale_code(code);
    if let Some((_, raw)) = EMBEDDED_LOCALES
        .iter()
        .find(|(c, _)| c.eq_ignore_ascii_case(&primary))
    {
        return raw;
    }
    EMBEDDED_LOCALES
        .iter()
        .find(|(c, _)| *c == "en")
        .map_or("{}", |(_, raw)| *raw)
}

fn available_locales() -> Vec<LocalePackMeta> {
    EMBEDDED_LOCALES
        .iter()
        .map(|(code, raw)| {
            let label = serde_json::from_str::<serde_json::Value>(raw)
                .ok()
                .and_then(|v| {
                    v.get("_meta")
                        .and_then(|m| {
                            m.get("nativeName")
                                .or_else(|| m.get("name"))
                                .or_else(|| m.get("language"))
                        })
                        .and_then(serde_json::Value::as_str)
                        .map(str::to_owned)
                })
                .filter(|s| !s.trim().is_empty())
                .unwrap_or_else(|| code.to_ascii_uppercase());
            LocalePackMeta {
                code: (*code).to_owned(),
                label,
            }
        })
        .collect()
}

#[derive(Debug, Clone, Serialize)]
struct StreamDeltaPayload<'a> {
    request_id: u64,
    chunk: &'a str,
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
#[allow(clippy::struct_excessive_bools)]
pub struct PlatformInfo {
    pub os: &'static str,
    pub is_wayland: bool,
    pub version: &'static str,
    pub shortcut_prefix: &'static str,
    pub shortcuts_registered: bool,
    pub can_setup_gnome_shortcuts: bool,
    pub gnome_shortcuts_installed: bool,
    pub ocr_available: bool,
    pub cli_command: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct UpdateCheckOutput {
    pub current_version: &'static str,
    pub update_available: bool,
    pub release: Option<ReleaseInfo>,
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

fn fmt_model_label(name: &str, model: &str, fallback: &str) -> String {
    let m = model.trim();
    let chosen = if m.is_empty() { fallback } else { m };
    if chosen.is_empty() {
        name.to_owned()
    } else {
        format!("{name} ({chosen})")
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_platform_info(
    state: State<'_, AppState>,
) -> Result<PlatformInfo, String> {
    let shortcut_prefix = if cfg!(target_os = "linux") {
        "Alt+Shift"
    } else {
        "Ctrl+Alt"
    };
    let can_gnome = can_configure_gnome_shortcuts();
    let gnome_installed = are_gnome_shortcuts_installed();
    let ocr_available = tokio::task::spawn_blocking(crate::platform::is_ocr_available)
        .await
        .unwrap_or(false);
    Ok(PlatformInfo {
        os: std::env::consts::OS,
        is_wayland: is_wayland_session(),
        version: env!("CARGO_PKG_VERSION"),
        shortcut_prefix,
        shortcuts_registered: state.shortcuts_registered.load(Ordering::Relaxed) || gnome_installed,
        can_setup_gnome_shortcuts: can_gnome,
        gnome_shortcuts_installed: gnome_installed,
        ocr_available,
        cli_command: resolve_cli_command(),
    })
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_configure_gnome_shortcuts(
    state: State<'_, AppState>,
    enable: bool,
) -> Result<bool, String> {
    let active = configure_gnome_shortcuts(enable)?;
    state.shortcuts_registered.store(active, Ordering::Relaxed);
    Ok(active)
}

#[tauri::command]
pub(crate) fn lektor_list_languages() -> &'static [LanguageMeta] {
    supported_languages()
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_check_local(
    state: State<'_, AppState>,
    text: String,
    language: LanguageCode,
    include_fixed: Option<bool>,
) -> Result<LocalCheckOutput, String> {
    let terms = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .protected_terms
        .clone();
    let want_fixed = include_fixed.unwrap_or(true);
    tokio::task::spawn_blocking(move || {
        let hints = check_local(&text, language, &terms);
        let fixed_text = if want_fixed {
            apply_all_auto_fixes(&text, &hints)
        } else {
            String::new()
        };
        LocalCheckOutput { hints, fixed_text }
    })
    .await
    .map_err(|_| "Local check task failed.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_get_settings(state: State<'_, AppState>) -> Result<SettingsSnapshot, String> {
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
pub(crate) fn lektor_take_initial_summon(state: State<'_, AppState>) -> Option<SummonPayload> {
    state.initial_summon.lock().ok().and_then(|mut g| g.take())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_save_settings(
    app: AppHandle,
    state: State<'_, AppState>,
    next_settings: DesktopSettings,
) -> Result<DesktopSettings, String> {
    let clean = next_settings.sanitized();
    let prev_launch_at_login = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .launch_at_login;
    if clean.launch_at_login != prev_launch_at_login {
        apply_launch_at_login(clean.launch_at_login)?;
    }
    save_settings(&state.config_path, &clean)?;
    state.is_pinned.store(clean.is_pinned, Ordering::Relaxed);
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.set_always_on_top(clean.is_pinned);
    }
    let mut guard = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?;
    *guard = clean.clone();
    Ok(clean)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_save_secret(
    state: State<'_, AppState>,
    slot: String,
    value: String,
) -> Result<bool, String> {
    let parsed =
        SecretSlot::from_str_id(&slot).ok_or_else(|| "Unsupported secret slot.".to_owned())?;
    let val_owned = zeroize::Zeroizing::new(value);
    let present = !val_owned.trim().is_empty();
    tokio::task::spawn_blocking(move || save_secret(parsed, val_owned.as_str()))
        .await
        .map_err(|_| "Secret vault task failed.".to_owned())??;
    if let Ok(mut guard) = state.secret_presence.lock() {
        guard.insert(parsed.id().to_owned(), present);
    }
    Ok(present)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_fetch_gateway_providers(
    state: State<'_, AppState>,
    draft_url: Option<String>,
    draft_key: Option<String>,
) -> Result<Vec<GatewayProviderInfo>, String> {
    let is_draft = draft_url.is_some() || draft_key.is_some();
    let draft_key_zero = draft_key.map(zeroize::Zeroizing::new);
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    let list = fetch_gateway_providers(
        &snapshot,
        draft_url.as_deref(),
        draft_key_zero.as_deref().map(String::as_str),
    )
    .await?;
    if !is_draft {
        if let Ok(mut guard) = state.gateway_providers.lock() {
            guard.clone_from(&list);
        }
    }
    Ok(list)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_list_available_engines(
    state: State<'_, AppState>,
) -> Result<Vec<EngineOption>, String> {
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
            label: fmt_model_label("Gemini", &s.gemini_model, "gemini-flash-lite-latest"),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::Claude) {
        list.push(EngineOption {
            id: "claude".to_owned(),
            label: fmt_model_label("Claude", &s.claude_model, "claude-3-5-haiku-latest"),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::OpenAI) {
        list.push(EngineOption {
            id: "openai".to_owned(),
            label: fmt_model_label("OpenAI", &s.openai_model, "gpt-4o-mini"),
            translate_only: false,
        });
    }
    if key_present(SecretSlot::Mistral) {
        list.push(EngineOption {
            id: "mistral".to_owned(),
            label: fmt_model_label("Mistral", &s.mistral_model, "mistral-small-latest"),
            translate_only: false,
        });
    }
    if !s.custom_base_url.trim().is_empty() {
        list.push(EngineOption {
            id: "custom".to_owned(),
            label: fmt_model_label("Custom API", &s.custom_model, ""),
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
pub(crate) fn lektor_resize_window(app: AppHandle, height: f64) {
    if !height.is_finite() {
        return;
    }
    if let Some(win) = app.get_webview_window("main") {
        let (adaptive_w, max_h) = monitor_adaptive_metrics(&win);
        let clamped_h = height.clamp(270.0, max_h);
        let state = app.state::<AppState>();
        let prev_auto_w = f64::from_bits(state.last_auto_width.load(Ordering::Relaxed));
        let (current_w, current_h) = win.inner_size().ok().zip(win.scale_factor().ok()).map_or(
            (adaptive_w, clamped_h),
            |(sz, scale)| {
                (
                    (f64::from(sz.width) / scale).clamp(520.0, 960.0),
                    f64::from(sz.height) / scale,
                )
            },
        );
        // Adopt the active monitor's adaptive width unless the user manually dragged the window
        // to a custom width different from the previous automatic width.
        let target_w = if (current_w - prev_auto_w).abs() <= 4.0 {
            state
                .last_auto_width
                .store(adaptive_w.to_bits(), Ordering::Relaxed);
            adaptive_w
        } else {
            current_w
        };
        // On Linux GTK3/Wayland, WebKitGTK can hold onto its previous expanded height;
        // briefly applying a max_size hint forces Mutter to commit the shrink configure cycle,
        // then releases max_size ~65 ms later (guarded by a generation counter).
        // When NOT shrinking, always clear max_size BEFORE set_size so rapid tab switches
        // never leave the GTK window permanently clamped to an earlier shorter tab height.
        #[cfg(target_os = "linux")]
        let shrinking = clamped_h + 4.0 < current_h;
        #[cfg(target_os = "linux")]
        let resize_gen = state.resize_gen.fetch_add(1, Ordering::Relaxed) + 1;
        #[cfg(target_os = "linux")]
        if shrinking {
            let _ = win.set_max_size(Some(tauri::LogicalSize::new(960.0, clamped_h)));
        } else {
            let _ = win.set_max_size(None::<tauri::LogicalSize<f64>>);
        }
        #[cfg(not(target_os = "linux"))]
        let _ = current_h;
        let _ = win.set_size(tauri::LogicalSize::new(target_w, clamped_h));
        #[cfg(target_os = "linux")]
        if shrinking {
            let app_release = app.clone();
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(65)).await;
                let state = app_release.state::<AppState>();
                if state.resize_gen.load(Ordering::Relaxed) == resize_gen {
                    if let Some(w) = app_release.get_webview_window("main") {
                        let _ = w.set_max_size(None::<tauri::LogicalSize<f64>>);
                    }
                }
            });
        }
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_set_pinned(app: AppHandle, state: State<'_, AppState>, pinned: bool) -> bool {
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
pub(crate) fn lektor_set_modal_open(state: State<'_, AppState>, open: bool) {
    state.is_modal_open.store(open, Ordering::Relaxed);
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_quit(app: AppHandle) {
    app.exit(0);
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_read_clipboard(app: AppHandle) -> Result<String, String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .read_text()
        .map_err(|_| "Clipboard is empty or contains non-text data.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_has_clipboard_image(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<Option<String>, String> {
    let enabled = state
        .settings
        .lock()
        .map_or(true, |s| s.clipboard_ocr_enabled);
    if !enabled {
        return Ok(None);
    }
    let fp =
        tokio::task::spawn_blocking(move || crate::platform::clipboard_image_fingerprint(&app))
            .await
            .unwrap_or(None);
    Ok(fp)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_extract_clipboard_text(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<String, String> {
    let (enabled, preferred_languages) = state.settings.lock().map_or_else(
        |_| (true, vec!["en".to_owned(), "de".to_owned()]),
        |s| {
            (
                s.clipboard_ocr_enabled,
                vec![
                    format!("{:?}", s.primary_language).to_ascii_lowercase(),
                    format!("{:?}", s.secondary_language).to_ascii_lowercase(),
                ],
            )
        },
    );
    if !enabled {
        return Err("OCR_NO_IMAGE".to_owned());
    }
    tokio::task::spawn_blocking(move || {
        crate::platform::extract_clipboard_text(&app, &preferred_languages)
    })
    .await
    .map_err(|_| "OCR_NO_TEXT".to_owned())?
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_write_clipboard(app: AppHandle, text: &str) -> Result<(), String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    app.clipboard()
        .write_text(text)
        .map_err(|_| "Failed to copy text to clipboard.".to_owned())
}

#[tauri::command]
pub(crate) fn lektor_open_external_url(url: &str) -> Result<(), String> {
    // Strict allowlist of official Lektor URLs only (zero arbitrary shell/URL execution)
    const ALLOWED_URLS: &[&str] = &[
        "https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo",
        "https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm",
        "https://addons.mozilla.org/en-US/firefox/addon/lektor/",
        "https://github.com/Bostame/lektor/releases/latest",
        "https://bostame.github.io/lektor/",
        "https://ollama.com/download",
        "https://lmstudio.ai",
    ];
    let trimmed = url.trim();
    if !ALLOWED_URLS.contains(&trimmed) {
        return Err("URL is not in the Lektor allowlist.".to_owned());
    }
    #[cfg(target_os = "windows")]
    let spawned = {
        use std::os::windows::process::CommandExt as _;
        let cmd_exe = crate::platform::resolve_windows_system_exe("cmd.exe");
        std::process::Command::new(cmd_exe)
            .args(["/C", "start", "", trimmed])
            .creation_flags(0x0800_0000)
            .spawn()
    };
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
pub(crate) fn lektor_apply_result(app: AppHandle, text: &str) -> Result<(), String> {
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
pub(crate) fn lektor_cancel_rewrite(state: State<'_, AppState>, request_id: Option<u64>) {
    if let Ok(mut guard) = state.active_rewrite_abort.lock() {
        let should_abort = match (request_id, guard.as_ref()) {
            (Some(expected), Some((active_id, _))) => expected == *active_id,
            (None, Some(_)) => true,
            _ => false,
        };
        if should_abort {
            if let Some((_, handle)) = guard.take() {
                handle.abort();
            }
        }
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_rewrite(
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
    let task = tokio::spawn(async move {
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
    });
    if let Ok(mut guard) = state.active_rewrite_abort.lock() {
        if let Some((_, prev)) = guard.replace((req_id, task.abort_handle())) {
            prev.abort();
        }
    }
    let result = match task.await {
        Ok(res) => res,
        Err(join_err) if join_err.is_cancelled() => Err("Cancelled.".to_owned()),
        Err(_) => Err("Rewrite worker failed unexpectedly.".to_owned()),
    };
    if let Ok(mut guard) = state.active_rewrite_abort.lock() {
        if guard
            .as_ref()
            .is_some_and(|(active_id, _)| *active_id == req_id)
        {
            *guard = None;
        }
    }
    result
}

#[tauri::command]
pub(crate) async fn lektor_detect_local_ai() -> Vec<DiscoveredLocalRuntime> {
    detect_local_ai().await
}

#[tauri::command]
pub(crate) async fn lektor_ollama_status() -> OllamaStatus {
    check_ollama_status().await
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) fn lektor_cancel_ollama_pull(state: State<'_, AppState>) {
    if let Ok(mut guard) = state.active_pull_abort.lock() {
        if let Some((_, handle)) = guard.take() {
            handle.abort();
        }
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_pull_ollama_model(
    app: AppHandle,
    state: State<'_, AppState>,
    model: String,
) -> Result<String, String> {
    let pull_id = state.next_pull_id.fetch_add(1, Ordering::Relaxed);
    let app_clone = app.clone();
    let task = tokio::spawn(async move {
        pull_ollama_model(&model, move |progress| {
            let _ = app_clone.emit("lektor://ollama-pull-progress", progress);
        })
        .await
    });
    if let Ok(mut guard) = state.active_pull_abort.lock() {
        if let Some((_, prev)) = guard.replace((pull_id, task.abort_handle())) {
            prev.abort();
        }
    }
    let result = match task.await {
        Ok(res) => res,
        Err(join_err) if join_err.is_cancelled() => Err("Cancelled.".to_owned()),
        Err(_) => Err("Ollama model download failed unexpectedly.".to_owned()),
    };
    if let Ok(mut guard) = state.active_pull_abort.lock() {
        if guard
            .as_ref()
            .is_some_and(|(active_id, _)| *active_id == pull_id)
        {
            *guard = None;
        }
    }
    result
}

#[tauri::command]
pub(crate) fn lektor_list_locales() -> Vec<LocalePackMeta> {
    available_locales()
}

#[tauri::command]
pub(crate) fn lektor_get_locale(code: &str) -> Result<serde_json::Value, String> {
    let raw = lookup_embedded_locale(code);
    serde_json::from_str(raw).map_err(|_| "Invalid embedded locale catalog.".to_owned())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
pub(crate) async fn lektor_test_provider(
    state: State<'_, AppState>,
    engine: String,
    draft_url: Option<String>,
    draft_key: Option<String>,
) -> Result<ProviderTestOutput, String> {
    let draft_key_zero = draft_key.map(zeroize::Zeroizing::new);
    let snapshot = state
        .settings
        .lock()
        .map_err(|_| "Settings lock poisoned.".to_owned())?
        .clone();
    test_provider_connection(
        &snapshot,
        &engine,
        draft_url.as_deref(),
        draft_key_zero.as_deref().map(String::as_str),
    )
    .await
}

#[tauri::command]
pub(crate) async fn lektor_check_updates() -> Result<UpdateCheckOutput, String> {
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

    #[test]
    fn scalable_locale_loader_resolves_bcp47_and_falls_back_to_english() {
        let locales = available_locales();
        assert!(locales
            .iter()
            .any(|l| l.code == "en" && l.label == "English"));
        assert!(locales
            .iter()
            .any(|l| l.code == "de" && l.label == "Deutsch"));

        let de = lookup_embedded_locale("de-AT");
        assert!(de.contains("Prüfen"));

        let fallback = lookup_embedded_locale("xx-UNKNOWN");
        assert!(fallback.contains("\"tab.fix\": \"Fix\""));
    }
}
