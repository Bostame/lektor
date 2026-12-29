# Code signing policy

This document defines the **Code signing policy**, build provenance, team roles, and verification policy for **Lektor** (`https://github.com/Bostame/lektor`), licensed under the **Apache License 2.0**.

## 1. Current Signing Status & Windows Code Signing Roadmap

- **Current Status:**
  - **Windows (Microsoft Store — Recommended):** Official Windows packages (`Lektor-Windows-x64-v*.msix`) published to the [**Microsoft Store**](https://apps.microsoft.com/detail/9NNPRGX5RJ8S) (`winget install 9NNPRGX5RJ8S`) are **signed by Microsoft's Store certificate** upon certification, providing verified publisher trust, zero SmartScreen warnings, and automatic Store updates.
  - **GitHub Releases (macOS, Windows direct `.msi`/`.exe`, Linux):** Official release installers on GitHub Releases are compiled exclusively on public GitHub Actions runners from immutable Git tags (`v*`) and verified via unified `SHA256SUMS.txt` digests. macOS binaries are **ad-hoc signed** (`--identifier dev.lektor.mac`), and direct GitHub Windows/Linux installers are currently **unsigned** open-source builds.
- **Planned Direct-Download Windows Signing:** Automated Authenticode signing for standalone GitHub `.msi`/`.exe` installers (via [SignPath Foundation](https://signpath.org/)) is pre-wired in `.github/workflows/release.yml` (disabled until community adoption thresholds for SignPath Foundation enrollment are met).

### Scope When Code Signing Is Enabled
- **Signed:** Official Windows installers (`Lektor_*_x64_en-US.msi`, `Lektor_*_x64-setup.exe`) and the bundled `lektor-desktop.exe` binary built from tagged releases (`v*`) on `Bostame/lektor`.
- **Not Signed by SignPath:**
  - Third-party system runtimes not shipped inside the Lektor binary (for example, Microsoft Edge WebView2 Runtime, which is signed by Microsoft).
  - Pull request / test CI artifacts (`ci.yml` uploads unsigned test builds strictly for maintainer verification).
  - macOS builds (`Lektor-macOS-Universal-v*.dmg` — currently ad-hoc signed with SHA-256 verification) and Linux packages (distributed with SHA-256 checksums and via Flathub).

## 2. Team Roles & Accountability

All team members holding commit, review, or signing-approval privileges MUST enforce **Two-Factor Authentication (2FA)** on both GitHub and SignPath:

| Role | Responsibility | Members |
| --- | --- | --- |
| **Authors / Committers** | Write code and submit Pull Requests to `Bostame/lektor` | `@Bostame` and external open-source contributors via PR |
| **Reviewers** | Review all code changes, run security/lint gates, and approve merges into protected `main` | `@Bostame` (`.github/CODEOWNERS`) |
| **Approvers** | Authorize production Windows `release-signing` requests in SignPath | `@Bostame` |

## 3. Build Provenance & Key Custody

- **Trusted CI/CD Only:** All release binaries submitted for signing are compiled exclusively on **GitHub-hosted runners** (`windows-latest`) triggered from immutable Git tags (`v*`) in `.github/workflows/release.yml`. Local developer builds are never signed with release certificates.
- **Artifact Origin Verification:** Unsigned Windows installers are staged via `actions/upload-artifact` and verified directly by the SignPath GitHub App before signing.
- **HSM Private Key Custody:** The signing private key is stored exclusively inside a **Hardware Security Module (HSM)** operated by SignPath Foundation. Project maintainers never possess or handle the private key.
- **Supply-Chain Verification:** Every GitHub Release publishes a `SHA256SUMS.txt` digest covering all desktop, browser, and shortcut artifacts.

## 4. Privacy Policy & Security Guarantees

- **Zero Unrequested Network Transfers:** This program will not transfer any information to other networked systems unless specifically requested by the user or the person installing or operating it.
- **Zero Telemetry & Zero Data Retention:** Lektor contains no analytics, ads, crash-reporting trackers, or user-text logging. See [PRIVACY.md](../PRIVACY.md).
- **Least-Privilege Runtime:** `clients/desktop/` enforces `#![forbid(unsafe_code)]`, strict WebView CSP (`script-src 'self'`), deny-by-default Tauri capabilities (zero filesystem/shell/process plugins), and OS Credential Vault encryption (`windows-native` Credential Manager / Linux Secret Service).

## 5. Verifying Signatures & Reporting Issues

- **Verify release integrity:** Compare the SHA-256 digest of any downloaded installer against `SHA256SUMS.txt` from the official [GitHub Releases](https://github.com/Bostame/lektor/releases) page (`shasum -a 256` on macOS/Linux, `Get-FileHash -Algorithm SHA256` in Windows PowerShell). Once Windows Authenticode signing is active, also inspect **Properties → Digital Signatures**.
- **Report vulnerabilities, tampering, or antivirus false positives:** Follow [SECURITY.md](../SECURITY.md) and report privately via GitHub **Security Advisories** (`https://github.com/Bostame/lektor/security/advisories`).
