<div align="center">

<img src="clients/browser/icons/icon-128.png" alt="Lektor logo" width="84" height="84" />

# Lektor

**A private, local-first, open-source writing assistant for macOS, Windows, Linux, Browsers, iOS / iPadOS, and AI Agents.**
Instant `0 ms` offline spelling & grammar · On-demand AI rewriting & translation across 11 languages · Zero telemetry, zero data retention.

<p>
  <a href="https://github.com/Bostame/lektor/releases/latest">
    <img src="https://img.shields.io/github/v/release/Bostame/lektor?style=flat&color=0D9488&label=Release" alt="Latest Release" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-Apache%202.0-0D9488?style=flat" alt="Apache 2.0 License" />
  </a>
  <a href="https://github.com/Bostame/lektor/releases/latest">
    <img src="https://img.shields.io/badge/macOS-13%2B%20Universal-181B22?style=flat&logo=apple&logoColor=white" alt="macOS 13+ Universal" />
  </a>
  <a href="https://apps.microsoft.com/detail/9NNPRGX5RJ8S">
    <img src="https://img.shields.io/badge/Windows-Microsoft%20Store-0D9488?style=flat&logo=windows&logoColor=white" alt="Microsoft Store" />
  </a>
  <a href="https://github.com/Bostame/lektor/releases/latest">
    <img src="https://img.shields.io/badge/Linux-AppImage%20%2F%20deb%20%2F%20rpm-181B22?style=flat&logo=linux&logoColor=white" alt="Linux x86_64" />
  </a>
  <a href="https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo">
    <img src="https://img.shields.io/badge/Chrome%20%2F%20Brave-Web%20Store-181B22?style=flat&logo=googlechrome&logoColor=white" alt="Chrome Web Store" />
  </a>
  <a href="https://addons.mozilla.org/en-US/firefox/addon/lektor/">
    <img src="https://img.shields.io/badge/Firefox-Add--ons-181B22?style=flat&logo=firefox&logoColor=white" alt="Firefox Add-ons" />
  </a>
  <a href="https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm">
    <img src="https://img.shields.io/badge/Edge-Add--ons-181B22?style=flat&logo=microsoftedge&logoColor=white" alt="Microsoft Edge Add-ons" />
  </a>
  <a href="PRIVACY.md">
    <img src="https://img.shields.io/badge/Telemetry-Zero-0D9488?style=flat" alt="Zero Telemetry" />
  </a>
</p>

<p>
  <a href="https://bostame.github.io/lektor/"><strong>Website</strong></a> ·
  <a href="https://apps.microsoft.com/detail/9NNPRGX5RJ8S"><strong>Microsoft Store</strong></a> ·
  <a href="https://github.com/Bostame/lektor/releases/latest"><strong>GitHub Releases</strong></a> ·
  <a href="https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo"><strong>Chrome Web Store</strong></a> ·
  <a href="https://addons.mozilla.org/en-US/firefox/addon/lektor/"><strong>Firefox Add-ons</strong></a> ·
  <a href="https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm"><strong>Edge Add-ons</strong></a> ·
  <a href="ROADMAP.md"><strong>Roadmap</strong></a>
</p>

<br />

<img src="site/assets/00-hero-ecosystem.png" alt="Lektor across macOS, Windows, Linux, Browser Extension, and iPhone" width="100%" />

</div>

---

## Install in Seconds

### Desktop Apps (macOS · Windows · Linux)

