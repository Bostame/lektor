# Lektor Privacy & Data-Flow Statement

**Lektor is built on a strict Privacy-by-Design model.**

## 1. Zero Telemetry & Zero User-Text Logging
- Lektor **never** collects analytics, usage telemetry, crash dumps, or user input.
- The Lektor Gateway logs only operational metadata (`request_id`, `mode`, `language`, `provider`, `model`, `input_chars`, `output_chars`, `latency_ms`, HTTP status). **Raw text and rewritten text are never written to logs.**
- Configuration secrets live exclusively in your local `.env` file (`chmod 600`, gitignored) for the gateway, in **Apple's encrypted macOS Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) inside `Lektor.app`, or in the isolated Manifest V3 background worker for the browser extension.

## 2. Two-Layer Data Flow

| Action | Where Your Text Goes |
| --- | --- |
| **Instant Local Checks (`0 ms`) & Embedded Browser Harper WASM** — spelling, indentation, spacing, punctuation, repeated words, `a`/`an`, offline English grammar | **Stays 100% on your device.** Zero network calls. |
| **On-Demand Update Check (`Check for Updates` in `Lektor.app` Settings)** | Fetches `api.github.com/repos/Bostame/lektor/releases/latest` **only when you explicitly click it** (ephemeral session, zero cookies, zero background pings, zero user data). |
| **AI Rewrite (`✨ AI Rewrite` / `⌘↩` / `Alt+Shift+L`)** | Sent **only when you trigger it**, strictly to the **AI provider you configured**: |
| ↳ `homelab` (Ollama / vLLM / llama.cpp) | **100% local / private** (LAN or your own WireGuard VPN). Never leaves your hardware. |
| ↳ `gemini` / `openai` / `claude` / `mistral` | Sent directly from your Lektor Gateway to that provider's API so the model can generate the rewrite, subject to that provider's API terms & privacy policy. |

## 3. Permissions Explained
- **macOS Accessibility (Optional):** Used *only* when you press **`⌥⌘L`** (to copy your highlighted selection and restore your clipboard) and when you click **`Apply`** / press **`⇧⌘↩`** (to paste the result back). Lektor never monitors keystrokes in the background.
- **Browser Extension Permissions:** All authenticated gateway requests run inside the Manifest V3 background service worker so host web pages never see your `LEKTOR_API_KEY`.
