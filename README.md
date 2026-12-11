# Lektor

**A private, local-first, open-source writing assistant for macOS, Browsers, iOS / iPadOS, and AI Agents (MCP) — supporting English & German with zero telemetry and zero data retention.**

Website: **https://bostame.github.io/lektor/** · Latest Release: **https://github.com/Bostame/lektor/releases/latest**

---

## Architecture at a Glance

```mermaid
flowchart LR
    subgraph Clients["Clients (All Platforms)"]
        Mac["macOS (Lektor.app)\n• 0 ms LektorCore + underlines\n• ⌥⌘L global hotkey + Apply"]
        Browser["Browser Extension (MV3)\n• Chrome, Brave, Edge, Arc, Firefox\n• 0 ms pill + Alt+Shift+L popover"]
        iOS["iOS / iPadOS\n• 3-action Apple Shortcut"]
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
- **0 ms Local-First Checking:** Spelling, stray indentation, trailing whitespace, punctuation spacing, repeated words, English `a`/`an` & common traps (`discuss about`, `could of`, `alot`), and German Duden spacing (`z. B.`, `d. h.`, `u. a.`) run offline with zero API calls.
- **7 Pre-AI Tone Pills:** Pick **Fix**, **Rephrase**, **Clarity**, **Concise**, **Formal**, **Casual**, or **Academic** *before* spending any AI tokens — with live SSE streaming, red/green word diffs, optional **Explain** bullets, and RAM-only undo history (`← Prev`).
- **Native English & German:** Strict same-language lock (never translates) and explicit German `Sie` vs. `du` formality controls.
- **Run Anywhere:** Completely offline (`0 ms`), directly against a **local model on your computer** ([docs/LOCAL_MODELS.md](docs/LOCAL_MODELS.md)), in a **dedicated Homelab over WireGuard** ([docs/HOMELAB_DEPLOYMENT.md](docs/HOMELAB_DEPLOYMENT.md)), or with your own Gemini / OpenAI / Claude / Mistral API key.
- **Zero Telemetry & Zero Data Retention:** See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

---

## Quick Start

### Option 1 — Normal Users (Zero Terminal, macOS & Browser)
1. Download **`Lektor-macOS-arm64-v0.2.1.dmg`** (and/or **`lektor-browser-extension-v0.2.1.zip`**) from [GitHub Releases](https://github.com/Bostame/lektor/releases/latest).
2. Drag **`Lektor.app`** to `/Applications` and open it.
3. Choose **Local Only (`0 ms`)**, **Direct AI Key** (Gemini / OpenAI / Mistral / **Local Ollama**), or **Lektor Gateway** in the welcome card.

### Option 2 — Guided Installer (Developers & Self-Hosters)
```bash
git clone https://github.com/Bostame/lektor.git
cd lektor
make setup
```

### Option 3 — Dedicated Homelab (Proxmox CT / Docker + WireGuard)
See the full production deployment guide in [docs/HOMELAB_DEPLOYMENT.md](docs/HOMELAB_DEPLOYMENT.md).

---

## Repository Map

| Path | Description |
| --- | --- |
| [`ROADMAP.md`](ROADMAP.md) | Living project compass (completed, current phase, upcoming milestones) |
| [`AGENTS.md`](AGENTS.md) | Authoritative Context Record, architectural invariants & verification gates |
| [`PRIVACY.md`](PRIVACY.md) / [`SECURITY.md`](SECURITY.md) | Zero-data-retention disclosure & vulnerability reporting policy |
| [`docs/APP_BLUEPRINT.md`](docs/APP_BLUEPRINT.md) | UX design system, 7 writing modes, keyboard shortcuts & client parity |
| [`docs/INFRASTRUCTURE_BLUEPRINT.md`](docs/INFRASTRUCTURE_BLUEPRINT.md) | Deployment topologies, WireGuard/Docker hardening & CI/CD |
| [`docs/LOCAL_MODELS.md`](docs/LOCAL_MODELS.md) | Step-by-step Ollama, LM Studio & llama.cpp setup guide |
| [`docs/HOMELAB_DEPLOYMENT.md`](docs/HOMELAB_DEPLOYMENT.md) | Proxmox CT / Docker + WireGuard + energy-saving homelab guide |
| [`docs/adr/`](docs/adr) | Architecture Decision Records (`ADR-001` .. `ADR-006`) |
| [`gateway/`](gateway) | FastAPI AI Gateway (`REST`, `SSE`, `plain`, `MCP`) + `LaunchAgent` + Docker |
| [`clients/macos/`](clients/macos) | Native SwiftUI/AppKit macOS app (`LektorCore` + `LektorMac` + `.dmg` packager) |
| [`clients/browser/`](clients/browser) | Cross-platform Manifest V3 Browser Extension (Chrome, Brave, Edge, Arc, Firefox) |
| [`clients/ios-shortcuts/`](clients/ios-shortcuts) | Hassle-free 3-action iOS / iPadOS Apple Shortcut guide |
| [`site/`](site) | Project website deployed to [bostame.github.io/lektor](https://bostame.github.io/lektor/) |

---

## License

MIT — see [LICENSE](LICENSE).
