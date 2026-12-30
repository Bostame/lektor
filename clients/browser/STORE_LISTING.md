# Browser Store Submission Kit (Chrome Web Store, Firefox AMO & Microsoft Edge)

Complete, review-ready metadata, permission justifications, privacy declarations, AMO WASM reviewer notes, and visual asset checklist for publishing **`Lektor — Private AI Writing Assistant`** publicly so users install in 1 click with **Developer Mode OFF**.

---

## 1. Store Listing Copy

- **Extension Name:** `Lektor — Private AI Writing Assistant`
- **Short Summary (126 / 132 chars):**
  > Local-first grammar & inline underlines (0 ms + offline Harper WASM) plus on-demand AI Rewrite & EN⇄DE Translate with your AI.
- **Category:** Productivity *(Edge: Productivity / Communication)*
- **Languages:** English, German (`Deutsch`)
- **Homepage URL:** `https://bostame.github.io/lektor/`
- **Support URL:** `https://github.com/Bostame/lektor/issues`
- **Source Code URL:** `https://github.com/Bostame/lektor`
- **Privacy Policy URL:** `https://github.com/Bostame/lektor/blob/main/PRIVACY.md`

### Detailed Description (Paste into CWS / AMO / Edge)

> **Lektor** is a minimalistic, open-source (Apache 2.0), zero-telemetry alternative to bloated cloud grammar checkers — built for people who write across **11 languages** and want complete privacy.
>
> **Instant Offline Grammar & Inline Underlines (~4 ms, Zero Server Required)**
> - Embedded offline **Harper WebAssembly** engine + deterministic EN/DE rules catch spelling, grammar, subject-verb agreement, English `a`/`an`, repeated words, punctuation spacing, and German Duden spacing (`z. B.`, `d. h.`, `u. a.`) right inside your browser with **zero network calls** and **zero AI tokens**.
> - Clean **flat 2 px editorial underlines** (Crimson spelling, Amber grammar, Sky formatting) with zero host DOM mutation — hover any underlined word for a soft highlight and a **1-click inline fix card**, or toggle underlines off anytime in Settings.
> - Surgical in-place replacement preserves rich editors (Gmail, GitHub, Slack, Notion, LinkedIn), email signatures, and scroll position.
>
> **3-Pillar Progressive HUD (`Fix` · `Rewrite` · `Translate`)**
> Press `Alt+Shift+L` or right-click selected text to open Lektor's calm Shadow DOM HUD:
> - **Fix:** Instant offline fixes + optional AI grammar pass.
> - **Rewrite:** 6 styles (*Rephrase*, *Clarity*, *Concise*, *Formal*, *Casual*, *Academic*) plus a 1-line **Custom Instruction** bar (*"turn into 3 bullets"*, *"make it warmer"*) protected by fail-closed EN/DE OWASP LLM01 guards.
> - **Translate (`EN ⇄ DE`):** Explicit English ⇄ German translation with **Formal (`Sie`)** and **Casual (`du`)** control. Writing modes stay strictly same-language locked.
>
> **Personalization Without Surveillance**
> - **Protected Terms (Glossary):** Keep up to 50 brand names or technical terms (`Ollama`, `WireGuard`, `Proxmox`) untouched by local checkers and AI prompts.
> - **Per-Site Tone Memory:** Automatically recalls your preferred `Formal`/`Casual` tone and language per site (stores **hostname only** — never full URLs or browsing history) with removable chips and 1-click Reset.
>
> **Bring Your Own Model or Server — Zero Lock-In**
> - **100% Local AI:** Ollama, LM Studio, Apple MLX, or any custom OpenAI-compatible server
> - **Bring Your Own API Key:** Google Gemini, Anthropic Claude, OpenAI, Mistral
> - **Optional Self-Hosted Lektor Gateway:** Docker + WireGuard + self-hosted LanguageTool
>
> **Privacy & Security Guarantee**
> - Zero telemetry, zero analytics, zero ads, zero data retention.
> - Least-privilege permissions: all authenticated AI calls run inside the isolated Manifest V3 background worker so web pages never see your API key.
> - 100% open source (Apache 2.0): https://github.com/Bostame/lektor

---

## 2. Chrome Web Store — Single Purpose & Permission Justifications

### Single Purpose Description
> Provides local-first English & German spelling/grammar checking with inline underlines and user-triggered AI rewriting/translation inside web text fields using the user's own local model, server, or API key.

### Permission Justifications

