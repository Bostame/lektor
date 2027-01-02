//! Loopback (`127.0.0.1`) Local AI auto-discovery and zero-telemetry GitHub Releases update check.

use super::http::{build_http_client, is_non_chat_model};
use super::{DiscoveredLocalRuntime, OllamaPullProgress, OllamaStatus};
use futures_util::StreamExt as _;
use lektor_core::{parse_github_release_json, ReleaseInfo};
use std::time::Duration;

const CURATED_OLLAMA_MODELS: &[&str] = &["qwen2.5:3b", "qwen2.5:7b-instruct"];

pub fn is_allowed_ollama_pull_model(model: &str) -> bool {
    CURATED_OLLAMA_MODELS.contains(&model.trim())
}

/// Best-effort safe system RAM detection in GiB (zero `unsafe_code`, zero subprocesses).
pub fn detect_system_ram_gb() -> u64 {
    #[cfg(target_os = "linux")]
    {
        if let Ok(content) = std::fs::read_to_string("/proc/meminfo") {
            for line in content.lines() {
                if let Some(rest) = line.strip_prefix("MemTotal:") {
                    if let Some(kb) = rest
                        .split_whitespace()
                        .next()
                        .and_then(|s| s.parse::<u64>().ok())
                    {
                        return kb / (1024 * 1024);
                    }
                }
            }
        }
        0
    }
    #[cfg(not(target_os = "linux"))]
    {
        0
    }
}

/// Probes strictly `http://127.0.0.1:11434/api/tags` to distinguish Ollama running with 0 models
/// from Ollama not installed/running.
pub async fn check_ollama_status() -> OllamaStatus {
    let system_ram_gb = detect_system_ram_gb();
    let Ok(client) = build_http_client(2) else {
        return OllamaStatus {
            running: false,
            models: Vec::new(),
            system_ram_gb,
        };
    };
    let Ok(resp) = client.get("http://127.0.0.1:11434/api/tags").send().await else {
        return OllamaStatus {
            running: false,
            models: Vec::new(),
            system_ram_gb,
        };
    };
    if !resp.status().is_success() {
        return OllamaStatus {
            running: false,
            models: Vec::new(),
            system_ram_gb,
        };
    }
    let models = resp
        .json::<serde_json::Value>()
        .await
        .ok()
        .map(|val| {
            val["models"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["name"].as_str().map(str::to_owned))
                .filter(|name| !is_non_chat_model(name, "local"))
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    OllamaStatus {
        running: true,
        models,
        system_ram_gb,
    }
}

/// Streams `POST http://127.0.0.1:11434/api/pull` for one of Lektor's curated allowlisted models.
pub async fn pull_ollama_model<F>(model: &str, mut on_progress: F) -> Result<String, String>
where
    F: FnMut(OllamaPullProgress),
{
    let clean_model = model.trim();
    if !is_allowed_ollama_pull_model(clean_model) {
        return Err("Model is not in Lektor's curated Ollama allowlist.".to_owned());
    }
    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(5))
        .build()
        .map_err(|_| "Failed to initialize local HTTP client.".to_owned())?;
    let resp = client
        .post("http://127.0.0.1:11434/api/pull")
        .json(&serde_json::json!({ "name": clean_model, "stream": true }))
        .send()
        .await
        .map_err(|_| "Could not reach Ollama on 127.0.0.1:11434.".to_owned())?;
    if !resp.status().is_success() {
        return Err(format!("Ollama returned HTTP {}.", resp.status().as_u16()));
    }

    let mut stream = resp.bytes_stream();
    let mut line_buf: Vec<u8> = Vec::new();
    let mut saw_success = false;
    while let Some(chunk_res) = tokio::time::timeout(Duration::from_secs(60), stream.next())
        .await
        .map_err(|_| "Ollama model download timed out.".to_owned())?
    {
        let chunk = chunk_res.map_err(|_| "Connection lost while downloading model.".to_owned())?;
        if line_buf.len().saturating_add(chunk.len()) > 64 * 1024 {
            return Err("Unexpected response size from Ollama.".to_owned());
        }
        line_buf.extend_from_slice(&chunk);
        while let Some(pos) = line_buf.iter().position(|&b| b == b'\n') {
            let line_bytes: Vec<u8> = line_buf.drain(..=pos).collect();
            let line = String::from_utf8_lossy(&line_bytes);
            if let Some(ev) = parse_pull_progress_line(clean_model, &line)? {
                if ev.status.eq_ignore_ascii_case("success") {
                    saw_success = true;
                }
                on_progress(ev);
            }
        }
    }
    if !line_buf.is_empty() {
        let line = String::from_utf8_lossy(&line_buf);
        if let Some(ev) = parse_pull_progress_line(clean_model, &line)? {
            if ev.status.eq_ignore_ascii_case("success") {
                saw_success = true;
            }
            on_progress(ev);
        }
    }
    if !saw_success {
        return Err("Ollama model download ended before completion.".to_owned());
    }
    Ok(clean_model.to_owned())
}

fn parse_pull_progress_line(model: &str, line: &str) -> Result<Option<OllamaPullProgress>, String> {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
        return Ok(None);
    };
    if let Some(err) = val["error"]
        .as_str()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        return Err(err.to_owned());
    }
    let status = val["status"].as_str().unwrap_or("").trim().to_owned();
    let total = val["total"].as_u64().unwrap_or(0);
    let completed = val["completed"].as_u64().unwrap_or(0);
    let percent = if total > 0 {
        let pct = completed.saturating_mul(100) / total;
        Some(u8::try_from(pct.min(100)).unwrap_or(100))
    } else if status.eq_ignore_ascii_case("success") {
        Some(100)
    } else {
        None
    };
    Ok(Some(OllamaPullProgress {
        model: model.to_owned(),
        status,
        completed,
        total,
        percent,
    }))
}

