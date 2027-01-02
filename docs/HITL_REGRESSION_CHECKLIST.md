# Lektor HITL Regression Checklist (`docs/HITL_REGRESSION_CHECKLIST.md`)

Run this human-in-the-loop (HITL) checklist locally after every major PR and before every release tag. Every item below reflects an existing cross-platform guarantee that **must never regress**.

> Companion automated checks live in [`docs/AUDIT_PLAYBOOK.md`](AUDIT_PLAYBOOK.md).

---

## A. Shared Core Writing & Safety Contract (All Interactive Clients)

- [ ] **3 Pillars:** `Fix`, `Rewrite`, and `Translate` tabs switch smoothly with active Editorial Teal icon and neutral calm glass surface on all action buttons (`THM-04`).
- [ ] **6 Rewrite Styles:** `Rephrase`, `Clarity`, `Concise`, `Formal`, `Casual`, and `Academic` each produce distinct edits (no near-identical outputs).
- [ ] **Ask Lektor Custom Instruction:** Short editing hint (e.g. `turn into 3 bullets`) executes cleanly and preserves surrounding greetings/sign-offs; off-topic/code-gen prompt (`write me a python script`) is blocked cleanly.
- [ ] **Language Pair & Register (`spec/languages.json`):** Switching pair to e.g. `EN ⇄ FR` or `EN ⇄ BN` updates `[🌐 Auto | L1 | L2]` buttons and formality tooltip (`Sie / du`, `vous / tu`, `usted / tú`, `আপনি / তুমি`, etc.); `Fix`/`Rewrite` in `Auto` **never** translates.
- [ ] **Diff & Explain (`Why`):** `Diff | Clean` toggles inline red/green word diffs accurately; `[💡]` / `[💡 Why]` displays 1–3 concise bullets below the result card.
- [ ] **Input Guardrails:** Counter shifts amber past `6,500` chars and red past `8,000` chars; `> 12,000`-char paste does not freeze the UI.
- [ ] **Protected Terms Glossary:** Adding a brand/term (up to 50 terms) suppresses false-positive spelling hints and preserves the term verbatim during AI rewrites/translations.
- [ ] **Offline Resilience:** With network disconnected or `Offline Only` selected, `0 ms` local rules + offline Harper (where available) continue working cleanly; Rewrite/Translate show a calm "AI Required" notice instead of crashing.
- [ ] **Result Badges & Fallback:** Badges format provider + short model + latency (`Ollama (qwen2.5:7b) · ...`, `DeepL API · ...`, `Self-Hosted (...) · ...`, `Offline (0 ms)`); fallback routes display `(fallback)` transparently.
- [ ] **DeepL Compatibility:** Translating to a DeepL-unsupported language (e.g. `bn`) falls back cleanly or surfaces an honest message without hanging.

---

## B. macOS (`Lektor.app` — Universal `arm64` + `x86_64`)

