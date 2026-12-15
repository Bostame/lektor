# Lektor macOS Menu Bar App (`Lektor.app`)

A lightweight, native **Universal (`arm64` + `x86_64`)** SwiftUI + AppKit borderless HUD client for **Lektor** with zero external Swift dependencies.

## Features
- **Local-First Instant Checking (`0 ms`, zero API calls):**
  - Pure Swift `LektorCore` engine (`StyleAndFormatChecker`) catching spelling, Duden spacing (`z. B.`, `d. h.`, `im Voraus`), stray indentation, double spaces, punctuation spacing, repeated words, sentence capitalization, and English `a`/`an` agreement.
  - Optional zero-disk `stdin` **Harper (`harper-cli`)** integration for deeper offline English grammar (`brew install harper`) + optional Gateway LanguageTool (`EN + DE`).
  - Color-coded clickable **Instant Hints** pills (`Tab` / `⇧⌘F` Fix All) + up to 50 **Protected Terms** (never flagged or altered).
- **3-Pillar Progressive HUD (`Fix` · `Rewrite` · `Translate`):**
  - 6 Rewrite styles (`Rephrase`, `Clarity`, `Concise`, `Formal`, `Casual`, `Academic`) + OWASP-guarded 1-line **Custom Instruction** ("Ask Lektor").
  - Explicit **EN ⇄ DE Translation** with German Formal (`Sie`) / Casual (`du`) register control and same-language lock on writing modes.
  - Opt-in **`Why`** explanations, word-level **Diff / Clean** view, RAM-only undo history (`← Prev`), and per-app tone memory.
- **Zero-Terminal Direct AI, Auto-Detect & Per-Action Routing:**
  - Works **Offline (`0 ms`)**, **Direct AI** (1-click loopback **Detect Local** for Ollama / LM Studio / Apple MLX, Custom Server, Gemini, Claude, OpenAI, Mistral), or via **Lektor Gateway** with live SSE streaming.
  - Split **Fix**, **Rewrite**, and **Translate** across different engines (including native **DeepL API v2**).
  - Single-item encrypted macOS Keychain storage (`"Lektor API Keys"`) + 1-click **CryptoKit SHA-256** verified updates.
- **Global Shortcuts & Services:**
  - `⌥⌘L` Fix / toggle · `⌃⌥R` 1-step Rewrite (last style) · `⌃⌥T` 1-step Translate · `⇧⌘↩` Apply back · Right-Click → **Services → Lektor**.

## Test, Build & Package
```bash
# From repo root:
make macos-test     # Run 28+ LektorCore Swift unit tests
make macos-build    # Release build
make macos-bundle   # Package Universal dist/Lektor.app
make macos-dmg      # Package drag-to-Applications .dmg installer
```
