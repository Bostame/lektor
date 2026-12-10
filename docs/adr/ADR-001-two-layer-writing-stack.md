# ADR-001: Local-First Two-Layer Writing Stack

- **Status:** Accepted (Updated 2026-12-10)
- **Date:** 2026-12-10

## Context
Grammarly combines two very different capabilities: instant keystroke-level checking (spelling, punctuation, indentation, basic grammar) and semantic sentence/paragraph rewriting. Running an LLM on every keystroke introduces latency, burns API/GPU quota, and wastes homelab electricity.

## Decision
Separate Lektor into two strictly decoupled layers:
1. **Layer 1 — Instant Local Checking (`< 10 ms`, offline, zero API calls):**
   - **Built-in `LektorCore` (`StyleAndFormatChecker`) + macOS `NSTextView`/`NSSpellChecker`:** Native red spelling underlines, green grammar underlines, stray indentation & trailing whitespace cleanup, punctuation spacing, repeated words, sentence capitalization, English `a`/`an` agreement, and one-click `Fix All (N)`.
   - **Optional External Engines:** [Harper](https://writewithharper.com/) for system-wide English rules across all macOS apps, and an optional **LanguageTool** Docker profile (`--profile languagetool`) for German + English browser/editor rules.
2. **Layer 2 — On-Demand AI Rewriting (`~400–800 ms`):**
   - Stateless FastAPI gateway (`lektor-gateway`) backed by configurable LLM providers (`homelab`, `gemini`, `openai`, `claude`, `mistral`), returning structured word-level diffs for *Improve Clarity*, *Make Concise*, *Professional*, *Casual*, and deep EN/DE polish.
   - Triggered on demand (`⌘↩` / **AI Rewrite**) by default, with an optional **Live AI** toggle (`450 ms` debounce with stale-request cancellation).

## Consequences
- Instant, zero-lag typing experience with zero API calls for everyday spelling, grammar, and formatting hygiene.
- AI quota and homelab power are consumed only when semantic rephrasing is actually requested.
- `LektorCore` is pure Swift with zero AppKit/network dependencies, enabling fast automated `swift test` verification.
