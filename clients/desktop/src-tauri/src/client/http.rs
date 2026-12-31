//! Shared pooled `rustls` HTTP clients, secret resolution, URL normalizers, and model filtering.

use crate::secrets::{read_secret, SecretSlot};
use reqwest::Client;
use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

static SHARED_HTTP_CLIENT: OnceLock<Client> = OnceLock::new();
static LOCAL_PROBE_CLIENT: OnceLock<Client> = OnceLock::new();
static REASONING_EFFORT_CACHE: OnceLock<Mutex<HashMap<String, Option<&'static str>>>> =
    OnceLock::new();

fn effort_cache() -> &'static Mutex<HashMap<String, Option<&'static str>>> {
    REASONING_EFFORT_CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

const USER_AGENT: &str = concat!("Lektor-Desktop/", env!("CARGO_PKG_VERSION"));
pub(super) const MAX_SSE_BYTES: usize = 256 * 1024;
pub(super) const STREAM_CHUNK_TIMEOUT: Duration = Duration::from_secs(35);

pub(super) fn build_http_client(timeout_secs: u64) -> Result<Client, String> {
    if timeout_secs <= 3 {
        if let Some(cached) = LOCAL_PROBE_CLIENT.get() {
            return Ok(cached.clone());
        }
        let client = Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(2))
            .connect_timeout(Duration::from_secs(2))
            .pool_idle_timeout(Duration::from_secs(30))
            .user_agent(USER_AGENT)
            .build()
            .map_err(|_| "Failed to initialize local HTTP client.".to_owned())?;
        let _ = LOCAL_PROBE_CLIENT.set(client.clone());
        return Ok(client);
    }

    if let Some(cached) = SHARED_HTTP_CLIENT.get() {
        return Ok(cached.clone());
    }
    let client = Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(60))
        .connect_timeout(Duration::from_secs(8))
        .tcp_keepalive(Duration::from_secs(30))
        .http2_keep_alive_interval(Duration::from_secs(20))
        .http2_keep_alive_timeout(Duration::from_secs(10))
        .pool_idle_timeout(Duration::from_secs(45))
        .pool_max_idle_per_host(6)
        .tcp_nodelay(true)
        .user_agent(USER_AGENT)
        .build()
        .map_err(|_| "Failed to initialize TLS HTTP client.".to_owned())?;
    let _ = SHARED_HTTP_CLIENT.set(client.clone());
    Ok(client)
}

pub(super) async fn read_secret_async(
    slot: SecretSlot,
) -> Result<Option<zeroize::Zeroizing<String>>, String> {
    tokio::task::spawn_blocking(move || read_secret(slot))
        .await
        .map_err(|_| "Secret vault task failed.".to_owned())?
}

fn same_origin(a: &str, b: &str) -> bool {
    let Ok(ua) = reqwest::Url::parse(a) else {
        return false;
    };
    let Ok(ub) = reqwest::Url::parse(b) else {
        return false;
    };
    ua.scheme().eq_ignore_ascii_case(ub.scheme())
        && ua.host_str().map(str::to_ascii_lowercase) == ub.host_str().map(str::to_ascii_lowercase)
        && ua.port_or_known_default() == ub.port_or_known_default()
}

/// Returns the user's explicit `draft_key` if provided; otherwise loads the stored vault secret
/// ONLY when `target_url` matches the saved provider origin (prevents exfiltrating stored keys
/// to an arbitrary unsaved `draft_url`).
pub(super) async fn resolve_secret_for_url(
    slot: SecretSlot,
    draft_key: Option<&str>,
    target_url: &str,
    saved_url: &str,
) -> Result<Option<zeroize::Zeroizing<String>>, String> {
    if let Some(k) = draft_key.map(str::trim).filter(|s| !s.is_empty()) {
        return Ok(Some(zeroize::Zeroizing::new(k.to_owned())));
    }
    if same_origin(target_url, saved_url) {
        read_secret_async(slot).await
    } else {
        Ok(None)
    }
}

pub(super) fn normalize_gateway_base(raw: &str) -> String {
    let trimmed = raw.trim().trim_end_matches('/');
    trimmed
        .strip_suffix("/v1")
        .unwrap_or(trimmed)
        .trim_end_matches('/')
        .to_owned()
}

pub(super) fn normalize_gemini_openai_base(raw: &str) -> String {
    let trimmed = raw.trim().trim_end_matches('/');
    let base = trimmed
        .strip_suffix("/chat/completions")
        .unwrap_or(trimmed)
        .trim_end_matches('/');
    if base.is_empty() {
        return "https://generativelanguage.googleapis.com/v1beta/openai".to_owned();
    }
    if base.eq_ignore_ascii_case("https://generativelanguage.googleapis.com") {
        return format!("{base}/v1beta/openai");
    }
    if base.ends_with("/v1beta") {
        return format!("{base}/openai");
    }
    base.to_owned()
}

