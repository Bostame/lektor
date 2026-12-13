# AGENTS.md — Lektor Context Record

This file is the authoritative context record for AI coding agents and human contributors working on **Lektor**.

## 1. Mission
Lektor is a privacy-first, open-source, local-first writing assistant (instant `0 ms` local spelling/grammar/formatting + on-demand AI rewriting) for **macOS**, **Browsers**, **iOS / iPadOS**, and **AI Agents (MCP)**, supporting **English (`en`)** and **German (`de`)** across **Local Models (Ollama / LM Studio)**, **Homelab AI over WireGuard**, and **Cloud APIs**.

## 2. Architectural Invariants (Non-Negotiable)
1. **Local-First, On-Demand AI:** Everyday spelling, formatting, indentation, punctuation spacing, repeated words, English `a`/`an` & common traps, and German Duden spacing run **100% locally in `0 ms`** with zero network latency. AI is invoked only on demand (`⌘↩` / **AI Rewrite**) or when **Live AI** is explicitly enabled.
2. **Zero PII & Zero Data Retention:** Never log raw user input (`req.text`) or LLM output (`rewritten_text`) in logs, error payloads, or metrics. In-memory undo history lives strictly in RAM and clears on app quit.
3. **Transport-Agnostic Core:** Business logic lives in `lektor_gateway/domain/` & `lektor_gateway/services/` (Python) and `clients/macos/Sources/LektorCore/` (Swift). REST (`api/`), MCP (`mcp/`), SwiftUI (`LektorMac/`), and Browser (`clients/browser/`) are thin adapters.
4. **Pure Domain Layers:** Neither `lektor_gateway/domain/` nor `LektorCore` may perform network or filesystem I/O.
5. **Constant-Time Auth:** Bearer token verification must always use `hmac.compare_digest`.
6. **Bilingual Integrity:** All 7 writing modes strictly preserve input language when `language=auto` (never translate), while explicit `mode=translate` translates `EN ⇄ DE` honoring German `Sie`/`du` register rules. All prompts wrap user drafts in `<text>...</text>` anti-chat framing.
7. **Decoupled MCP:** Lektor exposes its own self-contained MCP interface (`POST /mcp` and `stdio`). Never couple Lektor to personal/external homelab MCP codebases.
8. **Mandatory Documentation Synchronization:** Whenever any feature, mode, client, shortcut, or deployment flow changes, **always update all affected documents in the same commit**: `README.md`, `AGENTS.md`, `docs/APP_BLUEPRINT.md`, `docs/INFRASTRUCTURE_BLUEPRINT.md`, `CHANGELOG.md`, `site/index.html`, and relevant ADRs/guides.
9. **Strict Cross-Surface UI & Copy Parity (All 4 Interfaces):** Every visual component, color token (`Editorial Ink & Teal`: `#0D9488` / `#2DD4BF`), icon, button tier, control geometry (crisp architectural `7 pt` continuous squircles / `5 pt` inner active segments / `6 pt` status & meta tags — avoiding generic `999px` bubble capsules), control placement, and Settings metadata element (quiet bare `vX.Y.Z` muted text in the bottom Settings footer) MUST use the **exact same style, wording, and placement** across `Lektor.app` (macOS), Browser Extension (`content.js` & `popup.html`), `/app` Mobile PWA (`app.html`), and Website HUD (`site/index.html`). Never introduce a new UI pattern, label format, or badge style in one client without updating all sibling clients in the same commit.

## 3. Repository Map
- `ROADMAP.md` — Living project compass (completed, current phase, upcoming)
- `AGENTS.md` — Authoritative Context Record & invariants
- `PRIVACY.md`, `SECURITY.md`, & `THIRD_PARTY_LICENSES.md` — Zero-data-retention disclosure, vulnerability policy, dependency licenses & trademark notices
- `CONTRIBUTING.md` & `CHANGELOG.md` — Open-source contribution rules & SemVer history
- `docs/APP_BLUEPRINT.md` — Product design system, 3-pillar HUD, 8 modes, shortcuts & client UX parity
- `docs/INFRASTRUCTURE_BLUEPRINT.md` — Deployment topologies, WireGuard/Docker hardening & CI/CD
- `docs/LOCAL_MODELS.md` — Step-by-step local model setup (Ollama, LM Studio, llama.cpp)
- `docs/HOMELAB_DEPLOYMENT.md` — Dedicated homelab CT/Docker + WireGuard + energy-saving setup
- `docs/adr/` — Architecture Decision Records (`ADR-001` .. `ADR-006`)
- `Casks/lektor.rb` — Homebrew Cask formula for macOS (`brew install --cask lektor`)
- `gateway/` — FastAPI AI Gateway (`REST`, `SSE`, `plain`, `/v1/check` LanguageTool/Harper, `/app` Mobile PWA with dedicated Settings & verified Connect/Disconnect, `MCP`) + isolated `.venv` + macOS `LaunchAgent` scripts + Docker
- `clients/macos/Sources/LektorCore/` — Pure deterministic `0 ms` EN+DE rule engine & `WordDiff` (unit-tested)
- `clients/macos/Sources/LektorMac/` — Native Universal (`arm64` + `x86_64`) code-signed macOS app (`NSStatusItem`, unified borderless `LektorFloatingPanel`, inline `Auto/EN/DE` & Tone pills, unified `LektorActionButtonStyle`, 3 global Carbon hotkeys `⌥⌘L`/`⌃⌥R`/`⌃⌥T`, `NSServices` right-click menu, modular `SettingsView`/`OnboardingView`/`ShortcutGuideView`, `ErrorPresenter`, Keychain storage, `.dmg`)
- `clients/browser/` — Zero-dependency Manifest V3 browser extension (background-isolated auth, zero-clutter `0 ms` + Harper pill with hover fix-overview card & auto-fade `✓ Fixed`, frosted-glass 3-pillar HUD, Firefox `manifest.firefox.json`, and `STORE_LISTING.md` submission kit)
- `clients/ios-shortcuts/` — Hassle-free iOS / iPadOS Apple Shortcuts guide, `print-setup.sh` (`make ios-setup`), and connectivity test script
- `scripts/` — Guided interactive installer (`setup.sh` / `make setup`) and EN+DE latency benchmark suite (`benchmark.py` / `make benchmark`)
- `site/` — Self-contained GitHub Pages website (`https://bostame.github.io/lektor/`)
- `.github/workflows/` — Automated CI (`ci.yml`), GitHub Pages (`pages.yml`), and Tag Releases (`release.yml`)

## 4. Verification Gates (Required Before Merging)
```bash
# Gateway tests & lint (isolated .venv)
make gateway-test
make gateway-lint

# Browser Extension 0 ms checker unit tests (Node.js built-in test runner)
make browser-test

# macOS native client tests & Universal release build (arm64 + x86_64)
make macos-test
make macos-bundle
```

## 5. Secrets & Local Development
- Never commit `.env` or real API keys (`.env` is gitignored and `chmod 600`).
- Use `.env.example` as the documented template.
- Casual users can run in **Local-Only (`0 ms`)** or **Direct AI Key / Local Ollama** mode with zero terminal setup.
