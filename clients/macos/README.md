# Lektor macOS Menu Bar App (`LektorMac`)

A lightweight, native SwiftUI + AppKit macOS menu-bar client for **Lektor** (zero external Swift dependencies).

## Features
- **Local-First Instant Checking (`0 ms`, zero API calls):**
  - Native `NSTextView` red spelling underlines, green grammar underlines, and right-click suggestions.
  - Pure Swift `LektorCore` rule engine (`StyleAndFormatChecker`) catching stray indentation, trailing whitespace, double spaces, punctuation spacing, repeated words, sentence capitalization, and English `a`/`an` agreement.
  - Color-coded clickable **Instant Hints** pills (spelling / grammar / format) + one-click **`Fix All (N)`**.
- **On-Demand AI Rephrasing (`✨ AI Rewrite` / `⌘↩`):**
  - Modes: Fix Grammar, Improve Clarity, Make Concise, Professional, Casual.
  - Bilingual: Auto / English / Deutsch + German Formal (`Sie`) / Informal (`du`).
  - Live Provider Switcher (`homelab`, `gemini`, `openai`, `claude`, `mistral`).
  - Optional **Live AI** toggle (`450 ms` pause debounce) + Diff / Clean view toggle.

## Test, Build & Run
```bash
# From repo root:
make macos-test
make macos-build
make macos-run
```
