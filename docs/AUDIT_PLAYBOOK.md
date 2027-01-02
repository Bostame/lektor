# Lektor Engineering Audit Playbook (`docs/AUDIT_PLAYBOOK.md`)

This document is the authoritative, industry-standard **12-Domain Pre-Release & Continuous Audit Standard** for **Lektor**. Every release candidate—and any change touching security, theme tokens, design flows, dynamic configuration, Gateway architecture, MCP, performance/hot paths, legal notices, or client interfaces—must pass all applicable checks **locally first** before pushing to GitHub, merging a PR, or cutting a release tag.

## Pre-Release 5-Expert Independent Audit Panel

Before cutting any release tag, spawn all **5 independent read-only expert auditors** against the release candidate and resolve all blocking findings:

1. **Security & Hardening Auditor** — Domains 1 (`SEC`) & 9 (`LEG`)
2. **UI/UX & Cross-Surface Parity Expert** — Domains 2 (`THM`), 3 (`UX`) & 4 (`UI`/`I18N`)
3. **HITL Regression & Functional Expert** — Domains 5 (`DYN`), 6 (`GW`), 7 (`MCP`) & 10 (`FUNC`) + [`docs/HITL_REGRESSION_CHECKLIST.md`](HITL_REGRESSION_CHECKLIST.md) + [`.agents/skills/maintainer-hitl-pass/SKILL.md`](../.agents/skills/maintainer-hitl-pass/SKILL.md)
4. **Performance & Optimization Expert** — Domain 12 (`PERF`)
5. **Release Integrity & Cross-Doc Auditor** — Domains 8 (`CODE`) & 11 (`REL`)

---

## Domain 1 — Security & Privacy Audit (`SEC`, OWASP LLM Top 10 / AppSec)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **SEC-01** | **Prompt Injection & Off-Topic Guardrails (OWASP LLM01):** Input sanitizer blocks override attempts, system-prompt extraction, and off-topic code-generation / chatbot hijacks across all 11 supported languages (`EN`, `DE`, `FR`, `ES`, `IT`, `NL`, `PT`, `PL`, `SV`, `TR`, `BN`, including SOV verb-final syntax), while isolating user drafts in `<text>...</text>` and custom instructions in `<style_hint>...</style_hint>`. | `pytest` (`test_prompts.py`, `test_api.py`), `local_checker.test.mjs`, `LektorCoreTests`, `cargo test` |
| **SEC-02** | **Output Drift & Chat-Preamble Defense (Layer 3):** Gateway JSON, plain-text, and SSE streaming routes—plus macOS, Windows/Linux Desktop, and Browser Direct Mode—strip conversational preambles (`Sure! Here is...`, `Gerne, hier ist...`, etc.) and reject hijacked code blocks or chatbot refusals. | `test_api.py`, `local_checker.test.mjs`, `cargo test` |
| **SEC-03** | **Zero PII & Zero Data Retention:** Never log `req.text`, `rewritten_text`, `instruction`, or API keys in logs, metrics, crash reports, or HTTP errors. Undo history stays strictly in RAM and clears on exit. | Static `grep` + runtime log review |
| **SEC-04** | **Constant-Time Auth & Hardened OpenAPI Exposure:** Bearer token verification uses `hmac.compare_digest` exclusively. `/docs`, `/redoc`, and `/openapi.json` automatically return `404` whenever `LEKTOR_API_KEY` is set. | `test_api.py` (`test_docs_disabled_when_api_key_set`) |
| **SEC-05** | **Secret Storage & Least-Privilege Isolation:** macOS consolidates secrets in one encrypted Keychain bundle (`"Lektor API Keys"`); Windows & Linux Desktop (`clients/desktop/`) use OS Credential Manager / Secret Service + `zeroize` with `#![forbid(unsafe_code)]`; Browser Extension isolates all authenticated requests in `background.js` with minimal MV3 `host_permissions` + on-demand `optional_host_permissions`. | Manifest test + code inspection + `cargo test` |
| **SEC-06** | **Zero Unsafe DOM Sinks & Strict CSP:** Zero `.innerHTML`, `.outerHTML`, `insertAdjacentHTML`, `document.write`, or `DOMParser` across `clients/browser/` (recursive), `clients/desktop/ui/` (recursive), and `/app` Mobile PWA (`gateway/src/lektor_gateway/web/app.js`) — 100% pure DOM APIs. Strict `script-src 'self'` CSP + `X-Frame-Options: DENY` headers enforced on `/app`. | Recursive `grep` + `local_checker.test.mjs` + `ui_security.test.mjs` + `test_api.py` |
| **SEC-07** | **Endpoint Validation & Supply-Chain Integrity:** Strict URL scheme/credential/HTTPS validation for cloud keys; macOS in-app updater allows only `https://github.com/Bostame/lektor/releases/` and verifies CryptoKit SHA-256 checksums before swap; Browser update checker uses `credentials: "omit"` and rejects drafts/prereleases/untrusted URLs. | `LektorCoreTests`, `local_checker.test.mjs` |
| **SEC-08** | **Zero Private Infrastructure or Key Leakage:** Zero private domains, internal IPs, container IDs, or API tokens in tracked files, commits, or `git diff`. | `git diff` regex scan before commit |