pub(super) fn normalize_claude_root(raw: &str) -> String {
    let trimmed = raw.trim().trim_end_matches('/');
    if trimmed.is_empty() {
        return "https://api.anthropic.com".to_owned();
    }
    let without_msg = trimmed
        .strip_suffix("/v1/messages")
        .or_else(|| trimmed.strip_suffix("/messages"))
        .unwrap_or(trimmed)
        .trim_end_matches('/');
    without_msg
        .strip_suffix("/v1")
        .unwrap_or(without_msg)
        .trim_end_matches('/')
        .to_owned()
}

pub(super) fn normalize_openai_compat_base(raw: &str, default_base: &str) -> String {
    let trimmed = raw.trim().trim_end_matches('/');
    let cleaned = trimmed
        .strip_suffix("/chat/completions")
        .unwrap_or(trimmed)
        .trim_end_matches('/');
    if cleaned.is_empty() {
        default_base.to_owned()
    } else {
        cleaned.to_owned()
    }
}

pub(super) fn is_non_chat_model(id: &str, engine: &str) -> bool {
    let lower = id.to_ascii_lowercase();
    let generic_non_chat = [
        "embed",
        "bge-",
        "minilm",
        "rerank",
        "whisper",
        "tts",
        "dall-e",
        "imagen",
        "veo",
        "lyria",
        "sora",
        "audio",
        "realtime",
        "transcribe",
        "moderation",
        "aqa",
        "-image",
        "image-generation",
        "computer-use",
        "robotics",
        "deep-research",
        "vision-only",
        "bison",
        "gecko",
        "learnlm",
    ]
    .iter()
    .any(|kw| lower.contains(kw));
    if generic_non_chat {
        return true;
    }
    // Filter retired Gemini 1.x / 2.x model IDs that still appear in /models but return HTTP 404
    engine == "gemini"
        && (lower.starts_with("gemini-1.")
            || lower.starts_with("gemini-2.")
            || lower.starts_with("gemma-"))
}

fn model_priority_score(id: &str, engine: &str) -> u32 {
    let lower = id.to_ascii_lowercase();
    let penalty: u32 = if lower.contains("preview") || lower.contains("exp") {
        40
    } else {
        0
    };
    let base: u32 = match engine {
        "gemini" => {
            if lower == "gemini-flash-lite-latest" {
                0
            } else if lower == "gemini-flash-latest" {
                2
            } else if lower.contains("flash-lite") {
                5
            } else if lower.contains("flash") {
                10
            } else if lower.contains("pro") {
                25
            } else {
                35
            }
        }
        "claude" => {
            if lower.contains("haiku") {
                5
            } else if lower.contains("sonnet") {
                15
            } else {
                30
            }
        }
        "openai" => {
            if lower.contains("luna") || lower.contains("nano") || lower.contains("mini") {
                5
            } else if lower.contains("gpt-4o") || lower.contains("gpt-4.1") {
                12
            } else {
                28
            }
        }
        "mistral" => {
            if lower.contains("nano") || lower.contains("flash") || lower.contains("small") {
                5
            } else if lower.contains("ministral") {
                10
            } else {
                25
            }
        }
        "local" => {
            if lower.contains("qwen3") || lower.contains("qwen2.5") {
                5
            } else if lower.contains("gemma") || lower.contains("mistral") {
                12
            } else {
                25
            }
        }
        _ => 20,
    };
    base.saturating_add(penalty)
}

pub(super) fn parse_live_model_ids(val: &serde_json::Value, engine: &str) -> Vec<String> {
    let is_claude = engine == "claude";
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    let items = val["data"].as_array().or_else(|| val["models"].as_array());
    if let Some(arr) = items {
        for item in arr {
            let raw = item["id"].as_str().or_else(|| item["name"].as_str());
            let Some(raw_id) = raw else { continue };
            let clean = raw_id
                .trim()
                .strip_prefix("models/")
                .unwrap_or(raw_id.trim());
            if clean.is_empty() || (!is_claude && is_non_chat_model(clean, engine)) {
                continue;
            }
            if seen.insert(clean.to_owned()) {
                out.push(clean.to_owned());
            }
        }
    }
    // Sort fast, stable writing models to the top (descending version within same tier)
    out.sort_by(|a, b| {
        model_priority_score(a, engine)
            .cmp(&model_priority_score(b, engine))
            .then_with(|| b.cmp(a))
    });
    out.truncate(40);
    out
}

fn reasoning_effort_candidates(engine: &str, model: &str) -> &'static [Option<&'static str>] {
    let lower = model.to_ascii_lowercase();
    if engine == "gemini" {
        if lower.contains("flash-lite") {
            return &[Some("none"), Some("minimal"), None];
        }
        return &[Some("none"), Some("minimal"), Some("low"), None];
    }
    if engine == "openai"
        && (lower.starts_with("o1")
            || lower.starts_with("o3")
            || lower.starts_with("o4")
            || lower.starts_with("gpt-5")
            || lower.starts_with("gpt-6"))
    {
        return &[Some("minimal"), Some("low"), None];
    }
    &[None]
}

