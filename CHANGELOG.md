# Changelog

All notable changes to **Lektor** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.9.1] - 2027-01-01

### Performance & Reliability
- **macOS (`clients/macos/`):** Pre-compiled all static `NSRegularExpression` rules in `StyleAndFormatChecker`, `WordDiff` (with prefix/suffix trimming & `250k`-cell cap), and `PromptGuardrails`; debounced `NSSpellChecker` (`80 ms`) on drafts > 200 chars while keeping `0 ms` formatting instant; coalesced SSE `streamingText` updates (`40 ms`, instant first token, race-safe cancellation); cached `HarperBridge.binaryPath`; and scoped `SelectionQuickButtonController`'s global `scrollWheel`/`rightMouseDown` dismiss monitor strictly to when the button is visible.
- **macOS Electron Clipboard Fix (`GlobalHotkeyManager.swift`, `LektorMacApp.swift`):** Synchronized `NSPasteboard.general.changeCount` across `pasteInto` (including after async clipboard restore with a `writtenChangeCount` guard) and `copyRewrittenToClipboard`, and passed `allowClipboardFallback: false` for Selection Quick Button captures so Electron apps never mistake Lektor's own clipboard writes for a fresh user `⌘C`.
- **Gateway (`gateway/`):** Added prefix/suffix trimming + `250k`-cell cap in `diff_engine.py`, converted `RequestContextMiddleware` to pure ASGI for lower SSE streaming overhead, added zero-double-JSON `rewrite_raw_stream` for `/v1/chat/completions`, shared the primary `self-hosted` `httpx.AsyncClient` pool across `self-hosted:*` models, and bounded `harper-cli` concurrency with `asyncio.Semaphore(2)` + guaranteed `finally:` child-process cleanup.
- **Browser Extension (`clients/browser/`):** Hoisted module-level regexes & spelling lookup maps in `local_checker.js`, added binary search + `WeakRef` cached textarea mirror (with ZDR cleanup in `finally`) in `content/editable.js`, debounced `input` badge updates (`90 ms`), throttled capture-phase `scroll`/`resize` via `requestAnimationFrame` + `{ passive: true }` with container filtering, replaced the `220 ms` `setInterval` watcher with `ResizeObserver` + `IntersectionObserver`, and lazily triggered `loadSiteContext()` across focus, input, mouse, keyboard (`Alt+Shift+L`), and context-menu entry points.
- **Windows & Linux Desktop (`clients/desktop/`):** Converted `lektor_check_local` to `async` (`tokio::task::spawn_blocking`) with `include_fixed: Option<bool>` (skipping unused `fixed_text` IPC serialization during live typing), added off-thread background `FstDictionary::curated()` warmup, coalesced `lektor:stream_delta` with `requestAnimationFrame` + in-place `textNode.nodeValue` updates & `scrollHeight`-gated resizes, and capped `state.undoStack` at 20 entries.

### Governance & Quality
- **5-Expert / 12-Domain Pre-Release Audit Gate & Artificial HITL Skill (`AGENTS.md`, `docs/AUDIT_PLAYBOOK.md`, `.agents/skills/maintainer-hitl-pass/SKILL.md`):** Added the **Performance & Optimization Expert** (Domain 12 `PERF-01`–`PERF-04`) alongside Security, UI/UX & Parity, HITL Regression, and Release Integrity, plus a project-local `maintainer-hitl-pass` skill encoding real-world cross-platform HITL checks.

## [0.9.0] - 2026-12-31

### Added
- **Canonical Spec & Cross-Platform Parity Guardrails (`spec/`, `scripts/check-spec-parity.py`, `docs/HITL_REGRESSION_CHECKLIST.md`):** Added single-source `spec/languages.json` and `spec/modes.json` verified across Python, Rust, Swift, Browser, and PWA in CI, upgraded recursive JS syntax & zero-DOM-sink guards, and pinned remaining GitHub Actions to full 40-char commit SHAs.
- **macOS Post-Update 1-Click Accessibility Permission Refresh (`clients/macos/`):** Detects ad-hoc post-update TCC `cdhash` invalidation after upgrades, automatically resets Accessibility in the detached post-quit relaunch script for in-app updates, and offers a 1-click **Refresh Permission** banner with manual fallback for `.dmg`/Homebrew upgrades.
- **Scalable Community UI Locale Loader (`clients/desktop/src-tauri/build.rs`, `clients/macos/Sources/LektorMac/L10n.swift`):** Automatically discovers and bundles community locale packs from `locales/*.json` at build time across Desktop and macOS (gated by `scripts/check-locales.py`).
- **Browser Extension Pop-Out Tab & RAM-Only Draft Restore (`clients/browser/popup.html`, `popup.js`):** Added a **Pop-Out to Tab (`↗`)** button in the popup header so settings stay open while copying URLs/API keys from password managers, plus RAM-only non-secret draft persistence (`chrome.storage.session`) preserving active tab, engine, and URL across popup closes until Save.
- **Microsoft Edge Add-ons Onboarding Link (`clients/desktop/`, `clients/macos/`):** Added the live Microsoft Edge Add-ons link (`Chrome · Edge · Firefox`) to both Desktop and macOS onboarding welcome screens.

### Changed (Structural Modularization)
- **Full 4-Surface Modularization (Zero Runtime Behavior Regressions):**
  - Split Gateway `domain/prompts.py` into `languages.py`, `guardrails.py`, and `prompts.py`.
  - Split Desktop Rust `client.rs` & `lib.rs` into `client/*`, `platform/*`, `commands.rs`, and `window.rs`, and split Desktop UI `app.js` into `ui/modules/*`.
  - Modularized Browser Extension into `shared/defaults.js`, `background/*`, `popup/*`, and `content/*` (preserving zero `web_accessible_resources` and direct ESM unit tests).
  - Extracted all network/filesystem/subprocess I/O out of `LektorCore` into `LektorMac/Services/`, promoted pure `PromptGuardrails` into `LektorCore` (67 unit tests), and split `LektorMac` into `Gateway/`, `State/`, and `Views/{Popover,Settings}/`.

### Fixed & Improved
- **Linux Wayland/GTK3 Window-Height Lock & Keyring Latency (`clients/desktop/`):** Eliminated GTK3 `set_max_size` permanent height clamping, cached OS keyring secrets in RAM (`zeroize`) to remove Linux D-Bus stalls, added TCP/HTTP2 keep-alive + 35 s SSE per-chunk stall timeouts + 1-shot non-streaming fallback, and added a Wayland-accurate Pin tooltip (`Alt+Space` for Always on Top).
- **Cross-Platform HITL Polish (macOS, Windows, Linux, Chrome, Firefox):**
  - Fixed Desktop Fix-shortcut (`Alt+Shift+L` / `Ctrl+Alt+L` / `--toggle`) always switching to the **Fix** tab, resetting the clipboard guard after local/AI edits so re-copying the same text reloads fresh, hiding `Instant Hints` while `Suggested Changes` or streaming is active (and restoring on dismiss or failed AI Fix), formatting empty deletion hints as `to ✕`, localizing German hint buttons (`Beheben`), adding emerald Settings footer icons matching macOS, and widening compact laptop HUDs (`584 / 604 / 640`) across macOS and Desktop.
  - Filtered `file://` screenshot/file URI lists on auto-clipboard capture across Desktop and macOS (while keeping manual **Paste** intact).
  - Switched macOS `localHintsBar` to wrapping `FlowWrapLayout` with localized `+N more` / `+N weitere` and fresh clipboard capture via `NSPasteboard.changeCount`.
  - Added SPA layout-shift underline & badge realignment in `clients/browser/content/index.js` so closing a sibling Gmail Compose popup or collapsing a sidebar immediately realigns inline underlines.

## [0.8.3] - 2026-12-30

