# Lektor

**A private, local-first, open-source writing assistant for macOS, Browsers, iOS / iPadOS, and AI Agents (MCP) — supporting configurable language pairs (11 languages, default EN ⇄ DE) with zero telemetry and zero data retention.**

Website: **https://bostame.github.io/lektor/** · Latest Release: **https://github.com/Bostame/lektor/releases/latest** · Stores: [**Chrome Web Store**](https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo) · [**Firefox Add-ons**](https://addons.mozilla.org/en-US/firefox/addon/lektor/)

---

## Architecture at a Glance

```mermaid
flowchart LR
    subgraph Clients["Clients (All Platforms)"]
        Mac["macOS (Lektor.app)\n• 0 ms LektorCore + Harper\n• ⌥⌘L Fix · ⌃⌥R Rewrite · ⌃⌥T Translate\n• Right-click Services menu + Apply"]
        Browser["Browser Extension (MV3)\n• Chrome, Brave, Edge, Arc, Firefox\n• Offline Harper WASM + Selection Button + Alt+Shift+L HUD"]
        iOS["iOS, iPadOS & Android\n• Built-in /app PWA + 1-Click Apple Shortcut"]
        Agents["AI Agents / IDEs\n• MCP (/mcp & stdio)"]
    end

    subgraph Runtime["Flexible Backends"]
        Direct["Zero-Terminal Direct Mode\n(Local Ollama / LM Studio / Cloud API Key)"]
        GW["Lektor Gateway (FastAPI + Docker)\nLocal LaunchAgent or Homelab over WireGuard"]
    end

    Mac --> Direct
    Browser --> Direct
    Mac --> GW
    Browser --> GW
    iOS --> GW
    Agents --> GW
```

### Key Capabilities
- **0 ms Local-First + Deep Offline Grammar:** Spelling, stray indentation, trailing whitespace, punctuation spacing, repeated words, English `a`/`an` & common traps (`discuss about`, `could of`, `alot`), and German Duden spacing (`z. B.`, `d. h.`, `u. a.`) run offline in `0 ms` — seamlessly enriched by optional local **Harper** (`brew install harper`, EN) and self-hosted **LanguageTool** (`POST /v1/check`, EN + DE) in both `Lektor.app` and the Browser Extension.
- **3-Pillar Progressive HUD (`Fix` · `Rewrite` · `Translate`):** Pick **Fix** (`⌘1`), **Rewrite** (`⌘2`: *Rephrase*, *Clarity*, *Concise*, *Formal*, *Casual*, *Academic* + 1-line **Custom Instruction** with inline `Run`), or **Translate** (`⌘3`: *EN ⇄ DE*) *before* spending any AI tokens — with live SSE streaming, red/green word diffs, optional **Why** (`Explain`) bullets, **Protected Terms Glossary**, **Per-App / Per-Site Tone Memory**, `8,000`-char guardrails, and RAM-only undo history (`← Prev`).
- **Configurable Language Pairs (11 Languages, Default `EN ⇄ DE`):** Pick any primary & secondary pair in Settings (`[ English ⌄ ] ⇄ [ German ⌄ ]` across **EN, DE, FR, ES, IT, NL, PT, PL, SV, TR, BN (বাংলা)**) while keeping the 1-click 3-slot HUD switcher (`[ 🌐 Auto | L1 | L2 ]`). All 7 writing modes strictly preserve the input language (never translate), while explicit **Translate** respects formal/informal register (`DE` *Sie/du*, `FR` *vous/tu*, `ES` *usted/tú*, `IT` *Lei/tu*, `NL` *u/jij*, `PL` *Pan/Pani/ty*, `TR` *siz/sen*, `BN` *আপনি/তুমি*) and dynamically flags engine limitations (e.g. DeepL unsupported languages) inline.
  - **Best-Practice Multilingual Setup:** Local `Qwen3-4B-Instruct` / `Qwen2.5-7B-Instruct` models handle **Fix & Rewrite** cleanly across all 11 languages at low latency (`~150 ms – 1.5 s` on GPU). For the sharpest **European Translation** (and formal/informal register control), pair local models for Fix/Rewrite with **DeepL API Free (`:fx` — 500k chars/month free)** via **Per-Action Routing** (`Translate → DeepL API`), or route Translate to a frontier cloud API (`Gemini`, `Claude`, `Mistral`) — which also supports **Bengali (`bn`)**.