---

## Domain 2 — Theme Definition & Color System Audit (`THM`)

All five surfaces (`Lektor.app`, `clients/desktop/`, Browser Extension popup + Shadow DOM HUD, Phone `/app` PWA, and Website) must enforce Lektor's unified **Editorial Ink & Teal** design tokens across **Auto (System) / Dark / Light**:

| Token Role | Editorial Ink Dark (`data-theme="dark"`) | Editorial Paper Light (`data-theme="light"`) |
| :--- | :--- | :--- |
| **Primary Canvas (`--lk-bg` / `--bg`)** | `#14161A` (panel `#14161AF6`) | `#F4F3EF` (panel `#F7F7F5F9`) |
| **Card Surface (`--lk-surface-quiet`)** | `rgba(255, 255, 255, 0.045)` | `rgba(15, 23, 42, 0.036)` |
| **Input / Select / Elevated Surface** | `rgba(255, 255, 255, 0.045)` / `0.125` | `#FFFFFF` (crisp white contrast) |
| **Hairline Borders (`subtle` / `control`)** | `rgba(255, 255, 255, 0.08)` / `0.12` | `rgba(15, 23, 42, 0.09)` / `0.14` |
| **Primary Ink (`--lk-text`)** | `#F4F5F7` | `#14161A` |
| **Secondary Ink (`--lk-muted`)** | `#9CA3AF` | `#5C6370` |
| **Primary Accent (`--lk-accent` / `ink`)** | `#0D9488` / `#2DD4BF` | `#0D9488` / `#0F766E` |
| **Semantic Status (`ok` / `err` / `warn` / `fmt`)** | `#34D399` / `#F87171` / `#FBBF24` / `#38BDF8` | `#047857` / `#B91C1C` / `#B45309` / `#0369A1` |
| **Action Buttons (All CTAs & Sub-Buttons)** | Calm neutral glass (`rgba(255,255,255,0.08–0.12)` + hairline border; zero solid green fills) | Calm neutral glass (`rgba(15,23,42,0.06–0.10)` / `#FFFFFF` + hairline border; zero solid green fills) |
| **Save / Success Flash** | Transient emerald `#34D399` + `✓` (`~1.3–1.8 s`), quiet at rest | Transient emerald `#047857` + `✓` (`~1.3–1.8 s`), quiet at rest |

| ID | Audit Rule | Verification |
| :--- | :--- | :--- |
| **THM-01** | **Zero Hardcoded Dark-Only Colors:** No raw `#fff`, `#e5e7eb`, `#d1d5db`, or `rgba(255,255,255,...)` on interactive elements (switches, chips, secondary buttons, accordions, popovers) without a Light Mode CSS variable override. | CSS grep + Light Mode visual HITL |
| **THM-02** | **WCAG AA Contrast Compliance:** Body text `>= 4.5:1`, secondary labels & borders clearly legible (`>= 3:1`) in both Dark and Light themes; inputs in Light Mode use `#FFFFFF` backing over warm paper `#F4F3EF` cards. | Visual HITL in Light & Dark OS modes |
| **THM-03** | **Zero Flash of Wrong Theme:** `data-theme="auto"` declared statically on `<html>`; macOS applies `NSApp.appearance` inside `applicationDidFinishLaunching` before presenting UI. | Cold-launch visual check |
| **THM-04** | **Unified Calm Glass Action Buttons:** All action buttons (`AI Fix`, `Fix`, `AI Rephrase`, `Translate`, `Apply`, `Save`, `Test`, `Add`, `Detect Local`) share one calm neutral glass surface across `Lektor.app`, `clients/desktop/`, Browser Extension, and Phone `/app` (zero loud solid green fill rectangles); Editorial Teal is reserved for active tab icons, toggles, and precision accents, while emerald `#34D399` flashes transiently (`~1.3–1.8 s`) with `✓` on Save/Test success. | Visual HITL across all 4 interactive clients |

