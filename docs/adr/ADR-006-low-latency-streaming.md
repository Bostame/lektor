# ADR-006: Low-Latency Streaming & Cross-Platform Accessibility

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Non-streaming LLM calls force users to stare at a spinner until an entire paragraph finishes generating, and cold TLS handshakes add 300–500 ms to the first rewrite. Additionally, as an open-source project, Lektor's core gateway must remain platform-agnostic so users on any OS (macOS, iOS/iPadOS, Windows, Linux, Android, browsers, and AI agents) can integrate cleanly.

## Decision
1. **SSE Streaming Endpoint (`POST /v1/rewrite/stream`):** Stream token chunks immediately as `event: delta`, ending with `event: done` carrying the full `RewriteResponse` (word-level diffs + latency).
2. **Connection Warm-Up & Keep-Alive Pooling:** Warm up the default provider's HTTPS connection on gateway startup (`lifespan`) and maintain a reusable keep-alive pool in `httpx.AsyncClient`.
3. **Platform-Agnostic Core:** Keep all APIs (`REST`, `plain-text`, `SSE`, `MCP`) completely device-neutral. Reference clients begin with Apple platforms (macOS + iOS/iPadOS Shortcuts) and are designed to be joined by Windows, Linux, Android, and browser extensions using the exact same contract.

## Consequences
- Faster perceived response times (~150–250 ms time-to-first-token) while preserving rich word-level diffs upon completion.
- Any client on any device can consume Lektor with minimal integration code.