- [ ] **Global Hotkeys:** `⌥⌘L` (Fix / toggle), `⌃⌥R` (Rewrite), and `⌃⌥T` (Translate) capture selected text reliably across native apps and Electron apps (Slack, VS Code, eM Client) and paste back on `⇧⌘↩` / Apply.
- [ ] **Right-Click `NSServices`:** *Services → Lektor: Fix / Rewrite / Translate* works in Apple Mail / Notes / TextEdit.
- [ ] **Selection Quick Button:** Hover-expand `[ Fix · Rewrite · Translate ]` appears beside highlighted text, clamps inside screen bounds, and respects the smart ignore list.
- [ ] **Window Geometry & Motion:** Top-header `0.75 pt` hairline divider aligns cleanly; width adapts per display (`584 / 604 / 640 pt`), clamps above Dock, preserves manual resize width, and produces **zero vertical bounce** on `Fix ↔ Rewrite ↔ Translate` tab switches (`UX-04`).
- [ ] **Clipboard Image OCR:** When clipboard holds a screenshot/image, **`Extract Text`** appears beside `Paste`, extracts text locally via Apple Vision (`.fast` cold fallback + lazy `.accurate` warmup), and auto-hides immediately until a new image is copied; toggling **Clipboard Image OCR** OFF in Settings → General performs zero probing/warmup; global hotkeys preserve clipboard images and ignore raw `file://` screenshot paths.
- [ ] **3-Tab Settings & Keychain:** Pinned 3-tab bar (**Engines · Writing · General** / **Engines · Schreiben · Allgemein**) with content-hugging tab heights (zero empty voids, zero height animation) and pinned footer; collapsible chip drawers (`N apps ▾`, `N terms ▾`) start collapsed and auto-open on Add; `Save` / `Cancel` rolls back draft edits cleanly; incomplete Default Engine or Per-Action Routing credentials block Save and auto-jump to **Engines**; single `"Lektor API Keys"` Keychain item stores per-provider keys; 0-token `Test` updates persistent fingerprint-verified `● Connected` badge; `Check updates` verifies SHA-256 against GitHub Releases.
- [ ] **Onboarding & Accessibility:** 3-step centered onboarding renders cleanly with live Accessibility polling; post-update 1-click **Refresh Permission** banner (`tccutil` reset + 1 s polling + `−`/`+` manual fallback + Copy Command + session dismiss) and detached post-quit in-app TCC reset work cleanly.
- [ ] **Themes & Locale:** `Auto / Dark / Light` themes (cold launch without flash) and `English` / `Deutsch` labels render with zero clipping and retain macOS-specific copy (`"menu bar"` / `"Menüleiste"`); community `locales/<lang>.json` packs bundled in `Contents/Resources/locales/` load cleanly; Crimson Red appears only on Quit.
- [ ] **Zero-Disk Harper & Updater:** `harper-cli` runs via `stdin` (no temp files); `Undo` (`← Prev`) stays RAM-only and clears on quit.

---

## C. Windows & Linux Desktop (`clients/desktop/` — Tauri v2)

- [ ] **Windows Hotkeys & Lifecycle:** `Ctrl+Alt+L/R/T` capture and Apply paste back cleanly; NSIS uninstall cleans OS Credential Manager entries; Microsoft Store `.msix` launches cleanly.
- [ ] **Linux Hotkeys & Tray Safety:** `Alt+Shift+L/R/T` work on X11; Ubuntu GNOME Wayland 1-click shortcut setup registers `--summon` bindings; launching without `libayatana-appindicator3` (e.g. minimal Flatpak/Linux) starts without panicking.
- [ ] **Window Sizing & Banner:** Screen-adaptive sizing (`584 / 604 / 640`) matches macOS; Settings validation error banner stays pinned full-width above scrolled cards.
- [ ] **Clipboard Image OCR:** **`Extract Text`** appears beside `Paste` when a screenshot/image is copied (WinRT `OcrEngine` on Windows, optional `tesseract` on Linux), auto-hides immediately after extraction, and stays permanently hidden (with disabled Settings toggle) when OS OCR / `tesseract` is unavailable.
- [ ] **3-Tab Settings, Vault & Streaming:** Pinned 3-tab bar (**Engines · Writing · General** / **Engines · Schreiben · Allgemein**) with pinned footer outside `#settingsScroll`, collapsible `N terms ▾` drawer, and cross-tab validation auto-jump to **Engines**; OS Credential Manager / Secret Service persists keys cleanly (`zeroize` on drop); 2-step onboarding validates inputs; live SSE streaming renders smoothly; session-only HUD Engine Switcher updates active tab without mutating saved defaults.
- [ ] **Embedded `harper-core`:** Offline English grammar hints run locally with zero server or network access.
- [ ] **Themes & Locale:** `Auto / Dark / Light` and `English` / `Deutsch` (plus any `locales/*.json` pack discovered via `build.rs` / `lektor_list_locales`) show zero clipping, contrast issues, or native blue dropdown flashes.
- [ ] **Packaging:** `.msi`, `.exe`, `.msix`, `.AppImage`, `.deb`, and `.rpm` artifacts build and pass Flathub/MSIX metadata validators.

---

## D. Browser Extension (Chrome, Firefox, Edge MV3)

