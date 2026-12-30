//! Loopback (`127.0.0.1`) Local AI auto-discovery and zero-telemetry GitHub Releases update check.

use super::http::{build_http_client, is_non_chat_model};
use super::DiscoveredLocalRuntime;
use lektor_core::{parse_github_release_json, ReleaseInfo};
use std::time::Duration;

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