| Permission | Reviewer Justification |
| --- | --- |
| `storage` | Stores the user's local preferences (`chrome.storage.local`): connection mode, local/custom server URL, user-provided API key, Protected Terms glossary, inline-underlines toggle, and hostname-only per-site tone preferences. Never synced to developer servers. |
| `contextMenus` | Adds the "Lektor" right-click submenu when the user highlights text so they can trigger Fix, Rephrase, Clarity, Concise, Formal, Casual, Academic, or Translate (`EN ⇄ DE`) on demand. |
| `activeTab` | Reads the user's explicitly selected text on the active tab when invoked via shortcut or context menu and applies accepted edits cleanly in place. |
| `scripting` | Injects `local_checker.js` and `content/*.js` on demand into tabs that were already open prior to extension install/update so users do not have to refresh tabs to invoke Lektor. |
| `content_scripts` (`<all_urls>`) | Required for a general-purpose browser writing assistant so offline `0 ms` checks, inline underlines, and the Shadow DOM HUD work inside editable text fields on any website (Gmail, GitHub, Slack, Notion, webmail, forums). |
| `host_permissions` (`localhost`, `127.0.0.1`, `generativelanguage.googleapis.com`, `api.anthropic.com`, `api.openai.com`, `api.mistral.ai`) | Least-privilege endpoints allowing the MV3 background service worker to send strictly user-triggered AI rewrite requests to the user's local Ollama/Gateway or chosen AI provider without exposing API keys to host pages. |
| `optional_host_permissions` (`https://*/*`, `http://*/*`) | Requested strictly on demand for a single specific origin when a user explicitly configures a custom self-hosted Gateway, DeepL API (`api-free.deepl.com` / `api.deepl.com`), or OpenAI-compatible LAN/VPN server URL in Settings and clicks Save. |
| `content_security_policy` (`'wasm-unsafe-eval'`) | Required exclusively to instantiate the bundled offline **Harper** WebAssembly grammar engine (`vendor/harper/harper_wasm_slim_bg.wasm`, Apache-2.0) inside the extension's background worker with zero remote code execution. |

### Remote Code Certification (Chrome Web Store)
- **Are you using remote code?** → **`No, I am not using remote code.`**
  - All JS and the offline Harper WASM binary are packaged directly inside the extension zip. Zero external scripts or `eval()` calls exist.

---

## 3. Privacy Practices Tab (Chrome Web Store, Firefox AMO & Edge)

- **Does the extension collect or transmit user data?**
  - **Developer data collection:** **None** (Zero telemetry, zero analytics, zero crash reporting, zero developer-operated servers).
  - **Firefox AMO `manifest.firefox.json`:** Explicitly declares `"data_collection_permissions": { "required": ["none"] }`.
  - **Chrome Web Store checkboxes:** Check **NONE** of the user-data collection boxes (or if asked about *Website content* solely for user-configured AI endpoints, clarify: *"Offline grammar runs 100% locally in WebAssembly. Selected text is sent ONLY when the user explicitly clicks an AI Rewrite/Translate action, directly to the user's own local Ollama server or personal API key endpoint — never to the extension developer."*).
  - **Certify all 3 disclosures:**
    - [x] I do not sell or transfer user data to third parties, outside of the approved use cases
    - [x] I do not use or transfer user data for purposes that are unrelated to the item's single purpose
    - [x] I do not use or transfer user data to determine creditworthiness or for lending purposes

---

## 4. Firefox AMO — Reviewer Notes for Bundled Harper WASM

Paste this into the **"Notes to Reviewer"** box on `addons.mozilla.org`:

> **Bundled WebAssembly Binary Verification (`vendor/harper/`):**
> - All Lektor source files (`background.js`, `background/*.js`, `shared/defaults.js`, `local_checker.js`, `content/*.js`, `popup.html`, `popup.js`, `popup/*.js`) are unminified, human-readable vanilla ES2022 JavaScript with zero build step.
> - The only third-party files are the upstream open-source **Harper** English grammar checker WebAssembly release (`harper.js` v3.2.0, Apache-2.0 License, official npm package `https://registry.npmjs.org/harper.js/-/harper.js-3.2.0.tgz`, upstream Rust source at `https://github.com/Automattic/harper`).
> - Reproducible fetch & SHA-256 verification script is included at `scripts/fetch-harper-wasm.sh` (expected SHA-256 of `harper_wasm_slim_bg.wasm`: `af3652cd616d5c1b7833c3cafb4879b613474f8efc0f4b548296e5b1bdd77ece`).
> - **How to test without any AI key or server:** Install the extension, focus any `<textarea>` or `contenteditable` box (e.g., an empty HTML textarea), and type `We uses recieve a apple and it dont work.` — offline Harper WASM highlights all 4 issues with inline underlines, hover quick-fix cards, and the corner `Fix (4)` pill with zero network requests.

---

## 5. Visual Assets (`clients/browser/store-assets/`)

Generated with exact opaque 24-bit PNG dimensions required by Chrome Web Store, Firefox AMO, and Microsoft Edge Add-ons:

