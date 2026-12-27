# Lektor — Application Blueprint (`APP_BLUEPRINT.md`)

This document defines the product design system, client architecture, interaction patterns, and quality bar for all **Lektor** user-facing applications.

---

## 1. Product Philosophy
1. **Minimalistic & Quiet:** Zero clutter, zero upsells, zero dark patterns. Every pixel serves writing clarity.
2. **Local-First (`0 ms`):** Spelling, indentation, punctuation spacing, repeated words, capitalization, and EN/DE deterministic grammar rules run offline in `< 10 ms` with zero network calls.
3. **On-Demand AI (Token-Conscious):** Users choose their intent across 3 primary pillars (**Fix**, **Rewrite** [6 styles: *Rephrase*, *Clarity*, *Concise*, *Formal*, *Casual*, *Academic*], or **Translate** [*EN ⇄ DE*]) *before* spending any AI tokens. `Why` (`Explain`) mode is opt-in and parsed cleanly into its dedicated card below Suggested Changes.
4. **Zero Data Retention:** Local checks never leave the device; in-memory undo history (last 5 rewrites) lives strictly in RAM and vanishes on quit; no analytics or telemetry ever.
5. **Cross-Platform Keyboard-First & Mouse-Friendly Ergonomics (Unified Base Standard):**
   - **Unified Modifier Rule:** macOS `⌘` ⇄ Windows/Linux `Ctrl` · macOS `⌥` ⇄ Windows/Linux `Alt` · macOS `⌃⌥` ⇄ Windows/Linux `Ctrl+Alt`.
   - **Global Hotkeys (adaptive ~30–45 ms capture / ~60–90 ms paste — works in *every* desktop app including Electron apps like eM Client, Slack, VS Code, Notion, Teams):**
     - **Open / Fix:** `⌥⌘L` (macOS) · `Ctrl+Alt+L` (Windows / Linux) · `Alt+Shift+L` (Browser)
     - **Rewrite (uses last selected style, defaults to Rephrase):** `⌃⌥R` (macOS) · `Ctrl+Alt+R` (Windows / Linux)
     - **Translate (`EN ⇄ DE`):** `⌃⌥T` (macOS) · `Ctrl+Alt+T` (Windows / Linux)
   - **Native Right-Click Menu (`NSServices` on macOS):** *Services → Lektor: Fix / Rewrite / Translate (EN ⇄ DE)* in native Cocoa apps (Apple Mail, Notes, Safari, Pages, TextEdit).
   - **In-App Shortcuts:** `⌘1–3` / `Ctrl+1–3` pillars · `Tab` / `⇧⌘F` (`Ctrl+Shift+F`) local fixes · `⌘↩` / `Ctrl+Enter` AI · `⇧⌘↩` / `Ctrl+Shift+Enter` apply back · `⌘E` / `Ctrl+E` Why · `Esc` dismiss.

---

## 2. Visual Design System (Native macOS & Browser Parity)