### Added
- **Official Microsoft Store & Microsoft Edge Add-ons Launch (`site/index.html`, `README.md`, `ROADMAP.md`, `docs/CODE_SIGNING_POLICY.md`):** Published live **Microsoft Store** (`9NNPRGX5RJ8S` / `winget install 9NNPRGX5RJ8S`, Microsoft-signed MSIX with zero SmartScreen prompts and automatic updates) and **Microsoft Edge Add-ons** (`cdjnkdcnhefhdiflpalkimlofkcmcfpm`) badges and direct install links across the website, README, and docs — completing all 4 official stores alongside Chrome Web Store and Firefox Add-ons. Also submitted `Bostame.Lektor` to `microsoft/winget-pkgs` (PR #520805 validated).
- **Flathub Linux Store Readiness (`clients/desktop/packaging/flathub/`, `clients/desktop/packaging/SIGNING_AND_DISTRIBUTION.md`):** Upgraded the Flatpak manifest to `org.gnome.Platform//51`, added 4 clean `650 px`-wide native Ubuntu Linux window screenshots (`01-fix.png`–`04-offline-hints.png`) to `io.github.bostame.lektor.metainfo.xml`, verified offline `flathub-build` + all 3 `flatpak-builder-lint` checks (`manifest`, `appstream`, `repo`), and documented the exact resubmission runbook for after Flathub's 2-month repository age gate (`too-new`).

### Fixed & Improved
- **Linux Startup Crash Guard (`clients/desktop/src-tauri/src/lib.rs`):** Added pure safe-Rust `linux_appindicator_available()` probing standard `ld.so` paths before initializing `TrayIconBuilder`, preventing `libappindicator-sys` from aborting (`panic = "abort"`) inside Flatpak's `org.gnome.Platform` runtime or minimal Linux distros without `libayatana-appindicator3`.
- **iOS Live Text & Rich Text Pasteboard Support (`clients/ios-shortcuts/build_shortcut.py`, re-signed `Lektor.shortcut` & `Lektor-Quick-Fix.shortcut`, `gateway/src/lektor_gateway/api/routes_rewrite.py`):** Coerced clipboard/Share Sheet input via native `Get Text from Input` (`is.workflow.actions.detect.text`) before `POST /v1/rewrite/plain`, and added server-side decoding for BOM-less UTF-16LE/BE, Apple `bplist00` (`NSKeyedArchiver` / `NSAttributedString`), and RTF pasteboards while still rejecting genuine images and binary files cleanly.
- **Pinned Full-Width Desktop Settings Validation Banner & Flatpak Shortcut Copy (`clients/desktop/ui/`):** Replaced the truncated single-line `testStatusLabel` validation error with a full-width wrapping `#settingsErrorBanner` pinned below `Settings [Cancel] [Save]` (1:1 macOS parity), and refined the Wayland shortcut subtitle when running inside Flatpak.
- **Complete Docs, MCP & Agent Context Sync (`AGENTS.md`, `docs/APP_BLUEPRINT.md`, `docs/INFRASTRUCTURE_BLUEPRINT.md`, `docs/AUDIT_PLAYBOOK.md`, `PRIVACY.md`, `SECURITY.md`, `clients/ios-shortcuts/README.md`, `gateway/src/lektor_gateway/mcp/server.py`, `domain/models.py`):** Synchronized 5-surface parity, Linux `Alt+Shift+L/R/T` hotkeys, 11 languages (incl. Bengali `bn`), Microsoft Store `runFullTrust` & OS Credential Vault documentation, MCP `lektor_list_languages` capability flags, `RewriteRequest.provider` (`deepl`), and the upgraded pre-/post-release checklist (`REL-04`).

## [0.8.2] - 2026-12-28

### Added
- **Microsoft Store MSIX Packaging Pipeline (`clients/desktop/packaging/msix/`, `.github/workflows/ci.yml`, `release.yml`):** Automated Windows SDK `makeappx.exe` packaging producing `Lektor-Windows-x64-v0.8.2.msix` for **Lektor — Private AI Writing Assistant** (`Store ID: 9NNPRGX5RJ8S`) with full Store tile assets, EN/DE resources, `ShortName="Lektor"`, and ready-to-submit Partner Center kit (`STORE_LISTING.md`).
- **macOS Top-Header Separator Parity (`PopoverContentView.swift`):** Added a crisp edge-to-edge `0.75 pt` hairline divider directly below the macOS HUD header bar matching Windows & Linux Desktop in both Light and Dark mode.

### Fixed & Improved
- **macOS Bounded Settings Scroll & Dock Clamping (`SettingsView.swift`, `AppState.swift`, `PopoverContentView.swift`):** Replaced `ViewThatFits` with a 3-zone pinned Settings layout (pinned `Cancel`/`Save` header, auto-fitting `ScrollView` capped to the active display's `visibleFrame`, pinned footer) and clamped top/bottom panel edges so expanding multiple Per-Action Routing providers never pushes Settings behind the macOS Dock on built-in displays.
- **3-Platform Screen-Adaptive Sizing Parity (`clients/desktop/src-tauri/src/lib.rs`):** Unified Windows & Linux Desktop HUD default widths (`552` compact laptop / `588` standard / `640` large 27"–32" monitor) and `820` large-display max height with macOS while preserving manual drag-resize widths.
- **Settings Completeness Validation Before Save (macOS, Windows, Linux, Browser Extension):** Blocked saving Settings when either Default Engine or any Per-Action Routing override (`Fix`, `Rewrite`, `Translate`) is missing a required API key, Base URL, or Model name, surfacing clear EN/DE inline feedback to complete credentials or switch back to **Default**.
- **Release Provenance & Version-Sync Gate (`site/index.html`, `README.md`, `docs/CODE_SIGNING_POLICY.md`, `docs/AUDIT_PLAYBOOK.md`, `AGENTS.md`):** Clarified unsigned GitHub Release Windows provenance + SmartScreen tip and permanently codified the pre-release version-sync gate.

## [0.8.1] - 2026-12-27

### Security & Hardening
- **100% Zero-HTML-Sink Parity Across All 5 Surfaces (`gateway/src/lektor_gateway/web/app.js`):** Replaced all remaining `.innerHTML` sites in the `/app` Mobile PWA with pure DOM APIs (`createElement`, `createElementNS`, `textContent`, `replaceChildren`) and added an automated CI guard in `clients/browser/local_checker.test.mjs`.
- **Gateway SSE Disconnect Cancellation, Stream Caps & Redirect Defense (`routes_rewrite.py`, `routes_openai.py`, `llm_client.py`, `rewriter.py`, `grammar_checker.py`):** Added client-disconnect cancellation (`request.is_disconnected()`) to `/v1/rewrite/stream` and `/v1/chat/completions` streaming loops so cancelled requests abort upstream generation immediately, enforced a `256 KiB` SSE safety cap across OpenAI-compatible and Anthropic streams, and set `follow_redirects=False` on all outbound Gateway `httpx.AsyncClient` instances.
- **Browser Extension, macOS & Desktop Cross-Surface Hardening:**
  - Enforced `validateEndpointUrl()` on Browser Extension Gateway route testing, added `redirect: "error"` + `credentials: "omit"` on all extension `fetch()` calls, tightened MV3 CSP to `object-src 'none'`, validated `sender.id === chrome.runtime.id` in `content.js`, removed dead `LEKTOR_SET_TAB_ROUTE`, and allowlist-validated `rewriteStyle`.
  - Restricted Desktop OS vault key reuse during provider `Test` / `fetch_gateway_providers` strictly to same-origin endpoints (`resolve_secret_for_url`), added POSIX shell-quoting for `resolve_cli_command()`, and added `unicode-normalization` NFKC sanitization to `lektor-core` (matching Python, JS, and Swift).
  - Enforced HTTPS on macOS `testRoute()` whenever an API key is sent, added NFKC normalization and `256 KiB` SSE stream caps in `GatewayClient.swift`, and verified staged macOS update `.app` bundles are non-symlinks matching `CFBundleIdentifier == "dev.lektor.mac"`.
- **Deployment & Supply-Chain Hardening (`docker-compose.yml`, `deploy/caddy/Caddyfile`, `Makefile`, `scripts/publish-browser-stores.py`, `.github/workflows/`):** Defaulted Docker Compose and `make gateway-dev` bindings to `127.0.0.1`, added `cap_drop: [ALL]` + `no-new-privileges` on LanguageTool, added `X-Frame-Options: DENY` + `Permissions-Policy` in Caddy, disabled HTTP redirect credential forwarding in `publish-browser-stores.py`, and pinned third-party GitHub Actions (`dtolnay/rust-toolchain`, `Swatinem/rust-cache`, `signpath/github-action-submit-signing-request`) to exact 40-character commit SHAs.

### Changed
- **Website Premium Craft, WCAG AA & Accessibility Overhaul (`site/index.html`):** Eliminated dark-mode white FOWT, lifted `--ink-tertiary` to WCAG AA (`> 5.1:1`), unified `.deploy-tabs` to Editorial Ink & Teal segmented rails, fixed `<pre>` / Copy collisions with transient Emerald `✓ Copied` feedback, eliminated `16:9` gallery cropping and tablet orphan rows, added full WAI-ARIA keyboard tablists, mobile-docked swipeable Lightbox, skip link, `prefers-reduced-motion`, canonical/OpenGraph/Twitter meta tags, and removed unused `site/assets/04-privacy-settings.png`.

## [0.8.0] - 2026-12-27

### Added
- **Native Windows & Linux Desktop App (`clients/desktop/`, Rust + Tauri v2):** First-class native companion apps for **Windows x64** (`.msi` & NSIS `.exe` installer) and **Linux x86_64** (`.AppImage`, `.deb`, `.rpm`, and Flathub manifest `io.github.bostame.lektor`) built on a `#![forbid(unsafe_code)]` zero-I/O `lektor-core` Rust crate with **embedded offline `harper-core`**, **zero `node_modules`**, pooled `OnceLock` TLS clients, OS Credential Vault storage (Windows Credential Manager + uninstall cleanup / Linux Secret Service) with `zeroize` memory scrubbing, live `/v1/rewrite/stream` SSE streaming, 2-step validated onboarding, opt-in **Launch at login** (XDG autostart / `HKCU\...\Run` / macOS `SMAppService`), global `Ctrl+Alt+L/R/T` 1-step capture & Apply paste (Windows & X11), and 1-click **Ubuntu GNOME Wayland Shortcuts** (`Alt+Shift+L/R/T`) + CLI flags (`lektor-desktop --toggle`, `--summon fix|rewrite|translate`).
- **Session-Only HUD Engine Switcher with `Auto (Default)` Parity (macOS, Windows, Linux, Browser Extension, `/app` PWA):** Switching engines directly from the HUD header dropdown now overrides only the active tab/session without mutating saved Settings or `Per-Action Routing` defaults, with an explicit `Auto (Default)` reset entry at the top across all clients.
- **Automated 3-Store Browser Extension Publishing (`scripts/publish-browser-stores.py`, `.github/workflows/release.yml`):** Tag releases now automatically build, sign/verify, and publish Lektor's MV3 Browser Extension to **Chrome Web Store API v2**, **Firefox Add-ons (AMO v5)**, and **Microsoft Edge Add-ons API v1.1** alongside native macOS, Windows, and Linux installers + unified `SHA256SUMS.txt`.
- **3-Platform Website & Documentation Overhaul (`site/index.html`, `README.md`, `docs/CODE_SIGNING_POLICY.md`):** Upgraded the website with an OS auto-detecting Hero download CTA, interactive **`[ macOS | Windows | Linux ]`** download switcher, 4-column Engineering & Security Trust Strip, 6-card (`3 × 2`) Ecosystem grid, full Windows/Linux X11 & Wayland shortcut table, and SignPath Windows code-signing governance documentation.

### Changed
- **Cross-Surface Editorial Ink & Teal Light-Mode & Bilingual `DE` Parity:** Upgraded Browser Extension hover quick-fix card (`showWordFixCard`), `✓ Fixed` pill, corner badge `.preview`, HUD scrollbars/focus rings, popup WCAG status contrast, Desktop Light-mode menu hover / `.kicker` uppercase / `.result-footer` wrap / `:focus-visible`, macOS Settings footer (`Check updates` / `Updates prüfen`) + Per-Action Routing DE labels, and Mobile `/app` PWA button hover/focus + DE CTA/hints localization.
- **Anthropic Native SSE Streaming & OpenAI Reasoning Model Parity (`llm_client.py`, `GatewayClient.swift`, `client.rs`):** Implemented true SSE streaming and `httpx.Limits` keepalive pooling in Gateway `AnthropicProvider`, omitted unsupported `temperature` on OpenAI reasoning models (`o1`/`o3`/`o4`/`gpt-5`/`gpt-6`), evicted stale cached `reasoning_effort` probes on HTTP 400 across all clients, and parallelized Desktop `detect_local_ai()` probes with `tokio::join!`.

### Security & Fixed
- **6-Specialist Pre-Release Hardening (Security, Architecture, Gateway, UI, Functional HITL, Release Readiness):**
  - Closed unauthenticated public LanguageTool port `8010` in `deploy/caddy/docker-compose.self-hosted.yml` (`ports: !reset []`) and enabled `LEKTOR_TRUST_PROXY=true`.
  - Added `</text>` breakout escaping (`wrap_user_text`) and LAN/WireGuard/Tailscale private-host allowance (`is_private_or_local_host`) in Rust `lektor-core`, plus Layer-3 `isHijackedOutput` and `validateEndpointURL` enforcement across macOS & Browser direct/streaming calls.
  - Hardened GitHub Actions (`ci.yml`, `release.yml`, `pages.yml`) with `env:`-scoped expressions, SemVer tag validation, least-privilege job permissions, and Node-24 actions.
  - Fixed mid-stream cancellation races across all 4 clients: Mobile `/app` PWA duplicate `cancelInFlightAI()` button-lockup fix, macOS `activeRewriteGeneration` + Rewrite/Translate→Fix cancellation, Desktop request-ID-matched `lektor_cancel_rewrite` + mid-stream edit guard, and Browser `openLocalFixInPopover` sequence guard.
  - Fixed `/v1/rewrite/plain` BOM-less UTF-16 mojibake, MCP boolean coercion, Gateway `/v1/routing` default provider, Desktop atomic unique-temp settings writes, prefix/suffix trimming before the `250k`-cell LCS diff budget, language-gated German Duden / macOS Harper checks, and bundled Apache-2.0 `NOTICE` into `Lektor.app/Contents/Resources/NOTICE`.

## [0.7.6] - 2026-12-23

### Changed
- **License Migrated to Apache License 2.0 (`LICENSE`, `NOTICE`, `README.md`, `site/index.html`):** Adopted Apache License 2.0 with explicit patent grant and `NOTICE` attribution across all packages, manifests, store listings, and documentation.
- **Unified 1-Click 3-Segment Controls (`SettingsView.swift`, `popup.html`, `popup.js`, `app.html`, `app.js`):** Upgraded **Interface Language** (`Auto | English | Deutsch`) and **Theme** (`Auto | Dark | Light`) to crisp 3-segment pills across macOS, Browser Extension, and Phone `/app` PWA; aligned Browser `.wf-btn` to neutral glass (`THM-04`) and removed the duplicate footer provider count in `popup.js`.
- **Phone `/app` PWA `ETag` Caching (`routes_web.py`):** Added strong `ETag` + `If-None-Match` (`304 Not Modified`) caching on `/app` and `/app/app.js` for faster repeat mobile loads.
- **Universal 3-Store Visual Kit (`clients/browser/store-assets/`):** Organized reusable `1280 × 800` screenshots and refreshed `440 × 280` / `1400 × 560` promo tiles for Chrome Web Store, Firefox AMO, and Microsoft Edge Add-ons.

### Fixed
- **Phone `/app` Dark Mode Active Pill Legibility (`app.html`):** Scoped light-mode elevated surface overrides so active rewrite sub-pills and language pills stay high-contrast in Dark Mode, and tightened `Suggested Changes` header spacing on narrow phones.
- **Auto-Translation Umlaut-Free German Detection & DeepL Self-Correction (`HarperOutputParser.swift`, `GatewayClient.swift`, `background.js`, `prompts.py`, `rewriter.py`):** Expanded unambiguous umlaut-free German markers (excluding English false friends) and added 1-shot DeepL `detected_source_language` target-flip retry when `language=auto`, preventing unchanged echoes on casual mixed-language drafts.

## [0.7.5] - 2026-12-22

### Added
- **macOS Floating Selection Quick Button with Hover-Expand 3-Pillar Pill (`SelectionQuickButtonPolicy.swift`, `SelectionQuickButtonController.swift`, `GlobalHotkeyManager.swift`, `SettingsView.swift`, `L10n.swift`):** Highlighting, double-clicking, or triple-clicking text in any macOS app (Apple Mail, eM Client, Notes, Slack, Word, Pages) summons a quiet `28 × 28 pt` non-activating Lektor nib button beside your selection (zero keylogging, zero focus theft). Hovering expands it into `[ Fix · Rewrite · Translate ]` (localized for EN/DE and clamped inside screen edges), with an automatic ignore list for browsers (avoiding duplicate extension buttons), terminals, password managers, `AXSecureTextField` password inputs, and empty lines — toggleable via **Settings → Selection quick button**.
- **Website Overhaul & 3 New Showcase Visuals (`site/index.html`, `site/assets/08–10*.png`):** Added 3 dark Editorial Ink & Teal showcase visuals (macOS Selection Quick Button & Onboarding, eM Client / OpenAI API & MCP, and 11-Language Dropdown + Dark iPhone `/app` & Quick-Fix Shortcut), upgraded the Visual Showcase Gallery to a symmetrical 3×3 desktop grid, updated copy to global 11-language framing, and added an **`eM Client / OpenAI API`** setup tab.

### Changed
- **Menu Bar Icon RAM Caching & `⌘`-Click Guard (`LektorMacApp.swift`, `SelectionQuickButtonController.swift`):** Cached `MenuBarIcon` in memory to eliminate disk reads on hover redraws and ignored `⌘`-modified clicks so command-clicking links never triggers the quick button.

## [0.7.4] - 2026-12-22

### Fixed
- **Browser HUD Dark-Mode Engine Dropdown (`content.js`):** Replaced undefined `var(--lk-bg)` on `.engine-menu` with a solid frosted dark surface (`#1b1f27` + `backdrop-filter: blur(18px)`) so underlying HUD buttons never bleed through the engine picker in Dark Mode.
- **Phone `/app` PWA Thumb-Reachable Centering (`app.html`):** Added `min-height: 100dvh` on `.shell` and `margin: auto 0` on `.card` so compact views (idle workspace and Auth Lock) sit comfortably centered in the thumb zone on tall phones, adapt dynamically when the iOS keyboard opens, and expand smoothly downward with zero top clipping when results or Settings grow tall.

## [0.7.3] - 2026-12-22

### Added
- **Bengali (`bn` — বাংলা) Writing & Translation Support (11th Language):** Added `bn` across Gateway (`models.py`, `prompts.py`, `rewriter.py`), MCP (`lektor_list_languages`), macOS (`Lektor.app`), Browser Extension, and Phone `/app` PWA with automatic Bengali Unicode script detection (`U+0980–U+09FF`) and formal/informal register guidance (`আপনি / তুমি`). Built-in UI remains `Auto / English / Deutsch`.
- **Dynamic Language Capability Hints (`GET /v1/languages`, MCP `lektor_list_languages`, macOS, Browser, `/app`):** Exposed per-language capability flags (`native_name`, `supports_deepl`, `deepl_supports_formality`, `supports_languagetool`, `supports_harper`) dynamically from Gateway; clients now display a calm inline amber notice whenever a selected language (e.g. Bengali) is unsupported by DeepL API, while server-routed DeepL gracefully falls back to the default LLM with clear `fallback_from` metadata.
- **iPhone / iPad Quick-Fix Shortcut & Language Pair Import (`clients/ios-shortcuts/`):** Added zero-menu 1-tap Apple-signed **`Lektor-Quick-Fix.shortcut`** (ideal for iPhone Back Tap / Action Button — fixes grammar immediately with Preview Before Copy) and added an optional **`Language Pair`** Import Question (default `en,de`) to **`Lektor.shortcut`**.
- **Phone `/app` PWA iOS Share & Home-Screen Icon (`app.html`, `app.js`, `routes_web.py`):** Added a 1-tap native iOS **Share** button (`navigator.share`, auto-hidden on desktop) next to `Copy Result` and a crisp `180×180` PNG `apple-touch-icon.png` for iOS Home Screen installs.
- **Community Locale Parity Validator (`scripts/check-locales.py`):** Added a zero-dependency CI validator verifying 1:1 key and `{placeholder}` parity across all community `locales/*.json` packs.

### Security
- **Strict `script-src 'self'` CSP on Phone `/app` PWA (`routes_web.py`, `app.html`, `app.js`):** Extracted all inline JavaScript from `app.html` into external `/app/app.js` and removed `'unsafe-inline'` from `script-src`.
- **Gateway Proxy-Trust & Pre-Parse Body Size Cap (`middleware.py`, `config.py`, `main.py`, `.env.example`):** Added opt-in `LEKTOR_TRUST_PROXY` (default `false` so spoofed `X-Forwarded-For` headers cannot bypass rate limiting) and a pre-parse `LEKTOR_MAX_REQUEST_BODY_BYTES` cap (default 128 KB → HTTP `413`).
- **Docker Container Healthcheck (`gateway/Dockerfile`):** Added a stdlib Python `HEALTHCHECK` against `http://127.0.0.1:8090/healthz`.

### Fixed
- **Rate Limiter Monotonic Clock Edge Case (`middleware.py`):** Clamped token-bucket refill elapsed time with `max(0.0, ...)` so newly created buckets never return a spurious `429` under `rate_limit_rpm=1`.
- **Browser Popup General Tab Spacing (`popup.html`):** Tightened vertical padding inside the General tab so the entire view fits cleanly without scrolling for standard language pairs.

## [0.7.2] - 2026-12-22

### Added
- **OpenAI-Compatible Gateway API (`GET /v1/models`, `POST /v1/chat/completions`):** Any OpenAI-compatible client (**eM Client**, Raycast, Obsidian, IDEs) can connect directly to Lektor Gateway using `LEKTOR_API_KEY` (JSON & `stream: true` SSE, constant-time Bearer auth, zero-PII logging). Exposes all 8 virtual Lektor writing models (`lektor-fix`, `lektor-rephrase`, `lektor-clarity`, `lektor-concise`, `lektor-formal`, `lektor-casual`, `lektor-academic`, `lektor-translate`) by default, plus opt-in general chat passthrough (`LEKTOR_OPENAI_COMPAT_ENABLED=true`, `lektor-chat` + configured providers) with automatic `fallback_provider` failover.
- **macOS 3-Step First-Launch Onboarding & Draggable HUD (`OnboardingView.swift`, `PopoverContentView.swift`, `LektorMacApp.swift`):** Centered focal-point onboarding card (at `.normal` window level so macOS permission dialogs & System Settings always appear cleanly in front) with smooth fixed-height slide/fade transitions, loopback local AI auto-detection, live Accessibility permission polling, dynamic credentials check, 1-click Chrome/Firefox store links, replayable via `? → Welcome Guide` or `--onboarding`, plus native AppKit header drag-to-move for both Onboarding and the floating HUD.
- **Security & Regression Suite (`test_openai_compat.py`):** Added 11 security & regression tests covering `SEC-03` zero-PII logging, `SEC-04` constant-time auth & scheme checks, opt-in `403` isolation, `GW-02` `413` input caps, dynamic `RewriteMode` parity, and `SEC-06` `/app` CSP & auth-lock invariants.

### Security
- **Phone `/app` Strict Auth Lock Gate (`app.html`):** `/app` now starts with the main workspace and `✓` button hidden and stays strictly locked on the Gateway Connection screen until a valid Bearer API key passes live `200 OK` server verification (and immediately re-locks on Disconnect or `401`).

### Changed
- **macOS `.dmg` Volume Icon (`package-dmg.sh`):** Bundled `AppIcon.icns` as `.VolumeIcon.icns` for a polished Finder volume icon with zero external dependencies.

## [0.7.1] - 2026-12-17

### Fixed
- **Browser Extension Store Packaging (`Makefile`):** Bundled `clients/browser/_locales/` into both `browser-package` (Chrome Web Store) and `browser-package-firefox` (Firefox AMO) archives so `default_locale: "en"` passes store validation with 0 errors and 0 warnings, and added an automated CI regression check in `local_checker.test.mjs`.
- **Non-Chat Model Filtering & Auto-Healing (`LocalAIDiscovery.swift`, `GatewayClient.swift`, `AppState.swift`, `background.js`, `popup.js`):** Filtered out `-tts`, `tts-`, `imagen`, `veo`, `lyria`, `sora`, `-image`, `image-generation`, `audio`, `realtime`, `transcribe`, `embed`, `robotics`, `computer-use`, `deep-research`, and `aqa` from live `GET /models` lists so Gemini/OpenAI **Test** never auto-picks audio/TTS models (like `gemini-2.5-flash-preview-tts`), prefers stable text-chat models, and auto-heals previously saved non-chat models.
- **Actionable HTTP 400 Error Details (`GatewayClient.swift`, `ErrorPresenter.swift`):** Extracted concise upstream JSON `error.message` details (without logging user text) when streaming Direct AI requests fail instead of showing a generic `"Direct AI request failed"`.
- **`Retry with Default Engine` Fallback (`AppState.swift`, `PopoverContentView.swift`, `L10n.swift`, `locales/*.json`):** Renamed the fallback CTA to **`Retry with Default Engine`** (`Mit Standard-Engine wiederholen`) and fixed it to bypass a failing Per-Action Routing override for that retry.
- **Multi-Sentence Chat-Preamble Stripping & Prompt Faithfulness (`prompts.py`, `GatewayClient.swift`, `background.js`):** Hardened `strip_chat_preamble` across Gateway, macOS, and Browser to strip multi-sentence meta-acknowledgments from small local models (e.g. `qwen3:4b`) before a blank line while preserving genuine user text untouched.

### Changed
- **Unified Calm Neutral Glass `Run` Button (`PopoverContentView.swift`, `content.js`, `app.html`):** Aligned the Rewrite custom-instruction `Run` button with Lektor's `THM-04` calm neutral glass surface across macOS, Browser Extension, and Phone `/app` PWA.

## [0.7.0] - 2026-12-16

### Added
- **Configurable Language Pairs (10 Languages, Default `EN ⇄ DE`):** Pick any primary & secondary pair across **EN, DE, FR, ES, IT, NL, PT, PL, SV, TR** (`[ Primary ⌄ ] ⇄ [ Secondary ⌄ ]` in macOS, Browser Extension, Phone `/app` PWA, and MCP `language_pair`) driving the 1-click `[ 🌐 Auto | L1 | L2 ]` HUD pill, DeepL API v2 target/formality mapping, LanguageTool codes, and multilingual OWASP LLM01 + chat-preamble guards.
- **Built-In UI Localization (`Auto / English / Deutsch`) & Community `locales/` Catalog:** Added native `Auto (System) / English / Deutsch` interface switching across macOS (`L10n.swift`), Browser Extension (`_locales/en` & `_locales/de` + runtime switcher), and Phone `/app` PWA, plus shared `locales/en.json`, `locales/de.json`, and `locales/README.md` contributor templates with automated CI key-parity tests.
- **System-Aware `Auto / Dark / Light` Theme Parity:** Added explicit `Auto / Dark / Light` theme selectors across macOS (`NSApp.appearance`), Browser Extension (`Editorial Paper` Light Mode `#F4F3EF` / `#FFFFFF` across popup and Shadow DOM HUD), and Phone `/app` PWA.
- **Dynamic Discovery (`GET /v1/languages`, MCP `lektor_list_languages`, `LEKTOR_LLM_EXTRA_MODELS=auto`):** Gateway now serves the single-source language catalog over REST & MCP and can auto-discover pulled chat models on startup from `LEKTOR_LLM_BASE_URL/models`.
- **Daily Zero-Telemetry Update Checks & Split Update Pill:** Added throttled daily GitHub Releases update checks with header `↓ vX.Y.Z` notification pills and a unified `[Check updates | ● Auto]` footer pill across macOS and Browser Extension (zero extra permissions).
- **11-Domain Industry-Standard Audit Playbook (`docs/AUDIT_PLAYBOOK.md`):** Formalized pre-release audit gates across Security, Theme, Design Flows, Localization, Dynamicness, Gateway Architecture, MCP Protocol, Code Garbage / Unused Code, Legal/Licensing, Functional Parity, and Release Integrity.

### Changed
- **Unified Calm Neutral Glass Action Buttons & Sleek Footer:** Unified all action buttons (`AI Fix`, `Fix`, `AI Rephrase`, `Translate`, `Apply`, `Save`, `Test`, `Add`, `Detect Local`) across macOS, Browser, and Phone `/app` onto one calm neutral glass surface (transient emerald `✓` flash strictly on Save/Test success), replaced the oversized browser Save bar with a frosted single-row footer `Save` button, moved Browser `Site & Pause` into a clean header `Pause` popover, moved `Test`/`Reset` into the `DEFAULT ENGINE` header, stopped pre-filling hardcoded cloud models before an API key is configured, and added bounded scrolling to expanded macOS Settings.
- **Offline-Aware `Fix` Button & Dynamic Result Badges:** Offline Fix mode now displays **`✓ Fix`** (no AI sparkles) and runs local checks cleanly; result badges format provider + short model + compact latency dynamically (`Ollama (qwen2.5:7b) · 5.9 s`, `DeepL API · 864 ms`, `Offline (0 ms)`).

### Fixed
- **macOS `⌘1`–`⌘3` Tab Switching (`LektorMacApp.swift`):** Overrode `LektorFloatingPanel.performKeyEquivalent(with:)` so `⌘1–⌘3`, `⌘T`, `⌘E`, and `⌘[`/`⌘]` switch modes reliably even while the editor has focus.
- **Browser Live Language-Pair & Active-Tab Host Sync (`content.js`, `popup.js`):** Fixed out-of-scope variable references on live language-pair updates and added `LEKTOR_PING_HOST` fallback for per-site Pause.

## [0.6.11] - 2026-12-16

### Added
- **Gateway `DeepL API` Discovery (`models.py`, `routes_rewrite.py`, `app.html`, `Models.swift`, `AppState.swift`, `background.js`, `popup.js`):** Exposed `DeepL API` (`translate_only: true`) in `GET /v1/providers` whenever `LEKTOR_DEEPL_API_KEY` is configured on the server so Phone `/app`, macOS HUD, and Browser HUD automatically offer `DeepL API` strictly on the **Translate** tab.

### Changed
- **Per-Action Routing Collapsed by Default (`AppState.swift`, `popup.js`):** Kept **Per-Action Routing** always collapsed when opening Settings (while preserving the teal `Custom` badge next to the chevron) for a calmer, faster Settings experience.

### Security
- **Production Schema Hardening (`main.py`):** Automatically disabled `/docs`, `/redoc`, and `/openapi.json` whenever `LEKTOR_API_KEY` is configured so self-hosted deployments never expose interactive API schemas even without a reverse-proxy blocklist.
- **SSE Streaming Prompt-Injection Parity (`rewriter.py`):** Extended Layer-3 output drift fallback (`is_hijacked_output`) to `POST /v1/rewrite/stream` so macOS streaming shares 100% parity with JSON and plain-text endpoints.

## [0.6.10] - 2026-12-16

### Added
- **Multi-Model Self-Hosted Gateway Switching (`LEKTOR_LLM_EXTRA_MODELS`, `config.py`, `llm_client.py`, `AppState.swift`, `PopoverContentView.swift`, `background.js`, `popup.js`, `app.html`):** Expose multiple models hosted on the same self-hosted Ollama / vLLM / MLX server (e.g., `qwen2.5:7b-instruct` + `qwen3:4b-instruct`) via `GET /v1/providers` as `self-hosted:<slug>`, so macOS, Browser, and Phone `/app` users can switch between models live in 1 click.
- **Phone `/app` Top-Bar Provider Switcher & Single-Line Result Pill (`app.html`):** Added a 1-tap provider switcher pill in the mobile `/app` top bar beside Settings, moved `[Diff | Clean]` into the bottom action bar alongside `Copy Result` / `Use as Input`, and made the model/latency badge single-line (`1.0 s` compact formatting).

### Security
- **3-Layer Prompt Injection & Scope Hardening (`prompts.py`, `rewriter.py`, `GatewayClient.swift`, `background.js`):** Blocked off-topic code-generation, chatbot, and task-hijack requests (EN & DE) inside custom `"Ask Lektor"` instructions before hitting the LLM while keeping technical glossary terms (`Python`, `SQL`, etc.) intact, renamed untrusted `<instruction>` tags to `<style_hint>` with explicit `SECURITY & SCOPE` boundaries, and added a Layer-3 output drift guard (`is_hijacked_output`) that retries safely without the custom hint if unsolicited fenced code blocks appear.

## [0.6.9] - 2026-12-15

### Added
- **Unified `Default Engine` Selector & Live Multi-Engine HUD Switcher (`Models.swift`, `AppState.swift`, `SettingsView.swift`, `PopoverContentView.swift`, `popup.html`, `popup.js`, `background.js`, `content.js`):** Consolidated `Offline | Direct AI | Gateway` + `AI Provider` into one calm **Default Engine** selector alongside `Detect Local`, added **`Self-Hosted Gateway`** as a Per-Action Route override, and upgraded the top-right HUD pill across all 3 tabs (**Fix**, **Rewrite**, **Translate**) into a live switcher listing all configured local/cloud/self-hosted models with zero Settings detour.
- **Dynamic Editable Endpoints, Live `GET /models` Discovery & Strict URL Security (`GatewayClient.swift`, `AppState.swift`, `SettingsView.swift`, `background.js`, `popup.js`):** Exposed editable `Base URL` & `Model` inputs for every provider (with cached live multi-model dropdown pickers after clicking `Test` or `Detect Local`) and enforced `http`/`https`-only, zero-credential, HTTPS-required-for-public-cloud-keys validation across macOS & Browser.
- **Persistent Fingerprint-Verified `● Connected` Badges (`AppState.swift`, `popup.js`, `background.js`):** Persisted verified connection status keyed strictly by a non-secret hash fingerprint of `(url | key)` (zero raw secrets outside Keychain / extension storage); automatically clears on any credential edit, `Reset`, provider deselection, or live request error.
- **Runtime-Agnostic `Local Model` & Dynamic Runtime Pill (`Models.swift`, `PopoverContentView.swift`, `background.js`):** Generalized `Local Ollama` → **`Local Model`** in Settings so Ollama, LM Studio, MLX, llama.cpp, and vLLM all feel native, while dynamically displaying **`Ollama (model)`**, **`LM Studio (model)`**, **`MLX (model)`**, **`vLLM (model)`**, or **`Local (model)`** in the HUD header pill.
- **Local-First Build & HITL Sign-Off Workflow (`AGENTS.md`):** Documented Rule 12 requiring local build + HITL verification before commits, PRs, or releases.

### Changed
- **Unified Settings Cards, Wrapping Chips & Roomier Browser Popup (`SettingsView.swift`, `popup.html`, `popup.js`):** Deduplicated routed providers that match `Default Engine`, unified card anatomy across all providers (including `DeepL API`), replaced repetitive `Reset` boxes with subtle `↺` icon buttons, added native `FlowWrapLayout` so remembered apps & glossary chips wrap cleanly onto new lines with zero clipping, expanded the Browser Extension popup to `444×600` (auto-hiding the redundant 1-provider Gateway switcher), and streamlined `site/index.html` (`WHY LEKTOR` 2-column latency + 3-way GPU bake-off cards and bare 3-pillar editorial strip).

### Fixed
- **Zero-Shake `Fix ↔ Rewrite ↔ Translate` Transitions (`LektorMacApp.swift`, `PopoverContentView.swift`):** Top-anchored the SwiftUI root inside `NSHostingView` and removed root-level layout animations / animated `NSWindow` height bounces so the header and primary tab bar never jump vertically when `Rewrite` expands downward.
- **Hover Feedback & Singular/Plural Polish (`PopoverContentView.swift`, `GatewayClient.swift`, `background.js`):** Added unified hover highlights to `🔖` Saved Styles, `💡` Why, and header pills, and fixed `"1 models"` → `"1 model"`.

## [0.6.8] - 2026-12-15

### Added
- **Multi-Provider Per-Action Routing Keys & Inline Zero-Token `Test` (`KeychainStore.swift`, `AppState.swift`, `SettingsView.swift`, `popup.html`, `popup.js`, `background.js`):** Stored per-provider API keys inside the single macOS Keychain bundle (`providerKeys` in `LektorSecretBundle` — still 1 Keychain item) and `chrome.storage.local` so Fix, Rewrite, and Translate can simultaneously route to 3 different providers (e.g., Claude + Gemini + DeepL) even while default Connection Mode is Gateway. Each active routed provider dynamically renders its own API key / Base URL row with an inline 0-token **`Test`** button (`GET /v2/usage`, `/v1/models`, or `/models`), plus a **`Test Connection`** button in macOS Direct AI Settings.
- **Explicit macOS Settings Save & Cancel Draft Mode (`AppState.swift`, `SettingsView.swift`, `PopoverContentView.swift`, `LektorMacApp.swift`):** Opening Settings snapshots current settings and suppresses immediate `UserDefaults` / Keychain writes until **`✓` (Save)** is clicked; clicking **`Cancel`** (or closing via shortcut/guide without saving) cleanly reverts unsaved experiments instead of silently persisting them.
- **Expanded Website Benchmarks & HUD Copy Polish (`site/index.html`):** Reorganized the `TRY THE HUD` left column into 3 crisp scannable feature rows and expanded `WHY LEKTOR` with verified Self-Hosted LanguageTool, 8 GB GPU (`qwen2.5:7b-instruct`), DeepL `:fx`, and 3-way Local Model Bake-Off (`qwen2.5:7b-instruct` vs `gemma3:4b` vs `qwen3:8b`) benchmarks.

### Changed
- **Unified Provider Labels Across macOS & Browser (`Models.swift`, `popup.html`):** Standardized dropdown labels identically across macOS and Browser (`Default`, `Offline Only`, `Local Ollama`, `Gemini`, `Claude`, `OpenAI`, `Mistral`, `Custom`, `DeepL API`).

### Fixed
- **Assistant Chat Preambles on Question-Heavy Drafts (`prompts.py`, `GatewayClient.swift`, `background.js`):** Added deterministic EN + DE `strip_chat_preamble` sanitizer and reinforced anti-preamble prompt framing across Gateway, macOS Direct, and Browser Direct so local 7B models never prepend lines like `"Sure, let's rephrase that draft:"` while preserving genuine user prose untouched.
- **Direct Rewrite (`⌃⌥R`) & Translate (`⌃⌥T`) Hotkey Race Condition (`LektorMacApp.swift`, `PopoverContentView.swift`, `AppState.swift`):** Added an atomic `isApplyingHotkeyCapture` guard so SwiftUI `.onChange` observers never conflict with or cancel the single immediate AI run triggered by global hotkeys.

## [0.6.7] - 2026-12-15

### Fixed
- **False `DeepL translation failed (cancelled)` Banner on `⌃⌥T` (`clients/macos/Sources/LektorMac/AppState.swift`):** Ignored `NSURLErrorCancelled` / `Task.isCancelled` in the DeepL routing `catch` block and cleared `errorMessage` on successful translation so keyboard-triggered translations never display a stale cancellation error above a succeeded result.
- **No-Op Keychain Write Guard (`clients/macos/Sources/LektorMac/AppState.swift`):** Tracked `lastPersistedSecrets` so `flushSecretsNow()` skips `SecItemUpdate` unless an API key actually changed.

### Changed
- **Restored `🔖` Saved Styles & `💡` Why to Utility Row Across All 4 Surfaces (`PopoverContentView.swift`, `clients/browser/content.js`, `app.html`, `site/index.html`, `00-hero-ecosystem.png`):** Kept the top header bar clean and uncluttered (`[Self-Hosted (<model>) v] | 📌 ? ⚙ ⏻`) with `[🔖]` and `[💡]` / `[💡 Why]` back on the right edge of the writing utility row.

## [0.6.6] - 2026-12-15

### Fixed
- **Corrupted Small macOS App Icon Bitmaps (`assets/AppIcon.icns`):** Rebuilt `AppIcon.icns` cleanly via Apple `iconutil` with all 10 standard iconset sizes (`16×16` through `512×512@2x`), eliminating garbled rainbow static in macOS Keychain prompts and System Settings → Accessibility.
- **Browser Popup Focus Ring (`clients/browser/popup.html`):** Removed the bright browser-default blue outline on `<details><summary>` (`Per-Action Routing`) in favor of a calm monochrome `:focus-visible` hairline.

### Changed
- **Unified Header Placement for Why (`💡`) & Saved Styles (`🔖`) Across All 4 Surfaces (`PopoverContentView.swift`, `clients/browser/content.js`, `app.html`, `site/index.html`):** Moved icon-only **Why (`💡`)** (and **Saved Styles (`🔖`)** on macOS) into the top header bar with Editorial Teal active tint, keeping the writing utility row uncluttered (`[🌐 Auto | EN | DE]` + contextual Translate Tone).
- **Editorial Website Craft & Layered Hero (`site/index.html`, `scripts/generate-store-assets.py`):** Replaced generic boxed inline code/status pill chips with understated bare typography and redesigned `00-hero-ecosystem.png` into a layered multi-device studio composition.

## [0.6.5] - 2026-12-15

### Added
- **Optional Browser Selection Quick Button (`clients/browser/content.js`, `popup.html`, `popup.js`, `background.js`):** Subtle `26×26 px` pure-DOM Shadow DOM fountain-pen button appears beside highlighted text (≥ 4 chars) on any webpage to launch the Lektor HUD in 1 click (toggleable via **Selection quick button** in General settings; hides on scroll, click-away, Escape, or Pause).
- **Generic Self-Hosted HTTPS Caddy Template (`deploy/caddy/`, `docs/SELF_HOSTED_DEPLOYMENT.md`):** Drop-in Caddy 2 automatic Let's Encrypt HTTPS overlay blocking `/docs` and `/openapi.json` while keeping `lektor-gateway` and optional LanguageTool strictly on the internal Docker network.
- **Mobile `/app` PWA Server Routing Visibility & Live `Why` Re-Run (`routes_rewrite.py`, `app.html`):** Added non-secret `GET /v1/routing` so `/app` displays active server Per-Action Routing in Settings, added `✕` dismiss on `Suggested Changes`, and made toggling `Why` ON live re-run the current result.
- **Flagship Multi-Device Website Redesign (`site/index.html`, `scripts/generate-store-assets.py`):** Collapsed 9 repetitive sections into 6 zero-duplicate editorial sections on a `1120 px` canvas, added `00-hero-ecosystem.png` (`1600×900` Chrome + macOS + iPhone studio stage) and `07-mobile-ios-shortcut.png`, and added a `Custom` badge on Browser Popup `Per-Action Routing`.

### Changed
- **Single-Prompt macOS Keychain Bundle (`KeychainStore.swift`, `AppState.swift`, `SettingsView.swift`):** Consolidated Gateway, Direct AI, and DeepL API keys into a single encrypted Keychain item (`lektor_api_keys`) labeled **`"Lektor API Keys"`** (replacing raw `"dev.lektor.mac"`), debounced Keychain writes, safely migrated legacy items, and added a calm `Always Allow` tip on the 1-click updater.
- **Cross-Surface Editorial Ink & Teal Token Parity:** Aligned `/app` PWA (`#14161a` surface, `0.045`/`0.125`/`0.08`/`0.12` opacities, `#f87171`), Browser Extension shadow sheets, macOS adaptive `accentInk` (`#2DD4BF` dark / `#0F766E` light), and Website hover rules (`AGENTS.md` Rule 9).
- **CI, Release & Supply-Chain Hardening (`.github/workflows/*`, `scripts/fetch-harper-wasm.sh`, `bundle-app.sh`):** Added job-scoped least-privilege GitHub Actions `permissions`, gated Release tags on Gateway + Browser + Swift tests, injected tag version dynamically into `Info.plist`, extracted per-version Release notes from `CHANGELOG.md`, and pinned SHA-256 hashes for all Harper WASM + JS glue files.

### Fixed
- **Gateway Stability & Security (`llm_client.py`, `middleware.py`, `routes_rewrite.py`, `routes_web.py`, `rewriter.py`, `grammar_checker.py`, `prompts.py`, `mcp/`, `install-macos-service.sh`):** Fixed `AnthropicProvider._fail_fast_on_connect` `AttributeError` crash, rate-limited `/mcp` + bounded IP bucket memory, added CSP/framing/referrer headers on `/app`, pre-validated `/v1/rewrite/stream` + emitted SSE `event: error` on mid-stream errors, pooled DeepL `httpx.AsyncClient` with single-pass longest-first `<keep>` wrapping, hardened `sanitize_protected_terms` & neutralized `</text>` across Python/Swift/JS, sanitized MCP exceptions, killed timed-out `harper-cli` child processes, and defaulted macOS LaunchAgent bind to `127.0.0.1`.
- **Browser Extension Bugs (`background.js`, `content.js`):** Prevented Direct Mode `/v1/check` fallback from leaking German drafts to `127.0.0.1:8090`, aligned `DEFAULTS` (`direct` + `ollama`), guarded Per-Action cloud routing against sending wrong/empty keys, added monotonic request sequencing (`aiRequestSeq`) to prevent stale AI responses overwriting newer tabs, filtered Protected Terms in `showFixedConfirmation`, and added `try/catch` around clipboard writes.
- **macOS Client Bugs (`AppState.swift`, `LektorMacApp.swift`, `PopoverContentView.swift`, `LektorTextView.swift`, `UpdateChecker.swift`):** Fixed `⌃⌥R` to honor `lastRewriteStyle`, allowed DeepL Translate routing when connection mode is `Offline`, prevented cross-provider key reuse on cloud overrides, archived undo history on result `✕` dismiss, synced `LektorTextView.Coordinator.parent`, and made `/usr/bin/ditto` extraction non-blocking async.

## [0.6.4] - 2026-12-14

### Added
- **1-Click Zero-Secret Apple Shortcut (`clients/ios-shortcuts/build_shortcut.py`, `Lektor.shortcut`):** Auditable Python builder + Apple-signed zero-secret `Lektor.shortcut` with native Import Questions, trailing-`/` & `Bearer ` auto-cleanup, dual Share Sheet / Back Tap trigger, all 9 desktop modes (including OWASP-guarded `?instruction=` for **`✨ Ask Lektor…`**), and scrollable `Show Alert` preview before copying.
- **Smart 5-Quadrant Side-by-Side Browser HUD & Draggable Header (`clients/browser/content.js`):** Flex-column HUD eliminates double scrollbars, positions non-overlapping beside active inputs (Right / Left for Gmail Compose / Below / Above / Top-Right fallback), and supports header drag repositioning.
- **Expanded Legal & License Packaging (`THIRD_PARTY_LICENSES.md`, `PRIVACY.md`, `Makefile`, `bundle-app.sh`):** Added DeepL/LM Studio/Proxmox/WireGuard/Homebrew/GitHub/Microsoft notices and bundled `LICENSE` + `THIRD_PARTY_LICENSES.md` into `.app` and Chrome/Firefox store zips.

### Changed
- **Renamed `"Homelab"` → `"Self-Hosted (<short-model>)"` Across All 4 Surfaces:** Cleaner, universally understood provider labeling while preserving backwards-compatible `"homelab"` alias in `.env` and API requests.
- **Sharper Explicit Rewrite Directives (`prompts.py`, `background.js`, `GatewayClient.swift`):** Placed mode-specific style instructions directly above `<text>` so all 6 Rewrite modes transform drafts distinctly on 7B models.

### Fixed
- **Chrome MV3 Host-Permission Persistence (`clients/browser/popup.js`):** Persisted settings to `chrome.storage.local` before invoking `chrome.permissions.request` so Chrome closing the popup during permission approval never drops Gateway URL or API key inputs.

## [0.6.3] - 2026-12-14

### Added
- **Zero-Scroll Tabbed Extension Dashboard & Pause Controls (`clients/browser/popup.html`, `popup.js`, `background.js`, `content.js`):** Split the MV3 popup into a clean 2-tab bar (**`General`** | **`AI & Routing`**) with pinned **`Save Settings` / `Test`** actions, **`⏸ Pause`** quick toggle in the header, **`Pause on <hostname>`** and **`Pause on all sites`** switches with removable site chips, live underline/pill hiding, and an amber **`II`** toolbar badge while paused.
- **Transparent Adaptive In-App Brand Mark (`Lektor.app`, Browser HUD & Popup, `/app` PWA, Website):** Replaced the boxed dark tile inside UI headers with a crisp transparent fountain-pen nib + `#38BDF8 → #34D399` underline (adaptive Light/Dark ink), while keeping the solid Editorial Ink squircle icon for OS/browser toolbars and stores.
- **Expanded 6-Card Website Killer-Feature Showcase (`site/index.html`, `scripts/generate-store-assets.py`):** Added studio-grade renders for 1-click Local AI Auto-Detect + Per-Action Routing (DeepL) and the native macOS HUD + `Why` bullets.

### Changed
- **Strict Unified Editorial Ink & Teal Theme Parity Across All 4 Surfaces:** Restored calm neutral toolbar hovers (`Pin`, `?`, `Settings ⚙`) with Crimson Red reserved for `Quit ⏻`/`Close ✕` and Emerald/Coral flash strictly for Save/Done outcomes; replaced floating teal links (`Detect Local`) with our declared neutral-glass Secondary button; unified the Browser Extension HUD bar (`[🌐 Auto | EN | DE]` + `[💡]` utility row, Rewrite pen SVG, `💡 Why` card) 1:1 with `Lektor.app` and `/app` PWA; codified strict theme rules in `AGENTS.md`.

### Fixed
- **Mixed-Language `Auto` Detection & Quoted-Title Guard (`background.js`, `prompts.py`, `HarperOutputParser.swift`, `GatewayClient.swift`):** Strips quoted titles before scoring English vs. German markers so English drafts containing quoted German event titles or umlaut names (`"BAKEA-Präsenztreffen…"`, `München`) stay in English on Rewrite and translate cleanly to German on Translate (`Auto`), while preserving quoted titles in their original language.
- **Long-Paragraph Browser Word Diffs (`clients/browser/background.js`):** Prefix/suffix token trimming + `250,000`-cell LCS cap eliminates full-block red/green diffs on 120–300+ word paragraphs.
- **Browser Popup `runtime.lastError` & Privacy Hardening (`popup.js`, `manifest.json`, `manifest.firefox.json`):** Guarded every `chrome.runtime` / `chrome.storage` callback against mid-scan popup close errors, and removed unused `web_accessible_resources` (`icons/*`) so websites cannot probe extension installation.

## [0.6.2] - 2026-12-14

### Added
- **1-Click Local AI Auto-Discovery (`LektorCore/LocalAIDiscovery.swift`, `SettingsView.swift`, `clients/browser/background.js`, `popup.html`, `popup.js`):** Strictly loopback (`127.0.0.1`, `750 ms` timeout, zero LAN scanning, zero extra browser permissions) parallel scanner auto-detects locally running **Ollama (`:11434`)**, **LM Studio (`:1234`)**, and **Apple MLX / llama.cpp (`:8080`)**, filters out embedding models, ranks bilingual EN+DE models (`qwen2.5` / `gemma` / `mistral` / `llama3`), and populates an installed-model picker with zero copy-paste.
- **Per-Action AI Routing & Native DeepL Translate API (`Lektor.app`, Browser Extension, Gateway):** Collapsed-by-default **Per-Action Routing** in Settings (and `LEKTOR_FIX_PROVIDER` / `LEKTOR_REWRITE_PROVIDER` / `LEKTOR_TRANSLATE_PROVIDER` + `LEKTOR_DEEPL_API_KEY` on Gateway) lets power users split **Fix** (including `Offline Only`), **Rewrite**, and **Translate** across different engines — including native **DeepL API v2** (auto-detecting Free `:fx` vs Pro endpoints, German `prefer_more`/`prefer_less` `Sie`/`du` formality, `<keep>` Protected Terms preservation, macOS Keychain storage, and on-demand Browser `optional_host_permissions`).
- **4-Surface `Why` (`explain`) & Tactile Save Feedback Parity:** Added `Why` (`explain`) to Browser Extension & MCP (`lektor_rewrite`) with unified icon-only `[💡]` (off) → `[💡 Why]` (on) collapse across all 4 surfaces, hardened edit-verb trailing-bullet fallback in `splitExplanation` across Swift/Python/JS, added unified Editorial Teal hover tints on non-destructive toolbar icons, and added restrained emerald `✓ Saved` / coral `✕ Failed` Save feedback across `Lektor.app`, Browser Popup, and `/app` PWA.
- **Industry-Standard Open-Source Governance:** Added `.github/CODEOWNERS`, YAML Issue Forms (`blank_issues_enabled: false`), human-review PR template, `CODE_OF_CONDUCT.md`, and anti-spam `CONTRIBUTING.md` ("Issue First, PR Second").

### Changed
- **Refined Editorial Website (`site/index.html`):** Fixed inline script syntax (and added automated CI syntax check), added working Dark Mode toggle, interactive 3-pillar Custom Instruction playground, 4-screen lightbox gallery with `←`/`→`/`Esc` navigation, privacy comparison table, and decluttered editorial copy.

## [0.6.1] - 2026-12-14

### Added
- **1-Click SHA-256-Verified In-App Updater (`LektorCore/UpdateChecker.swift`, `AppState.swift`, `SettingsView.swift`):** Upgraded `Lektor.app`'s on-demand `Check for Updates` control from opening a browser tab to downloading `Lektor-macOS-Universal-v*.zip` + `SHA256SUMS.txt` directly from trusted GitHub Release URLs, verifying the exact **CryptoKit SHA-256 digest** (fail-closed on mismatch), extracting via `/usr/bin/ditto`, atomically replacing `Lektor.app`, and relaunching automatically (with Finder reveal fallback when not running from a writable `.app` bundle).
- **Public Browser Store Submission Kit (`clients/browser/STORE_LISTING.md`, `clients/browser/store-assets/`):** Scoped MV3 `host_permissions` to least-privilege built-in endpoints with on-demand `optional_host_permissions` for custom LAN/VPN servers, added Firefox `data_collection_permissions: { required: ["none"] }`, and generated exact 24-bit opaque PNG screenshots + promo tiles.

### Fixed
- **Zero-Warning Firefox AMO DOM Hardening (`clients/browser/content.js`, `popup.js`, `manifest.firefox.json`):** Replaced every `.innerHTML` assignment across the extension with pure DOM APIs (`document.createElement` / `createElementNS` / `textContent` / `replaceChildren`), aligned Firefox `strict_min_version` (`140.0` desktop / `142.0` Android), and added automated CI tests enforcing zero unsafe HTML sinks.
- **iOS Shortcuts `/v1/rewrite/plain` Binary/Image Clipboard Hardening (`gateway/src/lektor_gateway/api/routes_rewrite.py`):** Gracefully decodes UTF-8/UTF-16/CP1252 plain-text bodies and returns a clean `400` plain-text message instead of `500 UnicodeDecodeError` if the iPhone clipboard contains a screenshot or binary file.

## [0.6.0] - 2026-12-13

### Added
- **Embedded Offline `harper.js` WASM in Browser Extension (`clients/browser/background.js`, `scripts/fetch-harper-wasm.sh`):** Bundled Harper's slim WebAssembly engine (`v3.2.0`, Apache-2.0, SHA-256 verified) directly inside Chrome & Firefox MV3 extension packages for `~4 ms` warm offline English spelling & grammar checking even with zero Lektor Gateway running (auto-skips German drafts and respects Protected Terms).
- **Grammarly-Style Inline Underlines & 1-Click Hover Fix Card (`clients/browser/content.js`, `popup.html`, `popup.js`):** Added toggleable (`Inline underlines` Editorial Teal pill switch, instant live sync) zero-DOM-mutation Shadow DOM flat `2 px` rounded editorial bars (`#EF4444` spelling, `#F59E0B` grammar, `#0EA5E9` formatting) inside `<textarea>`, `<input>`, and `contenteditable` fields (Gmail, Slack, GitHub, Notion) with soft word-hover highlight and a 1-click floating quick-fix card right beneath each flagged word.
- **Strictly On-Demand In-App Update Checker (`LektorCore/UpdateChecker.swift`, `SettingsView.swift`):** Added a quiet `Check for Updates` control in `Lektor.app` Settings that queries GitHub Releases only when clicked (ephemeral zero-cookie session, validates trusted `github.com/Bostame/lektor/releases/` URLs, zero background pings, zero telemetry).

### Fixed
- **Surgical In-Place Range Replacement for Rich Web Editors (`clients/browser/content.js`):** Replaced full-body `selectAll` replacement on `contenteditable` editors (Gmail, Notion, Slack) with surgical DOM `Range` word replacement (`applyHintsInPlace`) across the inline hover card, corner badge `Fix (N)` / `Fix All`, and popover `Fix All`, eliminating extra blank lines, signature disturbance, and scroll jumps.

## [0.5.0] - 2026-12-13

### Added
- **Protected Terms / Personal Glossary (`Lektor.app`, Browser Extension, `/app` PWA, Gateway & MCP):** Keep up to 50 brand names, technical terms, or acronyms (e.g. `Ollama`, `WireGuard`, `Proxmox`) untouched by local spell/grammar checkers and AI prompts across every surface.
- **Per-App, Per-Site & Mobile Tone Memory with Visible Chips & Reset:**
  - `Lektor.app`: remembers preferred tone (`Sie`/`du`), language, and Rewrite style strictly per app bundle ID, displaying removable chips (`Mail · Formal ×`) + 1-click `Reset` inside Settings.
  - Browser Extension: remembers tone strictly per hostname (never full URLs/paths), with an Editorial Teal pill switch, removable site chips (`mail.google.com · Formal ×`), and `Reset`.
  - `/app` Mobile PWA: recalls last tone, language, and Rewrite style across reloads with live summary (`Saved: EN · Formal`) and `Reset`.
- **1-Line Custom Instruction ("Ask Lektor") with Unified Inline `Run` Button:** Optional instruction bar tightly paired (`6 px` gap) under the 6-style Rewrite strip across `Lektor.app`, Browser Extension, and `/app` PWA with identical `×` clear + Editorial Teal `Run` button (`Enter` to run).
- **Portable EN + DE OWASP LLM01 Prompt-Injection Guard:** Fail-closed sanitizer across Gateway Python, macOS Swift, and Browser JS stripping invisible zero-width/bidi characters and blocking English & German override, prompt-exfiltration, persona-hijack, template-spoofing, encoding, and output-hijack payloads — paired with faithfulness and context-preserving list rules + empty-bullet post-cleanup.
- **GitHub Sponsorship Support:** Added `.github/FUNDING.yml` and an understated *"Open source, free forever"* sponsorship section on the website and `README.md`.

### Changed
- **Unified Settings Rhythm & Phone App Save Flow (`Lektor.app`, Browser Extension, `/app` PWA):** Standardized `12 px` card padding, `10 px` section rhythm, `4 px` label-to-input spacing, Editorial Teal pill switches, unified top-right `checkmark.circle` (`Done`) save behavior on `/app` (auto-validating edited API keys and flushing Protected Terms while hiding redundant `Save & Connect` once connected), and `Cache-Control: no-cache, must-revalidate` on `/app`.

## [0.4.5] - 2026-12-13

### Changed
- **Clean Focus When `AI Fix` Output Is Active (`Lektor.app`, `/app` PWA):** Automatically hides the local `Instant Hints` bar while `AI Fix` is streaming or displaying `Suggested Changes` (matching the Browser Extension 1:1); dismissing `Suggested Changes` (`✕`) or editing text restores `Instant Hints` immediately.
- **Tighter Browser Popup Footer (`clients/browser/popup.html`):** Replaced verbose footer copy with a concise single-line shortcut hint aligned opposite quiet bottom-right `v0.4.5`.
- **Sequenced Phases 5–8 Roadmap (`ROADMAP.md`):** Documented upcoming milestones covering Homelab CT + LanguageTool, Per-App/Site Register Memory, Protected Glossary, Custom Instructions, Embedded `harper.js` WASM, Store Publishing, and Native Windows/Linux Tray App.

### Fixed
- **Browser Extension Settings Popup Crash (`clients/browser/popup.html`, `clients/browser/popup.js`):** Restored `<div id="providerWrap">` (`AI Provider` selector for Gateway mode) inside the Defaults card and added defensive DOM & `chrome.runtime.lastError` guards, eliminating `TypeError: Cannot read properties of null (reading 'classList')`.

## [0.4.4] - 2026-12-13

### Added
- **Screen-Adaptive HUD Sizing (`Lektor.app`, Browser Extension, `/app` PWA):** `Lektor.app` now automatically adapts its panel width, editor height, and result box headroom to whichever display you open or drag it onto (`552 pt` on compact 13"–14" laptops · `588 pt` on standard displays · `640 pt` on large 27"–32" external monitors, safely clamped within `visibleFrame.width - 32`); Browser Extension uses matching responsive width (`430–540 px`) and `/app` PWA scales smoothly (`clamp(560px, 46vw, 660px)`).

### Changed
- **High-Contrast Darker Frosted Glass (`LektorWindowSurface`, Browser Extension, `/app` PWA, Website):** Layered a `#16181C` (`82%`) dark-mode / `#F7F7F5` (`88%`) light-mode high-contrast backing scrim over macOS `.hudWindow` blur and deepened editor/result wells (`0.56–0.58`) alongside `rgba(20, 22, 26, 0.965)` across Browser Extension, `/app` PWA, and Website HUD so bright white webpages on high-brightness external monitors never bleed through or reduce text contrast.

## [0.4.3] - 2026-12-13

### Changed
- **Architectural Squircle Geometry & Unified Settings Craft Across All 4 Surfaces (`Lektor.app`, Browser Extension, `/app` PWA, Website):** Replaced generic `999px` / `Capsule` bubble pills with cohesive `7 pt` continuous squircles (`5 pt` inner active segments, `6 pt` status/meta tags, `8 pt` browser corner badge), redesigned Settings & Shortcuts into grouped dark-glass cards with full-width monochrome selectors (zero legacy Aqua blue controls), moved quiet bare `v0.4.3` to the dedicated bottom-right Settings footer across all 3 clients, and restored the understated monochrome top-bar close button.
- **Merged Setup Wizard into Unified `SettingsView` (`Lektor.app`):** Consolidated first-run onboarding and regular Settings into one view (`-203` lines of duplicate UI), adding a live **Shortcut Permission** row (`✓ Active` / `Enable`) directly inside Settings and fixing top-bar `✓` dismissal.
- **Zero-Disk In-Memory `stdin` Harper Streaming (`HarperBridge.swift`, `grammar_checker.py`):** Replaced `/tmp/lektor-harper-*.txt` temporary files with pure in-memory `harper-cli lint --format json --quiet` `stdin` piping + a `3.0s` subprocess timeout guard so user drafts never touch disk.
- **Cleaner Browser Extension Fix Badge (`clients/browser/content.js`):** Simplified the local Fix header tag to `Local + Harper` (removed redundant `· 0 AI tokens`).

### Fixed
- **Rock-Steady Top-Anchored Browser Popover (`clients/browser/content.js`):** Locked popover `(top, left)` on initial open with full downward headroom (`popoverAnchor`) and suppressed re-entrance animations on tab switches so switching **Fix ↔ Rewrite ↔ Translate** extends smoothly downward with zero jumping or flashing.
- **Fix-Only Instant Hints Scoping (`Lektor.app`, `/app` PWA):** Scoped `LocalChecker`, `HarperBridge`, `/v1/check`, and the `Instant Hints` bar strictly to the **`Fix`** tab (matching the Browser Extension 1:1), eliminating false English spelling hints on German text when switching to **Translate → EN** and keeping **Rewrite** / **Translate** clutter-free.
- **Full Codebase Dead-Code Cleanup (`AppState.swift`, `app.html`, `grammar_checker.py`, `test_api.py`):** Removed unused Swift properties, dead CSS rules, and unused test-double parameters (`ruff --select F,W,I,UP,B,SIM,ARG,ERA` clean).

## [0.4.2] - 2026-12-13

### Added
- **Browser Extension Hover Fix Preview (`clients/browser/content.js`):** Hovering over the floating corner `Fix (N)` pill (~170 ms hover-intent delay) opens a compact preview card above the pill listing each fix (`teh → The`, `␣␣ → ␣`, clickable to cherry-pick individual fixes) with **`Fix All (N)`** and **`Open Lektor`** actions.
- **Third-Party Licenses, Legal Disclaimers & Author Attribution (`THIRD_PARTY_LICENSES.md`, `LICENSE`, `README.md`, `gateway/pyproject.toml`):** Documented all MIT/BSD-3-Clause runtime dependencies, optional external tools (Harper Apache-2.0, LanguageTool LGPL-2.1, Ollama MIT), trademark disclaimers, and co-authorship (Md Bayazid Bostame & Antigravity).

### Changed
- **Refined `Lektor.app` Top Bar, Settings `Live AI`, & Writing-Only Utility Row (`PopoverContentView.swift`, `SettingsView.swift`, `Theme.swift`):** Kept the top-left brand lockup pure `[🖋 Lektor]` (matching Browser Extension, `/app` PWA, and Website 1:1), placed the interactive live engine chip (`● Ollama` / provider switcher) in the top-right before a crisp `1 pt` divider and tactile `26×26 pt` hover-responsive toolbar icons (`LektorToolbarIconButton`: Pin, Shortcuts, Settings, Quit), moved the niche **Live AI while typing** switch cleanly into Settings (off by default to prevent accidental cloud token burn), and left the utility row 100% focused on writing controls.
- **Single-Focal-Point CTA Flow, Dynamic Result Proportions & Tactile Polish (`Lektor.app`, `/app` PWA, Browser Extension):** Eliminated duplicate `Apply to <App>` buttons when `Suggested Changes` is visible (hiding the top draft Apply button and stepping the top AI button down to Secondary so the bottom `Apply to <App>` / `Copy Result` holds the single Primary Teal spotlight, plus a 1-click `✕` dismiss button on `Suggested Changes`); made the macOS result box dynamically compact (`54–156 pt`) with a `94 pt` editor; unified capsule `Diff | Clean` toggles across all clients; added tactile pointer hover states in `Theme.swift`; and fixed English `a/an` hint chips in `LektorCore` to display `a apple → an apple` instead of `a apple → an`.
- **Unified "Editorial Ink & Teal" Visual Language Across All 4 Surfaces (`Lektor.app`, Browser Extension, `/app` PWA, Website):** Replaced clashing neon blue/purple gradients with one cohesive **Editorial Teal (`#0D9488` / `#2DD4BF`)** brand system extracted directly from Lektor's fountain-pen icon (`#38BDF8 → #34D399`), added `Theme.swift` in `LektorMac`, switched the 3-pillar bar to a calm elevated segmented surface with Teal active icon (zero neon glow), enforced strict 1-primary-CTA-per-row hierarchy in `Lektor.app`, softened outer/inner borders to natural layered hairlines, and refined hint tags (`7 px` radius) and red/green diffs to calm editorial proofreader tones.
- **`/app` Mobile PWA 1:1 Alignment with `Lektor.app` & Dedicated Settings View (`gateway/src/lektor_gateway/web/app.html`):** Moved the **AI Provider** selector into Settings (persisted in `localStorage`, shown once connected) so the main utility row matches `Lektor.app` 1:1 (`[🌐 Auto | EN | DE]` + contextual `[👥 Auto | Formal | Casual]` on the left, compact `[💡]` / `[💡 Why]` toggle aligned on the right); opening Settings hides the main editor completely to show only the focused Gateway Bearer API Key view with live **`Connected` / `Not connected`** status, verified **`Save & Connect`**, and **`Disconnect`**.
- **Unified Inline `Auto | EN | DE` & `Auto | Formal | Casual` Pills + Diagonal Pencil Rewrite Icon (`Lektor.app`, `/app` PWA, Website):** Replaced the language and tone dropdown menus in `Lektor.app`, `/app` Mobile PWA, and the website HUD with the 1-click inline segmented pill groups from the Browser Extension, and unified the `Rewrite` tab icon across all 4 surfaces to the same clean diagonal pencil icon.

### Fixed
- **Single-Line Buttons Across All Interfaces (`clients/browser/content.js`, `PopoverContentView.swift`, `app.html`, `site/index.html`):** Prevented buttons (including **`AI Fix`** in the Browser Extension) from wrapping onto two lines (`white-space: nowrap; flex-shrink: 0` / SwiftUI `.lineLimit(1)` + `.fixedSize`), tightened the clean-state Fix row label, and capitalized sentence-initial offline spelling fixes (e.g. `teh` → `The`) in a single click.
- **Browser Extension Zero-Clutter Floating Corner Badge (`clients/browser/content.js`):** Only shows the corner pill while a text box is actively focused and has actionable fixes; after fixing (via corner **Fix (N)**, popover **Fix All**, or **Accept (Replace)**), briefly flashes a green `✓ Fixed` confirmation (~1.1 s) and fades away automatically; hides immediately when leaving the field (`focusout`), clicking outside, scrolling out of view, resizing, or switching tabs.

## [0.4.1] - 2026-12-12

### Added
- **Auto-Hide on Click-Away + Header Pin Toggle (`Lektor.app`):** Switching focus to another app now smoothly fades out the floating HUD (guarded while AI is actively streaming or during onboarding), with a 1-click **`📌` Pin** icon in the header bar when you want to keep Lektor floating side-by-side.
- **Direct Global Shortcuts for Rewrite & Translate (`macOS`):** Kept `⌥⌘L` as the instant Fix / toggle hotkey (pressing again while active closes the HUD) and added conflict-free **`⌃⌥R`** (capture & immediately Rewrite → Rephrase) and **`⌃⌥T`** (capture & immediately Translate EN ⇄ DE).
- **Native macOS Right-Click Services Menu (`NSServices`):** Right-click selected text in Mail, Notes, Safari, Pages, or Slack → *Services → Lektor: Fix / Rewrite / Translate (EN ⇄ DE)* for zero-shortcut mouse ergonomics.
- **Standardized Plain-Language Errors & "AI Required" Notice (`Lektor.app`, Browser, `/app` PWA):** Added `ErrorPresenter.swift` and unified `formatApiError` / `formatNetworkError` across all clients so offline/key/rate-limit errors are calm and actionable, plus an inline **AI Required** card with 1-click **Open Settings** when viewing Rewrite or Translate in Local-Only mode.

### Changed
- **Faster Adaptive Workflow (`~150–220 ms` shaved per trigger) & Smart Auto-Rerun:** Replaced hardcoded `140 ms` capture and `220 ms` paste sleeps in `GlobalHotkeyManager.swift` with adaptive 15 ms polling, skipped spawning `harper-cli` during direct Translate, added `keep_alive: "15m"` on local Ollama requests, and added smart coalesced auto-rerun (with stale-request cancellation) whenever switching `EN`/`DE`, `Formal`/`Casual`, or Rewrite/Translate options while text is loaded.
- **Codebase Cleanup & Modular SwiftUI Views:** Extracted `OnboardingView.swift`, `SettingsView.swift`, and `ShortcutGuideView.swift` out of `PopoverContentView.swift`, unified the Fountain Pen Nib brand icon across `Lektor.app` header and `/app` PWA, and cleaned up stale comments.

### Fixed
- **Unified Design & Monochromatic Vector Icon Set Across All Interfaces (`Lektor.app`, Browser Extension, `/app` PWA, Website):** Replaced all mixed emoji icons (`💡`, `⚙`, `🌐`, `👥`, `⚡`, `✓`, `✦`, `⇄`) in `/app` Mobile PWA, Browser Extension HUD, and Website HUD with one unified monochromatic vector icon set matching `Lektor.app`'s SF Symbols, and brought `/app` PWA to exact visual & auto-run parity with `Lektor.app`.
- **Browser Extension Spelling & Gmail Deep-Check Parity (`local_checker.js`, `background.js`, `content.js`):** Added `0 ms` offline EN/DE common spelling & contraction rules, normalized nested Gmail `contenteditable` child nodes to the outermost compose root (`resolveEditableRoot`), and enabled silent local-Gateway `/v1/check` Harper/LanguageTool enrichment even when the extension is in Direct Mode (30 s backoff if no local Gateway is running).
- **Browser Extension Full UX Parity with `Lektor.app` (`clients/browser/content.js`):** Defaulted `Alt+Shift+L` / corner-icon launch to local-first **`Fix`** (showing instant `0 ms` + Harper/LanguageTool hint chips, **`Fix All (N)`**, and an explicit **`AI Fix`** button with zero AI tokens spent by default); made switching to **`Rewrite`** auto-run **Rephrase** and switching to **`Translate`** (or `EN`/`DE`/`Formal`/`Casual`) auto-run translation immediately; added click-away popover dismissal and unified crisp SVG pillar icons matching `Lektor.app`.
- **Reliable Click-Away Auto-Hide & Modifier-Safe Selection Capture (`Lektor.app`):** Replaced `.nonactivatingPanel` with `NSWindowDelegate.windowDidResignKey` + a lightweight outside-click `NSEvent` monitor (removed when hidden) so clicking back into another app always fades Lektor out cleanly; added direct `AXSelectedText` capture (0–2 ms) plus isolated `CGEventSource(.privateState)` `⌘C` fallback so physically held `⌃`/`⌥` hotkey keys never corrupt selection capture into stale text.
- **English `Rewrite → Formal / Casual` Drifting into German on Local 7B Models:** Resolved editing language deterministically for `Auto` and omitted German `Sie`/`du` cues whenever the draft is English (`prompts.py`, `GatewayClient.swift`, `background.js`), so local Ollama never translates English text into German during Formal/Casual rewrites.
- **German → English `Auto` Translation on Local 7B Models:** Replaced the shared same-language editing 1-shot prompt during Translate with a dedicated bilingual `DE ⇄ EN` translation prompt + deterministic `looksLikelyGerman` direction resolver (`prompts.py`, `GatewayClient.swift`, `background.js`), fixing mixed German/English sentences (e.g., `"Hier ein aktualisierter Link zur Testing Plattform:"`) staying in German on local Ollama.
- **Blank `[ → ]` Whitespace Hint Pills (`Lektor.app` + `/app` PWA):** Mapped Harper's `Formatting`/`Spaces` rules to `.format` and rendered visible space/tab/newline glyphs (`␣␣ → ␣`, `↵`, `↹`) instead of invisible whitespace characters.

## [0.4.0] - 2026-12-11

### Added
- **Built-In Mobile & Cross-Platform Web App (PWA at `GET /app`):** Zero-dependency, zero-tracking Progressive Web App served directly from Lektor Gateway (`/app`, `/app/manifest.webmanifest`, `/app/icon.svg`) — works on **iPhone, iPad, Android, Linux, Windows, and Chromebooks** via *Add to Home Screen* with full 3-pillar `Fix` · `Rewrite` · `Translate`, `💡 Why` bullets, `Diff`/`Clean` toggle, live `/v1/check` offline grammar pills (`Fix All`), and local-only Bearer key storage.
- **Homebrew Cask (`Casks/lektor.rb`):** Install the Universal macOS app with `brew tap Bostame/lektor https://github.com/Bostame/lektor && brew install --cask lektor`.
- **Deeper Offline Grammar Engine (`Harper` EN + Gateway `POST /v1/check` LanguageTool EN & DE):**
  - **`Lektor.app`:** Replaced the stub `HarperBridge` with full structured `harper-cli lint --format json` integration (`HarperOutputParser` in `LektorCore`), mapping exact Unicode scalar spans to UTF-16 `NSRange`s, parsing `Replace`/`Remove`/`Insert` suggestions into 1-click auto-fixable hints (`Tab` / `⇧⌘F` / blue underlines), auto-skipping German prose so English rules never false-positive on German, and deduplicating overlaps cleanly in a non-blocking `180 ms` background pass.
  - **Gateway (`POST /v1/check`):** Added zero-PII `GrammarCheckService` supporting optional self-hosted **LanguageTool** (`LEKTOR_LANGUAGETOOL_URL`, full German + English grammar) and host **`harper-cli`** (`LEKTOR_ENABLE_HARPER=true`), emitting UTF-16 offsets for exact client highlighting.
  - **Browser Extension:** Automatically enriches the `0 ms` corner pill (`Fix (N)`) with debounced Gateway `/v1/check` deep grammar hints (Harper / LanguageTool) when connected to Lektor Gateway — zero extra network calls in Direct mode.
- **Native Anthropic Claude Direct Mode & Unified Brand Icons (`Lektor.app` + Browser Extension):** Added **Anthropic Claude** (`/v1/messages` with SSE streaming on macOS & `anthropic-dangerous-direct-browser-access` in Browser Direct Mode) alongside Ollama, Custom Server, Gemini, OpenAI, and Mistral; unified the Lektor brand icon (`icons/icon-48.png`) across the browser toolbar, popup, Shadow DOM HUD, and typing corner pill; and added clear HTTP 403 `OLLAMA_ORIGINS` guidance for local Ollama browser users.
- **Browser Extension 3-Pillar HUD & Auto-Injection Reliability:** Upgraded the in-page Shadow DOM popover to match `Lektor.app`'s 3-pillar `✓ Fix` · `✦ Rewrite` · `⇄ Translate` HUD (with shimmer loader, `Diff`/`Clean` toggle, inline Translate language & `Sie`/`du` pills, and human-readable errors), polished `popup.html`, and added on-demand `chrome.scripting` injection to eliminate `"Receiving end does not exist"` errors on already-open tabs.
- **Single Unified macOS Floating Window (`NSStatusItem` + `LektorFloatingPanel`):** Replaced the separate `MenuBarExtra(.window)` popover with one unified Raycast-style floating HUD panel toggled by either clicking the menu-bar icon (right-click for quick Settings/Quit) or pressing `⌥⌘L` — eliminating macOS popover clipping bugs and simplifying window architecture.
- **Anti-Conversation `<text>` Prompt Framing (All Providers):** Wrapped user input in `<text>...</text>` XML delimiters with explicit non-conversational editing rules across Gateway, `Lektor.app`, and Browser Direct Mode so local 4B–7B models (e.g., Ollama `qwen2.5:7b-instruct`) never answer questions or add chat preamble like `"Sure! How about this:"` when polishing question-form text.
- **3-Pillar Progressive macOS UI (`Fix` · `Rewrite` · `Translate`):** Simplified the top bar from 7 pills to 3 balanced pillars (`⌘1`–`⌘3`, tap `⌘2` again to cycle Rewrite styles) with full-surface `.contentShape` click targets, pixel-identical 24 pt capsule dropdowns across all tabs (including `Auto` Language & `Auto` Tone dropdowns in Translate), automatic `Formal` → German `Sie` and `Casual` → German `du` mapping, auto-sizing floating `NSPanel` (no bottom button clipping), and clean editorial presets (*Executive Polish*, *Quick Message*, *Brief & Direct*, *Academic Prose*) inside a quiet `🔖` menu.
- **macOS Bundle Code-Signing & Non-Nagging Accessibility Handling:** `bundle-app.sh` now code-signs `Lektor.app` (`--identifier dev.lektor.mac`, supporting `LEKTOR_SIGN_IDENTITY`) so macOS TCC properly persists Accessibility permission, prompts at most once per session, and offers a 1-click **Open Accessibility Settings** deep link.
- **Explicit `Translate (EN ⇄ DE)` Mode (Formality-Aware):** End-to-end support across Gateway (`mode=translate`), `Lektor.app` (`⇄ Translate` toggle + built-in presets), Browser Extension (Pre-AI Tone Strip + right-click menu), iOS Shortcuts, and MCP — respects German `Sie`/`du` register and works 100% offline with local Ollama / Homelab AI while keeping all 7 writing modes strictly same-language locked.
- **Client-Side Input Guardrails (`8,000`-Char AI Limit + `12,000`-Char Freeze Guard):** Live amber/red counter, friendly inline notice, and disabled AI trigger above `8,000` chars across `Lektor.app` and the Browser Extension (matching Gateway `413`), plus safe live-scan pause above `12,000` chars so massive pastes never lag.
- **De-Cluttered Premium macOS Secondary Bar:** Merged Language and German `Sie`/`du` Register into one compact `globe` menu (`Auto`, `EN`, `DE · Sie`, `DE · du`), added a live status dot to the Provider chip, and made `Explain` a quiet `💡` icon that expands gently to `Why` when active.
- **Fast-Failover Provider Routing (`LEKTOR_FALLBACK_PROVIDER` + `LEKTOR_LLM_CONNECT_TIMEOUT_SECONDS=2.0`):** Configure an always-on lightweight Lektor Gateway (e.g., Proxmox CT / Raspberry Pi) to prefer your homelab GPU AI and fail over in ≤ 2 s to a cloud provider (e.g., Gemini) when the GPU host is powered off — returning `fallback_from` for transparent UI badges while strictly respecting explicit per-request `provider` pins.
- **Direct Mode Live SSE Streaming (`Lektor.app`) & Word-Level LCS Diff (Browser Extension):** Local Ollama, Custom Servers, and Direct Cloud APIs now stream tokens live in `Lektor.app` and render word-by-word red/green diffs in the Browser Extension.
- **Universal macOS Binary (`arm64` + `x86_64`):** `bundle-app.sh`, `package-dmg.sh`, and `release.yml` now build a single Universal `.app` / `.dmg` supporting both Apple Silicon and Intel Macs.
- **Browser Extension CI Unit Tests (`clients/browser/local_checker.test.mjs`, `make browser-test`):** Automated zero-dependency Node.js tests for EN/DE local rules + Chrome/Firefox manifest JSON validation on every push.
- **Actionable Error Recovery & Fallback UI Polish (`Lektor.app` + Browser):** Translucent error banner with 1-click **Retry with <Provider>** and **Open Settings**, pulsing live streaming preview (cleanly hiding `---EXPLAIN---`), and warm amber `(fallback)` provider badge.
- **EN + DE Benchmark Suite & Verified Local Model Benchmarks (`scripts/benchmark.py`, `make benchmark`, `docs/LOCAL_MODELS.md`):** Measure rewrite latency and inspect EN/DE output across Lektor Gateway or `--direct` local OpenAI-compatible runtimes (verified `qwen2.5:7b-instruct` at `734 ms` warm median on 18 GB Apple Silicon).
- **1-Command iOS Shortcut Helper (`clients/ios-shortcuts/print-setup.sh`, `make ios-setup`):** Auto-detects host LAN IP (or accepts a WireGuard IP) and prints ready-to-paste `/v1/rewrite/plain` URLs and headers for Apple Shortcuts.
- **Browser Store Submission Kit (`clients/browser/STORE_LISTING.md`, `manifest.firefox.json`, `make browser-package-firefox`):** Ready-to-upload Chrome Web Store & Firefox AMO `.zip` packages, store listing copy, permission justifications, and privacy disclosures.

### Fixed
- **`Fix All` Now Fixes Overlapping Deep Grammar Hints (`Lektor.app`):** Upgraded `HarperOutputParser.mergeHints` and `StyleAndFormatChecker.deduplicateNonOverlapping` so auto-fixable **Harper** / **LanguageTool** hints replace overlapping non-fixable macOS `NSSpellChecker` advisories, and extracted `NSGrammarCorrections` directly in `LocalChecker.swift` so `Fix All` (`⇧⌘F`) applies every fixable hint in one click.
- **Tolerant `---EXPLAIN---` Delimiter Parsing (`Lektor.app` + Gateway):** Local 4B–7B models (such as `qwen2.5:7b-instruct`) occasionally insert a newline inside the explanation marker (`---\nEXPLAIN---`). Replaced exact string splitting with a whitespace-tolerant regex (`-{2,}\s*EXPLAIN(?:\s*-{2,}|:)`) in both `prompts.py` and `GatewayClient.swift` (plus streaming preview hiding in `PopoverContentView.swift`) so **Why** bullets always render cleanly in their dedicated card below Suggested Changes.

## [0.3.0] - 2026-12-11

### Added
- **Encrypted Apple Keychain Storage (`Lektor.app`):** Direct & Gateway API keys now live in macOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) with automatic migration & purge of legacy `UserDefaults` keys.
- **1-Click Style Presets (`Lektor.app`):** Built-in bilingual presets (*German Email (Sie)*, *German Chat (du)*, *Concise Update (EN)*, *Academic Paper*) plus save/delete custom combos.
- **Custom OpenAI-Compatible Endpoint (`custom`):** Point `Lektor.app` or Browser Extension directly at any self-hosted server (Ollama, LM Studio, Apple MLX, vLLM, LiteLLM, Open WebUI) without requiring Lektor Gateway.
- **Project Compass & Community Guides:** Added `ROADMAP.md`, `docs/LOCAL_MODELS.md`, `docs/HOMELAB_DEPLOYMENT.md`, and redesigned editorial website (`site/index.html`).

### Fixed
- Auto-clear stale **Suggested Changes** card in `Lektor.app` when capturing or typing new text (quietly archiving into RAM-only `← Prev` history).
- Keep Direct provider chips single-line (`Ollama`, `Custom API`).
- Show a quiet frosted-glass `✨` corner pill inside web text boxes (e.g., Gmail) for 1-click Pre-AI tone selection without shortcut conflicts.

## [0.2.1] - 2026-12-11

### Added
- **New `Rephrase` Mode (End-to-End):** Fresh, natural alternative wording across Gateway, `Lektor.app`, and Browser Extension.
- **Raycast / Spotlight-Grade macOS UI:** Native macOS frosted-glass vibrancy (`NSVisualEffectView` `.hudWindow`), gliding Tone Pill highlight (`matchedGeometryEffect`), flat translucent `Menu` chips replacing system blue pickers, animated `ShimmerLoadingBar`, smooth `Esc` fade-out, and automatic welcome panel on first launch / app reopen.
- **Browser Extension Polish:** Frosted-glass `backdrop-filter: blur(18px)` popover with spring entrance animation and reliable in-page `Alt+Shift+L` fallback.
- **Industry-Standard Governance & Automation:** Added `docs/APP_BLUEPRINT.md`, `docs/INFRASTRUCTURE_BLUEPRINT.md`, `SECURITY.md`, PR template, automated GitHub Pages deployment (`pages.yml`), automated tag-driven Release workflow (`release.yml`), and `SHA256SUMS.txt` release verification.

## [0.2.0] - 2026-12-11

### Added
- **1-Click Pre-AI Tone Pills & Academic Mode:** Pick `Fix`, `Clarity`, `Concise`, `Formal`, `Casual`, or `Academic` *before* spending any AI tokens in both `Lektor.app` and the Browser Extension (`Alt+Shift+L` Pre-AI Tone Strip).
- **Zero-Terminal Direct Mode & 2-Step In-App Onboarding:** Non-technical users can run **Local-Only (`0 ms`)** or connect directly to **Gemini, OpenAI, Mistral, or Local Ollama** without running Python, Docker, or Terminal — while keeping full **Lektor Gateway** support for Homelab, WireGuard, iOS, and MCP.
- **Personal Dictionary & Local Stats:** One-click `+` ignore word on spelling pills, `0 ms` word/char counter, and built-in `?` Keyboard Shortcut Guide (`⌥⌘L`, `Tab`, `⇧⌘F`, `⌘↩`, `⇧⌘↩`).
- **Optional `Explain` Learning Toggle & In-Memory Undo History:** Opt-in *"Why:"* bullets explaining grammar/style edits (zero extra tokens when off) + RAM-only last-5 rewrites (`← Prev`, zero disk retention).
- **Expanded `0 ms` EN + DE Grammar Rules & Optional Harper Bridge:** Native Duden/DIN 5008 German rules (`z. B.`, `d. h.`, `u. a.`, `ein bisschen`, `im Voraus`) and English rules (`could have`, `a lot`, `discuss`, `return`, `to`) with full unit tests + optional auto-detected `harper-cli` bridge.
- **Guided Installer & Drag-to-Applications `.dmg`:** Added `make setup`, `PRIVACY.md`, and `make macos-dmg`.

## [0.1.0] - 2026-12-11

### Added
- **Enterprise FastAPI Gateway (`gateway/`):**
  - Multi-provider AI routing (`homelab`, `gemini`, `openai`, `claude`, `mistral`) via `ProviderRegistry`.
  - Bilingual English (`en`) & German (`de`) prompt engine with strict same-language lock, *Neue deutsche Rechtschreibung*, and `Sie` vs. `du` formality controls.
  - Endpoints: `GET /`, `GET /healthz`, `GET /readyz`, `GET /v1/modes`, `GET /v1/providers`, `POST /v1/rewrite`, `POST /v1/rewrite/stream` (SSE), and `POST /v1/rewrite/plain` (zero-parsing iOS Shortcuts).
  - Decoupled Model Context Protocol (MCP) server over `POST /mcp` and `stdio`.
  - Privacy-by-design structured JSON logs (zero PII), constant-time Bearer auth, token-bucket rate limiting, RFC 7807 errors, startup connection warm-up, hardened non-root Docker image, and optional `--profile languagetool`.
  - Silent macOS `LaunchAgent` background service (`make gateway-service-install`).
- **Native macOS App (`clients/macos/` / `Lektor.app`):**
  - Lightweight SwiftUI + AppKit (`NSTextView`) menu-bar app with custom MIT-licensed app & template menu-bar icons.
  - Pure Swift `LektorCore` deterministic `0 ms` local grammar & formatting engine (indentation, whitespace, punctuation, repeated words, capitalization, English `a`/`an` agreement) + unit tests.
  - Keyboard-first UX (`⌥⌘L` global hotkey, `Tab` accept hint, `⇧⌘F` fix all local, `⌘↩` streaming AI Rewrite, `⇧⌘↩` apply directly back into the calling app).
- **Cross-Platform Browser Extension (`clients/browser/`):**
  - Zero-dependency Manifest V3 extension (Chrome, Brave, Edge, Arc, Firefox).
  - Background service worker security boundary (web pages never see `LEKTOR_API_KEY`).
  - `0 ms` local grammar/formatting corner pill (`Fix (N) · ✨`) + Shadow-DOM inline diff popover with in-place replacement.
- **iOS / iPadOS Shortcuts (`clients/ios-shortcuts/`):**
  - Hassle-free 3-action Apple Shortcut guide over WireGuard On-Demand + connectivity test script.
- **Open-Source Governance & Onboarding:**
  - `make setup` guided interactive installer with upfront privacy disclosure (`PRIVACY.md`).
  - `AGENTS.md` Context Record, `docs/adr/ADR-001`–`ADR-006`, `CONTRIBUTING.md`, `site/index.html`, and GitHub Actions CI (Node 24).