---

## Domain 3 — Design Flows, Typography & Motion Audit (`UX`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **UX-01** | **3-Tab Settings & Kicker Information Architecture:** Settings across macOS, Desktop, and Browser share the pinned 3-tab bar (**Engines · Writing · General** / **Engines · Schreiben · Allgemein**) with uppercase `10 px` kickers (`DEFAULT ENGINE`, `WRITING`, `APPEARANCE`, `SYSTEM`), collapsible chip disclosure pills (`N apps ▾`, `N sites ▾`, `N terms ▾`), content-hugging heights, cross-tab validation auto-jump to `Engines`, and `0.75–1 px` hairline dividers. | Visual HITL across macOS, Desktop & Browser |
| **UX-02** | **Consistent Title & Control Hierarchy:** Every setting row uses consistent `12–12.5 px` medium `--lk-text` titles paired with `11 px` `--lk-muted` subtitles where helpful, matching flat dark/light dropdown menus (zero clashing native system-blue popups), and consistent `↺` reset icon buttons. | Side-by-side macOS, Desktop & Browser HITL |
| **UX-03** | **Single-Line Footers & Zero-Scroll Efficiency:** Extension popup (`480 px` width) keeps the footer strictly single-line (`white-space: nowrap`) with compact `Auto · Check updates · vX.Y.Z` on the right and no double-line hint wrapping. Pause options live cleanly in the header `[|| Pause]` popover (no down arrow clutter). | Visual HITL in EN & DE |
| **UX-04** | **Zero Layout Bounce & Calm Motion:** Animate only non-layout micro-interactions (`120–150 ms ease-out` hover/tint transitions). NEVER animate vertical height changes (`withAnimation` / `animator().setFrame`) inside top-anchored auto-sizing macOS `NSPanel` windows (`Fix ↔ Rewrite ↔ Translate`, Per-Action Routing collapse). | Rapid tab-switch HITL on macOS |
| **UX-05** | **Honest Contextual Controls:** Offline Fix mode renders **`✓ Fix`** (no AI sparkles) and runs local checks cleanly; all action buttons share one calm neutral glass surface with Editorial Teal reserved strictly for active tab icons, toggles, and precision accents (`THM-04`). | Offline & AI HITL |

---

## Domain 4 — Interface Parity & Localization Audit (`UI` / `I18N`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **UI-01** | **5-Surface Parity:** `Lektor.app`, `clients/desktop/` (Windows & Linux), Browser Extension, Phone `/app` PWA, and Website share identical 3-pillar controls (`Fix`, `Rewrite`, `Translate`), `[🌐 Auto | L1 | L2]` language switcher, `[👥 Auto | Formal | Casual]` register control, `[💡]`/`[💡 Why]` explain toggle, and `Diff | Clean` view toggle. | Cross-surface HITL |
| **I18N-01** | **1:1 Locale Catalog Parity:** `locales/en.json` and `locales/de.json` share identical key sets; WebExtension `_locales/en/messages.json` & `_locales/de/messages.json` match `manifest.json` `default_locale: "en"`. | `python3 scripts/check-locales.py` + `local_checker.test.mjs` |
| **I18N-02** | **Zero Text Clipping on Longer Languages:** Verify German (`Deutsch`, ~25–35% longer labels than English) across every tab, pill, settings row, and footer with zero clipping or unintended line wraps. | Visual HITL in `Deutsch` on macOS, Windows/Linux Desktop, Browser, and Phone |

---