| Element | Standard |
| --- | --- |
| **Window Surface** | Borderless 14 pt high-contrast frosted-glass HUD (`LektorWindowSurface`: native macOS `.hudWindow` blur + `#16181C` 82% dark / `#F7F7F5` 88% light scrim so bright white pages on external displays never wash out text) with bounded screen-adaptive sizing per active monitor (`552 pt` compact laptop · `588 pt` standard · `640 pt` large external display, dynamic editor/result headroom, `NSStatusItem` anchor, draggable, `Esc` to dismiss); matching `rgba(20, 22, 26, 0.965)` frosted glass in Browser Extension with responsive width (`430–540 px`) and top-anchored session positioning (locks `(top, left)` on open and expands smoothly downward on tab switch without jumping). |
| **Primary Bar (3 Pillars)** | Calm, native elevated segmented bar (`Fix` · `Rewrite` · `Translate`, `@Namespace` + `matchedGeometryEffect`, full-pill `.contentShape` click hit targets, spring `response: 0.26, dampingFraction: 0.85`): elevated graphite/paper active tab + crisp **Editorial Teal (`#2DD4BF` dark / `#0F766E` light)** active icon (zero neon glow) with progressive Rewrite sub-strip (`Rephrase` · `Clarity` · `Concise` · `Formal` · `Casual` · `Academic`) tightly paired (`6 px` gap) with a 1-line **Custom Instruction** bar ("Ask Lektor", OWASP LLM01 injection-filtered `<instruction>` scope lock that preserves surrounding greetings/intros/sign-offs while formatting the body, Enter to run) across `Lektor.app`, Browser Extension, and `/app` PWA. |
| **Personalization & Glossary (Privacy-First)** | **Protected Terms (Glossary)** (up to 50 sanitized brand/tech terms) preserved verbatim by local checkers and AI prompts across all clients & MCP; **Per-App Register Memory** on macOS (keyed by bundle ID, visible removable chips like `Mail · Formal ×` + `Reset`), **Per-Site Register Memory** in Browser Extension (keyed by hostname — never full URLs — with Teal switch, visible removable site chips `mail.google.com · Formal ×`, and `Reset`), and **Remember last tone & language** in `/app` Mobile PWA (with live summary + `Reset`). |
| **Utility Row** | 1-click inline architectural segmented controls (`7 pt` continuous squircles, `5 pt` inner active segments, `24–26 pt` height — zero generic `999px` bubble pills) dedicated strictly to writing controls across **all 4 surfaces** (`Lektor.app`, Browser Extension, `/app` PWA, Website): dynamic `[🌐 Auto \| L1 \| L2]` Language (configured via single-row `[ Primary ⌄ ] ⇄ [ Secondary ⌄ ]` Language Pair in Settings across 10 curated languages: EN, DE, FR, ES, IT, NL, PT, PL, SV, TR; default EN ⇄ DE), contextual `[👥 Auto \| Formal \| Casual]` Translate Tone (`DE` *Sie/du*, `FR` *vous/tu*, `ES` *usted/tú*, etc.), quiet `🔖` Saved Styles (`Lektor.app`), and compact `[💡]` / `[💡 Why]` Explain toggle aligned on the right edge. Top-left brand lockup is pure `[🖋 Lektor]` across all 4 surfaces; live multi-engine switcher pill (`Self-Hosted (<model>)` / `Ollama (<model>)` / `DeepL API`) sits cleanly in the top-right toolbar. |
| **Unified Editorial Ink & Teal System** | Derived directly from Lektor's fountain-pen icon (`#38BDF8 → #34D399` underline) and shared 1:1 across `Lektor.app` (`Theme.swift`), Browser Extension (`content.js`, `popup.html`), `/app` PWA (`app.html`), and Website (`site/index.html`): **Primary Editorial Teal (`#0D9488`, `#0F9F93` hover)** with crisp white text + top specular hairline — strictly **one Primary CTA focal point on screen** (when no AI result is shown, `AI Fix`/`Rephrase`/`Translate` is Primary Teal; once `Suggested Changes` appears, the duplicate top `Apply` button hides, the top AI button steps down to Secondary, and the bottom `Apply to <App>` / `Copy Result` holds the single Primary Teal spotlight, with a 1-click `✕` dismiss button on the result header); **Secondary Neutral Glass** (`8 pt` radius, `0.12` hairline border, tactile hover feedback); **Destructive Soft Coral (`#F87171`)**; content-aware dynamic result card height (no empty black voids on short sentences); crisp `7 pt` architectural `Diff \| Clean` segmented toggles (`5 pt` inner segments) and `6 pt` status/meta tags (`Local + Harper`, `ollama • 673 ms`); natural editorial proofreader hint tags (`7 pt` radius: `a apple → an apple`, coral `#F87171` spelling, ochre `#FBBF24` grammar, sky `#38BDF8` format → emerald `#34D399` suggestion) and low-glare editorial diffs (`#FCA5A5` / `#6EE7B7` dark, `#B91C1C` / `#047857` light). |
| **Browser Corner Badge, Inline Underlines & Selection Button** | Zero-clutter floating `8 pt` squircle badge appears **only** while an editable field is focused and has actionable fixes, paired with toggleable zero-DOM-mutation Grammarly-style flat `2 px` rounded Shadow DOM underlines (`#EF4444` spelling, `#F59E0B` grammar, `#0EA5E9` format) with soft hover word tint + 1-click inline quick-fix card right beneath each flagged word, plus an optional toggleable `26×26 px` **Selection Quick Button** pen icon beside highlighted text (≥ 4 chars) to open the HUD in 1 click; hovering the badge (~170 ms intent delay) opens a compact fix-overview card listing each clickable fix (`teh → The`, `␣␣ → ␣`) with **`Fix All (N)`** and **`Open Lektor`**; applying fixes flashes a brief green `✓ Fixed` (~1.1 s) and fades away; hides immediately on `focusout`, click-away, scroll out of view, or tab switch. |
| **Unified Grouped Settings (`Lektor.app`, `/app` PWA, Browser Popup)** | Every client uses the exact same grouped card Settings aesthetic (`10 pt` continuous rounded cards with `0.04` layered fill + `0.08` hairline border, uppercase muted section kickers `CONNECTION` / `AI ENGINE` / `DEFAULTS`, custom full-width dark-glass monochrome selectors with zero legacy Aqua blue dropdowns, unified provider labels `Default` / `Offline Only` / `Local Ollama` / `Gemini` / `Claude` / `OpenAI` / `Mistral` / `Custom` / `DeepL API`, dynamic per-provider API key + inline 0-token `Test` rows inside `Per-Action Routing`, explicit `Save` / `Cancel` draft rollback on macOS + `Save Settings` on Browser so unsaved edits never leak, right-aligned Teal toggles, and quiet bare **`vX.Y.Z`** muted text in the bottom footer — plus a strictly on-demand `Check for Updates` control in `Lektor.app`). On `/app` PWA, tapping `⚙` hides the main editor completely to show Gateway Connection (`● Connected`, verified **`Save & Connect`**, **`Disconnect`**), active read-only **Server Per-Action Routing** (`GET /v1/routing`), and optional **AI Provider** once connected. |
| **Diff Highlighting** | Semantic red strikethrough (deletions) + crisp spacing + emerald green bold (insertions); instant **Diff / Clean** segmented toggle. |
| **Loading & Streaming** | Sleek animated shimmer bar + live token-by-token SSE streaming in both Direct Mode (Ollama / Cloud) and Gateway Mode (cleanly hiding `---EXPLAIN---`). |
| **Error Recovery & Status** | Standardized plain-language error presenter (`ErrorPresenter` / `formatApiError`) across macOS, Browser, and `/app` PWA; calm inline **AI Required** notice card when viewing Rewrite/Translate in Local-Only mode or without an API key; transparent provider/fallback pill (`gemini (fallback) • 640 ms`); 1-click **Retry with <Provider>** and **Open Settings**. |
| **Performance & Warm Cache** | Adaptive pasteboard/activation polling (zero hardcoded 140–220 ms sleeps), Harper skipped during direct Translate, and `keep_alive: "15m"` on local Ollama requests to prevent model cold reloads. |
| **Brand & UI Icon Parity** | Unified **Lektor Fountain Pen Nib + Editorial Underline** logo AND a single unified monochromatic vector icon set (`checkmark.circle` Fix, `diagonal pencil` Rewrite, `arrow.left.arrow.right` Translate, `globe` Language, `person.2` Tone, `lightbulb` Why, `gearshape` Settings, `bolt` Instant Hints — zero mixed emoji icons) across `Lektor.app`, Browser Extension, `/app` Mobile PWA, and Website HUD. |
| **Dismissal** | Smooth `NSAnimationContext` fade-in (`0.18s`) and fade-out (`0.14s`) on `Esc` or click-away (`applicationDidResignActive` + global/local mouse-down click-outside monitors, guarded while streaming/onboarding), plus a header `📌` **Pin** toggle to keep Lektor floating on top when comparing side-by-side. |