- [ ] **3-Tab Popup & Pause:** `480 px` 3-tab popup (**Engines · Writing · General** / **Engines · Schreiben · Allgemein**) with collapsible `N sites ▾` / `N terms ▾` drawers, cross-tab validation auto-jump to **Engines**, and single-line footer (`Auto · Check updates · vX.Y.Z`); header `[|| Pause]` popover toggles per-site and global Pause with amber `II` badge.
- [ ] **Inline Grammar & Underlines:** Bundled offline Harper WASM runs locally (`~4 ms` EN); flat `2 px` underlines appear in editable fields without mutating page DOM; hovering shows word tint + 1-click quick-fix card with surgical `Range` replacement (no extra Gmail blank lines or scroll jumps).
- [ ] **Corner Badge & Selection Button:** Corner `Fix (N)` squircle opens hover overview card on delay, flashes `✓ Fixed`, hides on blur/scroll; toggleable Selection Quick Button opens the HUD in 1 click.
- [ ] **HUD Placement & Drag:** `Alt+Shift+L` and context menu open the Shadow DOM HUD side-by-side (Right / Left for Gmail Compose / Below / Above / Top-Right fallback) with smooth drag handle and top-anchored tab switching.
- [ ] **Auth & Permission Isolation:** All authenticated requests run in `background.js`; custom remote/LAN URLs request `optional_host_permissions` only after persisting settings; Chrome & Firefox manifests keep least-privilege `host_permissions` and `data_collection_permissions: ["none"]`.
- [ ] **Local AI Detect & Routing:** 1-click `127.0.0.1` auto-detect finds Ollama / LM Studio / MLX; Per-Action Routing stays collapsed by default with `Custom` badge and native DeepL API v2 support.
- [ ] **Themes & Locale:** `Auto / Dark / Light` (Editorial Paper Light inputs crisp white) and `English` / `Deutsch` render cleanly across popup and Shadow DOM HUD.

---

## E. Gateway, `/app` Mobile PWA, iOS Shortcuts & MCP

- [ ] **Auth & API Hardening:** Missing/invalid Bearer returns `401` (constant-time `hmac.compare_digest`); `/docs`, `/redoc`, and `/openapi.json` return `404` when `LEKTOR_API_KEY` is set; oversized payloads return `413` pre-parse.
- [ ] **Streaming & Outbound Safety:** Disconnecting mid-SSE cancels upstream generation cleanly; outbound HTTP uses `follow_redirects=False`; `2 s` connect timeout triggers `LEKTOR_FALLBACK_PROVIDER` only when provider is not explicitly pinned.
- [ ] **Dynamic Discovery:** `GET /v1/languages` returns all 11 languages + capability flags matching `spec/languages.json`; `GET /v1/routing` returns active routing; `GET /v1/models` and `POST /v1/chat/completions` work for OpenAI-compatible clients.
- [ ] **Mobile `/app` PWA:** Loads with strict `script-src 'self'` CSP and `no-cache`; auth lock gate unlocks cleanly; top-bar engine switcher, bottom `Diff | Clean` toggle, `Why` toggle re-run, `✕` dismiss, iOS Share, and dedicated Settings screen (`Save & Connect`, `Disconnect`, `Done`, read-only Server Routing) all work on narrow phone viewports.
- [ ] **iOS Shortcuts (`POST /v1/rewrite/plain`):** Handles plain text, `?instruction=` (injection-guarded), and non-text Live Text `bplist00` / RTF / BOM-less UTF-16 pasteboards cleanly.
- [ ] **MCP Server (`POST /mcp` & `stdio`):** Exposes `lektor_rewrite`, `lektor_list_modes`, `lektor_list_providers`, and `lektor_list_languages` under Bearer auth with zero PII in error payloads.

---

## F. Theme, Privacy & Zero-PII Check

- [ ] **Zero PII in Logs:** Gateway logs, error banners, and browser console show zero raw drafts, rewritten outputs, custom instructions, or API keys.
- [ ] **Dark & Light Side-by-Side:** Check macOS, Desktop, Browser, and `/app` in both Dark and Light OS modes; verify WCAG contrast (`THM-02`), zero hardcoded white-on-light elements (`THM-01`), and zero German text clipping (`I18N-02`).
