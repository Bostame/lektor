# Lektor Roadmap & Project Compass

This document is the single source of truth for where **Lektor** stands today and what comes next. Updated alongside every milestone so contributors and users never lose sight of the direction.

---

## Completed Milestones

### v0.1.0 — Core Foundation
- [x] Enterprise FastAPI Gateway (`REST`, `plain-text`, `MCP` `/mcp` & `stdio`)
- [x] Multi-provider routing (`homelab`, `gemini`, `openai`, `claude`, `mistral`)
- [x] Bilingual English & German prompts (same-language lock + German `Sie`/`du`)
- [x] Native macOS menu-bar app (`Lektor.app`) + `0 ms` `LektorCore` engine + unit tests
- [x] Manifest V3 cross-platform Browser Extension (background-isolated auth + Shadow DOM)
- [x] iOS / iPadOS 3-action Apple Shortcut guide + hardened non-root Docker + Node 24 CI

### v0.2.0 – v0.2.1 — Daily Polish, Zero-Terminal UX & Governance
- [x] 7 Pre-AI Tone Pills (`Fix`, `Rephrase`, `Clarity`, `Concise`, `Formal`, `Casual`, `Academic`)
- [x] Zero-Terminal Direct Mode & 2-step in-app onboarding (no Python/Docker required)
- [x] Optional `Explain` learning toggle + RAM-only undo history (`← Prev`)
- [x] Expanded `0 ms` EN + DE grammar rules + Personal Dictionary + optional Harper bridge
- [x] Raycast/Spotlight-grade frosted-glass macOS UI, gliding pills, flat `Menu` chips & `⌥⌘L` / `⇧⌘↩`
- [x] Formal `APP_BLUEPRINT.md`, `INFRASTRUCTURE_BLUEPRINT.md`, `PRIVACY.md`, `SECURITY.md`
- [x] Automated tag-driven Releases (`v0.2.1` `.dmg` + `SHA256SUMS.txt`) & live GitHub Pages website

---

### v0.3.0 – v0.4.0 — Community Flexibility, Offline Grammar & Mobile PWA
- [x] **Bring-Your-Own Custom Endpoint (`custom`):** Point `Lektor.app` or Browser Extension directly at *any* OpenAI-compatible server (Ollama, LM Studio, Apple MLX, vLLM, LiteLLM, Open WebUI, OpenRouter, or your own server) — Homelab Gateway is 100% optional.
- [x] **Community-First Editorial Website & Deployment Guides:** Clear paths for Offline (`0 ms`), Laptop Local AI, Any Custom Server, or Optional Self-Hosted Gateway.
- [x] **macOS Keychain Storage:** Migrated Direct & Gateway API keys from `UserDefaults` to encrypted Apple Keychain (`KeychainStore.swift`, automatic legacy purge).
- [x] **Style Presets:** Built-in bilingual 1-click presets (*German Email (Sie)*, *German Chat (du)*, *Concise Update (EN)*, *Academic Paper*) + save/remove custom combos.
- [x] **Cross-Provider Benchmark Suite (`scripts/benchmark.py` / `make benchmark`):** Reproducible EN + DE latency & output benchmark supporting both Lektor Gateway and `--direct` local Ollama / LM Studio / Apple MLX endpoints.
- [x] **1-Command iOS Shortcut Helper (`make ios-setup`):** Prints ready-to-paste LAN / WireGuard `/v1/rewrite/plain` URLs and headers for 3-action Apple Shortcuts.
- [x] **Live Test with Laptop Local AI:** Benchmarked `qwen2.5:7b-instruct` locally on 18 GB Apple Silicon (`734 ms` warm median direct / `1,144 ms` via Gateway — matching or beating Cloud APIs 100% offline).
- [x] **Fast-Failover Provider Routing (`LEKTOR_FALLBACK_PROVIDER` + `2s` connect timeout):** Always-on lightweight homelab CT tries local GPU AI first and automatically falls back to a Cloud API in ≤ 2 s when the GPU host is powered off (never triggers on explicitly pinned local requests; surfaces transparent `(fallback)` badge in clients).
- [x] **Direct Mode SSE Streaming & Premium UI Polish:** Live token streaming in `Lektor.app` Direct Mode (Ollama / Custom API / Cloud keys), real word-level LCS diff in Browser Direct Mode, transparent fallback badges, and actionable error recovery banner (*Retry with <Provider>*).
- [x] **Universal macOS Binary (`arm64` + `x86_64`) & Browser JS CI Tests:** Single `.dmg` supports both Apple Silicon and Intel Macs; zero-dependency `node --test` suite tests `local_checker.js` + Chrome/Firefox manifests on every push.
- [x] **3-Pillar Progressive UI, Explicit `EN ⇄ DE` Translation & `8,000`-Char Guardrails:** Simplified `Lektor.app` and the Browser Extension Shadow DOM HUD to 3 primary pillars (`Fix` · `Rewrite` · `Translate`, `⌘1`–`⌘3`) with contextual sub-strips (auto-mapping `Formal` → German `Sie` and `Casual` → German `du`), quiet icon-only editorial presets (`🔖`) & Explain (`💡`), explicit `Translate (EN ⇄ DE)` across all clients, and `8,000`-char AI limits + `12,000`-char freeze protection.
- [x] **Native Claude Direct Mode, Unified Floating Panel & Anti-Chat Prompt Framing:** Added native **Anthropic Claude** Direct Mode on macOS & Browser, unified `Lektor.app` into a single borderless `LektorFloatingPanel` anchored below `NSStatusItem` (code-signed `--identifier dev.lektor.mac`), unified Lektor brand icons + on-demand `chrome.scripting` injection across Browser Extension surfaces, and added 1-shot `<text>` anti-chat prompt framing + whitespace-tolerant `---EXPLAIN---` parsing for local 4B–7B models.