---

## 3. Writing Modes Contract

| Mode ID | Pill Label | Purpose | Temperature |
| --- | --- | --- | --- |
| `fix_grammar` | **Fix** | Minimal spelling, grammar & punctuation fixes preserving voice | `0.10` |
| `rephrase` | **Rephrase** | Fresh, natural alternative wording with identical meaning | `0.45` |
| `improve_clarity` | **Clarity** | Smooth out awkward structure and improve readability | `0.25` |
| `concise` | **Concise** | Trim filler and wordiness while keeping all key facts | `0.25` |
| `professional` | **Formal** | Polished workplace register (German: `Sie`) | `0.30` |
| `casual` | **Casual** | Warm, conversational chat register (German: `du`) | `0.30` |
| `academic` | **Academic** | Objective, scholarly tone for papers & theses | `0.20` |
| `translate` | **⇄ Translate** | Explicit EN ⇄ DE translation respecting `Sie`/`du` register (never triggers on writing modes) | `0.20` |

### Input Length Guardrails (All Clients & Gateway)
- **AI Limit (`8,000` chars ≈ ~1,200 words):** Live counter shifts amber above `6,500` chars and red above `8,000` chars with a friendly inline guide; Gateway enforces `LEKTOR_MAX_INPUT_CHARS` (`413 Input Too Long`).
- **Local Scan Freeze Guard (`12,000` chars):** Live keystroke regex scanning pauses cleanly on massive pastes so the editor never lags.