#[allow(clippy::too_many_arguments)]
pub(super) async fn post_with_effort_cascade(
    client: &Client,
    endpoint: &str,
    secret: Option<&zeroize::Zeroizing<String>>,
    engine: &str,
    model: &str,
    mut body: serde_json::Value,
    accept_sse: bool,
    label: &str,
) -> Result<reqwest::Response, String> {
    let cache_key = format!("{endpoint}|{model}");
    let cached = effort_cache()
        .lock()
        .ok()
        .and_then(|g| g.get(&cache_key).copied());

    let candidates: Vec<Option<&'static str>> = if let Some(hit) = cached {
        if hit.is_some() {
            vec![hit, None]
        } else {
            vec![None]
        }
    } else {
        reasoning_effort_candidates(engine, model).to_vec()
    };

    let mut last_resp: Option<reqwest::Response> = None;
    for effort in candidates {
        if let Some(obj) = body.as_object_mut() {
            if let Some(val) = effort {
                obj.insert("reasoning_effort".to_owned(), serde_json::json!(val));
            } else {
                obj.remove("reasoning_effort");
            }
        }
        let mut req = client.post(endpoint).json(&body);
        if accept_sse {
            req = req.header("Accept", "text/event-stream");
        }
        if let Some(key) = secret {
            req = req.header("Authorization", format!("Bearer {}", key.as_str()));
        }
        let resp = req
            .send()
            .await
            .map_err(|_| format!("Could not reach {label}."))?;
        if resp.status().as_u16() == 400 && effort.is_some() {
            if let Ok(mut guard) = effort_cache().lock() {
                guard.remove(&cache_key);
            }
            last_resp = Some(resp);
            continue;
        }
        if resp.status().is_success() {
            if let Ok(mut guard) = effort_cache().lock() {
                if guard.len() >= 128 {
                    guard.clear();
                }
                guard.insert(cache_key, effort);
            }
        }
        return Ok(resp);
    }
    last_resp.ok_or_else(|| format!("Could not reach {label}."))
}

/// Zero-PII network error summary (never logs URLs with secrets or user drafts).
pub(super) fn describe_net_error(label: &str, err: &reqwest::Error) -> String {
    if err.is_timeout() {
        format!("{label} timed out.")
    } else if err.is_connect() {
        format!("Could not connect to {label} (check URL, TLS, or network).")
    } else if err.is_request() {
        format!("Request to {label} failed (check URL or TLS certificate).")
    } else {
        format!("Could not reach {label}.")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_all_vendor_urls_cleanly() {
        assert_eq!(
            normalize_gemini_openai_base(""),
            "https://generativelanguage.googleapis.com/v1beta/openai"
        );
        assert_eq!(
            normalize_gemini_openai_base("https://generativelanguage.googleapis.com"),
            "https://generativelanguage.googleapis.com/v1beta/openai"
        );
        assert_eq!(
            normalize_gemini_openai_base("https://generativelanguage.googleapis.com/v1beta/"),
            "https://generativelanguage.googleapis.com/v1beta/openai"
        );
        assert_eq!(
            normalize_gemini_openai_base(
                "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
            ),
            "https://generativelanguage.googleapis.com/v1beta/openai"
        );
        assert_eq!(
            normalize_claude_root("https://api.anthropic.com/v1/messages/"),
            "https://api.anthropic.com"
        );
        assert_eq!(
            normalize_claude_root("https://api.anthropic.com/v1"),
            "https://api.anthropic.com"
        );
        assert_eq!(
            normalize_gateway_base("https://gateway.example.com/v1/"),
            "https://gateway.example.com"
        );
        assert_eq!(
            normalize_openai_compat_base(
                "https://api.openai.com/v1/chat/completions",
                "https://api.openai.com/v1"
            ),
            "https://api.openai.com/v1"
        );
        assert_eq!(
            normalize_openai_compat_base("", "https://api.mistral.ai/v1"),
            "https://api.mistral.ai/v1"
        );
    }

    #[test]
    fn filters_non_chat_models() {
        let payload = serde_json::json!({
            "data": [
                {"id": "models/gemini-2.5-flash-lite"},
                {"id": "models/gemini-3.6-flash"},
                {"id": "models/gemini-flash-lite-latest"},
                {"id": "models/text-embedding-004"},
                {"id": "models/imagen-3.0"},
                {"id": "models/gemini-3.6-pro"}
            ]
        });
        let models = parse_live_model_ids(&payload, "gemini");
        assert_eq!(
            models,
            vec![
                "gemini-flash-lite-latest",
                "gemini-3.6-flash",
                "gemini-3.6-pro"
            ]
        );
    }
}
