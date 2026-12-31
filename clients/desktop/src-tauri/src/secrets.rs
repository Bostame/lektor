//! Write-only OS credential vault (`SEC-05`, `SEC-03`).
//!
//! - Uses OS-native encrypted keyrings (Windows Credential Manager, Linux Secret Service
//!   `libsecret` / `KWallet`, macOS Keychain for local dev).
//! - Secrets are returned strictly inside `zeroize::Zeroizing<String>` so raw key material is
//!   wiped from RAM on drop.
//! - Never exposes raw keys back to the `WebView` over IPC; UI queries `has_secret()` only.

use keyring::Entry;
use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use zeroize::Zeroizing;

const KEYRING_SERVICE: &str = "dev.lektor.desktop";

type SecretCacheMap = HashMap<SecretSlot, Option<Zeroizing<String>>>;

static SECRET_CACHE: OnceLock<Mutex<SecretCacheMap>> = OnceLock::new();

fn secret_cache() -> &'static Mutex<SecretCacheMap> {
    SECRET_CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Allowed provider secret slots (fixed allowlist prevents arbitrary keyring account injection).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum SecretSlot {
    Gateway,
    OpenAI,
    Gemini,
    Claude,
    Mistral,
    DeepL,
    Custom,
}

impl SecretSlot {
    pub fn from_str_id(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "gateway" => Some(Self::Gateway),
            "openai" => Some(Self::OpenAI),
            "gemini" => Some(Self::Gemini),
            "claude" => Some(Self::Claude),
            "mistral" => Some(Self::Mistral),
            "deepl" => Some(Self::DeepL),
            "custom" => Some(Self::Custom),
            _ => None,
        }
    }

    pub const fn account_name(self) -> &'static str {
        match self {
            Self::Gateway => "api_key_gateway",
            Self::OpenAI => "api_key_openai",
            Self::Gemini => "api_key_gemini",
            Self::Claude => "api_key_claude",
            Self::Mistral => "api_key_mistral",
            Self::DeepL => "api_key_deepl",
            Self::Custom => "api_key_custom",
        }
    }

    pub const fn all() -> [Self; 7] {
        [
            Self::Gateway,
            Self::OpenAI,
            Self::Gemini,
            Self::Claude,
            Self::Mistral,
            Self::DeepL,
            Self::Custom,
        ]
    }

    pub const fn id(self) -> &'static str {
        match self {
            Self::Gateway => "gateway",
            Self::OpenAI => "openai",
            Self::Gemini => "gemini",
            Self::Claude => "claude",
            Self::Mistral => "mistral",
            Self::DeepL => "deepl",
            Self::Custom => "custom",
        }
    }
}

/// Saves or clears a secret in the OS keyring. Never falls back to plaintext disk storage.
pub fn save_secret(slot: SecretSlot, value: &str) -> Result<(), String> {
    let entry = Entry::new(KEYRING_SERVICE, slot.account_name())
        .map_err(|_| "OS credential vault is unavailable.".to_owned())?;
    let trimmed = value.trim();
    if trimmed.is_empty() {
        match entry.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => {
                if let Ok(mut guard) = secret_cache().lock() {
                    guard.insert(slot, None);
                }
                Ok(())
            }
            Err(_) => Err("Failed to clear credential from OS vault.".to_owned()),
        }
    } else {
        entry.set_password(trimmed).map_err(|err| match err {
            keyring::Error::NoStorageAccess(_) => {
                "OS credential vault is unavailable or locked (on Linux, ensure gnome-keyring or kwallet is running and unlocked)."
                    .to_owned()
            }
            _ => "Failed to save credential to OS vault (ensure your system keyring is unlocked)."
                .to_owned(),
        })?;
        if let Ok(mut guard) = secret_cache().lock() {
            guard.insert(slot, Some(Zeroizing::new(trimmed.to_owned())));
        }
        Ok(())
    }
}

/// Reads a secret into a `Zeroizing<String>` strictly for Rust-side HTTP headers.
/// Uses an in-process RAM cache (wiped via `Zeroizing` on overwrite/exit) so rapid tab
/// switches never block on Linux D-Bus `gnome-keyring-daemon` or Windows Credential Manager.
pub fn read_secret(slot: SecretSlot) -> Result<Option<Zeroizing<String>>, String> {
    if let Ok(guard) = secret_cache().lock() {
        if let Some(cached) = guard.get(&slot) {
            return Ok(cached.clone());
        }
    }
    let entry = Entry::new(KEYRING_SERVICE, slot.account_name())
        .map_err(|_| "OS credential vault is unavailable.".to_owned())?;
    let resolved = match entry.get_password() {
        Ok(secret) if !secret.trim().is_empty() => Some(Zeroizing::new(secret)),
        Ok(_) | Err(keyring::Error::NoEntry) => None,
        Err(keyring::Error::NoStorageAccess(_)) => {
            return Err(
                "OS credential vault is locked or unavailable (on Linux, ensure gnome-keyring or kwallet is running)."
                    .to_owned(),
            );
        }
        Err(_) => return Err("Failed to access OS credential vault.".to_owned()),
    };
    if let Ok(mut guard) = secret_cache().lock() {
        guard.insert(slot, resolved.clone());
    }
    Ok(resolved)
}

/// Non-secret presence check safe to return across IPC to the `WebView`.
pub fn has_secret(slot: SecretSlot) -> bool {
    read_secret(slot).ok().flatten().is_some()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn secret_slot_allowlist_rejects_arbitrary_names() {
        assert_eq!(SecretSlot::from_str_id("deepl"), Some(SecretSlot::DeepL));
        assert_eq!(
            SecretSlot::from_str_id("gateway"),
            Some(SecretSlot::Gateway)
        );
        assert_eq!(SecretSlot::from_str_id("../etc/passwd"), None);
        assert_eq!(SecretSlot::from_str_id("unknown"), None);
    }
}
