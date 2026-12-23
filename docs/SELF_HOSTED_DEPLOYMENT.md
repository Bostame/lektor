# Self-Hosted Gateway Deployment Guide (Docker + HTTPS / Reverse Proxy / VPN)

Deploy **Lektor Gateway** on any Linux VPS, Docker host, NAS, Raspberry Pi, or cloud VM to share one central AI + grammar backend across your **macOS app**, **Browser Extension**, **iPhone / iPad (`/app` PWA & Shortcuts)**, **eM Client / OpenAI-compatible tools**, and **AI Agents (MCP)**.

> **Do you even need the Gateway?**
> If you only write on macOS or in your browser, you can skip the Gateway completely and use **Offline Only (`0 ms`)**, **Local AI (Ollama / LM Studio / MLX)**, or **Direct Cloud API keys** right inside the app. Deploy the Gateway only when you want **multi-device sync (`/app` mobile PWA, iOS Shortcuts)**, **centralized Per-Action Routing & cloud failover**, **self-hosted LanguageTool**, **MCP**, or an **OpenAI-compatible `/v1` endpoint**.

---

## Choose How You Expose Your Gateway

Lektor Gateway binds to `127.0.0.1:8090` by default and works behind **any** standard transport layer:

| Transport Option | Best For | Ports Opened |
| --- | --- | --- |
| **1. Automatic HTTPS via Caddy** *(included below)* | Access from anywhere (phone, laptop, office) with zero VPN client | TCP `80` & `443` |
| **2. Your Own Reverse Proxy (Nginx, Traefik, HAProxy, Cloudflare Tunnel)** | Existing self-hosted stack already managing TLS | None extra (proxy → `127.0.0.1:8090`) |
| **3. Private Mesh VPN (Tailscale, WireGuard, ZeroTier, Headscale)** | Strictly private access with zero public ports — see [HOMELAB_DEPLOYMENT.md](HOMELAB_DEPLOYMENT.md) | None public (VPN interface only) |

---

## Architecture (Caddy Auto-HTTPS Reference)

```text
macOS · Browser · iPhone (/app & Shortcuts) · eM Client (/v1) · MCP
                              │
                              │  HTTPS (TLS 1.3 + Bearer Token)
                              ▼
                  ┌───────────────────────┐
                  │  Reverse Proxy (:443) │  ← Caddy / Nginx / Traefik / Cloudflare
                  └───────────┬───────────┘
                              │  Internal Docker network (port 8090 never public)
                              ▼
                  ┌───────────────────────┐     ┌──────────────────────────────────┐
                  │    lektor-gateway     │────▶│ Ollama / vLLM / Cloud / DeepL    │
                  │ (Bearer + RPM + CSP)  │     └──────────────────────────────────┘
                  └───────────┬───────────┘
                              │  Optional (--profile languagetool)
                              ▼
                  ┌───────────────────────┐
                  │ LanguageTool (EN+DE)  │  ← 100% offline deep grammar
                  └───────────────────────┘
```

---

## 1. Prerequisites

- A Linux server, VM, or container with **Docker** and **Docker Compose v2**
- An AI backend: local/LAN **Ollama** (`qwen3:4b-instruct` or `qwen2.5:7b-instruct`), **vLLM**, or a cloud API key (**Gemini**, **Claude**, **OpenAI**, **Mistral**, and optional **DeepL** for translation)
- *(If using Caddy Auto-SSL)* A domain/subdomain (e.g. `lektor.yourdomain.com`) with an `A` / `AAAA` DNS record pointing to your server and TCP ports `80` & `443` reachable

---

## 2. Configure `.env`

```bash
git clone https://github.com/Bostame/lektor.git
cd lektor
cp .env.example .env
```

Generate a strong Bearer API key:

```bash
openssl rand -hex 32
```

Edit `.env` and set at minimum:

```env
# Public HTTPS domain (required when using deploy/caddy/docker-compose.self-hosted.yml)
LEKTOR_DOMAIN=lektor.yourdomain.com

# Strong Bearer token required on every /v1/* and /mcp request
# Automatically disables /docs, /redoc, and /openapi.json (404)
LEKTOR_API_KEY=<paste-output-of-openssl-rand-hex-32>

# Set true ONLY when behind a trusted reverse proxy (Caddy/Nginx/Traefik)
# so per-client rate limiting reads X-Forwarded-For accurately
LEKTOR_TRUST_PROXY=true

# Default provider: self-hosted | gemini | openai | claude | mistral
LEKTOR_DEFAULT_PROVIDER=self-hosted

# Point to your Ollama / vLLM / llama.cpp OpenAI-compatible server
LEKTOR_LLM_BASE_URL=http://host.docker.internal:11434/v1
LEKTOR_LLM_MODEL=qwen2.5:7b-instruct
# Optional: auto-discover all pulled Ollama/vLLM models at startup
# LEKTOR_LLM_EXTRA_MODELS=auto

# Optional: automatic 2-second cloud failover if your GPU host is offline
# LEKTOR_FALLBACK_PROVIDER=gemini
# LEKTOR_GEMINI_API_KEY=...

# Optional: route translations to DeepL (Free ':fx' 500k chars/mo or Pro key)
# LEKTOR_TRANSLATE_PROVIDER=deepl
# LEKTOR_DEEPL_API_KEY=...

# Optional: enable general chat passthrough ('lektor-chat') on /v1/chat/completions
# (Lektor writing models 'lektor-fix', 'lektor-formal', etc. work even when false)
# LEKTOR_OPENAI_COMPAT_ENABLED=false
```

Lock down file permissions:

```bash
chmod 600 .env
```

---

## 3. Launch

### Option A — Automatic HTTPS with Bundled Caddy 2 (Recommended)

```bash
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml up -d --build
```

With optional offline **LanguageTool** (`EN + DE` deep grammar):
1. Uncomment `LEKTOR_LANGUAGETOOL_URL=http://languagetool:8010` in `.env`
2. Run:

```bash
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml --profile languagetool up -d --build
```

### Option B — Behind Your Own Reverse Proxy (Nginx, Traefik, Cloudflare Tunnel)

```bash
docker compose up -d --build
```

Point your reverse proxy upstream to `http://127.0.0.1:8090` (make sure your proxy forwards `Authorization` and disables response buffering for SSE on `/v1/rewrite/stream` and `/v1/chat/completions`).

---

## 4. Verify Deployment

```bash
# Liveness check (returns {"status":"ok",...})
curl -sS https://lektor.yourdomain.com/healthz

# Confirm Swagger docs are hidden when LEKTOR_API_KEY is set (expected: HTTP 404)
curl -I https://lektor.yourdomain.com/docs

# Confirm unauthenticated API calls are rejected (expected: HTTP 401)
curl -I https://lektor.yourdomain.com/v1/providers

# Authenticated provider & language check
curl -sS -H "Authorization: Bearer YOUR_LEKTOR_API_KEY" https://lektor.yourdomain.com/v1/providers
```

---

## 5. Connect Every Client

| Client | Configuration |
| --- | --- |
| **macOS (`Lektor.app`)** | Settings → **Default Engine** → **Self-Hosted Gateway** → URL `https://lektor.yourdomain.com` + Bearer API Key |
| **Browser Extension** | Popup → **AI & Routing** → **Self-Hosted Gateway** → URL `https://lektor.yourdomain.com` + Bearer API Key |
| **Mobile PWA (`/app`)** | Open `https://lektor.yourdomain.com/app` in Safari/Chrome → enter Bearer Key → **Add to Home Screen** |
| **iPhone / iPad Shortcuts** | Install [`Lektor.shortcut`](../clients/ios-shortcuts/Lektor.shortcut) or [`Lektor-Quick-Fix.shortcut`](../clients/ios-shortcuts/Lektor-Quick-Fix.shortcut) → enter Gateway URL & Bearer Key during import |
| **eM Client / Raycast / IDEs (OpenAI API)** | Base URL `https://lektor.yourdomain.com/v1` · API Key `<LEKTOR_API_KEY>` · Model `lektor-fix`, `lektor-formal`, `lektor-translate`, or `lektor-chat` |
| **AI Agents (MCP)** | Streamable HTTP endpoint `https://lektor.yourdomain.com/mcp` with `Authorization: Bearer <LEKTOR_API_KEY>` |

---

## 6. Updating Later

```bash
cd lektor
git pull
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml up -d --build
```

Caddy renews TLS certificates automatically in the `caddy_data` Docker volume, and the gateway container itself is completely stateless (`read_only: true`, zero stored user text).
