# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.2.x` | Yes |
| `< 0.2.0` | Upgrade to latest `0.2.x` |

## Security & Privacy Guarantees
- **Zero Telemetry & Zero User-Text Logging:** Lektor never logs user input or LLM responses.
- **Constant-Time Auth:** All gateway `/v1/*` and `/mcp` endpoints verify `LEKTOR_API_KEY` via `hmac.compare_digest`.
- **Encrypted macOS Keychain:** `Lektor.app` stores Gateway and Direct AI API keys in Apple's encrypted Keychain (`Security.framework`), automatically purging any legacy plaintext `UserDefaults` entries.
- **Browser Isolation:** All authenticated requests run exclusively inside the Manifest V3 background service worker; host pages never see your API key.
- **Hardened Container:** Non-root (`uid 10001`), read-only root filesystem, `cap_drop: [ALL]`, `no-new-privileges:true`.

## Reporting a Vulnerability
Please **do not** open a public GitHub issue for security vulnerabilities.
Use GitHub's private **Security Advisories** tab on `Bostame/lektor` (Security → Report a vulnerability) and include reproduction steps and impact. We aim to acknowledge reports within 72 hours.
