# Code Signing Policy

This document defines the code signing governance, build provenance, and verification policy for **Lektor** (`https://github.com/Bostame/lektor`), licensed under the **Apache License 2.0**.

## 1. Windows Code Signing (SignPath Foundation)

Free code signing for official Windows releases is provided by **SignPath.io**, using a certificate issued by **SignPath Foundation**.

*(Active once SignPath Foundation enrollment is approved and `SIGNPATH_ORGANIZATION_ID` is configured in GitHub Actions.)*

### Scope of Signed Artifacts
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

## 4. Privacy & Security Guarantees

- **Zero Telemetry & Zero Data Retention:** Lektor contains no analytics, ads, crash-reporting trackers, or user-text logging. See [PRIVACY.md](../PRIVACY.md).
- **Least-Privilege Runtime:** `clients/desktop/` enforces `#![forbid(unsafe_code)]`, strict WebView CSP (`script-src 'self'`), deny-by-default Tauri capabilities (zero filesystem/shell/process plugins), and OS Credential Vault encryption (`windows-native` Credential Manager / Linux Secret Service).

## 5. Verifying Signatures & Reporting Issues

- **Verify Windows signature:** Right-click the downloaded `.msi` or `.exe` → **Properties** → **Digital Signatures** and verify the signer is **SignPath Foundation** and the digest matches `SHA256SUMS.txt` from the official [GitHub Releases](https://github.com/Bostame/lektor/releases) page.
- **Report vulnerabilities, tampering, or antivirus false positives:** Follow [SECURITY.md](../SECURITY.md) and report privately via GitHub **Security Advisories** (`https://github.com/Bostame/lektor/security/advisories`).