## Domain 5 — Dynamicness & Single Source of Truth Audit (`DYN`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **DYN-01** | **Single-Source Language & Provider Discovery:** Canonical `spec/languages.json` & `spec/modes.json` stay in verified parity with Gateway `LANGUAGE_META`, Rust `lektor-core`, Swift `LektorMac`, Browser `LANG_META`/HTML, and `/app` PWA. Gateway `LANGUAGE_META` drives `GET /v1/languages`, MCP `lektor_list_languages`, DeepL API v2 targets, and LanguageTool mappings. `LEKTOR_LLM_EXTRA_MODELS=auto` discovers pulled models via `GET /models` at startup. | `python3 scripts/check-spec-parity.py`, `test_api.py`, `test_mcp.py` |
| **DYN-02** | **Dynamic Result Badges & Runtime Names:** Result badges across all UIs format provider + short model + compact latency (`Ollama (qwen2.5:7b) · 5.9 s`, `DeepL API · 864 ms`, `Self-Hosted (qwen3:4b) · 886 ms`, `Offline (0 ms)`), never raw internal keys. | Unit tests + visual HITL |
| **DYN-03** | **Dynamic Version, Endpoints & Register Hints:** Extension footer reads version from `chrome.runtime.getManifest().version`; formality tooltips adapt dynamically to target language (`Sie / du`, `vous / tu`, `usted / tú`, `siz / sen`); provider Base URL & Model are editable with live `GET /models` discovery. | Code inspection + local HITL |

---

## Domain 6 — Gateway Architecture & Resilience Audit (`GW`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **GW-01** | **Pure Decoupled Domain Layer:** `gateway/src/lektor_gateway/domain/` performs zero network or filesystem I/O. REST (`api/`), SSE streaming, plain-text (`/v1/rewrite/plain`), and MCP (`mcp/`) all delegate to one shared `RewriteService` and `ProviderRegistry`. | Module import audit |
| **GW-02** | **Bounded Workloads & Fast Failover:** Requests enforce `8,000`-char input caps, `250k`-cell LCS diff caps, `2 s` connect timeout for primary self-hosted LLM, and optional `LEKTOR_FALLBACK_PROVIDER` automatic cloud failover (never hijacking explicitly pinned provider requests). | `test_api.py`, `test_prompts.py` |
| **GW-03** | **Hardened Deployment & Runtime Hygiene:** Non-root Docker image, `chmod 600 .env`, loopback `127.0.0.1` default binding, HTTPS Caddy 2 template (`deploy/caddy/`), `no-cache` on `/app` PWA, non-blocking async startup model discovery with bounded timeout. | Dockerfile + `main.py` review |

---

## Domain 7 — MCP Protocol & Server Audit (`MCP`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **MCP-01** | **JSON-RPC 2.0 & Dual-Transport Parity:** Both HTTP (`POST /mcp`) and `stdio` (`lektor_gateway/mcp/stdio.py`) share the exact same `LektorMCPServer` dispatcher (`initialize`, `ping`, `tools/list`, `tools/call`), returning `None` for notifications without `id` and standard JSON-RPC error codes (`-32601`, `-32602`, `-32000`). | `pytest gateway/tests/test_mcp.py` |
| **MCP-02** | **Auth & Zero-PII Error Isolation:** HTTP `POST /mcp` enforces constant-time Bearer auth (`401` when missing/invalid); unexpected server errors return generic `"Internal server error"` with zero user text, stack traces, or API keys leaked. | `test_mcp.py` (`test_mcp_requires_auth`) |
| **MCP-03** | **Schema Completeness & Dynamic Discovery:** `tools/list` exposes all 4 tools (`lektor_rewrite`, `lektor_list_modes`, `lektor_list_providers`, `lektor_list_languages`); `lektor_rewrite` schema stays in sync with `RewriteMode`, `LanguageCode` (11 languages + `auto`), `language_pair`, `formality`, `explain`, `instruction`, and `protected_terms`; `lektor_list_languages` reads directly from `LANGUAGE_META` (incl. capability flags). | `test_mcp.py` |
| **MCP-04** | **Prompt-Injection Safety & Repo Decoupling:** Every `lektor_rewrite` MCP call flows through the full 3-layer OWASP LLM01 guard (`RewriteService`); Lektor's MCP server remains 100% self-contained with zero coupling to external/personal MCP codebases. | Code audit + `test_mcp.py` |

---