---

## 4. Client Matrix & Architecture Parity

| Client | Local `0 ms` Engine | AI Connection Modes | Distribution |
| --- | --- | --- | --- |
| **macOS (`Lektor.app`)** | `LektorCore` + `NSSpellChecker` + live `harper-cli` (EN) + Gateway LanguageTool (EN+DE) | Offline / Direct AI (Ollama, Custom, Gemini, Claude, OpenAI, Mistral — SSE) / DeepL / Lektor Gateway (SSE) | Code-signed Universal (`arm64` + `x86_64`) `.dmg`, `.zip` & Homebrew Cask |
| **Windows & Linux (`clients/desktop/`)** | `lektor-core` (`#![forbid(unsafe_code)]`) + **embedded `harper-core`** (EN) + Gateway LanguageTool (EN+DE) | Offline / Direct AI (Ollama, Custom, Gemini, Claude, OpenAI, Mistral — SSE) / DeepL / Lektor Gateway (SSE), OS Credential Vault + `zeroize` | Native Windows `.msi` / `.exe`, Linux `.AppImage` / `.deb` / `.rpm` & Flathub (`io.github.bostame.lektor`) |
| **Browser (MV3)** | `local_checker.js` + bundled offline **Harper WASM** (`~4 ms` EN) + optional Gateway `/v1/check` (LanguageTool) | Direct AI (Ollama, Custom, Gemini, Claude, OpenAI, Mistral) / DeepL / Lektor Gateway (via `background.js`, least-privilege `host_permissions` + on-demand `optional_host_permissions`, pure DOM zero-`.innerHTML`) | Automated 3-store publish: Chrome Web Store / Firefox AMO / Microsoft Edge Add-ons |
| **Mobile & Web (`/app` PWA)** | Gateway `/v1/check` (Harper / LanguageTool) + device spellcheck | Lektor Gateway (`POST /v1/rewrite` & `/v1/check`) | Built-in zero-dependency PWA (iOS, Android, Linux, Windows) |
| **iOS / iPadOS Shortcuts** | Native iOS keyboard spellcheck | Lektor Gateway (`POST /v1/rewrite/plain`, incl. guarded `?instruction=`) | 1-click zero-secret Apple-signed `Lektor.shortcut` (9 modes, Import Questions, scrollable preview before copy, Share Sheet / Back Tap / Action Button) + auditable `build_shortcut.py` |
| **AI Agents / IDEs** | N/A | Lektor Gateway (`POST /mcp` & `stdio`: `lektor_rewrite`, `lektor_list_modes`, `lektor_list_providers`, `lektor_list_languages`) | Built-in JSON-RPC 2.0 MCP Server |
| **Interface Localization (`i18n`)** | Built-in `Auto (System) / English / Deutsch` across `Lektor.app` (`L10n.swift`), Browser Extension (`_locales/` + runtime switcher), and Phone `/app` PWA | Shared source-of-truth templates in `locales/en.json` & `locales/de.json` | Zero external dependencies, community-extensible |