/// Strictly loopback (`127.0.0.1`) auto-discovery for local Ollama, LM Studio, and MLX/llama.cpp runtimes (`SEC-07`).
pub async fn detect_local_ai() -> Vec<DiscoveredLocalRuntime> {
    let Ok(client) = build_http_client(2) else {
        return Vec::new();
    };
    let probe_ollama = async {
        let resp = client
            .get("http://127.0.0.1:11434/api/tags")
            .send()
            .await
            .ok()?;
        if !resp.status().is_success() {
            return None;
        }
        let val = resp.json::<serde_json::Value>().await.ok()?;
        let models: Vec<String> = val["models"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|m| m["name"].as_str().map(str::to_owned))
            .filter(|name| !is_non_chat_model(name, "local"))
            .collect();
        if models.is_empty() {
            return None;
        }
        let rec = pick_recommended_model(&models);
        Some(DiscoveredLocalRuntime {
            name: "Ollama".to_owned(),
            base_url: "http://127.0.0.1:11434/v1".to_owned(),
            models,
            recommended_model: rec,
        })
    };
    let probe_openai_local = |name: &'static str, url: &'static str| {
        let client = &client;
        async move {
            let models_url = format!("{url}/models");
            let resp = client.get(&models_url).send().await.ok()?;
            if !resp.status().is_success() {
                return None;
            }
            let val = resp.json::<serde_json::Value>().await.ok()?;
            let models: Vec<String> = val["data"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["id"].as_str().map(str::to_owned))
                .filter(|id| !is_non_chat_model(id, "local"))
                .collect();
            if models.is_empty() {
                return None;
            }
            let rec = pick_recommended_model(&models);
            Some(DiscoveredLocalRuntime {
                name: name.to_owned(),
                base_url: url.to_owned(),
                models,
                recommended_model: rec,
            })
        }
    };
    let (ollama, lm_studio, mlx) = tokio::join!(
        probe_ollama,
        probe_openai_local("LM Studio", "http://127.0.0.1:1234/v1"),
        probe_openai_local("Local MLX / llama.cpp", "http://127.0.0.1:8080/v1"),
    );
    [ollama, lm_studio, mlx].into_iter().flatten().collect()
}

fn pick_recommended_model(models: &[String]) -> Option<String> {
    models
        .iter()
        .find(|m| m.to_ascii_lowercase().contains("qwen"))
        .or_else(|| models.first())
        .cloned()
}

/// On-demand, zero-telemetry GitHub Releases update check (`SEC-07`).
pub async fn check_latest_release() -> Result<Option<ReleaseInfo>, String> {
    let client = build_http_client(10)?;
    let resp = client
        .get("https://api.github.com/repos/Bostame/lektor/releases/latest")
        .timeout(Duration::from_secs(10))
        .header("Accept", "application/vnd.github+json")
        .send()
        .await
        .map_err(|_| "Could not check GitHub Releases.".to_owned())?;
    if !resp.status().is_success() {
        return Err(format!(
            "GitHub API returned HTTP {}.",
            resp.status().as_u16()
        ));
    }
    let bytes = resp
        .bytes()
        .await
        .map_err(|_| "Failed to read GitHub Releases response.".to_owned())?;
    Ok(parse_github_release_json(&bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ollama_pull_allowlist_only_accepts_curated_models() {
        assert!(is_allowed_ollama_pull_model("qwen2.5:3b"));
        assert!(is_allowed_ollama_pull_model("qwen2.5:7b-instruct"));
        assert!(!is_allowed_ollama_pull_model("evil/model:latest"));
        assert!(!is_allowed_ollama_pull_model(""));
    }

    #[test]
    fn parse_pull_progress_line_tracks_percent_and_errors() -> Result<(), String> {
        let mid = parse_pull_progress_line(
            "qwen2.5:3b",
            r#"{"status":"pulling abc","total":1000,"completed":420}"#,
        )?
        .ok_or_else(|| "expected progress".to_owned())?;
        assert_eq!(mid.percent, Some(42));
        assert_eq!(mid.status, "pulling abc");

        let done = parse_pull_progress_line("qwen2.5:3b", r#"{"status":"success"}"#)?
            .ok_or_else(|| "expected success".to_owned())?;
        assert_eq!(done.percent, Some(100));

        assert!(parse_pull_progress_line("qwen2.5:3b", r#"{"error":"disk full"}"#).is_err());
        Ok(())
    }
}
