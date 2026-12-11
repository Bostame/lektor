# Hosting Lektor in a Dedicated Homelab (Proxmox CT / Docker + WireGuard)

This is the production homelab plan designed for Lektor from day 1: run a tiny, hardened **Lektor Gateway** container inside your homelab over **WireGuard** so your Mac, browser, iPhone/iPad, and MCP agents all share one private, encrypted endpoint from anywhere in the world.

---

## 1. Recommended Topology (Energy-Conscious Design)

If your AI GPU server is power-hungry and you do **not** want to leave it running 24/7, separate the lightweight gateway from the GPU inference box:

```mermaid
flowchart LR
    Devices["macOS · Browser · iPhone/iPad · MCP"] -->|WireGuard VPN| CT["Small Always-On CT / Mini-PC (~5W)\n• lektor-gateway (~40 MB RAM)\n• Optional LanguageTool"]
    CT -->|When GPU rig is ON| GPU["AI Homelab (Ollama / vLLM)\n100% Private Local Inference"]
    CT -.->|When GPU rig is OFF| Cloud["Optional Cloud Provider\n(Gemini / Mistral / Claude / OpenAI)"]
```

- **Always-on Gateway CT (Proxmox LXC or small VM):** 1 vCPU, 512 MB RAM (2 GB if enabling `--profile languagetool`), 4 GB disk. Uses almost zero electricity.
- **On-Demand AI Homelab:** When your GPU box is powered on, select **`Homelab AI`** in Lektor (or set `LEKTOR_DEFAULT_PROVIDER=homelab`). When your GPU box is powered off, switch to `gemini` / `mistral` / `claude` in 1 click without touching any client config!

---

## 2. Step-by-Step Proxmox CT / Docker Host Setup

### Step 1: Provision a Non-Root Docker Host (No Root SSH Required)
Create a minimal Debian/Ubuntu LXC container (with nesting enabled for Docker) or small VM, then create a dedicated non-root user:
```bash
adduser lektor
usermod -aG docker lektor
```

### Step 2: Clone & Configure `.env`
As the `lektor` user:
```bash
git clone https://github.com/Bostame/lektor.git
cd lektor
cp .env.example .env
chmod 600 .env
```

Edit `.env`:
```env
# Strong random bearer token (generate with: openssl rand -hex 32)
LEKTOR_API_KEY=<your-generated-64-char-hex-token>

# Default to your AI Homelab (or 'gemini'/'mistral' when GPU server is off)
LEKTOR_DEFAULT_PROVIDER=homelab

# Point to your AI Homelab's Ollama (:11434/v1) or vLLM (:8000/v1) LAN/VPN IP
LEKTOR_LLM_BASE_URL=http://192.168.1.50:11434/v1
LEKTOR_LLM_API_KEY=ollama
LEKTOR_LLM_MODEL=qwen2.5:14b-instruct

# Optional cloud fallback providers (switchable live from any client!)
# LEKTOR_GEMINI_API_KEY=...
# LEKTOR_MISTRAL_API_KEY=...
```

### Step 3: Bind Strictly to Your WireGuard Interface
In `docker-compose.yml`, bind port `8090` to your WireGuard interface IP (never `0.0.0.0` on a public host):
```yaml
ports:
  - "10.8.0.1:8090:8090"   # Replace 10.8.0.1 with your homelab WireGuard IP
```

### Step 4: Launch the Hardened Container
```bash
# Gateway only (~40 MB RAM, read-only rootfs, uid 10001, cap_drop ALL)
docker compose up -d --build

# Optional: include self-hosted LanguageTool for deep German + English inline rules
docker compose --profile languagetool up -d --build
```

Verify liveness and upstream AI connectivity:
```bash
curl http://10.8.0.1:8090/healthz
curl http://10.8.0.1:8090/readyz
```

---

## 3. Connect All Your Devices Over WireGuard

1. **WireGuard On-Demand (iOS / iPadOS):**
   - Open WireGuard → Edit tunnel → enable **On-Demand Activation** for Cellular and non-home Wi-Fi so Lektor works seamlessly everywhere.
2. **macOS (`Lektor.app`) & Browser Extension:**
   - Settings → Connection Mode: **Lektor Gateway**
   - Gateway URL: `http://10.8.0.1:8090`
   - API Key: `<your-LEKTOR_API_KEY>`
   - Click **Test & Refresh Providers** — both `Homelab AI` and any configured cloud providers appear automatically.
3. **iPhone / iPad (Apple Shortcuts):**
   - Follow [`clients/ios-shortcuts/README.md`](../clients/ios-shortcuts/README.md) pointing to `http://10.8.0.1:8090/v1/rewrite/plain?mode=fix_grammar&language=auto`.
4. **Existing Homelab MCP Aggregator (Optional):**
   - Point your homelab MCP aggregator to `POST http://10.8.0.1:8090/mcp` with `Authorization: Bearer <LEKTOR_API_KEY>`. Lektor remains cleanly decoupled from your other homelab services.

---

## 4. Upgrading Later
```bash
cd ~/lektor
git pull origin main
docker compose up -d --build
```
Zero state is stored inside the container — upgrades are instant and stateless.
