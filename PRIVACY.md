# Lektor Privacy & Data-Flow Statement

**Lektor is built on a strict Privacy-by-Design model.**

## 1. Zero Telemetry & Zero User-Text Logging
- Lektor **never** collects analytics, usage telemetry, crash dumps, or user input.
- The Lektor Gateway logs only operational metadata (`request_id`, `mode`, `language`, `provider`, `model`, `input_chars`, `output_chars`, `latency_ms`, HTTP status). **Raw text and rewritten text are never written to logs.**
- Configuration secrets live exclusively in your local `.env` file (`chmod 600`, gitignored) for the gateway, in **Apple's encrypted macOS Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) inside `Lektor.app`, in **Windows Credential Manager** / **Linux Secret Service** (with `zeroize` memory scrubbing and automatic Windows uninstall cleanup) inside `clients/desktop/`, or in the isolated Manifest V3 background worker for the browser extension.

## 2. Two-Layer Data Flow

| Action | Where Your Text Goes |
| --- | --- |
| **Instant Local Checks (`0 ms`), Embedded Desktop `harper-core` & Browser Harper WASM** — spelling, indentation, spacing, punctuation, repeated words, `a`/`an`, offline English grammar | **Stays 100% on your device.** Zero network calls. |
| **On-Demand Update Check (`Check for Updates` in macOS / Windows / Linux / Browser Settings)** | Fetches `api.github.com/repos/Bostame/lektor/releases/latest` **only when you explicitly click it** (ephemeral session, zero cookies, zero background pings, zero user data). Microsoft Store installs update automatically via Microsoft Store. |
| **AI Rewrite & Translate (`✨ AI Rewrite` / `⌘↩` / `Ctrl+Enter` / `Alt+Shift+L`)** | Sent **only when you trigger it**, strictly to the **AI provider you configured**: |
| ↳ `self-hosted` / local (Ollama, LM Studio, Apple MLX, vLLM, llama.cpp) | **100% local / private** (`127.0.0.1` loopback, LAN, or your own HTTPS/WireGuard server). Never leaves your hardware. |
| ↳ `gemini` / `openai` / `claude` / `mistral` | Sent directly to that provider's HTTPS API using your own API key, subject to that provider's API terms & privacy policy. |
| ↳ `deepl` (Optional Per-Action Translate via DeepL API v2) | Sent directly to `api-free.deepl.com` or `api.deepl.com` **only** when you explicitly assign Translate to DeepL and provide your own DeepL key, subject to DeepL's API terms & privacy policy. |
| **Local Personalization (Glossary, Per-App / Per-Site Tone & Pause List)** | Stored strictly locally on your device (hostname only for browser sites — never full URLs, paths, or page content). |

## 3. Permissions Explained
- **macOS Accessibility (Optional):** Used *only* when you press **`⌥⌘L`**, **`⌃⌥R`**, or **`⌃⌥T`** (to copy your highlighted selection and restore your clipboard) and when you click **`Apply`** / press **`⇧⌘↩`** (to paste the result back). Lektor never monitors keystrokes in the background.
- **Windows & Linux Desktop (incl. Microsoft Store `runFullTrust`):** Used solely for native desktop capabilities — global shortcuts (`Ctrl+Alt+L/R/T` on Windows, `Alt+Shift+L/R/T` on Linux), system tray icon, reading/pasting selected text only when you press a hotkey or click `Apply`, storing user-supplied API keys securely in Windows Credential Manager / Linux Secret Service (`org.freedesktop.secrets`), and optional `127.0.0.1` localhost discovery of local AI servers (Ollama / LM Studio). Lektor never logs keystrokes or sends telemetry.
- **Browser Extension Permissions:** All authenticated gateway requests run inside the Manifest V3 background service worker so host web pages never see your `LEKTOR_API_KEY` or cloud API keys.
