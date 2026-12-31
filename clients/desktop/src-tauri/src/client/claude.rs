//! Native Anthropic Claude Direct API client (streaming and non-streaming).

use super::http::{
    build_http_client, normalize_claude_root, read_secret_async, MAX_SSE_BYTES,
    STREAM_CHUNK_TIMEOUT,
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
struct ClaudeBlock {
    text: Option<String>,
}

#[derive(Deserialize)]
struct ClaudeResp {
    content: Option<Vec<ClaudeBlock>>,
}

#[allow(clippy::too_many_lines)]
pub(super) async fn call_claude_stream<F>(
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
    let key = read_secret_async(SecretSlot::Claude)
        .await?
        .ok_or_else(|| "Add your Anthropic Claude API key in Settings.".to_owned())?;
    let model = if settings.claude_model.trim().is_empty() {
        "claude-3-5-haiku-latest"
    } else {
        settings.claude_model.trim()
    };
    let root = normalize_claude_root(&settings.claude_base_url);
    let endpoint = format!("{root}/v1/messages");
    validate_endpoint_url(&endpoint, true)?;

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
        "max_tokens": 4096,
        "stream": true,
        "temperature": if input.mode == RewriteMode::FixGrammar { 0.1 } else { 0.25 },
        "system": system_prompt,
        "messages": [{"role": "user", "content": user_prompt}]
    });

    let resp = client
        .post(&endpoint)
        .header("x-api-key", key.as_str())
        .header("anthropic-version", "2023-06-01")
        .header("Accept", "text/event-stream")
        .json(&body)
        .send()
        .await
        .map_err(|_| "Could not reach Anthropic Claude API.".to_owned())?;
    if !resp.status().is_success() {
        return Err(format!(
            "Anthropic API returned HTTP {}.",
            resp.status().as_u16()
        ));
    }

    let mut stream = resp.bytes_stream();
    let mut raw_buf: Vec<u8> = Vec::new();
    let mut accumulated = String::new();
    while let Some(chunk_res) = tokio::time::timeout(STREAM_CHUNK_TIMEOUT, stream.next())
        .await
        .map_err(|_| "Claude stream timed out.".to_owned())?
    {
        let chunk = chunk_res.map_err(|_| "Claude stream interrupted.".to_owned())?;
        if raw_buf.len().saturating_add(chunk.len()) > MAX_SSE_BYTES
            || accumulated.len() > MAX_SSE_BYTES
        {
            return Err("Claude stream response exceeded safety size limit.".to_owned());
        }
        raw_buf.extend_from_slice(&chunk);
        drain_claude_sse_deltas(&mut raw_buf, &mut accumulated, on_delta);
    }
    if !raw_buf.is_empty() {
        raw_buf.push(b'\n');
        drain_claude_sse_deltas(&mut raw_buf, &mut accumulated, on_delta);
    }

    if accumulated.trim().is_empty() {
        return Err("Empty stream response from Anthropic API.".to_owned());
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
        provider_label: format!("Claude ({model})"),
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}

fn drain_claude_sse_deltas<F>(raw_buf: &mut Vec<u8>, accumulated: &mut String, on_delta: &mut F)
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
        if payload.is_empty() {
            continue;
        }
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(payload) {
            if val["type"].as_str() == Some("content_block_delta") {
                if let Some(delta) = val["delta"]["text"].as_str() {
                    if !delta.is_empty() {
                        accumulated.push_str(delta);
                        on_delta(delta);
                    }
                }
            }
        }
    }
}

pub(super) async fn call_claude(
    settings: &DesktopSettings,
    input: &RewriteInput,
    instruction: &str,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
) -> Result<RewriteOutput, String> {
    let key = read_secret_async(SecretSlot::Claude)
        .await?
        .ok_or_else(|| "Add your Anthropic Claude API key in Settings.".to_owned())?;
    let model = if settings.claude_model.trim().is_empty() {
        "claude-3-5-haiku-latest"
    } else {
        settings.claude_model.trim()
    };
    let root = normalize_claude_root(&settings.claude_base_url);
    let endpoint = format!("{root}/v1/messages");
    validate_endpoint_url(&endpoint, true)?;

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
        "max_tokens": 4096,
        "temperature": if input.mode == RewriteMode::FixGrammar { 0.1 } else { 0.25 },
        "system": system_prompt,
        "messages": [{"role": "user", "content": user_prompt}]
    });

    let resp = client
        .post(&endpoint)
        .header("x-api-key", key.as_str())
        .header("anthropic-version", "2023-06-01")
        .json(&body)
        .send()
        .await
        .map_err(|_| "Could not reach Anthropic Claude API.".to_owned())?;
    let status = resp.status();
    if !status.is_success() {
        return Err(format!("Anthropic API returned HTTP {}.", status.as_u16()));
    }

    let parsed: ClaudeResp = resp
        .json()
        .await
        .map_err(|_| "Malformed response from Anthropic API.".to_owned())?;
    let raw = parsed
        .content
        .and_then(|c| c.into_iter().next())
        .and_then(|b| b.text)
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
        provider_label: format!("Claude ({model})"),
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}
