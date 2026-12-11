# Lektor Roadmap & Project Compass

This document is the single source of truth for where **Lektor** stands today and what comes next. Updated alongside every milestone so contributors and users never lose sight of the direction.

---

## Completed Milestones

### v0.1.0 — Core Foundation
- [x] Enterprise FastAPI Gateway (`REST`, `plain-text`, `MCP` `/mcp` & `stdio`)
- [x] Multi-provider routing (`homelab`, `gemini`, `openai`, `claude`, `mistral`)
- [x] Bilingual English & German prompts (same-language lock + German `Sie`/`du`)
- [x] Native macOS menu-bar app (`Lektor.app`) + `0 ms` `LektorCore` engine + unit tests
- [x] Manifest V3 cross-platform Browser Extension (background-isolated auth + Shadow DOM)
- [x] iOS / iPadOS 3-action Apple Shortcut guide + hardened non-root Docker + Node 24 CI

### v0.2.0 – v0.2.1 — Daily Polish, Zero-Terminal UX & Governance
- [x] 7 Pre-AI Tone Pills (`Fix`, `Rephrase`, `Clarity`, `Concise`, `Formal`, `Casual`, `Academic`)
- [x] Zero-Terminal Direct Mode & 2-step in-app onboarding (no Python/Docker required)
- [x] Optional `Explain` learning toggle + RAM-only undo history (`← Prev`)
- [x] Expanded `0 ms` EN + DE grammar rules + Personal Dictionary + optional Harper bridge
- [x] Raycast/Spotlight-grade frosted-glass macOS UI, gliding pills, flat `Menu` chips & `⌥⌘L` / `⇧⌘↩`
- [x] Formal `APP_BLUEPRINT.md`, `INFRASTRUCTURE_BLUEPRINT.md`, `PRIVACY.md`, `SECURITY.md`
- [x] Automated tag-driven Releases (`v0.2.1` `.dmg` + `SHA256SUMS.txt`) & live GitHub Pages website

---

## Current Phase — v0.3.0 (Community Flexibility & Polish)
- [x] **Bring-Your-Own Custom Endpoint (`custom`):** Point `Lektor.app` or Browser Extension directly at *any* OpenAI-compatible server (Ollama, LM Studio, Apple MLX, vLLM, LiteLLM, Open WebUI, OpenRouter, or your own server) — Homelab Gateway is 100% optional.
- [x] **Community-First Editorial Website & Deployment Guides:** Clear paths for Offline (`0 ms`), Laptop Local AI, Any Custom Server, or Optional Self-Hosted Gateway.
- [x] **macOS Keychain Storage:** Migrated Direct & Gateway API keys from `UserDefaults` to encrypted Apple Keychain (`KeychainStore.swift`, automatic legacy purge).
- [x] **Style Presets:** Built-in bilingual 1-click presets (*German Email (Sie)*, *German Chat (du)*, *Concise Update (EN)*, *Academic Paper*) + save/remove custom combos.
- [x] **Cross-Provider Benchmark Suite (`scripts/benchmark.py` / `make benchmark`):** Reproducible EN + DE latency & output benchmark supporting both Lektor Gateway and `--direct` local Ollama / LM Studio / Apple MLX endpoints.
- [x] **1-Command iOS Shortcut Helper (`make ios-setup`):** Prints ready-to-paste LAN / WireGuard `/v1/rewrite/plain` URLs and headers for 3-action Apple Shortcuts.
- [x] **Live Test with Laptop Local AI:** Benchmarked `qwen2.5:7b-instruct` locally on 18 GB Apple Silicon (`734 ms` warm median direct / `1,144 ms` via Gateway — matching or beating Cloud APIs 100% offline).
- [x] **Optional Automatic Provider Fallback (`LEKTOR_FALLBACK_PROVIDER`):** Always-on lightweight homelab CT tries local GPU AI first and automatically falls back to a Cloud API when the GPU host is powered off (never triggers on explicitly pinned local requests).

---

## Upcoming — v0.4.0+ (Ecosystem & Distribution)
- [ ] **Browser Store Publishing (Listing Kit & Firefox MV3 Package Ready):** Upload `dist/lektor-browser-extension-firefox.zip` to Firefox AMO (free) and `dist/lektor-browser-extension.zip` to Chrome Web Store using `clients/browser/STORE_LISTING.md` (eliminates Developer Mode requirement).
- [ ] **macOS Code Signing & Notarization / Homebrew Cask:** `brew install --cask lektor`.
- [ ] **Cross-Platform Desktop Clients:** Community-contributed lightweight Windows & Linux tray clients sharing the same Gateway / Direct API contract.
- [ ] **Deeper Offline Grammar:** Seamless one-click Harper integration (EN) and optional self-hosted LanguageTool integration (DE + 30 languages).
