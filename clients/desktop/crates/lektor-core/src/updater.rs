use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const TRUSTED_RELEASE_PREFIX: &str = "https://github.com/Bostame/lektor/releases/";

/// Verified GitHub Release metadata (`SEC-07`, zero-telemetry on-demand update checker).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReleaseInfo {
    pub version: String,
    pub html_url: String,
    pub checksums_url: Option<String>,
    pub assets: Vec<ReleaseAsset>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReleaseAsset {
    pub name: String,
    pub download_url: String,
}

#[derive(Deserialize)]
struct RawRelease {
    tag_name: Option<String>,
    html_url: Option<String>,
    draft: Option<bool>,
    prerelease: Option<bool>,
    assets: Option<Vec<RawAsset>>,
}

#[derive(Deserialize)]
struct RawAsset {
    name: Option<String>,
    browser_download_url: Option<String>,
}

/// Compares two semantic version strings (`"v0.8.0"` vs `"0.7.6"`).
pub fn is_newer_version(candidate: &str, current: &str) -> bool {
    let parse = |s: &str| -> (u32, u32, u32) {
        let clean = s
            .trim()
            .trim_start_matches(['v', 'V'])
            .split(['-', '+'])
            .next()
            .unwrap_or("");
        let mut parts = clean.split('.').map(|p| p.parse::<u32>().unwrap_or(0));
        (
            parts.next().unwrap_or(0),
            parts.next().unwrap_or(0),
            parts.next().unwrap_or(0),
        )
    };
    parse(candidate) > parse(current)
}

/// Parses GitHub Releases JSON, rejecting drafts, prereleases, and any untrusted URL (`SEC-07`).
pub fn parse_github_release_json(json_bytes: &[u8]) -> Option<ReleaseInfo> {
    let raw: RawRelease = serde_json::from_slice(json_bytes).ok()?;
    if raw.draft.unwrap_or(false) || raw.prerelease.unwrap_or(false) {
        return None;
    }
    let tag = raw.tag_name?.trim().trim_start_matches('v').to_owned();
    let html_url = raw.html_url?;
    if tag.is_empty() || !html_url.starts_with(TRUSTED_RELEASE_PREFIX) {
        return None;
    }

    let mut checksums_url = None;
    let mut assets = Vec::new();
    for a in raw.assets.unwrap_or_default() {
        let (Some(name), Some(url)) = (a.name, a.browser_download_url) else {
            continue;
        };
        if !url.starts_with(TRUSTED_RELEASE_PREFIX)
            || name.contains('/')
            || name.contains('\\')
            || name.contains("..")
        {
            continue;
        }
        if name == "SHA256SUMS.txt" {
            checksums_url = Some(url);
        } else {
            assets.push(ReleaseAsset {
                name,
                download_url: url,
            });
        }
    }

    Some(ReleaseInfo {
        version: tag,
        html_url,
        checksums_url,
        assets,
    })
}

/// Computes lowercase hex SHA-256 digest for release artifact verification.
pub fn sha256_hex(data: &[u8]) -> String {
    let digest = Sha256::digest(data);
    let mut out = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{byte:02x}");
    }
    out
}

/// Extracts a valid 64-hex-char SHA-256 entry for `asset_name` from `SHA256SUMS.txt`.
pub fn parse_expected_sha256(sums_text: &str, asset_name: &str) -> Option<String> {
    for line in sums_text.lines() {
        let mut parts = line.split_whitespace();
        let Some(hash) = parts.next() else {
            continue;
        };
        let Some(name) = parts.next().map(|n| n.trim_start_matches('*')) else {
            continue;
        };
        if name == asset_name && hash.len() == 64 && hash.chars().all(|c| c.is_ascii_hexdigit()) {
            return Some(hash.to_ascii_lowercase());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_cleanly() {
        assert!(is_newer_version("v0.8.0", "0.7.6"));
        assert!(is_newer_version("0.10.0", "0.9.9"));
        assert!(!is_newer_version("v0.7.6", "0.7.6"));
        assert!(!is_newer_version("0.7.5", "0.7.6"));
    }

    #[test]
    fn parses_trusted_release_and_rejects_evil_urls() {
        let valid = br#"{
            "tag_name": "v0.8.0",
            "html_url": "https://github.com/Bostame/lektor/releases/tag/v0.8.0",
            "draft": false,
            "prerelease": false,
            "assets": [
                {"name": "Lektor-Windows-x64-v0.8.0.msi", "browser_download_url": "https://github.com/Bostame/lektor/releases/download/v0.8.0/Lektor-Windows-x64-v0.8.0.msi"},
                {"name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/Bostame/lektor/releases/download/v0.8.0/SHA256SUMS.txt"},
                {"name": "evil.msi", "browser_download_url": "https://evil.example.com/evil.msi"}
            ]
        }"#;
        let parsed = parse_github_release_json(valid);
        assert!(parsed.is_some());
        if let Some(info) = parsed {
            assert_eq!(info.version, "0.8.0");
            assert_eq!(info.assets.len(), 1);
            assert!(info.checksums_url.is_some());
        }

        let untrusted = br#"{"tag_name":"v9.9.9","html_url":"https://evil.example.com/r","draft":false,"prerelease":false}"#;
        assert!(parse_github_release_json(untrusted).is_none());
    }

    #[test]
    fn verifies_sha256_sums_format() {
        let digest = sha256_hex(b"lektor-verified-payload");
        assert_eq!(digest.len(), 64);
        let sums = format!("{digest}  Lektor-Windows-x64-v0.8.0.msi\ndeadbeef  corrupt.msi\n");
        assert_eq!(
            parse_expected_sha256(&sums, "Lektor-Windows-x64-v0.8.0.msi"),
            Some(digest)
        );
        assert_eq!(parse_expected_sha256(&sums, "corrupt.msi"), None);
    }
}
