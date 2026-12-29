#![forbid(unsafe_code)]

//! Hardened Tauri v2 backend for the Lektor Windows & Linux desktop app.

pub mod client;
pub mod secrets;
pub mod settings;

use client::{
    check_latest_release, detect_local_ai, fetch_gateway_providers, run_rewrite_streaming,
    test_provider_connection, DiscoveredLocalRuntime, GatewayProviderInfo, ProviderTestOutput,
    RewriteInput, RewriteOutput,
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
    initial_summon: Mutex<Option<SummonPayload>>,
    pending_wayland_summon: Mutex<Option<(SummonPayload, u64)>>,
    active_rewrite_abort: Mutex<Option<(u64, tokio::task::AbortHandle)>>,
    config_path: PathBuf,
    is_pinned: AtomicBool,
    is_modal_open: AtomicBool,
    has_tray: AtomicBool,
    shortcuts_registered: AtomicBool,
    last_summon_ms: AtomicU64,
    last_auto_width: AtomicU64,
    #[cfg(target_os = "linux")]
    resize_gen: AtomicU64,
}

#[derive(Debug, Clone, Serialize)]
struct SummonPayload {
    pillar: Option<&'static str>,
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

fn parse_summon_args(args: &[String]) -> Option<(Option<&'static str>, bool)> {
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

#[cfg(any(target_os = "linux", test))]
fn format_desktop_autostart_entry(exe_path: &str) -> String {
    let sanitized: String = exe_path
        .chars()
        .filter(|&c| c != '\r' && c != '\n')
        .collect();
    let escaped = sanitized
        .replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('$', "\\$")
        .replace('`', "\\`")
        .replace('%', "%%");
    format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Version=1.0\n\
         Name=Lektor\n\
         Comment=Private, local-first writing assistant\n\
         Exec=\"{escaped}\" --autostart\n\
         Icon=io.github.bostame.lektor\n\
         Terminal=false\n\
         Categories=Utility;Office;\n\
         X-GNOME-Autostart-enabled=true\n"
    )
}

#[cfg(target_os = "linux")]
fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
    use std::os::unix::fs::PermissionsExt as _;

    if std::env::var("FLATPAK_ID").is_ok_and(|v| !v.trim().is_empty()) {
        return Err(
            "In Flatpak, manage autostart from your desktop's Startup Applications settings."
                .to_owned(),
        );
    }

    let autostart_dir = std::env::var_os("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .ok_or_else(|| "Could not determine user config directory for autostart.".to_owned())?
        .join("autostart");
    let desktop_path = autostart_dir.join("io.github.bostame.lektor.desktop");

    if !enabled {
        return match std::fs::remove_file(&desktop_path) {
            Ok(()) => Ok(()),
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(_) => Err("Failed to remove Linux autostart entry.".to_owned()),
        };
    }

    let exe_path = std::env::var("APPIMAGE")
        .ok()
        .filter(|p| !p.trim().is_empty() && std::path::Path::new(p).is_file())
        .or_else(|| {
            std::env::current_exe()
                .ok()
                .and_then(|p| p.into_os_string().into_string().ok())
        })
        .ok_or_else(|| "Could not resolve Lektor executable path for autostart.".to_owned())?;

    std::fs::create_dir_all(&autostart_dir)
        .map_err(|_| "Failed to create XDG autostart directory.".to_owned())?;
    let entry = format_desktop_autostart_entry(&exe_path);
    std::fs::write(&desktop_path, entry)
        .map_err(|_| "Failed to write Linux autostart entry.".to_owned())?;
    let _ = std::fs::set_permissions(&desktop_path, std::fs::Permissions::from_mode(0o644));
    Ok(())
}

#[cfg(target_os = "windows")]
fn resolve_windows_system_exe(exe_name: &str) -> PathBuf {
    std::env::var_os("SystemRoot")
        .filter(|v| !v.is_empty())
        .map(|root| PathBuf::from(root).join("System32").join(exe_name))
        .filter(|p| p.is_file())
        .unwrap_or_else(|| PathBuf::from(exe_name))
}

#[cfg(target_os = "windows")]
fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
    use std::os::windows::process::CommandExt as _;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const RUN_KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
    let reg_exe = resolve_windows_system_exe("reg.exe");

