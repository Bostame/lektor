# Licenses, Third-Party Notices & Legal Disclaimers

## 1. Project License
**Lektor** is original open-source software licensed under the **Apache License, Version 2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

- **Copyright Holder:** Md Bayazid Bostame and Lektor Contributors
- **Creator & Maintainer:** Md Bayazid Bostame
- **Coding Partner:** Antigravity (Google DeepMind AI Assistant)

---

## 2. Direct Runtime Dependencies (100% Apache-2.0 Compatible)

### macOS Client (`clients/macos/`)
- **Zero third-party packages.** Built exclusively against Apple macOS system frameworks (`Foundation`, `AppKit`, `SwiftUI`, `Carbon`, `Security`, `CryptoKit`).

### Windows & Linux Desktop Client (`clients/desktop/`)
- **Frontend UI:** Pure vanilla HTML, CSS, and ES2022 JavaScript (`zero node_modules`, strict `script-src 'self'` CSP, zero unsafe DOM sinks).
- **Direct Rust Dependencies (`#![forbid(unsafe_code)]`, 100% Apache-2.0 / MIT compatible):**

| Crate | License | Role |
| --- | --- | --- |
| `tauri` / `tauri-plugin-clipboard-manager` / `tauri-plugin-global-shortcut` / `tauri-plugin-single-instance` | Apache-2.0 OR MIT | Native desktop window, tray, clipboard, global shortcuts & single-instance lock |
| `harper-core` (`v3.2`) | Apache-2.0 | Embedded offline English grammar engine (`0–4 ms`) |
| `reqwest` + `rustls` | Apache-2.0 OR MIT | TLS-hardened HTTP/SSE client using OS native root certificates |
| `keyring` | Apache-2.0 OR MIT | OS Credential Vault integration (Windows Credential Manager / Linux Secret Service) |
| `zeroize` | Apache-2.0 OR MIT | Deterministic RAM scrubbing for API key material |
| `enigo` | MIT | 1-step selection capture & apply paste (Win32 `SendInput` / pure-Rust `x11rb`) |
| `tokio` / `futures-util` / `serde` / `serde_json` / `sha2` | MIT OR Apache-2.0 | Async runtime, serialization, and SHA-256 verification |

### Browser Extension (`clients/browser/`), Mobile Web App (`/app` PWA), & Website (`site/`)
- **Core UI & rules:** Pure vanilla HTML, CSS, ES2022 JavaScript, and original SVG/PNG brand assets created specifically for Lektor.
- **Packaged Browser Release Zips (Optional Offline Grammar):** Include `harper.js` (`v3.2.0` slim WebAssembly binary + glue, **Apache-2.0 License**, fetched & SHA-256 verified via `scripts/fetch-harper-wasm.sh` with its original Apache-2.0 `LICENSE` file preserved inside `vendor/harper/LICENSE`).

### Python Gateway (`gateway/`)
| Package | License | Role |
| --- | --- | --- |
| `fastapi` | MIT License | HTTP / SSE / MCP web framework |
| `uvicorn` | BSD-3-Clause License | ASGI server |
| `httpx` | BSD-3-Clause License | Async HTTP client |
| `pydantic` | MIT License | Schema validation |
| `pydantic-settings` | MIT License | Environment configuration |

*Development & test tooling (not bundled in production runtime):* `pytest` (MIT), `pytest-asyncio` (Apache-2.0), `ruff` (MIT), `hatchling` (MIT).

---

## 3. Optional External Tools (Not Bundled or Linked)
Lektor can optionally communicate with the following independent tools if you choose to install or host them separately. None of these tools are bundled, linked, or redistributed with Lektor:

| External Tool / Service | License / Terms | Integration Method |
| --- | --- | --- |
| **Harper (`harper-cli`)** | Apache-2.0 License | Optional external CLI subprocess invoked when installed by the user |
| **LanguageTool** | LGPL-2.1 License | Optional user-hosted HTTP server (`LEKTOR_LANGUAGETOOL_URL`); never linked or redistributed |
| **Ollama / LM Studio / Apple MLX** | MIT / Vendor Terms | Optional user-hosted local OpenAI-compatible HTTP server (`127.0.0.1` or private network) |
| **DeepL API v2** | DeepL API Terms | Optional user-configured HTTPS API (`api-free.deepl.com` / `api.deepl.com`) using the user's own API key |

---

## 4. Trademark & Affiliation Notice
Lektor is an independent open-source project and is **not affiliated with, endorsed by, or sponsored by** Apple, Google, Anthropic, OpenAI, Mistral AI, DeepL, Grammarly, Ollama, LM Studio, Harper, LanguageTool, Mozilla, Microsoft, Proxmox, WireGuard, Homebrew, GitHub, or any other third-party company or service mentioned in documentation. All product names, logos, and trademarks are the property of their respective owners and are used strictly for descriptive compatibility and interoperability reference.

## 5. Warranty, AI Output & User Responsibility
As stated in the Apache License 2.0, Lektor is provided **"AS IS"**, without warranty of any kind. AI-generated rewrites, grammar edits, and translations may occasionally contain inaccuracies; users are solely responsible for reviewing output before sending or publishing it and for complying with the terms of service, privacy policies, and applicable laws (including GDPR) for any third-party AI API or self-hosted model they choose to connect.
