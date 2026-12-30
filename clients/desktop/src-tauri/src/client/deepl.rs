//! Native `DeepL` API v2 translation client with formality and `<keep>` protected-term XML wrapping.

use super::http::{build_http_client, read_secret_async};
use super::{RewriteInput, RewriteOutput};
use crate::secrets::SecretSlot;
use crate::settings::DesktopSettings;
use lektor_core::{
    compute_word_diff, language_meta, resolve_translation_target, validate_endpoint_url,
    FormalityLevel, LanguageCode,
};
use reqwest::Client;
use serde::Deserialize;
use std::time::Instant;

#[derive(Deserialize)]
struct DeepLItem {
    text: String,
    #[serde(default)]
    detected_source_language: String,
}

#[derive(Deserialize)]
struct DeepLResp {
    translations: Vec<DeepLItem>,
}

pub(super) async fn call_deepl(
    settings: &DesktopSettings,
    input: &RewriteInput,
    pair: (LanguageCode, LanguageCode),
    terms: &[String],
) -> Result<RewriteOutput, String> {
    let key = read_secret_async(SecretSlot::DeepL)
        .await?
        .ok_or_else(|| "Add your DeepL API key in Settings → Per-Action Routing.".to_owned())?;
    let custom_base = settings.deepl_base_url.trim().trim_end_matches('/');
    let endpoint = if !custom_base.is_empty() {
        if custom_base.ends_with("/translate") {
            custom_base.to_owned()
        } else if custom_base.ends_with("/v2") {
            format!("{custom_base}/translate")
        } else {
            format!("{custom_base}/v2/translate")
        }
    } else if key.ends_with(":fx") {
        "https://api-free.deepl.com/v2/translate".to_owned()
    } else {
        "https://api.deepl.com/v2/translate".to_owned()
    };
    validate_endpoint_url(&endpoint, true)?;

    let client = build_http_client(30)?;
    let started = Instant::now();
    let initial_target = resolve_translation_target(&input.text, input.language, pair);

    let (mut translated, detected) = send_deepl_once(
        &client,
        &endpoint,
        key.as_str(),
        &input.text,
        initial_target,
        input.formality,
        terms,
    )
    .await?;

    // 1-shot DeepL Auto self-correction: if DeepL detected the same language we targeted,
    // flip to the opposite language in `pair` and retry once.
    if input.language == LanguageCode::Auto && !detected.is_empty() {
        let initial_code = language_meta(initial_target).map_or("", |m| m.code_str);
        if !initial_code.is_empty() && detected.starts_with(initial_code) {
            let flipped = if initial_target == pair.0 {
                pair.1
            } else {
                pair.0
            };
            if language_meta(flipped)
                .and_then(|m| m.deepl_target)
                .is_some()
            {
                if let Ok((retry_text, _)) = send_deepl_once(
                    &client,
                    &endpoint,
                    key.as_str(),
                    &input.text,
                    flipped,
                    input.formality,
                    terms,
                )
                .await
                {
                    translated = retry_text;
                }
            }
        }
    }

    Ok(RewriteOutput {
        diff: compute_word_diff(&input.text, &translated),
        rewritten_text: translated,
        explanations: Vec::new(),
        provider_label: "DeepL API".to_owned(),
        latency_ms: u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    })
}

async fn send_deepl_once(
    client: &Client,
    endpoint: &str,
    api_key: &str,
    text: &str,
    target: LanguageCode,
    formality: FormalityLevel,
    terms: &[String],
) -> Result<(String, String), String> {
    let meta =
        language_meta(target).ok_or_else(|| "Target language is not supported.".to_owned())?;
    let deepl_target = meta.deepl_target.ok_or_else(|| {
        format!(
            "DeepL API does not support {} yet. Switch Translate to an AI engine in Settings.",
            meta.name
        )
    })?;

    let (payload_text, use_xml) = wrap_deepl_protected_terms(text, terms);
    let mut body = serde_json::json!({
        "text": [payload_text],
        "target_lang": deepl_target,
        "preserve_formatting": true,
    });
    if meta.deepl_supports_formality {
        match formality {
            FormalityLevel::Formal => body["formality"] = serde_json::json!("prefer_more"),
            FormalityLevel::Informal => body["formality"] = serde_json::json!("prefer_less"),
            FormalityLevel::Auto => {}
        }
    }
    if use_xml {
        body["tag_handling"] = serde_json::json!("xml");
        body["ignore_tags"] = serde_json::json!(["keep"]);
    }

    let resp = client
        .post(endpoint)
        .header("Authorization", format!("DeepL-Auth-Key {api_key}"))
        .json(&body)
        .send()
        .await
        .map_err(|_| "Could not reach DeepL API.".to_owned())?;
    let status = resp.status();
    if !status.is_success() {
        return Err(format!("DeepL API returned HTTP {}.", status.as_u16()));
    }

    let parsed: DeepLResp = resp
        .json()
        .await
        .map_err(|_| "Malformed response from DeepL API.".to_owned())?;
    let first = parsed
        .translations
        .into_iter()
        .next()
        .ok_or_else(|| "Empty translation returned by DeepL API.".to_owned())?;
    let mut translated = first.text.trim().to_owned();
    if use_xml {
        translated = translated
            .replace("<keep>", "")
            .replace("</keep>", "")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&amp;", "&");
    }
    Ok((
        translated,
        first.detected_source_language.to_ascii_lowercase(),
    ))
}

fn is_word_boundary_match(haystack: &str, pos: usize, needle: &str) -> bool {
    let starts_alnum = needle.chars().next().is_some_and(char::is_alphanumeric);
    let ends_alnum = needle.chars().last().is_some_and(char::is_alphanumeric);
    let before_ok = !starts_alnum
        || haystack[..pos]
            .chars()
            .next_back()
            .is_none_or(|c| !c.is_alphanumeric());
    let after_ok = !ends_alnum
        || haystack[pos + needle.len()..]
            .chars()
            .next()
            .is_none_or(|c| !c.is_alphanumeric());
    before_ok && after_ok
}

fn wrap_deepl_protected_terms(text: &str, terms: &[String]) -> (String, bool) {
    if terms.is_empty() {
        return (text.to_owned(), false);
    }
    let escaped = text
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;");
    let mut ordered: Vec<String> = terms
        .iter()
        .map(|t| {
            t.replace('&', "&amp;")
                .replace('<', "&lt;")
                .replace('>', "&gt;")
        })
        .filter(|t| !t.is_empty())
        .collect();
    ordered.sort_by_key(|t| std::cmp::Reverse(t.len()));
    let mut out = String::with_capacity(escaped.len() + 32);
    let mut pos = 0;
    let mut matched = false;
    while pos < escaped.len() {
        let rest = &escaped[pos..];
        if let Some(found) = ordered
            .iter()
            .find(|t| rest.starts_with(t.as_str()) && is_word_boundary_match(&escaped, pos, t))
        {
            out.push_str("<keep>");
            out.push_str(found);
            out.push_str("</keep>");
            pos += found.len();
            matched = true;
        } else if let Some(ch) = rest.chars().next() {
            out.push(ch);
            pos += ch.len_utf8();
        } else {
            break;
        }
    }
    if matched {
        (out, true)
    } else {
        (text.to_owned(), false)
    }
}
