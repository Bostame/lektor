//! Ubuntu/GNOME Wayland `gsettings` custom shortcut registration (`Alt+Shift+L/R/T`).

#[cfg(target_os = "linux")]
use super::{is_wayland_session, resolve_cli_command};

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
pub(crate) fn can_configure_gnome_shortcuts() -> bool {
    is_wayland_session()
        && is_gnome_desktop()
        && std::env::var("FLATPAK_ID").is_err()
        && std::process::Command::new("gsettings")
            .arg("--version")
            .output()
            .is_ok_and(|o| o.status.success())
}

#[cfg(target_os = "linux")]
pub(crate) fn are_gnome_shortcuts_installed() -> bool {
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
pub(crate) fn configure_gnome_shortcuts(enable: bool) -> Result<bool, String> {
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
pub(crate) fn can_configure_gnome_shortcuts() -> bool {
    false
}

#[cfg(not(target_os = "linux"))]
pub(crate) fn are_gnome_shortcuts_installed() -> bool {
    false
}

#[cfg(not(target_os = "linux"))]
#[allow(clippy::unnecessary_wraps)]
pub(crate) fn configure_gnome_shortcuts(_enable: bool) -> Result<bool, String> {
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::*;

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
}