| Platform | Install |
| --- | --- |
| **macOS** (Apple Silicon & Intel Universal) | `brew tap Bostame/lektor https://github.com/Bostame/lektor && brew install --cask lektor` (optional `brew install harper`) — or download **`Lektor-macOS-Universal-v0.9.0.dmg`** from [GitHub Releases](https://github.com/Bostame/lektor/releases/latest) |
| **Windows** (x64 · Rust + Tauri v2) | Install from the [**Microsoft Store**](https://apps.microsoft.com/detail/9NNPRGX5RJ8S) or run `winget install 9NNPRGX5RJ8S` (**Microsoft-signed, zero SmartScreen warning, automatic updates**) — or download direct **`Lektor-Windows-x64-v0.9.0.msi`** / **`-setup.exe`** from [GitHub Releases](https://github.com/Bostame/lektor/releases/latest) (embedded offline `harper-core`, zero `node_modules`) |
| **Linux** (x86_64 · Wayland & X11) | Download **`Lektor-Linux-x86_64-v0.9.0.AppImage`**, **`.deb`** (Ubuntu/Debian), or **`.rpm`** (Fedora/RHEL) from [GitHub Releases](https://github.com/Bostame/lektor/releases/latest) (embedded `harper-core`, Flathub manifest `io.github.bostame.lektor`) |

> [!NOTE]
> **First launch on macOS (Gatekeeper):** Because Lektor is a free, open-source app distributed with ad-hoc code signing (no paid Apple Developer notarization), macOS may show *"Apple could not verify 'Lektor' is free of malware"* on first launch. Click **Done**, open **System Settings → Privacy & Security**, and click **Open Anyway** — or clear the download quarantine flag once in Terminal:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Lektor.app
> ```
> *(Homebrew users can also pass `brew install --cask --no-quarantine lektor`.)*
> **First launch on Windows:** Install from the [**Microsoft Store**](https://apps.microsoft.com/detail/9NNPRGX5RJ8S) (`winget install 9NNPRGX5RJ8S`) for a Microsoft-signed build with zero SmartScreen prompts and automatic updates. Direct `.msi`/`.exe` installers from GitHub Releases are unsigned open-source builds verified via `SHA256SUMS.txt` (if SmartScreen prompts *"Windows protected your PC"*, click **More info** → **Run anyway**).

### Browsers, iPhone / iPad & Self-Hosted

| Surface | Install |
| --- | --- |
| **Chrome, Brave, Arc** | Install from the [**Chrome Web Store**](https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo) (offline Harper WASM bundled) |
| **Firefox** | Install from [**Firefox Add-ons (AMO)**](https://addons.mozilla.org/en-US/firefox/addon/lektor/) |
| **Microsoft Edge** | Install from [**Microsoft Edge Add-ons**](https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm) (automated store updates; MV3 `.zip` also in [Releases](https://github.com/Bostame/lektor/releases/latest)) |
| **iPhone & iPad** | Open `https://<your-gateway>/app` → **Add to Home Screen**, or install the 1-click Apple-signed [`Lektor.shortcut`](clients/ios-shortcuts/Lektor.shortcut) & [`Lektor-Quick-Fix.shortcut`](clients/ios-shortcuts/Lektor-Quick-Fix.shortcut) |
| **Self-Hosted Gateway** | Run `make setup`, deploy with [Docker + HTTPS / Reverse Proxy](docs/SELF_HOSTED_DEPLOYMENT.md), or follow the [Private Network / VPN Guide](docs/HOMELAB_DEPLOYMENT.md) |

---

## See Lektor in Action

<table>
  <tr>
    <td width="50%">
      <img src="site/assets/08-macos-selection-onboarding.png" alt="Native Desktop Selection Quick Button and Onboarding" />
      <p align="center"><strong>Native Desktop HUD &amp; Onboarding (macOS · Windows · Linux)</strong><br />Hover-pick Fix, Rewrite, or Translate on macOS, or press <code>Ctrl+Alt+L/R/T</code> on Windows &amp; <code>Alt+Shift+L/R/T</code> on Linux.</p>
    </td>
    <td width="50%">
      <img src="site/assets/01-inline-underlines.png" alt="Browser Extension Offline Inline Underlines" />
      <p align="center"><strong>Offline Browser Underlines (~4 ms)</strong><br />Bundled Harper WASM + flat 2 px editorial underlines with 1-click hover fixes and zero server calls.</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="site/assets/09-openai-emclient-mcp.png" alt="OpenAI-Compatible Gateway API, eM Client and MCP" />
      <p align="center"><strong>OpenAI-Compatible API, eM Client &amp; MCP</strong><br />Drop your Gateway <code>/v1</code> URL into eM Client, Raycast, or IDEs alongside self-contained MCP tools.</p>
    </td>
    <td width="50%">
      <img src="site/assets/10-multilingual-phone-light.png" alt="11 Languages, Light/Dark Themes and Mobile PWA" />
      <p align="center"><strong>11 Languages, Auto/Dark/Light &amp; iPhone <code>/app</code></strong><br />Configurable language pairs with register control, Editorial Paper Light mode, and thumb-centered mobile PWA.</p>
    </td>
  </tr>
</table>

---

## Why Lektor

- **Local-First (`0 ms`) Offline Grammar:** Spelling, whitespace, punctuation spacing, repeated words, English `a`/`an` & common traps, and German Duden spacing run 100% locally in `0 ms` — enriched offline by **Harper** (embedded `harper-core` on Windows & Linux, CLI on macOS, bundled WASM in Browsers) and optional self-hosted **LanguageTool**.
- **3-Pillar Progressive HUD (`Fix` · `Rewrite` · `Translate`):** Pick your exact action (`⌘1`–`⌘3` / `Ctrl+1–3`, global hotkeys `⌥⌘L` / `⌃⌥R` / `⌃⌥T` on macOS, `Ctrl+Alt+L/R/T` on Windows, `Alt+Shift+L/R/T` on Linux X11 & 1-click Ubuntu Wayland shortcuts, or `Alt+Shift+L` in browsers) *before* spending a single token — with live SSE streaming, session-only **HUD Engine Switcher**, word-level diffs, optional **Why** (`Explain`) bullets, **Custom Instructions**, **Protected Terms Glossary**, **Per-App / Per-Site Tone Memory**, and RAM-only undo (`← Prev`).
- **11 Configurable Languages (Default `EN ⇄ DE`):** Pick any pair across **EN, DE, FR, ES, IT, NL, PT, PL, SV, TR, BN (বাংলা)**. Writing modes strictly lock to your input language (never translate), while **Translate** respects formal/informal register (*Sie/du*, *vous/tu*, *usted/tú*, *আপনি/তুমি*, etc.) and auto-corrects mixed-language `Auto` detection.
- **Per-Action Routing (Zero Lock-In):** Run completely offline, auto-detect local **Ollama / LM Studio / MLX** in 1 click, route **Translate** to **DeepL API** (500k chars/mo free `:fx`), or connect **Gemini, Anthropic Claude, OpenAI, Mistral**, or any OpenAI-compatible server.
- **Privacy & Security by Architecture:** Zero analytics, zero telemetry, zero PII in logs, `#![forbid(unsafe_code)]` Rust desktop core with zero `node_modules`, OS Vault key encryption (Apple Keychain, Windows Credential Manager, Linux Secret Service + `zeroize`), background-isolated MV3 browser auth, strict `script-src 'self'` CSP on `/app`, and EN/DE OWASP LLM01 prompt-injection guards. See [PRIVACY.md](PRIVACY.md), [SECURITY.md](SECURITY.md), and [docs/CODE_SIGNING_POLICY.md](docs/CODE_SIGNING_POLICY.md).

---

## Choose Your Engine

| Setup | Privacy | Cost | Best For |
| --- | --- | --- | --- |
| **Offline Only (`0 ms` + Harper)** | 100% on-device | Free | Everyday spelling, grammar & formatting with zero AI |
| **Local AI (Ollama / LM Studio / MLX)** | 100% on-device | Free | Fast local Fix & Rewrite (`Qwen3-4B` / `Qwen2.5-7B`) — [Guide](docs/LOCAL_MODELS.md) |
| **Local AI + DeepL (`Per-Action Routing`)** | Hybrid | Free tier (`:fx`) | Sharpest European translation + formal/informal control |
| **Bring Your Own Cloud Key** | Direct to provider | Pay-per-token | Gemini, Claude, OpenAI, Mistral (also supports Bengali `bn`) |
| **Self-Hosted Gateway (Docker)** | Your own server | Self-hosted | Shared across macOS, Windows, Linux, Browser, iPhone `/app`, eM Client & MCP |

---

<details>
<summary><strong>Architecture Overview (Mermaid Diagram)</strong></summary>

<br />

```mermaid
flowchart LR
    subgraph Clients["Clients (All Platforms)"]
        Mac["macOS (Lektor.app)\n• 0 ms LektorCore + Harper\n• Selection Quick Button + ⌥⌘L / ⌃⌥R / ⌃⌥T\n• Right-click Services menu + Apply"]
        Desktop["Windows & Linux (Rust + Tauri v2)\n• 0 ms lektor-core + embedded harper-core\n• Ctrl+Alt+L/R/T (Win) · Alt+Shift+L/R/T (Linux)\n• OS Credential Vault + zero node_modules"]
        Browser["Browser Extension (MV3)\n• Chrome, Brave, Edge, Arc, Firefox\n• Offline Harper WASM + Alt+Shift+L HUD"]
        iOS["iOS, iPadOS & Android\n• Built-in /app SSE PWA + 1-Click Apple Shortcuts"]
        Agents["AI Agents & Mail Clients\n• MCP (/mcp & stdio) + OpenAI /v1 API"]
    end

    subgraph Runtime["Flexible Backends"]
        Direct["Zero-Terminal Direct Mode\n(Local Ollama / LM Studio / MLX / DeepL / Cloud Key)"]
        GW["Lektor Gateway (FastAPI + Docker)\nHTTPS Reverse Proxy or Private VPN + 2s Failover"]
    end

    Mac --> Direct
    Desktop --> Direct
    Browser --> Direct
    Mac --> GW
    Desktop --> GW
    Browser --> GW
    iOS --> GW
    Agents --> GW
```

</details>

<details>
<summary><strong>Repository Map &amp; Documentation</strong></summary>

<br />

| Path | Description |
| --- | --- |
| [`ROADMAP.md`](ROADMAP.md) | Living project compass (completed, current phase, upcoming milestones) |
| [`CHANGELOG.md`](CHANGELOG.md) | Full SemVer release history |
| [`AGENTS.md`](AGENTS.md) | Authoritative Context Record, architectural invariants & verification gates |
| [`PRIVACY.md`](PRIVACY.md) / [`SECURITY.md`](SECURITY.md) | Zero-data-retention disclosure & vulnerability reporting policy |
| [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) | Dependency licenses, optional tool notices & trademark disclaimers |
| [`docs/APP_BLUEPRINT.md`](docs/APP_BLUEPRINT.md) | UX design system, 3-pillar HUD, 8 modes, keyboard shortcuts & client parity |
| [`docs/AUDIT_PLAYBOOK.md`](docs/AUDIT_PLAYBOOK.md) | Industry-standard pre-release & continuous engineering audit playbook |
| [`docs/CODE_SIGNING_POLICY.md`](docs/CODE_SIGNING_POLICY.md) | Windows SignPath Foundation code-signing governance & build provenance |
| [`docs/INFRASTRUCTURE_BLUEPRINT.md`](docs/INFRASTRUCTURE_BLUEPRINT.md) | Deployment topologies, fast failover, reverse-proxy/VPN & Docker hardening, CI/CD |
| [`docs/LOCAL_MODELS.md`](docs/LOCAL_MODELS.md) | Step-by-step Ollama, LM Studio & llama.cpp setup + verified local benchmarks |
| [`docs/SELF_HOSTED_DEPLOYMENT.md`](docs/SELF_HOSTED_DEPLOYMENT.md) | Docker + Caddy Auto-SSL, Nginx/Traefik, or Cloudflare Tunnel deployment guide |
| [`docs/HOMELAB_DEPLOYMENT.md`](docs/HOMELAB_DEPLOYMENT.md) | Private-network, LAN & homelab guide (Tailscale / WireGuard / LAN + 2s failover) |
| [`deploy/caddy/`](deploy/caddy) | Hardened Caddy 2 reverse-proxy `Caddyfile` + Docker Compose HTTPS overlay |
| [`docs/adr/`](docs/adr) | Architecture Decision Records (`ADR-001` .. `ADR-007`) |
| [`Casks/lektor.rb`](Casks/lektor.rb) | Homebrew Cask formula for macOS (`brew install --cask lektor`) |
| [`gateway/`](gateway) | FastAPI AI Gateway (`REST`, `SSE`, `plain`, `/v1/chat/completions`, `/v1/check`, `/app` PWA, `MCP`) |
| [`clients/macos/`](clients/macos) | Native Universal (`arm64` + `x86_64`) SwiftUI/AppKit macOS app (`LektorCore` + `LektorMac` + `.dmg`) |
| [`clients/desktop/`](clients/desktop) | Native Windows & Linux desktop app (Rust + Tauri v2, `#![forbid(unsafe_code)]`, embedded `harper-core`, Flathub) |
| [`clients/browser/`](clients/browser) | Cross-platform Manifest V3 Browser Extension (Chrome, Brave, Edge, Arc, Firefox + automated 3-store kit) |
| [`clients/ios-shortcuts/`](clients/ios-shortcuts) | Apple-signed `Lektor.shortcut` & `Lektor-Quick-Fix.shortcut`, `build_shortcut.py` & How-To guide |
| [`locales/`](locales) | Shared UI localization catalogs (`en.json`, `de.json`) and community translation guide |
| [`scripts/`](scripts) | Guided installer (`make setup`), locale validator & EN/DE latency benchmark suite |
| [`site/`](site) | Project website deployed to [bostame.github.io/lektor](https://bostame.github.io/lektor/) |

</details>

---

## Code signing & release provenance

All macOS, Windows, and Linux installers are built exclusively on public GitHub Actions runners from immutable Git tags (`v*`) and published with unified `SHA256SUMS.txt` checksums. Windows builds on the [**Microsoft Store**](https://apps.microsoft.com/detail/9NNPRGX5RJ8S) (`winget install 9NNPRGX5RJ8S`) are **Microsoft-signed MSIX** packages with zero SmartScreen warnings; standalone GitHub `.dmg`, `.msi`/`.exe`, and Linux packages are currently ad-hoc signed on macOS and unsigned on Windows/Linux until SignPath Foundation / Apple Developer ID signing is enabled. This program will not transfer any information to other networked systems unless specifically requested by the user or the person installing or operating it. See our [Code signing policy](docs/CODE_SIGNING_POLICY.md) and [Privacy Policy](PRIVACY.md).

---

## Contributing, Support & License

- **Creator & Maintainer:** **Md Bayazid Bostame** · **Coding Partner:** Antigravity
- **Contributing:** See [CONTRIBUTING.md](CONTRIBUTING.md) (*Issue first, PR second*) and [locales/README.md](locales/README.md) for UI translation packs.
- **Support:** Lektor is free and open-source forever — if it saves you time, you can [Sponsor on GitHub](https://github.com/sponsors/Bostame) or drop a star!
- **License:** Apache License 2.0 — see [LICENSE](LICENSE), [NOTICE](NOTICE), and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
