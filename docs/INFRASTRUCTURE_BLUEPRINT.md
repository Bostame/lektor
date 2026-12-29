# Lektor — Infrastructure Blueprint (`INFRASTRUCTURE_BLUEPRINT.md`)

This document defines the deployment topologies, security controls, networking, observability, and CI/CD standards for running **Lektor** in local, homelab, and production environments.

---

## 1. Deployment Topologies

### Topology A — Zero-Terminal Direct Mode (Casual Desktop / Browser Users)
```mermaid
flowchart LR
    App["Desktop Apps (macOS / Win / Linux) & Browser\n(0 ms Local Engine + Embedded Harper + WordDiff)"] -->|HTTPS TLS 1.3| Cloud["User's Chosen AI API\n(Ollama / Custom Server / DeepL / Gemini / Claude / OpenAI / Mistral)"]
```
- **Zero infrastructure required:** No Python, no Docker, no Terminal.
- API keys remain encrypted on the user's device (**macOS Keychain**, **Windows Credential Manager**, **Linux Secret Service + `zeroize`**, or isolated Browser `background.js` service worker).

### Topology B — Local macOS Background Service (Single-Host + Home Wi-Fi)
```mermaid
flowchart LR
    Mac["Lektor.app + Browser"] --> GW["lektor-gateway\n(macOS LaunchAgent • ~40 MB RAM)"]
    Phone["iPhone / iPad\n(Apple Shortcuts on LAN)"] --> GW
    GW --> AI["Gemini / OpenAI / Claude / Mistral / Ollama"]
```
- Managed via `make gateway-service-install` / `make gateway-service-uninstall` (`~/Library/LaunchAgents/dev.lektor.gateway.plist`).
- Runs inside an isolated Python `.venv` (`gateway/.venv`) so dependencies never collide with other projects.

### Topology C — Self-Hosted Production (HTTPS Reverse Proxy or Private VPN Mesh)
```mermaid
flowchart LR
    subgraph Clients["Remote & Local Devices"]
        Mac["Desktop (macOS / Windows / Linux + Browsers)"]
        iOS["iOS / iPadOS (/app PWA + Shortcuts)"]
        Tools["eM Client / IDEs (/v1) & AI Agents (MCP)"]
    end

    subgraph Transport["Encrypted Transport (Choose Any)"]
        Net["HTTPS Reverse Proxy (Caddy / Nginx / Traefik)\nor Private VPN (Tailscale / WireGuard / Cloudflare Tunnel)"]
    end

    subgraph Host["Self-Hosted Docker Host (Non-Root)"]
        GW["lektor-gateway Container\n(read_only • cap_drop ALL • uid 10001)"]
        LLM["Ollama / vLLM / llama.cpp"]
        LT["LanguageTool (Optional --profile languagetool)"]
    end

    Mac --> Net
    iOS --> Net
    Tools --> Net
    Net --> GW
    GW --> LLM
    GW -.->|Optional 2s cloud failover| Cloud["Gemini / Mistral / Claude / OpenAI / DeepL"]
    GW -.->|Optional EN+DE rules| LT
```

---

## 2. Security & Hardening Baseline

| Layer | Control | Implementation |
| --- | --- | --- |
| **Network** | Private-by-default binding | Gateway defaults to `127.0.0.1:8090`; expose only via a TLS reverse proxy (Caddy/Nginx/Traefik with `LEKTOR_TRUST_PROXY=true`) or a private VPN interface (Tailscale/WireGuard). Never expose unauthenticated. |
| **Authentication** | Constant-time Bearer token & schema lock | `hmac.compare_digest` on all `/v1/*` and `/mcp` routes (`LEKTOR_API_KEY`); `/docs`, `/redoc`, and `/openapi.json` automatically return `404` when auth is enabled. |
| **Secrets** | Strict file hygiene | `.env` is `.gitignore`d and `chmod 600`; zero secrets in logs or images. |
| **Container** | Least privilege | Multi-stage `python:3.12-slim`, non-root user (`uid 10001`), `read_only: true`, `tmpfs: [/tmp]`, `cap_drop: [ALL]`, `no-new-privileges:true`. |
| **Abuse Protection** | Guardrails, stream caps & SSRF hygiene | Opt-in `LEKTOR_TRUST_PROXY=false`, per-client token-bucket rate limiter (`LEKTOR_RATE_LIMIT_RPM`), pre-parse `LEKTOR_MAX_REQUEST_BODY_BYTES` & `max_input_chars` caps (`413`), SSE `request.is_disconnected()` cancellation + `256 KiB` stream caps, `follow_redirects=False` on outbound `httpx.AsyncClient`, safe `/v1/rewrite/plain` binary rejection + iOS Live Text (`bplist00`/RTF/UTF-16) decoding, bounded exponential retries, RFC 7807 error payloads. |
| **CORS** | Scoped origins | Explicitly allows `localhost`, `127.0.0.1`, `chrome-extension://`, and `moz-extension://`. |
| **macOS TCC Identity** | Bundle code signing | `bundle-app.sh` signs `Lektor.app` (`--identifier dev.lektor.mac`, optional `LEKTOR_SIGN_IDENTITY`) so macOS Accessibility permissions persist across rebuilds. |

---