---

- [x] **Deeper Offline Grammar (Harper EN + Optional LanguageTool EN & DE):** Live structured `harper-cli lint --format json` integration in `Lektor.app` (`HarperOutputParser` + `HarperBridge` with exact Unicode/UTF-16 spans, 1-click `Tab`/`Fix All` pills, and German auto-skip), plus Gateway `POST /v1/check` bridging optional self-hosted LanguageTool (`LEKTOR_LANGUAGETOOL_URL`) and host `harper-cli` directly into both `Lektor.app` and the Browser Extension corner pill (`Fix (N)`).
- [x] **Built-In Mobile & Cross-Platform Web App (`/app` PWA) & Homebrew Cask (`v0.4.0`):** Zero-dependency installable PWA at `GET /app` for iPhone, iPad, Android, Linux & Windows + `Casks/lektor.rb` (`brew install --cask lektor`) + automated Universal `v0.4.0` release.
- [x] **1-Step Global Shortcuts, macOS Services Menu, Standardized Errors & Speed Polish (`v0.4.1`):** Direct `⌃⌥R` (Rewrite → Rephrase) & `⌃⌥T` (Translate) global hotkeys alongside `⌥⌘L` (Fix / toggle), native macOS Right-Click `NSServices` menu (*Lektor: Fix / Rewrite / Translate*), unified plain-English `ErrorPresenter` + calm "AI Required" card across all clients, adaptive ~150–220 ms faster capture/paste polling, Ollama `keep_alive: "15m"`, and modularized SwiftUI views (`SettingsView`, `OnboardingView`, `ShortcutGuideView`).
- [x] **Unified Editorial Ink & Teal Design System, Browser Hover Fix Preview & Dedicated Mobile PWA Settings (`v0.4.2`):** Extracted Lektor's signature `#0D9488` Editorial Teal palette from the fountain-pen icon across all 4 surfaces (`Theme.swift`, Browser Extension, `/app` PWA, Website), unified 1-click inline `[🌐 Auto | EN | DE]` & `[👥 Auto | Formal | Casual]` pills + diagonal pencil `Rewrite` icon + single-focal-point Apply flow + tactile macOS top bar (`[● Ollama]` + Settings `Live AI`), added zero-clutter Browser corner pill with hover fix-overview card + auto-fade `✓ Fixed`, upgraded `/app` Mobile PWA with a dedicated Settings screen (`Connected`, verified `Save & Connect`, `Disconnect`, `AI Provider`), and added `THIRD_PARTY_LICENSES.md` + author attribution.
- [x] **Architectural Squircle Polish, Unified Settings, Zero-Disk Harper & Non-Jumping Browser HUD (`v0.4.3`):** Unified `7 pt` continuous squircles & quiet bottom-right `v0.4.3` Settings footers across all 4 surfaces, merged Setup Wizard into unified `SettingsView` with live Shortcut Permission status, upgraded Harper to zero-disk `stdin` streaming (`Lektor.app` + Gateway), locked top-anchored Browser popover positioning across tab switches, and scoped Instant Hints strictly to the **Fix** tab.
- [x] **High-Contrast Frosted Glass & Screen-Adaptive HUD Sizing (`v0.4.4`):** Added `LektorWindowSurface` high-contrast dark/light backing scrim over macOS vibrancy (`rgba(20, 22, 26, 0.965)` parity across Browser, `/app` PWA, and Website) for crisp legibility over bright external screens, plus bounded screen-adaptive sizing per active monitor (`552 pt` compact laptop · `588 pt` standard · `640 pt` large external monitor).
- [x] **Personalization, Protected Terms, Hardened Custom Instructions & EN/DE OWASP Guard (`v0.5.0`):** Added **Protected Terms Glossary** (up to 50 terms across all clients + MCP), **Per-App / Per-Site / Mobile Tone Memory** with visible removable chips & 1-click Reset, 1-line **Custom Instruction ("Ask Lektor")** with unified inline `Run` button across `Lektor.app`, Browser Extension, and `/app` PWA, portable **EN + DE OWASP LLM01** fail-closed injection & invisible-char defense, unified phone `/app` Settings `Done` save flow + `no-cache`, and GitHub Sponsors support.

