//! `OpenAI`-compatible Direct LLM providers (Local Ollama/LM Studio/MLX, Gemini, `OpenAI`, Mistral, Custom).

use super::http::{
    build_http_client, normalize_gemini_openai_base, normalize_openai_compat_base,
    post_with_effort_cascade, read_secret_async, MAX_SSE_BYTES, STREAM_CHUNK_TIMEOUT,
};
use super::prompt::{build_direct_system_prompt, split_direct_explanations};
use super::{RewriteInput, RewriteOutput};
use crate::secrets::SecretSlot;
use crate::settings::DesktopSettings;
use futures_util::StreamExt as _;
use lektor_core::{
    compute_word_diff, is_hijacked_output, validate_endpoint_url, LanguageCode, RewriteMode,
};
use serde::Deserialize;
use std::time::Instant;

#[derive(Deserialize)]
struct OpenAIMsg {
    content: Option<String>,
}

#[derive(Deserialize)]
struct OpenAIChoice {
    message: OpenAIMsg,
}

#[derive(Deserialize)]
struct OpenAIChatResp {
    choices: Vec<OpenAIChoice>,
}

fn resolve_openai_compat_target(
    engine: &str,
    settings: &DesktopSettings,
) -> Result<(String, String, Option<SecretSlot>, bool, String), String> {
    match engine {
        "local" => {
            let base = normalize_openai_compat_base(&settings.local_base_url, "");
            if base.is_empty() {
                return Err("Enter your Local AI Base URL in Settings.".to_owned());
            }
            let model = settings.local_model.trim().to_owned();
            if model.is_empty() {
                return Err("Enter a Local AI Model name in Settings.".to_owned());
            }
            Ok((base, model.clone(), None, false, format!("Local ({model})")))
        }
        "gemini" => {
            let base = normalize_gemini_openai_base(&settings.gemini_base_url);
            let model = if settings.gemini_model.trim().is_empty() {
                "gemini-flash-lite-latest".to_owned()
            } else {
                settings.gemini_model.trim().to_owned()
            };
            Ok((
                base,
                model.clone(),
                Some(SecretSlot::Gemini),
                true,
                format!("Gemini ({model})"),
            ))
        }
        "openai" => {
            let base = normalize_openai_compat_base(
                &settings.openai_base_url,
                "https://api.openai.com/v1",
            );
            let model = if settings.openai_model.trim().is_empty() {
                "gpt-4o-mini".to_owned()
            } else {
                settings.openai_model.trim().to_owned()
            };
            Ok((
                base,
                model.clone(),
                Some(SecretSlot::OpenAI),
                true,
                format!("OpenAI ({model})"),
            ))
        }
        "mistral" => {
            let base = normalize_openai_compat_base(
                &settings.mistral_base_url,
                "https://api.mistral.ai/v1",
            );
            let model = if settings.mistral_model.trim().is_empty() {
                "mistral-small-latest".to_owned()
            } else {
                settings.mistral_model.trim().to_owned()
            };
            Ok((
                base,
                model.clone(),
                Some(SecretSlot::Mistral),
                true,
                format!("Mistral ({model})"),
            ))
        }
        "custom" => {
            let base = normalize_openai_compat_base(&settings.custom_base_url, "");
            if base.is_empty() {
                return Err("Enter your Custom API Base URL in Settings.".to_owned());
            }
            let model = settings.custom_model.trim().to_owned();
            let label = if model.is_empty() {
                "Custom API".to_owned()
            } else {
                format!("Custom ({model})")
            };
            Ok((base, model, Some(SecretSlot::Custom), false, label))
        }
        _ => Err("Unsupported OpenAI-compatible engine.".to_owned()),
    }
}

