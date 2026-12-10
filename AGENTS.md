# AGENTS.md — Lektor Context Record

This file is the authoritative context record for AI coding agents and human contributors working on **Lektor**.

## 1. Mission
Lektor is a privacy-first, open-source, self-hosted writing assistant (grammar correction, clarity/tone rewriting, and inline hints) for **macOS**, **iPhone**, and **AI Agents (MCP)**, supporting **English (`en`)** and **German (`de`)** across **Homelab AI** and **Cloud APIs**.

## 2. Architectural Invariants (Non-Negotiable)
1. **Zero PII in Logs & Metrics:** Never log raw user input (`req.text`) or LLM output (`rewritten_text`) in application logs, error responses, or telemetry. Log only metadata (`request_id`, `mode`, `language`, `provider`, `model`, `input_chars`, `output_chars`, `latency_ms`).
2. **Transport-Agnostic Core:** All business logic lives in `lektor_gateway/domain/` and `lektor_gateway/services/`. Both the REST API (`api/`) and MCP Server (`mcp/`) are thin adapters calling the exact same `RewriteService` and `ProviderRegistry`.
3. **Pure Domain Layer:** `lektor_gateway/domain/` must never perform network or filesystem I/O.
4. **Constant-Time Auth:** Bearer token verification must always use `hmac.compare_digest`.
5. **Bilingual Integrity:** Prompts must strictly preserve the input language when `language=auto` (never translate) and respect German `Sie`/`du` register rules.
6. **Decoupled MCP:** Lektor exposes its own self-contained MCP interface (`stdio` and `/mcp` HTTP). Never couple Lektor to personal/external homelab MCP codebases.

## 3. Repository Map
- `gateway/src/lektor_gateway/domain/` — Pydantic schemas, modes, EN/DE prompt specs
- `gateway/src/lektor_gateway/services/` — `ProviderRegistry`, OpenAI-compatible & Anthropic clients, `diff_engine`, `RewriteService`
- `gateway/src/lektor_gateway/api/` — FastAPI REST endpoints (`/v1/rewrite`, `/v1/rewrite/plain`, `/v1/providers`, `/v1/modes`, `/healthz`, `/readyz`)
- `gateway/src/lektor_gateway/mcp/` — Decoupled MCP server adapter (JSON-RPC 2.0 over `/mcp` HTTP and `stdio`)
- `gateway/src/lektor_gateway/core/` — Structured JSON logging, RFC 7807 errors, rate limiting
- `clients/macos/` — Native SwiftUI macOS menu-bar app (`LektorMac`)
- `clients/ios-shortcuts/` — Hassle-free iPhone 13 Apple Shortcuts guide & test script
- `docs/adr/` — Architecture Decision Records (`ADR-001` .. `ADR-005`)

## 4. Verification Gates (Required Before Merging)
```bash
# Gateway tests & lint
make gateway-test
make gateway-lint

# macOS native client build
make macos-build
```

## 5. Secrets & Local Development
- Never commit `.env` or real API keys.
- Use `.env.example` as the documented template.
- For zero-laptop-load testing without powering on a homelab, configure `LEKTOR_DEFAULT_PROVIDER=gemini` with a free-tier Google AI Studio key in `.env`.