## Upcoming — Sequenced Enhancement Plan

### Phase 5b — Homelab Deployment
- [ ] **Homelab CT Deployment + Optional LanguageTool Container:** Deploy `lektor-gateway` on dedicated CT over WireGuard with local AI host + Gemini fallback and optional self-hosted LanguageTool (`EN` + `DE` offline spelling & grammar for Mac, Browser, and iPhone 24/7).

### Phase 6 (`v0.6.0`) — Standalone Browser Intelligence & macOS Polish
- [x] **Embedded `harper.js` (WASM) in Browser Extension:** Bundled Harper's slim WebAssembly engine (Apache-2.0, SHA-256 verified via `scripts/fetch-harper-wasm.sh`) inside the MV3 background worker for `~4 ms` offline English spelling & grammar in any browser even without a local Gateway (auto-skips German drafts, respects Protected Terms).
- [x] **Optional Inline Squiggle Underlines in Browser:** Toggleable (`Inline underlines` Teal pill switch in popup) zero-DOM-mutation Shadow DOM wavy underlines (`#F87171` spelling, `#FBBF24` grammar, `#38BDF8` formatting) inside web text fields and `contenteditable` editors alongside the hover fix preview card.
- [x] **In-App Update Checker (`Lektor.app`):** Quiet, strictly on-demand *"Check for Updates"* control in Settings (ephemeral zero-cookie fetch to GitHub Releases only when clicked, validates trusted `Bostame/lektor/releases` URLs — zero background pings, zero telemetry).

### Phase 7 (`v0.7.0`) — Public Store Distribution
- [ ] **Public Browser Store Publishing (Chrome Web Store & Firefox AMO):** Publish once Phases 5–6 are complete using `clients/browser/STORE_LISTING.md` so general users install in 1 click with zero Developer Mode steps.
- [ ] **Apple Developer ID Notarization:** Optional paid Developer ID certificate for Gatekeeper-notarized `.dmg` builds.

### Phase 8 (`v0.8.0+`) — Native Windows/Linux & Community Language Packs
- [ ] **Native Windows & Linux Companion Tray App (Tauri v2):** Lightweight Rust tray app (embedded `harper-core` + OS credential store + `Ctrl+Alt+L/R/T` global hotkeys) sharing the exact same Direct / Gateway contract and Editorial Ink & Teal design language.
- [ ] **Configurable Language Pairs (`Community-Friendly`):** Contributor-ready architecture for additional languages beyond `EN` / `DE` (e.g., `FR`, `ES`, `NL`, `IT`) while keeping the fast 3-slot switcher (`Auto | L1 | L2`).