#[allow(clippy::too_many_lines)]
pub(super) async fn call_openai_compat_stream<F>(
    engine: &str,
    settings: &DesktopSettings,
    input: &RewriteInput,
    instruction: &str,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
    on_delta: &mut F,
) -> Result<RewriteOutput, String>
where
    F: FnMut(&str) + Send,
{
    let (base_url, model, slot, requires_key, label) =
        resolve_openai_compat_target(engine, settings)?;

    let endpoint = format!("{base_url}/chat/completions");
    let secret = match slot {
        Some(s) => read_secret_async(s).await?,
        None => None,
    };
    if requires_key && secret.is_none() {
        return Err(format!("Add your {label} API key in Settings."));
    }
    validate_endpoint_url(&endpoint, requires_key || secret.is_some())?;

    let system_prompt = build_direct_system_prompt(
        input.mode,
        input.language,
        pair,
        input.formality,
        input.explain,
        !instruction.is_empty(),
        terms,
        &input.text,
    );
    let user_prompt = lektor_core::wrap_user_text(&input.text, instruction);

    let client = build_http_client(60)?;
    let started = Instant::now();
    let body = serde_json::json!({
        "model": model,
        "stream": true,
        "temperature": if input.mode == RewriteMode::FixGrammar { 0.1 } else { 0.25 },
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt}
        ]
    });

    let resp = post_with_effort_cascade(
        &client,
        &endpoint,
        secret.as_ref(),
        engine,
        &model,
        body,
        true,
        &label,
    )
    .await?;
    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        if code == 404 {
            return Err(format!(
                "{label} returned HTTP 404 (model retired or unavailable — click Test in Settings to pick an active model)."
            ));
        }
        return Err(format!("{label} returned HTTP {code}."));
    }

    let mut stream = resp.bytes_stream();
    let mut raw_buf: Vec<u8> = Vec::new();
    let mut accumulated = String::new();
    while let Some(chunk_res) = tokio::time::timeout(STREAM_CHUNK_TIMEOUT, stream.next())
        .await
        .map_err(|_| "Stream timed out.".to_owned())?
    {
        let chunk = chunk_res.map_err(|_| "Stream interrupted.".to_owned())?;
        if raw_buf.len().saturating_add(chunk.len()) > MAX_SSE_BYTES
            || accumulated.len() > MAX_SSE_BYTES
        {
            return Err("Stream response exceeded safety size limit.".to_owned());
        }
        raw_buf.extend_from_slice(&chunk);
        drain_sse_deltas(&mut raw_buf, &mut accumulated, on_delta);
    }
    if !raw_buf.is_empty() {
        raw_buf.push(b'\n');
        drain_sse_deltas(&mut raw_buf, &mut accumulated, on_delta);
    }

    if accumulated.trim().is_empty() {
        return Err("Empty stream response.".to_owned());
    }
    let (cleaned, explanations) = split_direct_explanations(&accumulated, input.explain);
    let final_text = if is_hijacked_output(&input.text, &cleaned) {
        input.text.clone()
    } else {
        cleaned
    };

    Ok(RewriteOutput {
        diff: compute_word_diff(&input.text, &final_text),
        rewritten_text: final_text,
        explanations,
        provider_label: label,
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}

fn drain_sse_deltas<F>(raw_buf: &mut Vec<u8>, accumulated: &mut String, on_delta: &mut F)
where
    F: FnMut(&str),
{
    while let Some(pos) = raw_buf.iter().position(|&b| b == b'\n') {
        let line_bytes: Vec<u8> = raw_buf.drain(..=pos).collect();
        let line = String::from_utf8_lossy(&line_bytes).trim().to_owned();
        let Some(data) = line.strip_prefix("data:") else {
            continue;
        };
        let payload = data.trim();
        if payload.is_empty() || payload == "[DONE]" {
            continue;
        }
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(payload) {
            if let Some(delta) = val["choices"][0]["delta"]["content"].as_str() {
                if !delta.is_empty() {
                    accumulated.push_str(delta);
                    on_delta(delta);
                }
            }
        }
    }
}

pub(super) async fn call_openai_compat(
    engine: &str,
    settings: &DesktopSettings,
    input: &RewriteInput,
    instruction: &str,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
) -> Result<RewriteOutput, String> {
    let (base_url, model, slot, requires_key, label) =
        resolve_openai_compat_target(engine, settings)?;

    let endpoint = format!("{base_url}/chat/completions");
    let secret = match slot {
        Some(s) => read_secret_async(s).await?,
        None => None,
    };
    if requires_key && secret.is_none() {
        return Err(format!("Add your {label} API key in Settings."));
    }
    validate_endpoint_url(&endpoint, requires_key || secret.is_some())?;

    let system_prompt = build_direct_system_prompt(
        input.mode,
        input.language,
        pair,
        input.formality,
        input.explain,
        !instruction.is_empty(),
        terms,
        &input.text,
    );
    let user_prompt = lektor_core::wrap_user_text(&input.text, instruction);

    let client = build_http_client(45)?;
    let started = Instant::now();
    let body = serde_json::json!({
        "model": model,
        "temperature": if input.mode == RewriteMode::FixGrammar { 0.1 } else { 0.25 },
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt}
        ]
    });

    let resp = post_with_effort_cascade(
        &client,
        &endpoint,
        secret.as_ref(),
        engine,
        &model,
        body,
        false,
        &label,
    )
    .await?;
    let status = resp.status();
    if !status.is_success() {
        let code = status.as_u16();
        if code == 404 {
            return Err(format!(
                "{label} returned HTTP 404 (model retired or unavailable — click Test in Settings to pick an active model)."
            ));
        }
        return Err(format!("{label} returned HTTP {code}."));
    }

    let parsed: OpenAIChatResp = resp
        .json()
        .await
        .map_err(|_| format!("Malformed response from {label}."))?;
    let raw = parsed
        .choices
        .into_iter()
        .next()
        .and_then(|c| c.message.content)
        .unwrap_or_default();
    let (cleaned, explanations) = split_direct_explanations(&raw, input.explain);
    let final_text = if is_hijacked_output(&input.text, &cleaned) {
        input.text.clone()
    } else {
        cleaned
    };

    Ok(RewriteOutput {
        diff: compute_word_diff(&input.text, &final_text),
        rewritten_text: final_text,
        explanations,
        provider_label: label,
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}
