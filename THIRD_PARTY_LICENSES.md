# Licenses, Third-Party Notices & Legal Disclaimers

## 1. Project License
**Lektor** is original open-source software licensed under the **MIT License** (see [`LICENSE`](LICENSE)).

- **Copyright Holder:** Md Bayazid Bostame and Lektor Contributors
- **Creator & Maintainer:** Md Bayazid Bostame
- **Coding Partner:** Antigravity (Google DeepMind AI Assistant)

---

## 2. Direct Runtime Dependencies (100% MIT-Compatible)

### macOS Client (`clients/macos/`)
- **Zero third-party packages.** Built exclusively against Apple macOS system frameworks (`Foundation`, `AppKit`, `SwiftUI`, `Carbon`, `Security`).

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

| External Tool | License | Integration Method |
| --- | --- | --- |
| **Harper (`harper-cli`)** | Apache-2.0 License | Optional external CLI subprocess invoked when installed by the user |
| **LanguageTool** | LGPL-2.1 License | Optional user-hosted HTTP server (`LEKTOR_LANGUAGETOOL_URL`); never linked or redistributed |
| **Ollama** | MIT License | Optional user-hosted HTTP server (`localhost:11434` or LAN/WireGuard) |

---

## 4. Trademark & Affiliation Notice
Lektor is an independent open-source project and is **not affiliated with, endorsed by, or sponsored by** Apple, Google, Anthropic, OpenAI, Mistral AI, Grammarly, Ollama, Harper, LanguageTool, Mozilla, or any other third-party company or service mentioned in documentation. All product names, logos, and trademarks are the property of their respective owners.

## 5. Warranty & User Responsibility
As stated in the MIT License, Lektor is provided **"AS IS"**, without warranty of any kind. Users are responsible for complying with the terms of service, privacy policies, and applicable laws for any third-party AI API or self-hosted model they choose to connect.
