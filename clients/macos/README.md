# Lektor macOS Menu Bar App (`LektorMac`)

A lightweight, native SwiftUI macOS menu-bar client for **Lektor** (zero external Swift dependencies, compiles in seconds).

## Features
- Lives quietly in your macOS menu bar (`pencil.and.outline` icon).
- **Mode picker:** Fix Grammar, Improve Clarity, Make Concise, Professional, Casual.
- **Language & Formality:** Auto / English / Deutsch + Auto / Formal (`Sie`) / Informal (`du`).
- **Live Provider Switcher:** Choose between `homelab`, `gemini`, `openai`, `claude`, or `mistral` directly from the gateway's `/v1/providers` list.
- **Inline Word-Level Diff:** Deletions shown in red strikethrough, insertions in green bold, with one-click **Copy Result** or **Rewrite Clipboard**.

## Build & Run
```bash
# From repo root:
make macos-build
make macos-run
```

## Pairing with Local Inline Hints
For instant (<10ms) red-underline hints as you type in Mail, Slack, Notes, and browsers on macOS, install [Harper](https://writewithharper.com/) alongside `LektorMac`.
