# Browser Store Submission Kit (Chrome Web Store & Firefox AMO)

Ready-to-paste metadata, permission justifications, and privacy declarations for publishing **`lektor-browser-extension`** publicly so users install in 1 click with **Developer Mode OFF**.

---

## 1. Store Listing Copy

- **Name:** `Lektor — Private AI Writing Assistant`
- **Short Summary (≤ 132 chars):**
  > Local-first 0 ms grammar & formatting checks plus on-demand AI rewrites (EN & DE) using your own model, server, or API key.
- **Category:** Productivity
- **Homepage URL:** `https://bostame.github.io/lektor/`
- **Support / Source URL:** `https://github.com/Bostame/lektor/issues`
- **Privacy Policy URL:** `https://github.com/Bostame/lektor/blob/main/PRIVACY.md`

### Detailed Description
> Lektor is a minimalistic, open-source, zero-telemetry alternative to bloated cloud grammar checkers.
>
> **Instant 0 ms Local Checking (Zero API Calls)**
> Catches repeated words, double spaces (including HTML non-breaking spaces), punctuation spacing, sentence capitalization, English `a`/`an` & common phrasing slips (`discuss about`, `could of`, `alot`), and German Duden spacing (`z. B.`, `d. h.`, `u. a.`) completely offline in any web text field.
>
> **Pick Your Tone Before Spending Any Tokens**
> Click the quiet `✨` pill in any text box (or press `Alt+Shift+L` / Right-click → Lektor) to choose **Fix**, **Rephrase**, **Clarity**, **Concise**, **Formal**, **Casual**, or **Academic** — then review the inline red/green word diff and click **Accept (Replace)** in place.
>
> **Bring Your Own Model or Server — Zero Lock-In**
> - **Local Ollama / LM Studio / Apple MLX** right on your computer
> - **Any Custom OpenAI-Compatible Server** (vLLM, LiteLLM, Open WebUI, self-hosted)
> - **Direct API Key** (Google Gemini, OpenAI, Mistral)
> - **Optional Self-Hosted Lektor Gateway** (Docker + WireGuard + MCP)
>
> **Strict Privacy & Security**
> - Zero analytics, zero telemetry, zero data retention.
> - All authenticated requests run strictly inside the Manifest V3 background service worker so web pages never see your API key.
> - 100% MIT open source: https://github.com/Bostame/lektor

---

## 2. Permission Justifications (Required for Chrome Web Store Review)

| Permission | Reviewer Justification |
| --- | --- |
| `storage` | Stores the user's chosen connection mode, gateway/server URL, API key, default tone, language, and formality locally via `chrome.storage.local`. Never synced to third parties. |
| `contextMenus` | Adds the "Lektor" right-click submenu when the user highlights text so they can trigger Fix, Rephrase, Clarity, Concise, Formal, Casual, or Academic on demand. |
| `activeTab` | Reads the user's explicitly selected text on the active tab when invoked and replaces it in place when the user clicks "Accept (Replace)". |
| `scripting` | Injects Lektor's local checker & popover into already-open tabs on demand when invoked via right-click or `Alt+Shift+L` so users never have to refresh tabs after install or update. |
| `host_permissions` (`localhost`, `127.0.0.1`, `https://*/*`) | Required so the background service worker can send user-initiated rewrite requests to the user's configured local Ollama/Lektor Gateway or HTTPS AI provider without exposing API keys to host web pages. |
| `optional_host_permissions` (`http://*/*`) | Optional permission only requested if a user configures a custom LAN or private VPN HTTP server (e.g., WireGuard homelab IP). |

---

## 3. Privacy Practices Tab (Chrome Web Store / Firefox AMO)
- **Data collected by developer:** **None** (Zero telemetry, zero analytics, zero logging).
- **Data transmission disclosure:** User text is transmitted *only* when the user explicitly clicks an AI Rewrite action, sent directly to the AI server or API endpoint configured by the user.
- **Data sold or used for advertising/creditworthiness:** **No**.

---

## 4. Packaging Commands
```bash
# Chrome / Brave / Edge / Arc package (Chrome Web Store)
make browser-package
# -> dist/lektor-browser-extension.zip

# Firefox Add-ons (AMO — 100% free signing!)
make browser-package-firefox
# -> dist/lektor-browser-extension-firefox.zip
```
