# Changelog

All notable changes to **Lektor** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
