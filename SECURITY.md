# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.6.x` | Yes |
| `< 0.6.0` | Upgrade to latest `0.6.x` |

## Security & Privacy Guarantees
- **Zero Telemetry & Zero User-Text Logging:** Lektor never logs user input or LLM responses.
- **Constant-Time Auth & Rate Limiting:** All gateway `/v1/*` and `/mcp` endpoints verify `LEKTOR_API_KEY` via `hmac.compare_digest` and enforce per-client token-bucket rate limits.
- **Encrypted macOS Keychain:** `Lektor.app` stores Gateway, Direct AI, and DeepL API keys inside a single encrypted Apple Keychain item (`"Lektor API Keys"`, `Security.framework`), automatically purging any legacy plaintext entries.
- **Browser Isolation & Pure DOM:** All authenticated requests run exclusively inside the Manifest V3 background service worker with least-privilege `host_permissions` and zero `.innerHTML` / `DOMParser` sinks.
- **Prompt-Injection Defense (3-Layer Multilingual):** Fail-closed multilingual OWASP LLM01 & off-topic/code-generation sanitization (EN, DE, FR, ES, IT, NL, PT, PL, SV, TR) on custom `<style_hint>` instructions and protected terms, `<text>` delimiter neutralization across Python, Swift, and JavaScript, and Layer-3 output drift fallback across JSON, plain-text, and SSE streaming.
- **Production Schema Hardening:** Interactive FastAPI `/docs`, `/redoc`, and `/openapi.json` routes are automatically disabled (`404`) whenever `LEKTOR_API_KEY` is configured.
- **Verified Self-Updates & Supply Chain:** `Lektor.app` verifies CryptoKit SHA-256 digests against `SHA256SUMS.txt` before applying updates; Harper WASM & JS glue files are SHA-256 pinned in `scripts/fetch-harper-wasm.sh`.
- **Hardened Container & Web Headers:** Non-root (`uid 10001`), read-only root filesystem, `cap_drop: [ALL]`, `no-new-privileges:true`, and strict CSP / `X-Frame-Options: DENY` headers on `/app`.

## Reporting a Vulnerability
Please **do not** open a public GitHub issue for security vulnerabilities.
Use GitHub's private **Security Advisories** tab on `Bostame/lektor` (Security → Report a vulnerability) and include reproduction steps and impact. We aim to acknowledge reports within 72 hours.
