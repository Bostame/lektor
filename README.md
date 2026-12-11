# Lektor

**A private, self-hosted, enterprise-grade Grammarly alternative for macOS, iPhone, and AI Agents (MCP) — supporting English & German across your AI Homelab and Cloud APIs.**

Lektor focuses exclusively on what matters for everyday writing: **instant inline grammar hints**, **fast AI corrections**, and **one-click rewrites** — with zero subscriptions, zero telemetry, and zero bloat.

---

## Architecture at a Glance

```mermaid
flowchart LR
    subgraph Clients["Your Devices & Agents"]
        Mac["macOS\n• Harper (local <10ms hints)\n• LektorMac Menu Bar App (Diff UI)"]
        iPhone["iOS / iPadOS\n• Apple Shortcuts\n(Share Sheet / Back Tap)"]
        Agents["AI Agents / IDEs\n(MCP stdio / HTTP)"]
    end

    subgraph VPN["Private Tunnel"]
        WG["WireGuard VPN\n(On-Demand on iOS)"]
    end

    subgraph Homelab["Homelab / Localhost"]
        GW["Lektor Gateway\n(FastAPI • Auth • Rate Limit • Diff Engine • MCP)"]
        AI["AI Providers\nHomelab (Ollama/vLLM) • Gemini • OpenAI/Codex • Claude • Mistral"]
    end

    Mac --> WG
    iPhone --> WG
    WG --> GW
    Agents --> GW
    GW --> AI
```

### Key Features
- **Two-Layer Design:** Local `<10ms` inline hints ([Harper](https://writewithharper.com/) for English, optional `--profile languagetool` for German + English) paired with semantic AI rewriting via `lektor-gateway`.
- **Bilingual (English + German):** Auto-detects language and **never translates**; enforces *Neue deutsche Rechtschreibung* and German `Sie` vs. `du` formality controls.
- **Multi-Provider AI Routing:** Switch live or per request between `homelab` (Ollama / vLLM / llama.cpp), `gemini`, `openai`, `claude`, and `mistral`.
- **Decoupled MCP Server:** Built-in JSON-RPC 2.0 MCP adapter over both `POST /mcp` and `python -m lektor_gateway.mcp.stdio`.
- **Privacy by Design:** Zero PII logging, constant-time Bearer auth, token-bucket rate limiting, RFC 7807 errors, and non-root read-only Docker container.

---

## Quick Start (Guided Installer — Recommended)

```bash
git clone https://github.com/Bostame/lektor.git
cd lektor
make setup
```
The guided installer explains Lektor's **zero-telemetry privacy model** ([PRIVACY.md](PRIVACY.md)), lets you choose your AI provider (Homelab, Gemini, OpenAI, Claude, or Mistral), optionally sets up the silent macOS background service & `/Applications/Lektor.app` (with clear permission explanations), and walks you through installing the browser extension.

---

## Manual Quick Start (Zero Laptop Load — Gemini Free Tier)

### 1. Configure Your Isolated Environment
```bash
cp .env.example .env
```
Edit `.env`:
```env
LEKTOR_API_KEY=pick-a-random-local-secret
LEKTOR_DEFAULT_PROVIDER=gemini
LEKTOR_GEMINI_API_KEY=<your-google-ai-studio-key>
LEKTOR_GEMINI_MODEL=gemini-3.5-flash-lite
```
*(Later, when your homelab is powered on, flip one line: `LEKTOR_DEFAULT_PROVIDER=homelab`.)*

### 2. Start the Gateway Locally (Isolated `.venv`)
```bash
make gateway-dev
```
Verify:
```bash
./clients/ios-shortcuts/test-curl.sh http://127.0.0.1:8090 <your-lektor-api-key>
```

### 3. Launch the Native macOS Menu Bar App
```bash
make macos-run
```
Click the **Lektor** icon in your menu bar → Gear icon → enter `http://127.0.0.1:8090` and your `LEKTOR_API_KEY` → **Test & Refresh Providers**.

### 4. Connect Your iOS / iPadOS
Follow the 3-action Apple Shortcut guide in [`clients/ios-shortcuts/README.md`](clients/ios-shortcuts/README.md).

---

## Repository Layout

| Path | Description |
| --- | --- |
| `AGENTS.md` | Enterprise Context Record (invariants, boundaries, verification gates) |
| `docs/adr/` | Architecture Decision Records (`ADR-001` .. `ADR-005`) |
| `docs/architecture.md` | Full system architecture, API contract, and roadmap |
| `gateway/` | FastAPI AI Gateway + decoupled MCP server + isolated `.venv` + Docker |
| `clients/macos/` | Native SwiftUI macOS Menu Bar App (`LektorMac` / `dist/Lektor.app`) |
| `clients/browser/` | Cross-platform Manifest V3 Browser Extension (Chrome, Edge, Brave, Arc, Firefox — works on macOS, Windows & Linux) |
| `clients/ios-shortcuts/` | Hassle-free iOS / iPadOS Apple Shortcuts guide & connectivity test script |

---

## License

MIT — see [LICENSE](LICENSE).