## Domain 8 — Code Quality, Static Analysis & Stability Audit (`CODE`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **CODE-01** | **Zero Static Analysis Warnings:** `ruff check` (0 errors), `cargo fmt --check` & `cargo clippy --workspace --all-targets -- -D warnings`, recursive `node --check` on all `.js` files across `clients/browser/`, `clients/desktop/ui/`, and `gateway/src/lektor_gateway/web/app.js`, plus clean Universal Swift release build (`arm64` + `x86_64`). | Automated verification script |
| **CODE-02** | **Zero SwiftUI `@State` in AppKit Panels:** No `@State` properties in `clients/macos/Sources/LektorMac/**/*.swift` views hosted inside `NSPanel` + `NSHostingView` (use `AppState` or `@StateObject` boxes). | `grep -rnE '@State\b' clients/macos/Sources/LektorMac --include='*.swift'` |
| **CODE-03** | **Code Garbage & Unused Code Audit:** Zero unused imports, dead variables, unreachable branches, orphaned CSS rules/DOM IDs, unused Swift/JS/Python helper functions, or stale temporary/debug files (`console.log`, `print(`, `TODO` leftovers, `.bak`/`.orig` files). | `ruff check --select F,W,E,I,UP,B,SIM`, dead-code grep, `git status` review |
| **CODE-04** | **Audit-Gated Release Workflow:** **No version bump, commit, PR merge, or release tag may proceed unless all 12 audit domains pass cleanly.** Any finding is fixed and re-verified before cutting the version. | Full audit sign-off before `git tag` |

---

## Domain 9 — Legal, Licensing & Trademark Compliance Audit (`LEG`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **LEG-01** | **Apache License 2.0 & `NOTICE` Integrity:** Root `LICENSE` (Apache-2.0) and `NOTICE` remain intact; no copyleft (GPL/AGPL) source code copied into Lektor's codebase. | License & dependency audit |
| **LEG-02** | **Third-Party License Attribution:** `THIRD_PARTY_LICENSES.md` accurately lists every bundled or optional dependency (Harper WASM Apache-2.0, FastAPI/Pydantic MIT, optional LanguageTool LGPL-2.1, local/cloud model engines) with links and notices. | Review `THIRD_PARTY_LICENSES.md` on any dependency change |
| **LEG-03** | **Trademark & Non-Affiliation Hygiene:** Zero unauthorized proprietary vendor logos/icons bundled in the app or extension; clear non-affiliation disclaimers for third-party trademarks (Apple, macOS, Chrome, Firefox, Ollama, DeepL, OpenAI, Anthropic, Google, Mistral, Grammarly). | Asset & copy audit |
| **LEG-04** | **Store Privacy Declarations:** Firefox `manifest.firefox.json` declares `data_collection_permissions: { required: ["none"] }`; `PRIVACY.md` and `STORE_LISTING.md` match actual network behavior 100% (including zero-telemetry GitHub Releases update check). | Manifest & `PRIVACY.md` audit |

---

## Domain 10 — Cross-Surface Functional Audit (`FUNC`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **FUNC-01** | **All Writing Modes & Shortcuts:** `Fix`, `Rewrite` (6 distinct tones + Ask Lektor instruction), `Translate` (11 languages + Formal/Casual), Protected Terms, Per-App/Site memory, macOS hover-expand Selection Quick Button, global hotkeys (`⌥⌘L`/`⌃⌥R`/`⌃⌥T` on macOS, `Ctrl+Alt+L/R/T` on Windows, `Alt+Shift+L/R/T` on Linux X11 & Wayland, `Alt+Shift+L` in browsers), and panel shortcuts (`⌘1–⌘3`/`Ctrl+1–3`, `⌘T`, `⌘E`/`Ctrl+E`, `⇧⌘↩`/`Ctrl+Shift+Enter`, `Esc`) work end-to-end. | Automated suites + live HITL |
| **FUNC-02** | **MCP Contract Integrity:** `POST /mcp` & `stdio` expose `lektor_rewrite` (incl. `language_pair`, `explain`, `instruction`, `protected_terms`), `lektor_list_modes`, `lektor_list_providers`, and `lektor_list_languages` under constant-time Bearer auth. | `pytest gateway/tests/test_mcp.py` |
| **FUNC-03** | **Offline Resilience:** Disconnecting network / Gateway preserves `0 ms` local grammar + Harper (`Lektor.app`, `clients/desktop/` embedded `harper-core`, & Browser WASM) cleanly without crashes or broken controls. | Offline local HITL |

