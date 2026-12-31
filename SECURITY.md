# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.8.x` / `0.9.x` | Yes |
| `< 0.8.0` | Upgrade to latest release |

## Security & Privacy Guarantees
- **Zero Telemetry & Zero User-Text Logging:** Lektor never logs user input or LLM responses.
- **Constant-Time Auth & Rate Limiting:** All gateway `/v1/*` and `/mcp` endpoints verify `LEKTOR_API_KEY` via `hmac.compare_digest` and enforce per-client token-bucket rate limits.
- **Encrypted OS Credential Storage & Least-Privilege Desktop:** `Lektor.app` stores Gateway, Direct AI, and DeepL API keys inside a single encrypted Apple Keychain item (`"Lektor API Keys"`, `Security.framework`). The Windows & Linux desktop app (`clients/desktop/`) stores keys write-only in the OS Credential Vault (Windows Credential Manager / Linux Secret Service) with `zeroize` memory scrubbing, `#![forbid(unsafe_code)]`, same-origin vault key guards, strict WebView CSP (`script-src 'self'`), and deny-by-default Tauri capabilities (zero `fs`/`shell`/`http`/`process` plugins).
- **Browser, Desktop & PWA Pure-DOM Isolation:** All authenticated browser requests run exclusively inside the Manifest V3 background service worker with least-privilege `host_permissions`; CI enforces zero `.innerHTML` / `DOMParser` sinks across Browser Extension (`clients/browser/`), Desktop (`clients/desktop/ui/`), and `/app` PWA (`app.js`).
- **Prompt-Injection Defense (3-Layer Multilingual):** Fail-closed multilingual OWASP LLM01 & off-topic/code-generation sanitization (11 languages: EN, DE, FR, ES, IT, NL, PT, PL, SV, TR, BN) on custom `<style_hint>` instructions and protected terms, `<text>` delimiter neutralization across Python, Swift, Rust, and JavaScript, and Layer-3 output drift fallback across JSON, plain-text, and SSE streaming.
- **Production Schema & Outbound Hardening:** Interactive FastAPI `/docs`, `/redoc`, and `/openapi.json` routes are automatically disabled (`404`) whenever `LEKTOR_API_KEY` is configured; outbound Gateway `httpx.AsyncClient` disables redirects (`follow_redirects=False`) and enforces SSE client-disconnect cancellation + `256 KiB` stream caps.
- **Verified Self-Updates, Code Signing & Supply Chain:** Official Windows Microsoft Store packages (`9NNPRGX5RJ8S`) are signed by Microsoft's Store certificate; `Lektor.app` verifies CryptoKit SHA-256 digests against `SHA256SUMS.txt` before applying updates; Harper WASM & JS glue files are SHA-256 pinned in `scripts/fetch-harper-wasm.sh`; third-party GitHub Actions are pinned to 40-char commit SHAs; see [docs/CODE_SIGNING_POLICY.md](docs/CODE_SIGNING_POLICY.md) for Microsoft Store, SignPath Foundation, and Flathub governance.
- **Hardened Container & Web Headers:** Non-root (`uid 10001`), read-only root filesystem, `cap_drop: [ALL]`, `no-new-privileges:true`, and strict CSP / `X-Frame-Options: DENY` headers on `/app`.

## Reporting a Vulnerability
Please **do not** open a public GitHub issue for security vulnerabilities, suspected binary tampering, or code-signing issues.
Use GitHub's private **Security Advisories** tab on `Bostame/lektor` (Security → Report a vulnerability) and include reproduction steps and impact. We aim to acknowledge reports within 72 hours.
