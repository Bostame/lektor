# Private Network, LAN & Homelab Deployment Guide (Optional)

**Lektor never requires a specific VPN or homelab stack.** If you prefer keeping your AI server strictly on a private network (zero public ports open), use whichever private transport you already run: **Tailscale**, **WireGuard**, **ZeroTier**, **Cloudflare Tunnel**, or **Local LAN**.

> Prefer automatic public HTTPS with zero VPN client on your phone? Follow [SELF_HOSTED_DEPLOYMENT.md](SELF_HOSTED_DEPLOYMENT.md) instead.

---

## Option A — Connect Directly to Your Existing AI Server (Zero Lektor Gateway)

Already running **Ollama**, **vLLM**, **LM Studio**, **LiteLLM**, **Open WebUI**, or **llama.cpp** on your LAN, Tailscale tailnet, or WireGuard network?

You do **not** need to deploy Lektor Gateway at all:
1. Open **`Lektor.app`** (macOS) or the **Browser Extension** → **Settings**.
2. Set **Default Engine** to **`Local AI`** or **`Custom OpenAI-Compatible`**.
3. Enter your server's **Base URL** (e.g., `http://100.x.y.z:11434/v1` over Tailscale, `http://10.8.0.1:11434/v1` over WireGuard, or `https://llm.yourdomain.com/v1`), **Model**, and optional **API Key**.

---

## Option B — Self-Hosted Lektor Gateway on a Private Network (Docker)

Deploy the lightweight (~40 MB RAM) **Lektor Gateway** on an always-on host (mini-PC, Raspberry Pi, NAS, Proxmox CT/VM, or Docker host) if you want:
- **Multi-provider routing & 2-second cloud failover** (use your local GPU when awake; fall back automatically to a cloud API when your GPU machine is asleep)
- **Phone `/app` PWA & 1-click iOS Shortcuts** (`POST /v1/rewrite/plain`)
- **OpenAI-compatible `/v1` endpoint** (for eM Client, Raycast, IDEs) and **MCP (`/mcp`)**
- **Optional offline LanguageTool** (`--profile languagetool`) for deep `EN + DE` grammar

### Reference Energy-Conscious Topology

```mermaid
flowchart LR
    Devices["macOS · Browser · iOS · eM Client · MCP"] -->|Tailscale / WireGuard / LAN / Reverse Proxy| GW["Lektor Gateway (~40 MB RAM)\nNon-root Docker • read_only • cap_drop ALL"]
    GW -->|When GPU host is ON| Local["Your AI Server (Ollama / vLLM / llama.cpp)"]
    GW -.->|Optional 2s failover| Cloud["Cloud API (Gemini / Claude / OpenAI / Mistral / DeepL)"]
```

### Step-by-Step Setup

1. Clone and create `.env` on your Docker host:
   ```bash
   git clone https://github.com/Bostame/lektor.git
   cd lektor
   cp .env.example .env && chmod 600 .env
   ```
2. Edit `.env` with your chosen providers:
   ```env
   LEKTOR_API_KEY=<output of: openssl rand -hex 32>

   # Try your private GPU server first, auto-fallback to a cloud API in <= 2s if GPU is asleep:
   LEKTOR_DEFAULT_PROVIDER=self-hosted
   LEKTOR_FALLBACK_PROVIDER=gemini

   # Your private Ollama / vLLM / llama.cpp endpoint
   LEKTOR_LLM_BASE_URL=http://<YOUR_GPU_HOST_IP>:11434/v1
   LEKTOR_LLM_MODEL=qwen2.5:7b-instruct
   LEKTOR_LLM_EXTRA_MODELS=auto

   # Optional Cloud API (for failover or live model switching)
   LEKTOR_GEMINI_API_KEY=<your-gemini-key>
   LEKTOR_GEMINI_MODEL=gemini-2.5-flash-lite
   ```
   *(Privacy safeguard: `LEKTOR_FALLBACK_PROVIDER` only triggers on auto-routed requests. If a client explicitly pins `self-hosted`, Lektor never silently routes that text to a cloud provider.)*
3. Restrict exposure to your private interface:
   - **Tailscale / WireGuard / LAN:** Bind `ports:` in `docker-compose.yml` to your private interface IP (e.g., `"100.x.y.z:8090:8090"` or `"10.x.y.z:8090:8090"`) instead of `0.0.0.0`.
   - **Behind a local reverse proxy (Nginx / Traefik / Caddy):** Keep `127.0.0.1:8090:8090` and set `LEKTOR_TRUST_PROXY=true` in `.env`.
4. Start the container:
   ```bash
   docker compose up -d --build
   # Optional: add offline LanguageTool (EN + DE)
   docker compose --profile languagetool up -d --build
   ```
5. Verify health:
   ```bash
   curl -sS http://<your-private-host>:8090/healthz
   curl -sS http://<your-private-host>:8090/readyz
   ```
6. Connect your clients:
   - **`Lektor.app` (macOS):** Settings → **Default Engine** → **Self-Hosted Gateway** → URL + Bearer Key → **Test**
   - **Browser Extension:** Popup → **AI & Routing** → **Self-Hosted Gateway** → URL + Bearer Key → **Test**
   - **iPhone / iPad:** Open `http(s)://<your-private-host>:8090/app` → **Add to Home Screen**, or install [`Lektor.shortcut`](../clients/ios-shortcuts/Lektor.shortcut) & [`Lektor-Quick-Fix.shortcut`](../clients/ios-shortcuts/Lektor-Quick-Fix.shortcut)

Upgrades are stateless: `git pull && docker compose up -d --build`.
