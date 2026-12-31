//! Lektor Self-Hosted Gateway client (`/v1/rewrite`, `/v1/rewrite/stream`, `/v1/providers`).

use super::http::{
    build_http_client, describe_net_error, normalize_gateway_base, read_secret_async,
    resolve_secret_for_url, MAX_SSE_BYTES, STREAM_CHUNK_TIMEOUT,
};
use super::{GatewayProviderInfo, RewriteInput, RewriteOutput};
use crate::secrets::SecretSlot;
use crate::settings::DesktopSettings;
use futures_util::StreamExt as _;
use lektor_core::{
    compute_word_diff, is_hijacked_output, strip_chat_preamble, validate_endpoint_url, LanguageCode,
};
use serde::Deserialize;
use std::time::{Duration, Instant};

#[derive(Deserialize)]
struct GwResp {
    rewritten_text: String,
    #[serde(default)]
    explanations: Vec<String>,
    #[serde(default)]
    provider: String,
    #[serde(default)]
    model: String,
}

#[allow(clippy::too_many_lines)]
pub(super) async fn call_gateway_stream<F>(
    settings: &DesktopSettings,
    input: &RewriteInput,
    instruction: &str,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
    provider_id: Option<&str>,
    on_delta: &mut F,
) -> Result<RewriteOutput, String>
where
    F: FnMut(&str) + Send,
{
    let base = normalize_gateway_base(&settings.gateway_url);
    let endpoint = format!("{base}/v1/rewrite/stream");
    let has_key = read_secret_async(SecretSlot::Gateway).await?;
    validate_endpoint_url(&endpoint, has_key.is_some())?;

    let client = build_http_client(60)?;
    let started = Instant::now();
    let mut payload = serde_json::json!({
        "text": input.text,
        "mode": input.mode,
        "language": input.language,
        "language_pair": [pair.0, pair.1],
        "formality": input.formality,
        "explain": input.explain,
        "instruction": instruction,
        "protected_terms": terms,
    });
    if let Some(prov) = provider_id {
        if !prov.is_empty() {
            payload["provider"] = serde_json::json!(prov);
        }
    }

    let mut req = client.post(&endpoint).json(&payload);
    if let Some(key) = has_key {
        req = req.header("Authorization", format!("Bearer {}", key.as_str()));
    }

    let resp = req
        .send()
        .await
        .map_err(|e| describe_net_error("Lektor Gateway", &e))?;
    if !resp.status().is_success() {
        return Err(format!(
            "Lektor Gateway returned HTTP {}.",
            resp.status().as_u16()
        ));
    }

    let mut stream = resp.bytes_stream();
    let mut raw_buf: Vec<u8> = Vec::new();
    let mut current_event = String::new();
    let mut accumulated = String::new();
    let mut final_resp: Option<GwResp> = None;

    while let Some(chunk_res) = tokio::time::timeout(STREAM_CHUNK_TIMEOUT, stream.next())
        .await
        .map_err(|_| "Gateway stream timed out.".to_owned())?
    {
        let chunk = chunk_res.map_err(|_| "Gateway stream interrupted.".to_owned())?;
        if raw_buf.len().saturating_add(chunk.len()) > MAX_SSE_BYTES
            || accumulated.len() > MAX_SSE_BYTES
        {
            return Err("Gateway stream exceeded safety size limit.".to_owned());
        }
        raw_buf.extend_from_slice(&chunk);
        drain_gateway_sse(
            &mut raw_buf,
            &mut current_event,
            &mut accumulated,
            &mut final_resp,
            on_delta,
        )?;
    }
    if !raw_buf.is_empty() {
        raw_buf.push(b'\n');
        drain_gateway_sse(
            &mut raw_buf,
            &mut current_event,
            &mut accumulated,
            &mut final_resp,
            on_delta,
        )?;
    }

    if let Some(data) = final_resp {
        let cleaned = strip_chat_preamble(&data.rewritten_text);
        let final_text = if is_hijacked_output(&input.text, &cleaned) {
            input.text.clone()
        } else {
            cleaned
        };
        let display_label = format_gateway_result_label(&data.provider, &data.model);
        return Ok(RewriteOutput {
            diff: compute_word_diff(&input.text, &final_text),
            rewritten_text: final_text,
            explanations: data.explanations,
            provider_label: display_label,
            latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
        });
    }

    if accumulated.trim().is_empty() {
        return Err("Empty stream response from Lektor Gateway.".to_owned());
    }
    let cleaned = strip_chat_preamble(&accumulated);
    let final_text = if is_hijacked_output(&input.text, &cleaned) {
        input.text.clone()
    } else {
        cleaned
    };
    Ok(RewriteOutput {
        diff: compute_word_diff(&input.text, &final_text),
        rewritten_text: final_text,
        explanations: Vec::new(),
        provider_label: "Self-Hosted".to_owned(),
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}

fn drain_gateway_sse<F>(
    raw_buf: &mut Vec<u8>,
    current_event: &mut String,
    accumulated: &mut String,
    final_resp: &mut Option<GwResp>,
    on_delta: &mut F,
) -> Result<(), String>
where
    F: FnMut(&str),
{
    while let Some(pos) = raw_buf.iter().position(|&b| b == b'\n') {
        let line_bytes: Vec<u8> = raw_buf.drain(..=pos).collect();
        let line = String::from_utf8_lossy(&line_bytes)
            .trim_end_matches('\r')
            .trim()
            .to_owned();
        if line.is_empty() {
            current_event.clear();
            continue;
        }
        if let Some(ev) = line.strip_prefix("event:") {
            current_event.clear();
            current_event.push_str(ev.trim());
            continue;
        }
        let Some(data_raw) = line.strip_prefix("data:") else {
            continue;
        };
        let payload = data_raw.trim();
        if payload.is_empty() {
            continue;
        }
        match current_event.as_str() {
            "done" => {
                if let Ok(parsed) = serde_json::from_str::<GwResp>(payload) {
                    *final_resp = Some(parsed);
                }
            }
            "error" => {
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(payload) {
                    if let Some(detail) = val["detail"].as_str() {
                        return Err(detail.to_owned());
                    }
                }
                return Err("Lektor Gateway streaming error.".to_owned());
            }
            _ => {
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(payload) {
                    if let Some(delta) = val["delta"].as_str() {
                        if !delta.is_empty() {
                            accumulated.push_str(delta);
                            on_delta(delta);
                        }
                    }
                }
            }
        }
    }
    Ok(())
}

pub(super) async fn call_gateway(
    settings: &DesktopSettings,
    input: &RewriteInput,
    instruction: &str,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
    provider_id: Option<&str>,
) -> Result<RewriteOutput, String> {
    let base = normalize_gateway_base(&settings.gateway_url);
    let endpoint = format!("{base}/v1/rewrite");
    let has_key = read_secret_async(SecretSlot::Gateway).await?;
    validate_endpoint_url(&endpoint, has_key.is_some())?;

    let client = build_http_client(45)?;
    let started = Instant::now();
    let mut payload = serde_json::json!({
        "text": input.text,
        "mode": input.mode,
        "language": input.language,
        "language_pair": [pair.0, pair.1],
        "formality": input.formality,
        "explain": input.explain,
        "instruction": instruction,
        "protected_terms": terms,
    });
    if let Some(prov) = provider_id {
        if !prov.is_empty() {
            payload["provider"] = serde_json::json!(prov);
        }
    }

    let mut req = client.post(&endpoint).json(&payload);
    if let Some(key) = has_key {
        req = req.header("Authorization", format!("Bearer {}", key.as_str()));
    }

    let resp = req
        .send()
        .await
        .map_err(|e| describe_net_error("Lektor Gateway", &e))?;
    let status = resp.status();
    if !status.is_success() {
        return Err(format!("Lektor Gateway returned HTTP {}.", status.as_u16()));
    }

    let data: GwResp = resp
        .json()
        .await
        .map_err(|_| "Malformed response from Lektor Gateway.".to_owned())?;
    let cleaned = strip_chat_preamble(&data.rewritten_text);
    let final_text = if is_hijacked_output(&input.text, &cleaned) {
        input.text.clone()
    } else {
        cleaned
    };

    let display_label = format_gateway_result_label(&data.provider, &data.model);

    Ok(RewriteOutput {
        diff: compute_word_diff(&input.text, &final_text),
        rewritten_text: final_text,
        explanations: data.explanations,
        provider_label: display_label,
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}

fn format_gateway_result_label(provider: &str, model: &str) -> String {
    let base = match provider.trim().to_ascii_lowercase().as_str() {
        "self-hosted" | "homelab" | "" => "Self-Hosted",
        "deepl" => return "DeepL API".to_owned(),
        "gemini" => "Gemini",
        "claude" => "Claude",
        "openai" => "OpenAI",
        "mistral" => "Mistral",
        other => {
            if model.trim().is_empty() {
                return other.to_owned();
            }
            return format!("{other} ({})", model.trim());
        }
    };
    let clean_model = model.trim();
    if clean_model.is_empty() {
        base.to_owned()
    } else {
        format!("{base} ({clean_model})")
    }
}

/// Fetches live configured providers & models from `GET <gateway>/v1/providers`.
pub async fn fetch_gateway_providers(
    settings: &DesktopSettings,
    draft_url: Option<&str>,
    draft_key: Option<&str>,
) -> Result<Vec<GatewayProviderInfo>, String> {
    let base = normalize_gateway_base(
        draft_url
            .map(str::trim)
            .filter(|u| !u.is_empty())
            .unwrap_or(&settings.gateway_url),
    );
    if base.is_empty() {
        return Ok(Vec::new());
    }
    let saved_base = normalize_gateway_base(&settings.gateway_url);
    let endpoint = format!("{base}/v1/providers");
    let effective_key =
        resolve_secret_for_url(SecretSlot::Gateway, draft_key, &base, &saved_base).await?;
    validate_endpoint_url(&endpoint, effective_key.is_some())?;

    let client = build_http_client(10)?;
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
    resp.json::<Vec<GatewayProviderInfo>>()
        .await
        .map_err(|_| "Malformed provider list from Lektor Gateway.".to_owned())
}
