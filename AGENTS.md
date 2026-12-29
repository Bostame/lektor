# AGENTS.md — Lektor Context Record

This file is the authoritative context record for AI coding agents and human contributors working on **Lektor**.

## 1. Mission
Lektor is a privacy-first, open-source, local-first writing assistant (instant `0 ms` local spelling/grammar/formatting + on-demand AI rewriting) for **macOS**, **Browsers**, **iOS / iPadOS**, and **AI Agents (MCP)**, supporting **11 configurable writing languages (default EN ⇄ DE, incl. Bengali `bn`)** and **built-in English & German UI localization (`Auto / Dark / Light` themes)** across **Local Models (Ollama / LM Studio / Apple MLX)**, **Self-Hosted AI (HTTPS Caddy / WireGuard)**, and **Cloud APIs (incl. DeepL)**.

## 2. Architectural Invariants (Non-Negotiable)
1. **Local-First, On-Demand AI:** Everyday spelling, formatting, indentation, punctuation spacing, repeated words, English `a`/`an` & common traps, and German Duden spacing run **100% locally in `0 ms`** with zero network latency. AI is invoked only on demand (`⌘↩` / **AI Rewrite**) or when **Live AI** is explicitly enabled.
2. **Zero PII & Zero Data Retention:** Never log raw user input (`req.text`) or LLM output (`rewritten_text`) in logs, error payloads, or metrics. In-memory undo history lives strictly in RAM and clears on app quit.
3. **Transport-Agnostic Core:** Business logic lives in `lektor_gateway/domain/` & `lektor_gateway/services/` (Python) and `clients/macos/Sources/LektorCore/` (Swift). REST (`api/`), MCP (`mcp/`), SwiftUI (`LektorMac/`), and Browser (`clients/browser/`) are thin adapters.
4. **Pure Domain Layers:** Neither `lektor_gateway/domain/` nor `LektorCore` may perform network or filesystem I/O.
5. **Constant-Time Auth:** Bearer token verification must always use `hmac.compare_digest`.
6. **Multilingual Integrity:** All 7 writing modes strictly preserve input language when `language=auto` (never translate), while explicit `mode=translate` translates across the configured `[primary, secondary]` language pair (11 curated languages, default `EN ⇄ DE`, incl. `BN` বাংলা) honoring formal/informal register rules (`DE` *Sie/du*, `FR` *vous/tu*, `ES` *usted/tú*, `BN` *আপনি/তুমি*, etc.) and dynamically exposing capability flags (`supports_deepl`, `supports_languagetool`, `supports_harper`). All prompts wrap user drafts in `<text>...</text>` anti-chat framing.
7. **Decoupled MCP:** Lektor exposes its own self-contained MCP interface (`POST /mcp` and `stdio`, tools: `lektor_rewrite` incl. `language_pair`/`explain`/`instruction`/`protected_terms`, `lektor_list_modes`, `lektor_list_providers`, and `lektor_list_languages`). Never couple Lektor to personal/external homelab MCP codebases.
8. **Mandatory Release Version-Sync, Documentation & Website Gate:** Whenever any feature, mode, client/platform, shortcut, or deployment flow changes—and **before cutting every new version tag `vX.Y.Z` without exception**—always update all affected documents, manifests, and download links in the release PR: **`site/index.html`** (Hero CTA, Download Hub `.dmg`/`.zip`/`.msi`/`.exe`/`.AppImage`/`.deb`/`.rpm`/Shortcut/`SHA256SUMS.txt` URLs, OS auto-detect JS, Setup snippets, and feature copy), **`README.md`** (hero badges, platform install table, and exact installer filenames for macOS/Windows/Linux), `CHANGELOG.md`, `Makefile`, `gateway/` (`pyproject.toml`, `__init__.py`), `clients/browser/` (`manifest*.json`, `popup.html`, `popup.js`), `clients/desktop/` (`Cargo.toml`, `tauri.conf.json`, `ui/index.html`, `ui/app.js`, Flathub `.metainfo.xml`), `clients/macos/` (`bundle-app.sh`, `package-dmg.sh`, `AppState.swift`, `SettingsView.swift`), `AGENTS.md`, `ROADMAP.md`, and relevant blueprints/ADRs. Immediately after `release.yml` publishes `SHA256SUMS.txt`, always update **`Casks/lektor.rb`** (`version` + `.dmg` SHA-256) so Homebrew stays synced with the new tag, and remind the maintainer to upload **`Lektor-Windows-x64-vX.Y.Z.msix`** to Microsoft Partner Center (`9NNPRGX5RJ8S`) whenever Windows desktop changes ship.
9. **Strict Cross-Surface UI & Copy Parity (All 5 Interfaces):** Every visual component, color token (`Editorial Ink & Teal`: `#0D9488` / `#2DD4BF` dark & `#0F766E` light reserved strictly for active tab icons, toggles, and precision accents; **all action buttons** — `AI Fix`, `Fix`, `AI Rephrase`, `Translate`, `Apply`, `Save`, `Test`, `Add`, `Detect Local` — share one calm neutral glass surface with zero solid green fill rectangles; Crimson Red `#F87171` exclusively on destructive Quit/Close actions; and transient Emerald `#34D399` + `✓` flash reserved strictly for Save/Done/Test success outcomes), icon, control geometry (crisp architectural `7–8 pt` continuous squircles / `5 pt` inner active segments / `6 pt` status & meta tags), control placement, and Settings footer (`[Check updates | ● Auto]  vX.Y.Z`) MUST use the **exact same style, wording, and placement** across `Lektor.app` (macOS), `clients/desktop/` (Windows & Linux), Browser Extension (`content.js` & `popup.html`), `/app` Mobile PWA (`app.html`), and Website (`site/index.html`). **Mandatory macOS ↔ Desktop Sync:** Whenever any UX, Settings, Onboarding, engine-switcher, or bug fix is applied to Windows/Linux (`clients/desktop/`), ALWAYS cross-check `Lektor.app` (`clients/macos/`) and apply the matching fix in the same commit (and vice versa). Never introduce a new UI pattern, ad-hoc color, label format, or badge style in one client without updating all sibling clients in the same commit.
10. **Browser Store Security & Zero Unsafe DOM Sinks:** Keep MV3 `host_permissions` strictly scoped to the 6 built-in endpoints (moving custom remote/LAN URLs to on-demand `optional_host_permissions`), declare Firefox `data_collection_permissions: { required: ["none"] }` with `strict_min_version >= 140.0`, and never use `.innerHTML`, `.outerHTML`, `insertAdjacentHTML`, or `DOMParser` in `clients/browser/*.js` (use pure DOM APIs `createElement` / `createElementNS` / `textContent` / `replaceChildren` — enforced by `make browser-test`).
11. **Open-Source Governance & Anti-Spam Discipline:** Respect `ROADMAP.md` phase sequencing, `.github/CODEOWNERS`, `CODE_OF_CONDUCT.md`, and `CONTRIBUTING.md` ("Issue First, PR Second"; zero unreviewed AI-slop PRs).
12. **Local-First Build & HITL Sign-Off Workflow:** Always implement, run all automated local test suites (`gateway-lint`, `gateway-test`, `browser-test`, `macos-test`), build the local Universal app (`dist/Lektor.app`), reload unpacked `clients/browser/`, and preview `site/index.html` **locally first** so the maintainer can run real Human-in-the-Loop (HITL) checks and iterate rapidly without CI/version churn. Only commit, open a PR, squash-merge into `main`, and cut a new GitHub Release tag once local HITL feedback is approved.
13. **Unified Design, Typography, Theme & Motion Rules:** All 4 surfaces (`Lektor.app`, Browser Extension, `/app` PWA, Website) MUST share Lektor's Editorial Ink & Teal tokens (`Theme.swift` `LektorTheme.TypeScale` / `Radius` / `Motion` and `--lk-*` CSS variables) with system-aware `Auto / Dark / Light` theme parity. Animate only non-layout micro-interactions (hover fills, active tab background tint, feedback color at `120–150 ms ease-out`); NEVER animate vertical layout/height changes (`withAnimation` on panel-resizing toggles/tabs or `window.animator().setFrame`) inside top-anchored auto-sizing macOS panels.
14. **Mandatory Pre-Release Audit Gate:** Follow [`docs/AUDIT_PLAYBOOK.md`](docs/AUDIT_PLAYBOOK.md) (Security, Architecture, Dynamicness, UI/Theme, Functional/MCP, Release Integrity) before cutting any release tag.
15. **Conventional PR & Squash-Merge Title Parity:** Every Pull Request title and its squash-merge commit title on `main` MUST match and follow clean **Conventional Commits** format (`feat(scope): ...`, `fix(scope): ...`, `docs(scope): ...`, or `chore(release): vX.Y.Z — ...`) so Git history and PR lists stay concise and professional.