## 3. Observability & Health Probes (Zero-PII)
- **Liveness:** `GET /healthz` (process healthy, no upstream calls, Docker `HEALTHCHECK` every 30s).
- **Readiness:** `GET /readyz` (verifies default AI provider connectivity).
- **Fallback Routing (`LEKTOR_FALLBACK_PROVIDER` + `LEKTOR_LLM_CONNECT_TIMEOUT_SECONDS=2.0`):** Fast 2-second connect-timeout failover when the default provider (e.g., a sleeping homelab GPU host) is unreachable. Respects explicit per-request `provider` pins so pinned local requests never silently route to a cloud API.
- **Structured JSON Logs:** Every request emits `timestamp`, `level`, `request_id` (`X-Request-ID`), `method`, `path`, `status_code`, `mode`, `language`, `provider`, `fallback_from`, `model`, `input_chars`, `output_chars`, `latency_ms`. **Raw user text is never logged.**
- **Startup Warm-Up & Local Model Warmth:** Non-blocking background TLS warm-up in FastAPI `lifespan` eliminates first-request handshake lag, while local Ollama requests include `keep_alive: "15m"` so models stay hot in VRAM during active writing sessions.

---

## 4. CI/CD & Release Pipeline (`.github/workflows/ci.yml`, `release.yml`, `pages.yml`)
- **Concurrency & Supply Chain:** `ci-${{ github.ref }}` with `cancel-in-progress: true`; native Node 24 actions (`actions/checkout@v7`, `actions/setup-python@v7`); third-party GitHub Actions (`dtolnay/rust-toolchain`, `Swatinem/rust-cache`, `signpath/github-action-submit-signing-request`) strictly pinned to 40-char commit SHAs.
- **Automated Gates on Every Push & PR (`ci.yml`):**
  1. **Gateway:** `ruff check src tests` + `pytest -v` (covering `/v1/chat/completions`, `/v1/languages`, `/v1/check`, `/v1/routing`, `/v1/rewrite/stream`, `/v1/rewrite/plain` incl. iOS Live Text pasteboards, `/app` PWA CSP & ETag, `Lektor.shortcut` builder, and MCP)
  2. **Docker:** `docker build ./gateway` verification
  3. **Browser Extension & PWA:** `node --test clients/browser/local_checker.test.mjs` (least-privilege MV3 manifests, zero unsafe DOM HTML sinks across extension & `/app/app.js`, side-by-side HUD geometry, unified defaults, locale parity via `scripts/check-locales.py`, and `site/index.html` JS syntax) + Chrome & Firefox MV3 manifest validation
  4. **macOS:** `swift run LektorCoreTests` (CryptoKit SHA-256 `UpdateChecker`, `LocalAIDiscovery`, `SelectionQuickButtonPolicy`, EN/DE rule engine) + Universal `swift build -c release --arch arm64 --arch x86_64` (path-filtered)
  5. **Linux Desktop (`desktop-linux`):** `xmllint` on Flathub `.metainfo.xml` & MSIX `AppxManifest.xml.template`, `desktop-file-validate`, `node --test clients/desktop/ui_security.test.mjs`, `cargo fmt/clippy/test`, and `.deb`/`.rpm`/`.AppImage` bundling (path-filtered)
  6. **Windows Desktop (`desktop-windows`):** `node --test clients/desktop/ui_security.test.mjs`, `cargo fmt/clippy/test`, `.msi`/`.exe` build, and `clients/desktop/packaging/msix/build-msix.ps1` MSIX validation (path-filtered)
- **Repository Governance & Anti-Spam Protections:** `.github/CODEOWNERS` (`* @Bostame`), GitHub `Protect main` branch ruleset, structured YAML `.github/ISSUE_TEMPLATE/` forms (`blank_issues_enabled: false`), human-review `.github/pull_request_template.md`, `CODE_OF_CONDUCT.md`, and `CONTRIBUTING.md` ("Issue First, PR Second").
- **Tag-Driven Releases (`release.yml` on `v*` tags):**
  - `Lektor-macOS-Universal-vX.Y.Z.dmg` & `.zip` (Universal Apple Silicon + Intel; paired with `Casks/lektor.rb`)
  - `Lektor-Windows-x64-vX.Y.Z.msi`, `-setup.exe` (optional SignPath signing), and **`Lektor-Windows-x64-vX.Y.Z.msix`** (Microsoft Store `9NNPRGX5RJ8S`)
  - `Lektor-Linux-x86_64-vX.Y.Z.AppImage`, `.deb`, and `.rpm`
  - `lektor-browser-extension-vX.Y.Z.zip` (Chrome / Edge) & `lektor-browser-extension-firefox-vX.Y.Z.zip` (Firefox AMO) — **auto-published** by `publish-browser-stores` (`scripts/publish-browser-stores.py` → Chrome Web Store API v2, Firefox AMO v5, Microsoft Edge Add-ons API v1.1)
  - `Lektor-iOS-Shortcut-vX.Y.Z.shortcut` & `Lektor-Quick-Fix-iOS-Shortcut-vX.Y.Z.shortcut` (zero-secret Apple-signed)
  - `SHA256SUMS.txt` (unified integrity checksums for all artifacts)
- **GitHub Pages (`pages.yml`):** Automatically deploys `site/` to `https://bostame.github.io/lektor/` on every `main` update touching `site/`.

---

## 5. Companion Deployment Guides
- **Local Models on Your Own Computer (Ollama / LM Studio / Apple MLX):** See [`docs/LOCAL_MODELS.md`](LOCAL_MODELS.md).
- **Self-Hosted HTTPS Production Overlay (Docker + Caddy Auto-SSL):** See [`docs/SELF_HOSTED_DEPLOYMENT.md`](SELF_HOSTED_DEPLOYMENT.md) and [`deploy/caddy/`](../deploy/caddy/).
- **Dedicated Homelab CT / Docker + WireGuard + Energy-Saving Topology:** See [`docs/HOMELAB_DEPLOYMENT.md`](HOMELAB_DEPLOYMENT.md).
- **Guided Interactive Setup (`make setup`):** See [`scripts/setup.sh`](../scripts/setup.sh) and [`PRIVACY.md`](../PRIVACY.md).