- **Multilingual UI (`Auto / English / Deutsch`) & Dynamic Discovery:** Switch the interface language natively across macOS (`Lektor.app`), the Browser Extension (with Chrome/Firefox `_locales/` store support), and Phone `/app` PWA — plus contribute new UI packs via [`locales/`](locales/README.md). Gateway exposes `GET /v1/languages`, MCP `lektor_list_languages`, and `LEKTOR_LLM_EXTRA_MODELS=auto` startup model discovery.
- **Run Anywhere:** Completely offline (`0 ms`), directly against a **local model on your computer** ([docs/LOCAL_MODELS.md](docs/LOCAL_MODELS.md)), in a **dedicated Homelab CT over WireGuard** with fast 2-second cloud failover ([docs/HOMELAB_DEPLOYMENT.md](docs/HOMELAB_DEPLOYMENT.md)), or with your own **Gemini, OpenAI, Anthropic Claude, Mistral, or Custom OpenAI-compatible** endpoint.
- **OpenAI-Compatible Gateway API & MCP:** Plug third-party tools (**eM Client**, Raycast, Obsidian, IDEs) directly into your Lektor Gateway via `GET /v1/models` and `POST /v1/chat/completions` (JSON + SSE) using virtual Lektor writing models (`lektor-fix`, `lektor-formal`, `lektor-translate`, …) or opt-in `LEKTOR_OPENAI_COMPAT_ENABLED=true` chat passthrough (`lektor-chat` with automatic failover), alongside self-contained MCP (`/mcp` & `stdio`).
- **Zero Telemetry & Zero Data Retention:** Encrypted macOS Keychain storage, background-isolated browser auth, auth-locked `/app` PWA, and strict zero-PII logs — see [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

---

## Quick Start

### Option 1 — Normal Users (Zero Terminal, macOS & Browser)
1. **Browser Extension (1-Click Store Install):** Install directly from the [**Chrome Web Store**](https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo) (Chrome, Brave, Edge, Arc) or [**Firefox Add-ons**](https://addons.mozilla.org/en-US/firefox/addon/lektor/) — or download **`Lektor-macOS-Universal-v0.7.5.dmg`** (Apple Silicon + Intel) from [GitHub Releases](https://github.com/Bostame/lektor/releases/latest), or install on macOS via Homebrew:
   ```bash
   brew tap Bostame/lektor https://github.com/Bostame/lektor
   brew install --cask lektor
   brew install harper   # optional: deeper offline English grammar (0 AI tokens)
   ```
2. Drag **`Lektor.app`** to `/Applications` and open it.
3. Choose **Local Only (`0 ms`)**, **Direct AI** (Local **Ollama**, **Custom Server**, **Gemini**, **Anthropic Claude**, **OpenAI**, or **Mistral**), or **Lektor Gateway** in the welcome card.
4. **Phones & Tablets (iPhone, iPad, Android):** Open `https://<your-gateway>/app` in Safari/Chrome and tap **Add to Home Screen** (includes native iOS Share + strict CSP auth lock), or install the **1-click Apple-signed [`Lektor.shortcut`](clients/ios-shortcuts/Lektor.shortcut)** (all 9 modes + Language Pair) and **[`Lektor-Quick-Fix.shortcut`](clients/ios-shortcuts/Lektor-Quick-Fix.shortcut)** (zero-menu 1-tap grammar fix for Back Tap / Action Button — see [`clients/ios-shortcuts/README.md`](clients/ios-shortcuts/README.md)).

### Option 2 — Guided Installer (Developers & Self-Hosters)
```bash
git clone https://github.com/Bostame/lektor.git
cd lektor
make setup
```

### Option 3 — Self-Hosted Server (Automatic HTTPS Caddy or WireGuard Homelab)
- **Automatic HTTPS (Docker + Caddy Auto-SSL):** See [docs/SELF_HOSTED_DEPLOYMENT.md](docs/SELF_HOSTED_DEPLOYMENT.md) and [`deploy/caddy/`](deploy/caddy/).
- **Private LAN / WireGuard Homelab CT:** See [docs/HOMELAB_DEPLOYMENT.md](docs/HOMELAB_DEPLOYMENT.md).

---

## Repository Map

| Path | Description |
| --- | --- |
| [`ROADMAP.md`](ROADMAP.md) | Living project compass (completed, current phase, upcoming milestones) |
| [`AGENTS.md`](AGENTS.md) | Authoritative Context Record, architectural invariants & verification gates |
| [`PRIVACY.md`](PRIVACY.md) / [`SECURITY.md`](SECURITY.md) | Zero-data-retention disclosure & vulnerability reporting policy |
| [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) | Dependency licenses, optional tool notices & trademark disclaimers |
| [`docs/APP_BLUEPRINT.md`](docs/APP_BLUEPRINT.md) | UX design system, 3-pillar HUD, 8 modes, keyboard shortcuts & client parity |
| [`docs/AUDIT_PLAYBOOK.md`](docs/AUDIT_PLAYBOOK.md) | Industry-standard 6-domain pre-release & continuous engineering audit standard |
| [`docs/INFRASTRUCTURE_BLUEPRINT.md`](docs/INFRASTRUCTURE_BLUEPRINT.md) | Deployment topologies, fast failover, WireGuard/Docker hardening & CI/CD |
| [`docs/LOCAL_MODELS.md`](docs/LOCAL_MODELS.md) | Step-by-step Ollama, LM Studio & llama.cpp setup + verified local benchmarks |
| [`docs/SELF_HOSTED_DEPLOYMENT.md`](docs/SELF_HOSTED_DEPLOYMENT.md) | 3-minute automatic HTTPS deployment guide (Docker + Caddy 2 Auto-SSL) |
| [`docs/HOMELAB_DEPLOYMENT.md`](docs/HOMELAB_DEPLOYMENT.md) | Proxmox CT / Docker + WireGuard + 2s cloud failover homelab guide |
| [`deploy/caddy/`](deploy/caddy) | Hardened Caddy 2 reverse-proxy `Caddyfile` + Docker Compose HTTPS overlay |
| [`docs/adr/`](docs/adr) | Architecture Decision Records (`ADR-001` .. `ADR-006`) |
| [`Casks/lektor.rb`](Casks/lektor.rb) | Homebrew Cask formula for macOS (`brew install --cask lektor`) |
| [`gateway/`](gateway) | FastAPI AI Gateway (`REST`, `SSE`, `plain`, `/v1/check`, `/app` PWA, `MCP`) + `LaunchAgent` + Docker |
| [`clients/macos/`](clients/macos) | Native Universal (`arm64` + `x86_64`) SwiftUI/AppKit macOS app (`LektorCore` + `LektorMac` + `.dmg`) |
| [`clients/browser/`](clients/browser) | Cross-platform Manifest V3 Browser Extension (Chrome, Brave, Edge, Arc, Firefox + store kit) |
| [`clients/ios-shortcuts/`](clients/ios-shortcuts) | 1-click zero-secret Apple-signed `Lektor.shortcut` (9 modes + preview), auditable `build_shortcut.py` & How-To guide |
| [`locales/`](locales) | Shared UI localization catalogs (`en.json`, `de.json`) and community translation guide |
| [`scripts/`](scripts) | Guided installer (`make setup`) + EN/DE latency benchmark suite (`make benchmark`) |
| [`site/`](site) | Project website deployed to [bostame.github.io/lektor](https://bostame.github.io/lektor/) |

---

## Authors, Support & License

- **Creator & Maintainer:** **Md Bayazid Bostame** · **Coding Partner:** Antigravity
- **Support:** Lektor is free and open-source forever — if it saves you time, you can [Sponsor on GitHub](https://github.com/sponsors/Bostame).
- **License:** Apache 2.0 — see [LICENSE](LICENSE), [NOTICE](NOTICE), and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for attribution, third-party dependency licenses, and trademark notices.