## 3. Repository Map
- `ROADMAP.md` — Living project compass (completed, current phase, upcoming)
- `AGENTS.md` — Authoritative Context Record & invariants
- `PRIVACY.md`, `SECURITY.md`, & `THIRD_PARTY_LICENSES.md` — Zero-data-retention disclosure, vulnerability policy, dependency licenses & trademark notices
- `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, & `CHANGELOG.md` — Open-source contribution anti-spam rules, Contributor Covenant v2.1 & SemVer history
- `.github/CODEOWNERS`, `.github/ISSUE_TEMPLATE/`, & `.github/pull_request_template.md` — Maintainer code-ownership, YAML issue forms (`blank_issues_enabled: false`), and human-reviewed PR gates
- `docs/APP_BLUEPRINT.md` — Product design system, 3-pillar HUD, 8 modes, shortcuts & client UX parity
- `docs/AUDIT_PLAYBOOK.md` — Industry-standard 11-domain pre-release security, architecture, dynamicness, UI & release audit standard
- `docs/CODE_SIGNING_POLICY.md` — Windows SignPath Foundation signing governance, HSM key custody & build provenance policy
- `locales/` — Shared UI localization templates (`en.json`, `de.json`) & community contributor guide
- `docs/INFRASTRUCTURE_BLUEPRINT.md` — Deployment topologies, WireGuard/Docker hardening & CI/CD
- `docs/LOCAL_MODELS.md` — Step-by-step local model setup (Ollama, LM Studio, llama.cpp)
- `docs/SELF_HOSTED_DEPLOYMENT.md` & `deploy/caddy/` — Generic automatic-HTTPS Caddy 2 reverse-proxy deployment overlay (zero personal domains/IPs)
- `docs/HOMELAB_DEPLOYMENT.md` — Dedicated homelab CT/Docker + WireGuard + energy-saving setup
- `docs/adr/` — Architecture Decision Records (`ADR-001` .. `ADR-007`)
- `Casks/lektor.rb` — Homebrew Cask formula for macOS (`brew install --cask lektor`)
- `gateway/` — FastAPI AI Gateway (`REST`, `SSE`, `plain` + `?instruction=` + `?pair=`, OpenAI-compatible `/v1/models` & `/v1/chat/completions`, `/v1/check` LanguageTool/Harper, `/v1/routing`, `/v1/languages` capability flags, opt-in `LEKTOR_TRUST_PROXY`, pre-parse `413` body cap, auth-locked `/app` Mobile PWA with strict `script-src 'self'` CSP, live `/v1/rewrite/stream` SSE, external `app.js`, iOS Share, `apple-touch-icon.png` & read-only Server Routing, `MCP`) + isolated `.venv` + macOS `LaunchAgent` scripts (`127.0.0.1` default) + Docker with `HEALTHCHECK`
- `clients/macos/Sources/LektorCore/` — Pure deterministic `0 ms` EN+DE rule engine, `WordDiff`, `HarperOutputParser`, `LocalAIDiscovery` (`127.0.0.1` Ollama/LM Studio/MLX scanner), `SelectionQuickButtonPolicy` (smart ignore list & screen clamping), and CryptoKit SHA-256 verified `UpdateChecker` (unit-tested)
- `clients/macos/Sources/LektorMac/` — Native Universal (`arm64` + `x86_64`) code-signed macOS app (`NSStatusItem`, unified borderless draggable `LektorFloatingPanel`, toggleable non-activating hover-expand `[ Fix · Rewrite · Translate ]` `SelectionQuickButtonController`, centered 3-step `OnboardingView` with inline setup & live Accessibility polling, single-item `"Lektor API Keys"` Keychain bundle, Home + calm neutral toolbar hovers + Crimson Quit, inline `Save` + top-bar `✓` Save & Done, conditional `Detect Local`, `Gateway Provider / Model` picker, collapsed Per-Action Routing + native DeepL Translate API, inline `Auto/EN/DE` & Tone squircles, unified `LektorActionButtonStyle`, 3 global Carbon hotkeys `⌥⌘L`/`⌃⌥R`/`⌃⌥T`, `NSServices` right-click menu, unified `SettingsView` with 1-click SHA-256 verified updater + `ShortcutGuideView`, `ErrorPresenter`, `.dmg`)
- `clients/desktop/` — Native Windows & Linux companion desktop app (Rust + Tauri v2, `#![forbid(unsafe_code)]`, embedded `harper-core`, pooled `OnceLock` TLS client, OS Credential Vault + `zeroize`, 1-step `Ctrl+Alt+L/R/T` selection capture & Apply paste via `enigo`, live `/v1/rewrite/stream` SSE, 2-step validated Onboarding, pure-DOM zero-`node_modules` Editorial Ink & Teal UI, Flathub & SignPath packaging)
- `clients/browser/` — Zero-dependency pure-DOM Manifest V3 browser extension (bundled SHA-256-verified offline Harper WASM `~4 ms`, toggleable flat `2 px` inline underlines + 1-click hover quick-fix card, toggleable floating **Selection Quick Button** beside highlighted text, surgical `Range` replacement, background-isolated auth, 1-click `127.0.0.1` Local AI auto-detect, collapsed Per-Action Routing + `Custom` badge + native DeepL API via on-demand `optional_host_permissions`, side-by-side non-overlapping draggable 3-pillar HUD with icon-only `[💡]` → `[💡 Why]` explanations & Custom Instruction, least-privilege `host_permissions`, Firefox `manifest.firefox.json`, `store-assets/`, and `STORE_LISTING.md` submission kit)
- `clients/ios-shortcuts/` — Auditable `build_shortcut.py`, Apple-signed zero-secret `Lektor.shortcut` (9 modes + Language Pair + Import Questions + Preview Before Copy) & `Lektor-Quick-Fix.shortcut` (zero-menu 1-tap grammar fix for Back Tap / Action Button), `README.md` how-to, `print-setup.sh` (`make ios-setup`), and connectivity test script
- `scripts/` — Guided interactive installer (`setup.sh` / `make setup`), community locale parity validator (`check-locales.py`), and EN+DE latency benchmark suite (`benchmark.py` / `make benchmark`)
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

# Windows & Linux desktop client security tests, Clippy & Rust unit tests
node --test clients/desktop/ui_security.test.mjs
cargo clippy --workspace --all-targets --manifest-path clients/desktop/Cargo.toml -- -D warnings
cargo test --workspace --manifest-path clients/desktop/Cargo.toml
```

## 5. Secrets & Local Development
- Never commit `.env` or real API keys (`.env` is gitignored and `chmod 600`).
- Use `.env.example` as the documented template.
- Casual users can run in **Local-Only (`0 ms`)** or **Direct AI Key / Local Ollama** mode with zero terminal setup.