---

## Domain 11 — Documentation, Governance & Release Integrity Audit (`REL`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **REL-01** | **Same-Commit Documentation & Instruction Hygiene:** `README.md`, `AGENTS.md`, `ROADMAP.md`, `docs/APP_BLUEPRINT.md`, `docs/AUDIT_PLAYBOOK.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `THIRD_PARTY_LICENSES.md`, `site/index.html`, and `locales/README.md` reflect all shipped features with zero cross-doc contradictions (shortcuts, stores, surfaces, security rules); completed phases are moved out of `Upcoming`; stale rules are deleted/replaced rather than appended over; `AGENTS.md` stays concise (`≤ 120 lines`). | Cross-doc contradiction sweep + `wc -l AGENTS.md` before commit |
| **REL-02** | **Version & Checksum Alignment:** Version strings match across `gateway/pyproject.toml`, `lektor_gateway/__init__.py`, `clients/browser/manifest.json`, `manifest.firefox.json`, `clients/desktop/` (`Cargo.toml`, `Cargo.lock` workspace crates, `tauri.conf.json`, `ui/`, Flathub `.metainfo.xml` & `.yml`), `clients/macos/scripts/bundle-app.sh`, `site/index.html`, `README.md`, and (post-release) `Casks/lektor.rb` with exact `.dmg` SHA-256. | Release checklist + tag workflow |
| **REL-03** | **Local-First HITL Sign-Off Gate:** All automated suites pass locally, Universal `dist/Lektor.app` is rebuilt & visually verified, unpacked `clients/browser/` is reloaded & visually verified, [`docs/HITL_REGRESSION_CHECKLIST.md`](HITL_REGRESSION_CHECKLIST.md) passes, and the maintainer signs off before `git push`, PR squash-merge into `main`, and tagging a release. | Maintainer approval |
| **REL-04** | **Mandatory Website, README, Store & Homebrew Version-Sync Gate:** Before cutting any version tag `vX.Y.Z`, update **every** package/download version reference in the same release PR: `site/index.html` (Hero CTA, Download Hub `.dmg`/`.zip`/`.msi`/`.exe`/`.AppImage`/`.deb`/`.rpm`/Shortcut/`SHA256SUMS.txt` links, OS auto-detect JS, Setup snippets), `README.md` (platform installer filenames & badges), `CHANGELOG.md`, `Makefile`, `gateway/`, `clients/browser/`, `clients/desktop/` (`Cargo.toml`, `Cargo.lock` workspace crates, `tauri.conf.json`, `ui/`, Flathub `.metainfo.xml` & `.yml`), `clients/macos/`, and re-signed `clients/ios-shortcuts/*.shortcut` (if `build_shortcut.py` changed). Immediately after `release.yml` publishes `SHA256SUMS.txt`: (1) update `Casks/lektor.rb` (`version` + `.dmg` SHA-256), (2) verify `publish-browser-stores` succeeded across Chrome, Firefox, and Edge, (3) upload `Lektor-Windows-x64-vX.Y.Z.msix` to Microsoft Partner Center (`9NNPRGX5RJ8S`) whenever Windows changes ship, and (4) update WinGet `Bostame.Lektor` & Flathub `io.github.bostame.lektor` once live. | Local diff audit + version grep |
| **REL-05** | **Conventional PR & Commit Title Parity:** PR titles and squash-merge commit titles on `main` must use the exact same clean Conventional Commits format (`feat(scope): ...`, `fix(scope): ...`, `docs(scope): ...`, `chore(release): vX.Y.Z — ...`) with zero mismatched or ad-hoc titles. | PR creation & merge check |
| **REL-06** | **Continuous Dependency & Supply-Chain Routine:** Grouped weekly Dependabot PRs (`.github/dependabot.yml` — Cargo `/clients/desktop`, pip `/gateway`, GitHub Actions `/`) must pass full CI before squash-merge; any new direct dependency must be permissive-licensed (checked against `clients/desktop/deny.toml`) and documented in `THIRD_PARTY_LICENSES.md`. | Dependabot CI + `deny.toml` + `THIRD_PARTY_LICENSES.md` |

