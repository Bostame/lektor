# Connecting Your Own Server or Homelab (100% Optional)

**Lektor never forces a specific server architecture.** Use whichever setup matches your own infrastructure:

---

## Option A — Connect Directly to Your Existing Server (Simplest, No Lektor Gateway Required)

Already running **Ollama**, **vLLM**, **LiteLLM**, **Open WebUI**, **LocalAI**, **llama.cpp**, or your own reverse-proxied OpenAI-compatible server over Tailscale, WireGuard, Cloudflare Tunnel, or HTTPS?

You do **not** need to deploy Lektor's Docker gateway at all:
1. Open **`Lektor.app`** (or the **Browser Extension**) → **Settings**.
2. Set **Connection Mode** to **`Direct AI Key (No Terminal)`**.
3. Pick **`Custom Server / API`** (or `Local Ollama`).
4. Enter your server's **Base URL** (e.g., `https://llm.yourdomain.com/v1` or `http://10.8.0.1:11434/v1`), **Model name**, and optional **API Key**.

That's it — Lektor speaks standard OpenAI `/v1/chat/completions` directly to your server.

---

## Option B — Optional Self-Hosted Lektor Gateway (Docker)

Deploy the optional **Lektor Gateway** (`docker-compose.yml`) only if you want:
- **Multi-provider routing** (switch live between your GPU server, Gemini, Mistral, Claude, and OpenAI from one place)
- **Zero-parsing iOS / iPadOS Shortcuts** (`POST /v1/rewrite/plain`)
- **Decoupled MCP Server** (`POST /mcp`) for AI agents & IDEs
- **Optional LanguageTool** (`--profile languagetool`) for heavy offline German + English rule sets

### Reference Topology (Energy-Conscious Homelab Example)
This is one example pattern — adapt freely to Kubernetes, Nomad, systemd, Podman, or any Docker host:

```mermaid
flowchart LR
    Devices["macOS · Browser · iOS · MCP"] -->|Your VPN / HTTPS| GW["Optional Lektor Gateway (~40 MB RAM)\nNon-root Docker • read_only • cap_drop ALL"]
    GW -->|When GPU host is ON| Local["Your AI Server (Ollama / vLLM / llama.cpp)"]
    GW -.->|Optional fallback| Cloud["Any Cloud API (Gemini / Mistral / Claude / OpenAI)"]
```

### Quick Docker Deployment
1. On any Docker host (Proxmox CT/VM, Raspberry Pi, VPS, or NAS) using a non-root user:
   ```bash
   git clone https://github.com/Bostame/lektor.git
   cd lektor
   cp .env.example .env && chmod 600 .env
   ```
2. Set `LEKTOR_API_KEY` (`openssl rand -hex 32`), `LEKTOR_DEFAULT_PROVIDER=homelab`, and `LEKTOR_LLM_BASE_URL` pointing to your AI server (e.g. `http://192.168.1.50:11434/v1`).
3. Bind `ports:` in `docker-compose.yml` to your private VPN/LAN interface (e.g. `"10.8.0.1:8090:8090"`) or place it behind your own TLS reverse proxy (Caddy, Traefik, Nginx).
4. Start it:
   ```bash
   docker compose up -d --build
   # Optional: include LanguageTool for deep DE + EN rules
   docker compose --profile languagetool up -d --build
   ```
5. Verify:
   ```bash
   curl http://<your-gateway-host>:8090/healthz
   curl http://<your-gateway-host>:8090/readyz
   ```

Zero state is persisted inside the container — upgrades are simply `git pull && docker compose up -d --build`.
