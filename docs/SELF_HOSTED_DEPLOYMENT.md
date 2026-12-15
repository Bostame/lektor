# Self-Hosted HTTPS Deployment Guide (Caddy Auto-SSL)

Run Lektor Gateway on your own VPS, home server, or Proxmox/Docker host with automatic Let's Encrypt HTTPS in under 3 minutes — giving your **macOS app**, **Browser Extension**, **iPhone 1-Click Shortcut**, and **`/app` mobile PWA** encrypted access from anywhere without a VPN.

> Want private LAN/VPN-only access without opening port 443? Use the WireGuard or Tailscale guide in [HOMELAB_DEPLOYMENT.md](HOMELAB_DEPLOYMENT.md) instead.

---

## Architecture

```
macOS / Browser / iPhone Shortcut / /app PWA
                │
                │  HTTPS (TLS 1.3 + Bearer Token)
                ▼
     ┌──────────────────────┐
     │  Caddy 2 (:80 / :443)│  ← Auto Let's Encrypt SSL, blocks /docs & /openapi.json
     └──────────┬───────────┘
                │  Internal Docker network (port 8090 never exposed publicly)
                ▼
     ┌──────────────────────┐     ┌───────────────────────────────┐
     │    lektor-gateway    │────▶│ Ollama / vLLM / Cloud / DeepL │
     │   (Bearer + RPM cap) │     └───────────────────────────────┘
     └──────────┬───────────┘
                │  Optional (--profile languagetool)
                ▼
     ┌──────────────────────┐
     │  LanguageTool (EN+DE)│  ← 100% offline deep grammar
     └──────────────────────┘
```

---

## 1. Prerequisites

- A Linux server or VM/container with **Docker** and **Docker Compose v2**
- A domain or subdomain (for example `lektor.yourdomain.com`) with an `A` / `AAAA` DNS record pointing to your server
- TCP ports **80** and **443** reachable from the internet (required for Let's Encrypt HTTP-01 renewal)
- An AI backend: local/LAN **Ollama** (recommended: `qwen2.5:7b-instruct`), **vLLM**, or a cloud API key (**Gemini**, **Claude**, **OpenAI**, **Mistral**, and optional **DeepL** for translation)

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
# Public HTTPS domain served by Caddy
LEKTOR_DOMAIN=lektor.yourdomain.com

# Strong Bearer token required on every /v1/* and /mcp request
LEKTOR_API_KEY=<paste-output-of-openssl-rand-hex-32>

# Default provider: self-hosted | gemini | openai | claude | mistral
LEKTOR_DEFAULT_PROVIDER=self-hosted

# Point to your Ollama / vLLM host (or use a cloud key below)
LEKTOR_LLM_BASE_URL=http://host.docker.internal:11434/v1
LEKTOR_LLM_MODEL=qwen2.5:7b-instruct

# Optional: automatic cloud fallback if your GPU server is offline
# LEKTOR_FALLBACK_PROVIDER=gemini
# LEKTOR_GEMINI_API_KEY=...

# Optional: route EN <-> DE translations to DeepL (Free ':fx' or Pro key)
# LEKTOR_TRANSLATE_PROVIDER=deepl
# LEKTOR_DEEPL_API_KEY=...
```

Lock down file permissions:

```bash
chmod 600 .env
```

---

## 3. Launch with Automatic HTTPS

```bash
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml up -d --build
```

To also enable offline **English + German LanguageTool** grammar checking:

1. Uncomment `LEKTOR_LANGUAGETOOL_URL=http://languagetool:8010` in `.env`
2. Start with the `languagetool` profile:

```bash
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml --profile languagetool up -d --build
```

---

## 4. Verify Deployment

```bash
# Public health probe (returns {"status":"ok",...})
curl -sS https://lektor.yourdomain.com/health

# Confirm Swagger docs are hidden (expected: HTTP 404)
curl -I https://lektor.yourdomain.com/docs

# Confirm unauthenticated requests are rejected (expected: HTTP 401)
curl -I https://lektor.yourdomain.com/v1/providers

# Authenticated provider check
curl -sS -H "Authorization: Bearer YOUR_LEKTOR_API_KEY" https://lektor.yourdomain.com/v1/providers
```

---

## 5. Connect Every Client

| Client | Configuration |
|---|---|
| **macOS (`Lektor.app`)** | Settings → **Gateway** → URL `https://lektor.yourdomain.com` + Bearer API Key |
| **Browser Extension** | Popup → **AI & Routing** → **Gateway** → URL `https://lektor.yourdomain.com` + Bearer API Key |
| **iPhone / iPad Shortcut** | Download `Lektor.shortcut` from [Releases](https://github.com/Bostame/lektor/releases/latest) → enter `https://lektor.yourdomain.com` and your Bearer API Key when prompted |
| **Mobile PWA (`/app`)** | Open `https://lektor.yourdomain.com/app` in Safari/Chrome → **Add to Home Screen** |
| **AI Agents (MCP)** | Point MCP client to `https://lektor.yourdomain.com/mcp` with `Authorization: Bearer <key>` |

---

## 6. Updating Later

```bash
cd lektor
git pull
docker compose -f docker-compose.yml -f deploy/caddy/docker-compose.self-hosted.yml up -d --build
```

Caddy renews TLS certificates automatically before expiration and stores them in the `caddy_data` Docker volume.