| File | Dimensions | Purpose |
| --- | --- | --- |
| `clients/browser/icons/icon-128.png` | `128 × 128` | Store icon (CWS, AMO, Edge) |
| `clients/browser/store-assets/screenshots/01-inline-underlines.png` | `1280 × 800` | Screenshot 1 — Offline Harper WASM inline underlines + hover quick-fix card |
| `clients/browser/store-assets/screenshots/02-rewrite-hud.png` | `1280 × 800` | Screenshot 2 — 3-pillar Shadow DOM HUD (Rewrite + Custom Instruction + word diff) |
| `clients/browser/store-assets/screenshots/03-11-languages-mobile.png` | `1280 × 800` | Screenshot 3 — 11 configurable languages dropdown + iPhone `/app` & Quick-Fix Shortcut |
| `clients/browser/store-assets/screenshots/04-local-detect-deepl.png` | `1280 × 800` | Screenshot 4 — 1-click Local AI Auto-Detect + Per-Action Routing (Ollama + DeepL) |
| `clients/browser/store-assets/screenshots/05-openai-emclient-mcp.png` | `1280 × 800` | Screenshot 5 — eM Client / OpenAI-compatible `/v1` API & MCP Gateway |
| `clients/browser/store-assets/screenshots/06-macos-selection-onboarding.png` | `1280 × 800` | Screenshot 6 *(Firefox & Edge)* — macOS Selection Quick Button & 3-Step Onboarding |
| `clients/browser/store-assets/promos/promo-small-440x280.png` | `440 × 280` | Small Promo Tile (Chrome Web Store & Edge — Apache 2.0, 11 languages) |
| `clients/browser/store-assets/promos/promo-marquee-1400x560.png` | `1400 × 560` | Marquee Promo Tile (Chrome Web Store & Edge — Apache 2.0, 11 languages) |

---

## 6. Build & Upload Checklist

```bash
# 1. Fetch & SHA-256 verify offline Harper WASM (idempotent)
make browser-harper

# 2. Run unit tests & build both store-ready packages
make browser-test
make browser-package           # -> dist/lektor-browser-extension.zip (Chrome Web Store + Edge)
make browser-package-firefox   # -> dist/lektor-browser-extension-firefox.zip (Firefox AMO)
```

1. **Chrome Web Store** (one-time \$5 USD registration — unlimited free updates forever):
   - Go to https://chrome.google.com/webstore/devconsole → **Add new item** → upload `dist/lektor-browser-extension.zip`.
   - Paste Section 1 copy, upload `store-assets/*.png`, paste Section 2 permission justifications & Section 3 privacy answers → **Submit for review** (typically 24–72 hours).
2. **Firefox Add-ons (AMO)** (100% free forever):
   - Go to https://addons.mozilla.org/developers/ → **Submit a New Add-on** → **On this site** → upload `dist/lektor-browser-extension-firefox.zip`.
   - Paste Section 1 copy & Section 4 **Notes to Reviewer** → **Submit** (often approved in hours!).
3. **Microsoft Edge Add-ons** (100% free forever):
   - Go to https://partner.microsoft.com/dashboard/microsoftedge → upload the exact same `dist/lektor-browser-extension.zip` + screenshots!

---

## Automated Store Updates on Every Release (Free)

[`.github/workflows/release.yml`](../../.github/workflows/release.yml) automatically runs [`scripts/publish-browser-stores.py`](../../scripts/publish-browser-stores.py) (zero third-party dependencies) after every `v*` tag release. Each store is **independently opt-in** — add only the GitHub Repository Secrets (**Settings → Secrets and variables → Actions**) for the stores you want automated; unconfigured stores are skipped cleanly.

All three store publishing APIs are **100% free**:

| Store | Required GitHub Repository Secrets | Where to Generate |
| :--- | :--- | :--- |
| **Chrome Web Store** (API v2) | `CHROME_PUBLISHER_ID`, `CHROME_EXTENSION_ID`, `CHROME_CLIENT_ID`, `CHROME_CLIENT_SECRET`, `CHROME_REFRESH_TOKEN` | Chrome Developer Dashboard → Account (Publisher ID) + Google Cloud Console OAuth2 (`https://www.googleapis.com/auth/chromewebstore`) |
| **Firefox Add-ons** (AMO API v5) | `FIREFOX_ADDON_ID`, `FIREFOX_JWT_ISSUER`, `FIREFOX_JWT_SECRET` | `https://addons.mozilla.org/developers/addon/api/key/` (`FIREFOX_ADDON_ID` is `lektor@bostame.github.io` from `manifest.firefox.json`) |
| **Microsoft Edge Add-ons** (API v1.1) | `EDGE_PRODUCT_ID`, `EDGE_CLIENT_ID`, `EDGE_API_KEY` | Microsoft Partner Center → Edge Add-ons → Publish API → Create API credentials |
