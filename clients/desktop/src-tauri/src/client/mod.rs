//! Hardened Rust-side HTTP client (`SEC-03`, `SEC-05`, `SEC-07`).
//!
//! All external network calls execute strictly inside Rust with `rustls` TLS; API keys are
//! read from the OS keyring into `Zeroizing<String>` and never returned to the `WebView`.

mod claude;
mod deepl;
mod discovery;
mod gateway;
mod http;
mod openai;
mod prompt;
mod test_conn;

pub use discovery::{
    check_latest_release, check_ollama_status, detect_local_ai, pull_ollama_model,
};
pub use gateway::fetch_gateway_providers;
pub use test_conn::test_provider_connection;

use crate::settings::DesktopSettings;
use lektor_core::{
    normalize_language_pair, sanitize_instruction, sanitize_protected_terms, DiffSegment,
    FormalityLevel, InstructionResult, LanguageCode, RewriteMode, MAX_AI_INPUT_CHARS,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Deserialize)]
pub struct RewriteInput {
    pub text: String,
    pub mode: RewriteMode,
    pub language: LanguageCode,
    pub formality: FormalityLevel,
    #[serde(default)]
    pub explain: bool,
    #[serde(default)]
    pub instruction: String,
    #[serde(default)]
    pub engine_override: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct RewriteOutput {
    pub rewritten_text: String,
    pub diff: Vec<DiffSegment>,
    pub explanations: Vec<String>,
    pub provider_label: String,
    pub latency_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GatewayProviderInfo {
    pub id: String,
    #[serde(default)]
    pub label: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub is_default: bool,
    #[serde(default)]
    pub translate_only: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct DiscoveredLocalRuntime {
    pub name: String,
    pub base_url: String,
    pub models: Vec<String>,
    pub recommended_model: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct OllamaStatus {
    pub running: bool,
    pub models: Vec<String>,
    pub system_ram_gb: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct OllamaPullProgress {
    pub model: String,
    pub status: String,
    pub completed: u64,
    pub total: u64,
    pub percent: Option<u8>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ProviderTestOutput {
    pub message: String,
    pub models: Vec<String>,
}

fn resolve_engine(settings: &DesktopSettings, input: &RewriteInput) -> String {
    if let Some(ov) = input.engine_override.as_deref() {
        let trimmed = ov.trim();
        if !trimmed.is_empty() {
            return trimmed.to_owned();
        }
    }
    let routed = match input.mode {
        RewriteMode::FixGrammar => settings.routing.fix.as_str(),
        RewriteMode::Translate => settings.routing.translate.as_str(),
        _ => settings.routing.rewrite.as_str(),
    };
    if routed == "default" || routed.is_empty() {
        settings.default_engine.clone()
    } else {
        routed.to_owned()
    }
}

/// Streaming rewrite/translate entry point: emits `on_delta` token chunks live for OpenAI-compatible
/// and Gateway SSE endpoints, falling back cleanly to `run_rewrite` for `DeepL` / Gemini / Claude.
#[allow(clippy::too_many_lines)]
pub async fn run_rewrite_streaming<F>(
    settings: &DesktopSettings,
    input: &RewriteInput,
    mut on_delta: F,
) -> Result<RewriteOutput, String>
where
    F: FnMut(&str) + Send,
{
    let trimmed = input.text.trim();
    if trimmed.is_empty() {
        return Err("Enter or select text first.".to_owned());
    }
    if trimmed.chars().count() > MAX_AI_INPUT_CHARS {
        return Err(format!(
            "Text exceeds the {MAX_AI_INPUT_CHARS}-character AI safety limit."
        ));
    }

    let clean_instruction = match sanitize_instruction(&input.instruction) {
        InstructionResult::Allowed(val) => val,
        InstructionResult::Rejected(msg) => return Err(msg.to_owned()),
    };

    let engine = resolve_engine(settings, input);
    let pair = normalize_language_pair((settings.primary_language, settings.secondary_language));
    let terms = sanitize_protected_terms(&settings.protected_terms);

    if let Some(gw_prov) = engine.strip_prefix("gateway:") {
        let mut emitted = false;
        let mut track_delta = |chunk: &str| {
            emitted = true;
            on_delta(chunk);
        };
        return match gateway::call_gateway_stream(
            settings,
            input,
            &clean_instruction,
            pair,
            &terms,
            Some(gw_prov),
            &mut track_delta,
        )
        .await
        {
            Ok(out) => Ok(out),
            Err(err) if !emitted && is_gateway_stream_fallback_error(&err) => {
                gateway::call_gateway(
                    settings,
                    input,
                    &clean_instruction,
                    pair,
                    &terms,
                    Some(gw_prov),
                )
                .await
            }
            Err(err) => Err(err),
        };
    }

    if engine == "gateway" {
        let preferred = settings.gateway_provider.trim();
        let prov_opt = if preferred.is_empty() {
            None
        } else {
            Some(preferred)
        };
        let mut emitted = false;
        let mut track_delta = |chunk: &str| {
            emitted = true;
            on_delta(chunk);
        };
        return match gateway::call_gateway_stream(
            settings,
            input,
            &clean_instruction,
            pair,
            &terms,
            prov_opt,
            &mut track_delta,
        )
        .await
        {
            Ok(out) => Ok(out),
            Err(err) if !emitted && is_gateway_stream_fallback_error(&err) => {
                gateway::call_gateway(settings, input, &clean_instruction, pair, &terms, prov_opt)
                    .await
            }
            Err(err) => Err(err),
        };
    }

    if engine == "claude" {
        let mut emitted = false;
        let mut track_delta = |chunk: &str| {
            emitted = true;
            on_delta(chunk);
        };
        return match claude::call_claude_stream(
            settings,
            input,
            &clean_instruction,
            pair,
            &terms,
            &mut track_delta,
        )
        .await
        {
            Ok(out) => Ok(out),
            Err(err) if !emitted && is_direct_stream_unsupported_error(&err) => {
                claude::call_claude(settings, input, &clean_instruction, pair, &terms).await
            }
            Err(err) => Err(err),
        };
    }

    if matches!(
        engine.as_str(),
        "local" | "gemini" | "openai" | "mistral" | "custom"
    ) {
        let mut emitted = false;
        let mut track_delta = |chunk: &str| {
            emitted = true;
            on_delta(chunk);
        };
        return match openai::call_openai_compat_stream(
            &engine,
            settings,
            input,
            &clean_instruction,
            pair,
            &terms,
            &mut track_delta,
        )
        .await
        {
            Ok(out) => Ok(out),
            Err(err) if !emitted && is_direct_stream_unsupported_error(&err) => {
                run_rewrite(settings, input).await
            }
            Err(err) => Err(err),
        };
    }
    run_rewrite(settings, input).await
}

fn is_gateway_stream_fallback_error(err: &str) -> bool {
    err.contains("HTTP 404")
        || err.contains("HTTP 405")
        || err.contains("HTTP 501")
        || err.contains("stream interrupted")
        || err.contains("stream timed out")
        || err.contains("Empty stream response")
        || err.contains("Could not connect")
        || err.contains("Request to")
}

fn is_direct_stream_unsupported_error(err: &str) -> bool {
    err.contains("HTTP 405") || err.contains("HTTP 501")
}

/// Executes an AI rewrite or translation request via the active engine (Gateway, `DeepL`, or Direct LLM).
pub async fn run_rewrite(
    settings: &DesktopSettings,
    input: &RewriteInput,
) -> Result<RewriteOutput, String> {
    let trimmed = input.text.trim();
    if trimmed.is_empty() {
        return Err("Enter or select text first.".to_owned());
    }
    if trimmed.chars().count() > MAX_AI_INPUT_CHARS {
        return Err(format!(
            "Text exceeds the {MAX_AI_INPUT_CHARS}-character AI safety limit."
        ));
    }

    let clean_instruction = match sanitize_instruction(&input.instruction) {
        InstructionResult::Allowed(val) => val,
        InstructionResult::Rejected(msg) => return Err(msg.to_owned()),
    };

    let engine = resolve_engine(settings, input);
    let pair = normalize_language_pair((settings.primary_language, settings.secondary_language));
    let terms = sanitize_protected_terms(&settings.protected_terms);

    if let Some(gw_prov) = engine.strip_prefix("gateway:") {
        return gateway::call_gateway(
            settings,
            input,
            &clean_instruction,
            pair,
            &terms,
            Some(gw_prov),
        )
        .await;
    }

    match engine.as_str() {
        "offline" => Err(
            "Offline Only mode is active. Switch to Local AI, DeepL, or Gateway for AI actions."
                .to_owned(),
        ),
        "gateway" => {
            let preferred = settings.gateway_provider.trim();
            let prov_opt = if preferred.is_empty() {
                None
            } else {
                Some(preferred)
            };
            gateway::call_gateway(settings, input, &clean_instruction, pair, &terms, prov_opt).await
        }
        "deepl" if input.mode == RewriteMode::Translate => {
            deepl::call_deepl(settings, input, pair, &terms).await
        }
        "claude" => claude::call_claude(settings, input, &clean_instruction, pair, &terms).await,
        "local" | "gemini" | "openai" | "mistral" | "custom" => {
            openai::call_openai_compat(&engine, settings, input, &clean_instruction, pair, &terms)
                .await
        }
        _ => Err(format!("Unsupported engine '{engine}'.")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gateway_stream_fallback_triggers_on_transport_and_unsupported_errors_only() {
        assert!(is_gateway_stream_fallback_error(
            "Could not connect to Lektor Gateway (check URL, TLS, or network)."
        ));
        assert!(is_gateway_stream_fallback_error(
            "Gateway stream interrupted."
        ));
        assert!(is_gateway_stream_fallback_error(
            "Gateway stream timed out."
        ));
        assert!(is_gateway_stream_fallback_error(
            "Empty stream response from Lektor Gateway."
        ));
        assert!(is_gateway_stream_fallback_error(
            "Lektor Gateway returned HTTP 404."
        ));
        assert!(!is_gateway_stream_fallback_error(
            "Lektor Gateway returned HTTP 401."
        ));
        assert!(!is_gateway_stream_fallback_error(
            "Lektor Gateway returned HTTP 429."
        ));
    }
}
