//! Launch-at-login integration for Linux XDG autostart and Windows Registry (`HKCU\...\Run`).

#[cfg(any(target_os = "linux", target_os = "windows"))]
use std::path::PathBuf;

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
pub(crate) fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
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
pub(crate) fn resolve_windows_system_exe(exe_name: &str) -> PathBuf {
    std::env::var_os("SystemRoot")
        .filter(|v| !v.is_empty())
        .map(|root| PathBuf::from(root).join("System32").join(exe_name))
        .filter(|p| p.is_file())
        .unwrap_or_else(|| PathBuf::from(exe_name))
}

#[cfg(target_os = "windows")]
pub(crate) fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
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
pub(crate) fn apply_launch_at_login(enabled: bool) -> Result<(), String> {
    let _ = enabled;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn desktop_autostart_entry_escapes_path_and_sets_autostart_flag() {
        let entry = format_desktop_autostart_entry("/opt/My Apps/lektor-desktop");
        assert!(entry.contains("Exec=\"/opt/My Apps/lektor-desktop\" --autostart"));
        assert!(entry.contains("X-GNOME-Autostart-enabled=true"));
    }
}
