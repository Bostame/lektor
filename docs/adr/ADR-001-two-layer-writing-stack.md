# ADR-001: Two-Layer Writing Stack (Local Hints + Gateway AI Rewrites)

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Grammarly combines two very different capabilities: instant keystroke-level underlines and semantic sentence/paragraph rewriting. Running an LLM on every keystroke introduces unacceptable latency, GPU/battery drain, and network chatter.

## Decision
Separate Lektor into two decoupled layers:
1. **Layer 1 (Instant Inline Hints, `<10ms`):** Deterministic local grammar checking via **Harper** (English, local on macOS/browser) and an optional **LanguageTool** Docker profile (`--profile languagetool`) for German + English rules.
2. **Layer 2 (Semantic Correction & Rewriting, `300ms–2s`):** Stateless FastAPI gateway (`lektor-gateway`) backed by configurable LLM providers, returning structured word-level diffs (`diffs`) for inline visual review.

## Consequences
- Zero keystroke lag and minimal laptop/homelab energy draw.
- Clean separation makes both layers independently upgradeable and open-source friendly.
