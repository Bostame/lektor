# ADR-004: Privacy-by-Design & WireGuard Transport

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
A writing assistant processes sensitive personal and work communications. Exposing an unauthenticated endpoint to the public internet or logging user text creates severe privacy risks.

## Decision
Enforce defense in depth:
1. **Transport:** Private WireGuard VPN between macOS, iOS / iPadOS (On-Demand Activation), and the homelab gateway.
2. **Auth:** Constant-time Bearer token comparison (`hmac.compare_digest`).
3. **Zero PII Logging:** Structured JSON logs emit operational metrics only — never user text.
4. **Hardened Runtime:** Non-root read-only Docker container with `cap_drop: [ALL]` and `no-new-privileges`, plus token-bucket rate limiting and RFC 7807 error responses.

## Consequences
- Enterprise security posture with minimal operational overhead.