---

## Domain 12 — Performance, Memory & Runtime Efficiency Audit (`PERF`)

| ID | Standard & Audit Rule | Verification |
| :--- | :--- | :--- |
| **PERF-01** | **Hot-Path Allocation & Compilation Hygiene:** Pre-compile recurring regexes (`static let` / `OnceLock` / module-level `RegExp`), cache external binary paths and icon assets, and debounce expensive per-keystroke checks (`NSSpellChecker`, local scans, inline underline scans) so typing stays smooth up to `12,000` chars. | Performance & Optimization Expert audit + local typing HITL |
| **PERF-02** | **Non-Blocking I/O & Off-Thread Heavy Work:** Never block the FastAPI event loop, macOS `@MainActor`, or Tauri IPC/GUI thread with heavy diffs, dictionary initialization, keyring probes, or subprocesses (`spawn_blocking` / `Task.detached` / `asyncio.to_thread` + bounded concurrency semaphores). | Static audit + large-draft latency check |
| **PERF-03** | **Connection Pooling & Streaming Coalescing:** Share pooled HTTP/2 keep-alive clients per upstream host (`httpx.AsyncClient` / `OnceLock<reqwest::Client>` / ephemeral `URLSession`) and coalesce high-frequency SSE token deltas (`requestAnimationFrame` or `33–50 ms` batching) without rebuilding entire DOM trees or SwiftUI view hierarchies per token. | Code audit + SSE streaming HITL |
| **PERF-04** | **Idle CPU, Event Listeners & Memory Bounds:** Avoid global scroll/mouse monitors or `setInterval` loops while UI is hidden; throttle capture-phase browser `scroll`/`resize` via `requestAnimationFrame` + `{ passive: true }`; trigger MV3 service-worker lookups lazily on editable focus/selection; cap diff matrices (`250k` cells / prefix-suffix trim) and RAM undo histories (`5–20` entries). | Performance & Optimization Expert audit + browser/desktop profiler check |

---

## Standard Pre-Release Automated Audit Script

Run locally before every PR and release tag:

```bash
# 1. Gateway lint + full unit/API/MCP suite
gateway/.venv/bin/ruff check gateway/src gateway/tests
gateway/.venv/bin/pytest -q gateway/tests

# 2. Browser recursive syntax + unit + manifest + DOM-sink + locale/spec parity suite
find clients/browser \( -name '*.js' -o -name '*.mjs' \) ! -path '*/vendor/*' ! -name '*.test.mjs' -exec node --check {} +
node --test clients/browser/local_checker.test.mjs
python3 scripts/check-locales.py
python3 scripts/check-spec-parity.py

# 3. macOS Core unit tests + Universal binary build (arm64 + x86_64)
swift run --disable-sandbox --package-path clients/macos LektorCoreTests
bash clients/macos/scripts/bundle-app.sh --disable-sandbox

# 4. Windows & Linux Desktop recursive JS syntax, security, fmt, Clippy & Rust unit tests
find clients/desktop/ui \( -name '*.js' -o -name '*.mjs' \) -exec node --check {} +
node --test clients/desktop/ui_security.test.mjs
cargo fmt --manifest-path clients/desktop/Cargo.toml --all -- --check
cargo clippy --workspace --all-targets --manifest-path clients/desktop/Cargo.toml -- -D warnings
cargo test --workspace --manifest-path clients/desktop/Cargo.toml

# 5. Security, Architecture & Legal invariants (recursive; must return 0 matches)
! grep -rnE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|DOMParser' clients/browser --include='*.js' --exclude-dir=vendor
! grep -rnE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|DOMParser' clients/desktop/ui --include='*.js'
! grep -rnE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|DOMParser' gateway/src/lektor_gateway/web/app.js
! grep -rnE '@State\b' clients/macos/Sources/LektorMac --include='*.swift'

# 6. Release Version-Sync Gate (replace OLD_VER with previous tag; must show 0 stale package/download links)
# Verify site/index.html, README.md, Makefile, gateway, browser, desktop & macOS all match NEW_VER
grep -rn "OLD_VER" site/index.html README.md Makefile gateway/ clients/browser/ clients/desktop/Cargo.toml clients/desktop/src-tauri/tauri.conf.json clients/desktop/ui/ clients/macos/
```