    if !enabled {
        let _ = std::process::Command::new(&reg_exe)
            .args(["delete", RUN_KEY, "/v", "Lektor", "/f"])
            .creation_flags(CREATE_NO_WINDOW)
            .output();
        return Ok(());
    }

    let exe_path = std::env::current_exe()
        .map_err(|_| "Could not resolve Lektor executable path for startup.".to_owned())?;
    let value = format!("\"{}\" --autostart", exe_path.display());
    let out = std::process::Command::new(&reg_exe)
        .args([
            "add", RUN_KEY, "/v", "Lektor", "/t", "REG_SZ", "/d", &value, "/f",
        ])
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .map_err(|_| "Failed to update Windows startup registry entry.".to_owned())?;
    if out.status.success() {
        Ok(())
    } else {
        Err("Windows rejected the Launch at login registry update.".to_owned())
    }
}

#[cfg(not(any(target_os = "linux", target_os = "windows")))]
#[allow(clippy::unnecessary_wraps)]
fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
    let _ = enabled;
    Ok(())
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

fn resolve_cli_command() -> String {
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

#[cfg(target_os = "linux")]
const GNOME_MEDIA_KEYS_SCHEMA: &str = "org.gnome.settings-daemon.plugins.media-keys";
#[cfg(target_os = "linux")]
const GNOME_CUSTOM_KEYBINDING_SCHEMA: &str =
    "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding";
#[cfg(any(target_os = "linux", test))]
const GNOME_LEKTOR_SLOTS: [&str; 3] = [
    "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/lektor-fix/",
    "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/lektor-rewrite/",
    "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/lektor-translate/",
];

#[cfg(any(target_os = "linux", test))]
fn merge_gsettings_keybinding_list(current: &str, slots: &[&str], add: bool) -> String {
    let trimmed = current.trim();
    let mut items: Vec<String> = Vec::new();
    if let Some(inner) = trimmed.strip_prefix('[').and_then(|s| s.strip_suffix(']')) {
        for raw in inner.split(',') {
            let entry = raw.trim().trim_matches('\'').trim_matches('"').trim();
            if !entry.is_empty() && !items.iter().any(|existing| existing == entry) {
                items.push(entry.to_owned());
            }
        }
    }
    if add {
        for slot in slots {
            if !items.iter().any(|existing| existing == slot) {
                items.push((*slot).to_owned());
            }
        }
    } else {
        items.retain(|existing| !slots.iter().any(|slot| existing == slot));
    }
    if items.is_empty() {
        "@as []".to_owned()
    } else {
        let joined = items
            .iter()
            .map(|item| format!("'{item}'"))
            .collect::<Vec<_>>()
            .join(", ");
        format!("[{joined}]")
    }
}

#[cfg(target_os = "linux")]
fn is_gnome_desktop() -> bool {
    let cur = std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default();
    let sess = std::env::var("DESKTOP_SESSION").unwrap_or_default();
    let combined = format!("{cur}:{sess}").to_ascii_lowercase();
    combined.contains("gnome") || combined.contains("ubuntu")
}

#[cfg(target_os = "linux")]
fn can_configure_gnome_shortcuts() -> bool {
    is_wayland_session()
        && is_gnome_desktop()
        && std::env::var("FLATPAK_ID").is_err()
        && std::process::Command::new("gsettings")
            .arg("--version")
            .output()
            .is_ok_and(|o| o.status.success())
}

#[cfg(target_os = "linux")]
fn are_gnome_shortcuts_installed() -> bool {
    if !can_configure_gnome_shortcuts() {
        return false;
    }
    std::process::Command::new("gsettings")
        .args(["get", GNOME_MEDIA_KEYS_SCHEMA, "custom-keybindings"])
        .output()
        .ok()
        .filter(|o| o.status.success())
        .is_some_and(|o| {
            let txt = String::from_utf8_lossy(&o.stdout);
            txt.contains(GNOME_LEKTOR_SLOTS[0])
        })
}

#[cfg(target_os = "linux")]
fn configure_gnome_shortcuts(enable: bool) -> Result<bool, String> {
    if !can_configure_gnome_shortcuts() {
        return Err(
            "GNOME gsettings shortcuts are only available on Ubuntu/GNOME Wayland.".to_owned(),
        );
    }
    let cur_out = std::process::Command::new("gsettings")
        .args(["get", GNOME_MEDIA_KEYS_SCHEMA, "custom-keybindings"])
        .output()
        .map_err(|_| "Failed to read GNOME custom keyboard shortcuts.".to_owned())?;
    if !cur_out.status.success() {
        return Err("Could not read existing GNOME custom keyboard shortcuts.".to_owned());
    }
    let current = String::from_utf8_lossy(&cur_out.stdout);
    let updated = merge_gsettings_keybinding_list(&current, &GNOME_LEKTOR_SLOTS, enable);

    // Populate relocatable keybinding entries BEFORE appending them to `custom-keybindings`
    // so `gsd-media-keys` never observes half-configured slots.
    if enable {
        let cli = resolve_cli_command();
        let specs = [
            (
                GNOME_LEKTOR_SLOTS[0],
                "Lektor — Fix / Toggle",
                format!("{cli} --toggle"),
                "<Alt><Shift>l",
            ),
            (
                GNOME_LEKTOR_SLOTS[1],
                "Lektor — Rewrite",
                format!("{cli} --summon rewrite"),
                "<Alt><Shift>r",
            ),
            (
                GNOME_LEKTOR_SLOTS[2],
                "Lektor — Translate",
                format!("{cli} --summon translate"),
                "<Alt><Shift>t",
            ),
        ];
        for (slot, name, cmd, binding) in specs {
            let schema_path = format!("{GNOME_CUSTOM_KEYBINDING_SCHEMA}:{slot}");
            for (key, val) in [
                ("name", name),
                ("command", cmd.as_str()),
                ("binding", binding),
            ] {
                let res = std::process::Command::new("gsettings")
                    .args(["set", &schema_path, key, val])
                    .output()
                    .map_err(|_| "Failed to configure GNOME custom keybinding.".to_owned())?;
                if !res.status.success() {
                    return Err("GNOME rejected one of the Lektor shortcut entries.".to_owned());
                }
            }
        }
    }

    let set_list = std::process::Command::new("gsettings")
        .args([
            "set",
            GNOME_MEDIA_KEYS_SCHEMA,
            "custom-keybindings",
            &updated,
        ])
        .output()
        .map_err(|_| "Failed to update GNOME custom keyboard shortcuts.".to_owned())?;
    if !set_list.status.success() {
        return Err("GNOME rejected the keyboard shortcuts update.".to_owned());
    }

    if !enable {
        for slot in GNOME_LEKTOR_SLOTS {
            let schema_path = format!("{GNOME_CUSTOM_KEYBINDING_SCHEMA}:{slot}");
            let _ = std::process::Command::new("gsettings")
                .args(["reset-recursively", &schema_path])
                .output();
        }
    }
    Ok(enable)
}

#[cfg(not(target_os = "linux"))]
fn can_configure_gnome_shortcuts() -> bool {
    false
}

#[cfg(not(target_os = "linux"))]
fn are_gnome_shortcuts_installed() -> bool {
    false
}

#[cfg(not(target_os = "linux"))]
#[allow(clippy::unnecessary_wraps)]
fn configure_gnome_shortcuts(_enable: bool) -> Result<bool, String> {
    Ok(false)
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
#[allow(clippy::struct_excessive_bools)]
pub struct PlatformInfo {
    pub os: &'static str,
    pub is_wayland: bool,
    pub version: &'static str,
    pub shortcut_prefix: &'static str,
    pub shortcuts_registered: bool,
    pub can_setup_gnome_shortcuts: bool,
    pub gnome_shortcuts_installed: bool,
    pub cli_command: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct UpdateCheckOutput {
    pub current_version: &'static str,
    pub update_available: bool,
    pub release: Option<ReleaseInfo>,
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_platform_info(state: State<'_, AppState>) -> PlatformInfo {
    let shortcut_prefix = if cfg!(target_os = "linux") {
        "Alt+Shift"
    } else {
        "Ctrl+Alt"
    };
    let can_gnome = can_configure_gnome_shortcuts();
    let gnome_installed = are_gnome_shortcuts_installed();
    PlatformInfo {
        os: std::env::consts::OS,
        is_wayland: is_wayland_session(),
        version: env!("CARGO_PKG_VERSION"),
        shortcut_prefix,
        shortcuts_registered: state.shortcuts_registered.load(Ordering::Relaxed) || gnome_installed,
        can_setup_gnome_shortcuts: can_gnome,
        gnome_shortcuts_installed: gnome_installed,
        cli_command: resolve_cli_command(),
    }
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_configure_gnome_shortcuts(
    state: State<'_, AppState>,
    enable: bool,
) -> Result<bool, String> {
    let active = configure_gnome_shortcuts(enable)?;
    state.shortcuts_registered.store(active, Ordering::Relaxed);
    Ok(active)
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
fn lektor_take_initial_summon(state: State<'_, AppState>) -> Option<SummonPayload> {
    state.initial_summon.lock().ok().and_then(|mut g| g.take())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_save_settings(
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
async fn lektor_save_secret(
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
async fn lektor_fetch_gateway_providers(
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

/// Screen-adaptive HUD default geometry matching macOS (`AppState.swift`):
/// compact laptop (`<= 1520`) -> `552`, standard (`<= 2040`) -> `588`, large 27"–32" -> `640`.
fn adaptive_panel_metrics(logical_w: f64, logical_h: f64) -> (f64, f64) {
    let target_w: f64 = if logical_w <= 1520.0 {
        552.0
    } else if logical_w <= 2040.0 {
        588.0
    } else {
        640.0
    };
    let width = target_w
        .min((logical_w - 32.0).max(520.0))
        .clamp(520.0, 960.0);
    let max_h = (logical_h - 90.0).clamp(420.0, 820.0);
    (width, max_h)
}

fn monitor_adaptive_metrics(win: &tauri::WebviewWindow) -> (f64, f64) {
    let mon = win
        .current_monitor()
        .ok()
        .flatten()
        .or_else(|| win.primary_monitor().ok().flatten());
    mon.map_or((588.0, 740.0), |m| {
        let scale = m.scale_factor().max(0.5);
        let logical_w = f64::from(m.size().width) / scale;
        let logical_h = f64::from(m.size().height) / scale;
        adaptive_panel_metrics(logical_w, logical_h)
    })
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn lektor_resize_window(app: AppHandle, height: f64) {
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
        let _ = win.set_min_size(Some(tauri::LogicalSize::new(520.0, 270.0)));
        // On Linux GTK3/Wayland, WebKitGTK can hold onto its previous expanded height;
        // briefly applying a max_size hint forces Mutter to commit the shrink configure cycle,
        // then releases max_size ~65 ms later (guarded by a generation counter).
        #[cfg(target_os = "linux")]
        let shrinking = clamped_h + 4.0 < current_h;
        #[cfg(target_os = "linux")]
        let resize_gen = state.resize_gen.fetch_add(1, Ordering::Relaxed) + 1;
        #[cfg(target_os = "linux")]
        if shrinking {
            let _ = win.set_max_size(Some(tauri::LogicalSize::new(960.0, clamped_h)));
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
    let spawned = {
        use std::os::windows::process::CommandExt as _;
        let cmd_exe = resolve_windows_system_exe("cmd.exe");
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
fn lektor_cancel_rewrite(state: State<'_, AppState>, request_id: Option<u64>) {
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
            present_and_emit_summon(&app_clone, pillar, auto_run, captured);
        });
    } else {
        let clip = read_clipboard_snapshot(app);
        present_and_emit_summon(app, pillar, auto_run, clip);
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

fn setup_tray_and_shortcuts(app: &tauri::App) -> Result<(bool, bool), tauri::Error> {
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
            let startup_args: Vec<String> = std::env::args().collect();
            let launched_autostart = startup_args.iter().any(|a| a == "--autostart");
            let startup_summon = parse_summon_args(&startup_args);
            let boot_clip = read_clipboard_snapshot(app.handle());
            let mut pending_boot_wayland = None;
            let initial_summon = startup_summon.map(|(pillar, auto_run)| {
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
                config_path,
                is_pinned: AtomicBool::new(initial_pinned),
                is_modal_open: AtomicBool::new(false),
                has_tray: AtomicBool::new(false),
                shortcuts_registered: AtomicBool::new(false),
                last_summon_ms: AtomicU64::new(now_epoch_ms()),
                last_auto_width: AtomicU64::new(588.0_f64.to_bits()),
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
            lektor_platform_info,
            lektor_configure_gnome_shortcuts,
            lektor_list_languages,
            lektor_fetch_gateway_providers,
            lektor_list_available_engines,
            lektor_get_locale,
            lektor_check_local,
            lektor_get_settings,
            lektor_save_settings,
            lektor_take_initial_summon,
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
            lektor_cancel_rewrite,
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

    #[test]
    fn desktop_autostart_entry_escapes_path_and_sets_autostart_flag() {
        let entry = format_desktop_autostart_entry("/opt/My Apps/lektor-desktop");
        assert!(entry.contains("Exec=\"/opt/My Apps/lektor-desktop\" --autostart"));
        assert!(entry.contains("X-GNOME-Autostart-enabled=true"));
    }

    #[test]
    fn gsettings_keybinding_list_merges_and_removes_non_destructively() {
        let added_empty = merge_gsettings_keybinding_list("@as []", &GNOME_LEKTOR_SLOTS, true);
        assert!(added_empty.contains("lektor-fix/"));
        assert!(added_empty.contains("lektor-translate/"));

        let existing =
            "['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/']";
        let merged = merge_gsettings_keybinding_list(existing, &GNOME_LEKTOR_SLOTS, true);
        assert!(merged.contains("custom0/"));
        assert!(merged.contains("lektor-rewrite/"));

        let removed = merge_gsettings_keybinding_list(&merged, &GNOME_LEKTOR_SLOTS, false);
        assert_eq!(removed, existing);

        let cleared = merge_gsettings_keybinding_list(&added_empty, &GNOME_LEKTOR_SLOTS, false);
        assert_eq!(cleared, "@as []");
    }

    #[test]
    fn adaptive_panel_metrics_match_macos_breakpoints() {
        let (w_laptop, h_laptop) = adaptive_panel_metrics(1440.0, 900.0);
        assert!((w_laptop - 552.0).abs() < f64::EPSILON);
        assert!((h_laptop - 810.0).abs() < f64::EPSILON);

        let (w_std, h_std) = adaptive_panel_metrics(1920.0, 1080.0);
        assert!((w_std - 588.0).abs() < f64::EPSILON);
        assert!((h_std - 820.0).abs() < f64::EPSILON);

        let (w_large, h_large) = adaptive_panel_metrics(2560.0, 1440.0);
        assert!((w_large - 640.0).abs() < f64::EPSILON);
        assert!((h_large - 820.0).abs() < f64::EPSILON);
    }
}
