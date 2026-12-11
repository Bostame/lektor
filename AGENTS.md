# AGENTS.md — Lektor Context Record

This file is the authoritative context record for AI coding agents and human contributors working on **Lektor**.

## 1. Mission
Lektor is a privacy-first, open-source, self-hosted writing assistant (instant local spelling/grammar/formatting + on-demand AI rewriting) for **macOS**, **iPhone**, and **AI Agents (MCP)**, supporting **English (`en`)** and **German (`de`)** across **Homelab AI** and **Cloud APIs**.

## 2. Architectural Invariants (Non-Negotiable)
1. **Local-First, On-Demand AI:** Everyday spelling, formatting, indentation, punctuation spacing, repeated words, and deterministic grammar checks run **100% locally in `< 10 ms`** with zero network latency. AI (`Gemini`, `Homelab`, `OpenAI`, `Claude`, `Mistral`) is invoked only on demand (`⌘↩` / **AI Rewrite**) or when the user explicitly enables **Live AI**.
2. **Zero PII in Logs & Metrics:** Never log raw user input (`req.text`) or LLM output (`rewritten_text`) in application logs, error responses, or telemetry. Log only operational metadata (`request_id`, `mode`, `language`, `provider`, `model`, `input_chars`, `output_chars`, `latency_ms`).
3. **Transport-Agnostic Core:** Business logic lives in `lektor_gateway/domain/` & `lektor_gateway/services/` (Python) and `clients/macos/Sources/LektorCore/` (Swift). REST (`api/`), MCP (`mcp/`), and SwiftUI (`LektorMac/`) are thin adapters.
4. **Pure Domain Layers:** Neither `lektor_gateway/domain/` nor `LektorCore` may perform network or filesystem I/O.
5. **Constant-Time Auth:** Bearer token verification must always use `hmac.compare_digest`.
6. **Bilingual Integrity:** Prompts must strictly preserve the input language when `language=auto` (never translate) and respect German `Sie`/`du` register rules.
7. **Decoupled MCP:** Lektor exposes its own self-contained MCP interface (`POST /mcp` and `stdio`). Never couple Lektor to personal/external homelab MCP codebases.

## 3. Repository Map
- `gateway/src/lektor_gateway/domain/` — Pydantic schemas, modes, EN/DE prompt specs
- `gateway/src/lektor_gateway/services/` — `ProviderRegistry`, OpenAI-compatible & Anthropic clients, `diff_engine`, `RewriteService`
- `gateway/src/lektor_gateway/api/` — FastAPI REST endpoints (`/`, `/v1/rewrite`, `/v1/rewrite/plain`, `/v1/providers`, `/v1/modes`, `/healthz`, `/readyz`)
- `gateway/src/lektor_gateway/mcp/` — Decoupled MCP server adapter (`POST /mcp` and `stdio`)
- `gateway/src/lektor_gateway/core/` — Structured JSON logging, RFC 7807 errors, rate limiting
- `clients/macos/Sources/LektorCore/` — Pure deterministic local grammar, indentation & formatting engine (unit-tested)
- `clients/macos/Sources/LektorMac/` — Native SwiftUI + AppKit (`NSTextView`) macOS menu-bar app
- `clients/browser/` — Zero-dependency Manifest V3 browser extension (background-isolated auth + Shadow DOM diff popover)
- `clients/ios-shortcuts/` — Hassle-free iOS / iPadOS Apple Shortcuts guide & connectivity script
- `docs/APP_BLUEPRINT.md` — Product design system, client UX & motion standards
- `docs/INFRASTRUCTURE_BLUEPRINT.md` — Deployment topologies, WireGuard/Docker hardening & CI/CD
- `docs/adr/` — Architecture Decision Records (`ADR-001` .. `ADR-006`)

## 4. Verification Gates (Required Before Merging)
```bash
# Gateway tests & lint (isolated .venv)
make gateway-test
make gateway-lint

# macOS native client tests & build
make macos-test
make macos-build
```

## 5. Secrets & Local Development
- Never commit `.env` or real API keys (`.env` is gitignored and `chmod 600`).
- Use `.env.example` as the documented template.
- For zero-laptop-load testing without powering on a homelab, configure `LEKTOR_DEFAULT_PROVIDER=gemini` with a free-tier Google AI Studio key (`gemini-3.5-flash-lite`) in `.env`.
