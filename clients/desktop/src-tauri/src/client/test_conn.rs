//! Zero-token provider connectivity and model discovery tests for Settings `Test`.

use super::http::{
    build_http_client, describe_net_error, normalize_claude_root, normalize_gateway_base,
    normalize_gemini_openai_base, normalize_openai_compat_base, parse_live_model_ids,
    read_secret_async, resolve_secret_for_url,
};
use super::ProviderTestOutput;
use crate::secrets::SecretSlot;
use crate::settings::DesktopSettings;
use lektor_core::validate_endpoint_url;
use reqwest::Client;
use std::time::Duration;

/// Zero-token connectivity & credential test for Settings `Test` button.
/// Accepts optional unsaved `draft_url` and `draft_key` so users can test before clicking Save,
/// and returns live chat models discovered from `GET /models` or `GET /v1/models`.
pub async fn test_provider_connection(
    settings: &DesktopSettings,
    engine: &str,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<ProviderTestOutput, String> {
    let client = build_http_client(10)?;
    let clean_key = draft_key.map(str::trim).filter(|k| !k.is_empty());
    let clean_url = draft_url.map(str::trim).filter(|u| !u.is_empty());
    match engine {
        "offline" => Ok(ProviderTestOutput {
            message: "Offline (0 ms + Harper EN) ready".to_owned(),
            models: Vec::new(),
        }),
        "gateway" => test_gateway(&client, settings, clean_url, clean_key).await,
        "deepl" => test_deepl(&client, settings, clean_url, clean_key).await,
        "claude" => test_claude(&client, settings, clean_url, clean_key).await,
        "local" | "gemini" | "openai" | "mistral" | "custom" => {
            test_openai_compat(&client, settings, engine, clean_url, clean_key).await
        }
        _ => Err(format!("Unsupported engine '{engine}'.")),
    }
}

async fn test_gateway(
    client: &Client,
    settings: &DesktopSettings,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<ProviderTestOutput, String> {
    let base = normalize_gateway_base(draft_url.unwrap_or(&settings.gateway_url));
    if base.is_empty() {
        return Err("Enter your Gateway URL first.".to_owned());
    }
    let saved_base = normalize_gateway_base(&settings.gateway_url);
    let endpoint = format!("{base}/v1/providers");
    let effective_key =
        resolve_secret_for_url(SecretSlot::Gateway, draft_key, &base, &saved_base).await?;
    validate_endpoint_url(&endpoint, effective_key.is_some())?;
    let mut req = client.get(&endpoint).timeout(Duration::from_secs(10));
    if let Some(key) = effective_key {
        req = req.header("Authorization", format!("Bearer {}", key.as_str()));
    }
    let resp = req
        .send()
        .await
        .map_err(|e| describe_net_error("Lektor Gateway", &e))?;
    if !resp.status().is_success() {
        return Err(format!("Gateway returned HTTP {}.", resp.status().as_u16()));
    }
    Ok(ProviderTestOutput {
        message: "Connected to Lektor Gateway".to_owned(),
        models: Vec::new(),
    })
}

async fn test_deepl(
    client: &Client,
    settings: &DesktopSettings,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<ProviderTestOutput, String> {
    let custom_base = draft_url
        .unwrap_or(settings.deepl_base_url.trim())
        .trim_end_matches('/');
    let saved_custom = settings.deepl_base_url.trim().trim_end_matches('/');
    let key = if custom_base.is_empty() && saved_custom.is_empty() {
        if let Some(k) = draft_key.map(str::trim).filter(|s| !s.is_empty()) {
            Some(zeroize::Zeroizing::new(k.to_owned()))
        } else {
            read_secret_async(SecretSlot::DeepL).await?
        }
    } else {
        let target_cmp = if custom_base.is_empty() {
            "https://api.deepl.com"
        } else {
            custom_base
        };
        let saved_cmp = if saved_custom.is_empty() {
            "https://api.deepl.com"
        } else {
            saved_custom
        };
        resolve_secret_for_url(SecretSlot::DeepL, draft_key, target_cmp, saved_cmp).await?
    }
    .ok_or_else(|| "Enter or save a DeepL API key first.".to_owned())?;
    let endpoint = if custom_base.is_empty() {
        if key.ends_with(":fx") {
            "https://api-free.deepl.com/v2/usage".to_owned()
        } else {
            "https://api.deepl.com/v2/usage".to_owned()
        }
    } else if let Some(prefix) = custom_base.strip_suffix("/translate") {
        format!("{prefix}/usage")
    } else if custom_base.ends_with("/v2") {
        format!("{custom_base}/usage")
    } else {
        format!("{custom_base}/v2/usage")
    };
    validate_endpoint_url(&endpoint, true)?;
    let resp = client
        .get(&endpoint)
        .timeout(Duration::from_secs(10))
        .header("Authorization", format!("DeepL-Auth-Key {}", key.as_str()))
        .send()
        .await
        .map_err(|_| "Could not reach DeepL API.".to_owned())?;
    if !resp.status().is_success() {
        return Err(format!(
            "DeepL API returned HTTP {}.",
            resp.status().as_u16()
        ));
    }
    let message = if key.ends_with(":fx") {
        "Connected (Free :fx)".to_owned()
    } else {
        "Connected (Pro)".to_owned()
    };
    Ok(ProviderTestOutput {
        message,
        models: Vec::new(),
    })
}

async fn test_claude(
    client: &Client,
    settings: &DesktopSettings,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<ProviderTestOutput, String> {
    let root = normalize_claude_root(draft_url.unwrap_or(&settings.claude_base_url));
    let saved_root = normalize_claude_root(&settings.claude_base_url);
    let key = resolve_secret_for_url(SecretSlot::Claude, draft_key, &root, &saved_root)
        .await?
        .ok_or_else(|| "Enter or save a Claude API key first.".to_owned())?;
    let endpoint = format!("{root}/v1/models");
    validate_endpoint_url(&endpoint, true)?;
    let resp = client
        .get(&endpoint)
        .timeout(Duration::from_secs(10))
        .header("x-api-key", key.as_str())
        .header("anthropic-version", "2023-06-01")
        .send()
        .await
        .map_err(|_| "Could not reach Anthropic API.".to_owned())?;
    if !resp.status().is_success() {
        return Err(format!(
            "Anthropic API returned HTTP {}.",
            resp.status().as_u16()
        ));
    }
    let models = resp
        .json::<serde_json::Value>()
        .await
        .map(|v| parse_live_model_ids(&v, "claude"))
        .unwrap_or_default();
    let message = if models.is_empty() {
        "Connected".to_owned()
    } else if models.len() == 1 {
        "Connected (1 model)".to_owned()
    } else {
        format!("Connected ({} models)", models.len())
    };
    Ok(ProviderTestOutput { message, models })
}

async fn test_openai_compat(
    client: &Client,
    settings: &DesktopSettings,
    engine: &str,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<ProviderTestOutput, String> {
    let (base, saved_base, slot, requires_key, display_name) = match engine {
        "local" => (
            normalize_openai_compat_base(draft_url.unwrap_or(&settings.local_base_url), ""),
            normalize_openai_compat_base(&settings.local_base_url, ""),
            None,
            false,
            "Local AI",
        ),
        "gemini" => (
            normalize_gemini_openai_base(draft_url.unwrap_or(&settings.gemini_base_url)),
            normalize_gemini_openai_base(&settings.gemini_base_url),
            Some(SecretSlot::Gemini),
            true,
            "Gemini",
        ),
        "openai" => (
            normalize_openai_compat_base(
                draft_url.unwrap_or(&settings.openai_base_url),
                "https://api.openai.com/v1",
            ),
            normalize_openai_compat_base(&settings.openai_base_url, "https://api.openai.com/v1"),
            Some(SecretSlot::OpenAI),
            true,
            "OpenAI",
        ),
        "mistral" => (
            normalize_openai_compat_base(
                draft_url.unwrap_or(&settings.mistral_base_url),
                "https://api.mistral.ai/v1",
            ),
            normalize_openai_compat_base(&settings.mistral_base_url, "https://api.mistral.ai/v1"),
            Some(SecretSlot::Mistral),
            true,
            "Mistral",
        ),
        _ => (
            normalize_openai_compat_base(draft_url.unwrap_or(&settings.custom_base_url), ""),
            normalize_openai_compat_base(&settings.custom_base_url, ""),
            Some(SecretSlot::Custom),
            false,
            "Custom API",
        ),
    };
    if base.is_empty() {
        return Err(format!("Enter your {display_name} Base URL first."));
    }
    let effective_key = match slot {
        Some(s) => resolve_secret_for_url(s, draft_key, &base, &saved_base).await?,
        None => None,
    };
    if requires_key && effective_key.is_none() {
        return Err(format!("Enter or save a {display_name} API key first."));
    }
    let endpoint = format!("{base}/models");
    validate_endpoint_url(&endpoint, requires_key || effective_key.is_some())?;
    let mut req = client.get(&endpoint).timeout(Duration::from_secs(10));
    if let Some(key) = effective_key {
        req = req.header("Authorization", format!("Bearer {}", key.as_str()));
    }
    let resp = req
        .send()
        .await
        .map_err(|_| format!("Could not reach {display_name} endpoint."))?;
    if !resp.status().is_success() {
        return Err(format!(
            "{display_name} returned HTTP {}.",
            resp.status().as_u16()
        ));
    }
    let models = resp
        .json::<serde_json::Value>()
        .await
        .map(|v| parse_live_model_ids(&v, engine))
        .unwrap_or_default();
    let message = if models.is_empty() {
        "Connected".to_owned()
    } else if models.len() == 1 {
        "Connected (1 model)".to_owned()
    } else {
        format!("Connected ({} models)", models.len())
    };
    Ok(ProviderTestOutput { message, models })
}
