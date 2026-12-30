# Lektor Architecture Reference

> For the product design system and client UX contract, see [`docs/APP_BLUEPRINT.md`](APP_BLUEPRINT.md). For deployment topologies and CI/CD, see [`docs/INFRASTRUCTURE_BLUEPRINT.md`](INFRASTRUCTURE_BLUEPRINT.md) and [`docs/SELF_HOSTED_DEPLOYMENT.md`](SELF_HOSTED_DEPLOYMENT.md).

## 1. Design Principles

1. **Two-Layer Local-First Writing Stack**
   - **Keystroke-level checking (`0–4 ms`):** Deterministic EN/DE rule engines (`LektorCore` in Swift, `lektor-core` + embedded `harper-core` in Rust, `local_checker.js` in Browser) plus embedded **Harper WASM** (`~4 ms`, Chrome & Firefox MV3) and optional host `harper-cli` / self-hosted LanguageTool (`/v1/check`). Zero network calls by default.
   - **On-demand semantic editing:** 3-pillar progressive workflow (**Fix**, **Rewrite** [6 styles + 1-line Custom Instruction], **Translate** [11 configurable languages, default EN ⇄ DE, with formal/informal register rules]) routed to any local, self-hosted, or cloud AI provider (including dedicated **DeepL API v2** for translation).
2. **Privacy by Design**
   - Structured JSON logs record `request_id`, `mode`, `language`, `provider`, `fallback_from`, `model`, `input_chars`, `output_chars`, `latency_ms`, and HTTP status.
   - **Raw user text and rewritten text are never logged** in logs, error payloads, or metrics.
3. **Zero Vendor Lock-In & Per-Action Routing**
   - Clients run completely standalone in **Direct AI Mode** (Ollama, LM Studio, Apple MLX, Custom OpenAI-compatible server, Gemini, Claude, OpenAI, Mistral, DeepL) or connect to the optional **Lektor Gateway** for multi-device sharing, 2-second failover (`LEKTOR_FALLBACK_PROVIDER`), `/app` PWA, iPhone Shortcuts, and MCP.
4. **Defense in Depth**
   - Network edge: Optional Caddy 2 automatic HTTPS (`deploy/caddy/`) or WireGuard private mesh.
   - Application layer: Constant-time Bearer verification (`hmac.compare_digest`), bounded token-bucket rate limiting across `/v1/*` and `/mcp`, fail-closed EN + DE OWASP LLM01 prompt-injection & `<text>` delimiter guards, strict CSP/framing headers on `/app`, and a non-root read-only Docker container (`uid 10001`, `cap_drop: [ALL]`, `no-new-privileges`).

---

## 2. Gateway Internal Layout

```
gateway/src/lektor_gateway/
├── main.py                  # FastAPI app factory, lifespan warm-up & client shutdown, RFC 7807 handlers
├── config.py                # Typed Pydantic Settings (env config, per-action routing, fallback, DeepL)
├── core/
│   ├── logging.py           # JSON structured logger + request_id contextvar (zero PII)
│   ├── middleware.py        # RequestID, Process-Time header, bounded Token-Bucket Rate Limiter (/v1 & /mcp)
│   └── errors.py            # RFC 7807 Problem Details exceptions
├── domain/
│   ├── models.py            # Strict Pydantic v2 contracts (8 RewriteModes, 11 Languages, Formality, DiffOp)
│   ├── languages.py         # Single-source LANGUAGE_META, pair normalization & deterministic language detection
│   ├── guardrails.py        # Multilingual OWASP LLM01 sanitizers, preamble/drift guards & ---EXPLAIN--- parser
│   └── prompts.py           # Prompt templates, <text> wrapping, system/user prompt assembly & compat re-exports
├── services/
│   ├── llm_client.py        # LLMProvider ABC + OpenAI-compat & native Anthropic Claude clients + Registry
│   ├── diff_engine.py       # Bounded granular word-level LCS diff engine
│   ├── grammar_checker.py   # Offline LanguageTool + zero-disk stdin harper-cli bridge (/v1/check)
│   └── rewriter.py          # Orchestration: per-action routing, DeepL v2 client, SSE streaming & failover
├── api/
│   ├── deps.py              # Dependency injection & constant-time Bearer auth
│   ├── routes_health.py     # /healthz, /health, and /readyz
│   ├── routes_rewrite.py    # /v1/modes, /v1/providers, /v1/routing, /v1/check, /v1/rewrite (+ /stream, /plain)
│   └── routes_web.py        # /app installable Mobile PWA + manifest.webmanifest with CSP headers
├── mcp/
│   ├── server.py            # Decoupled JSON-RPC 2.0 MCP server (POST /mcp)
│   └── stdio.py             # Stdio MCP transport for IDEs & local coding agents
└── web/
    ├── app.html             # Editorial Ink & Teal Mobile PWA shell (`script-src 'self'` CSP)
    ├── app.js               # Pure-DOM external Mobile PWA controller (zero unsafe DOM sinks)
    └── apple-touch-icon.png # iOS Home Screen icon
```

---

## 3. Core API Contract

| Endpoint | Auth | Purpose |
| --- | --- | --- |
| `GET /healthz` / `GET /health` | Public | Liveness probe (zero upstream calls) |
| `GET /readyz` | Public | Readiness probe verifying default AI provider connectivity |
| `GET /app` | Public (API key entered in UI) | Installable mobile/cross-platform PWA (CSP + `X-Frame-Options: DENY`) |
| `GET /v1/modes` | Bearer | Lists all 8 modes (`fix_grammar`, `rephrase`, `improve_clarity`, `concise`, `professional`, `casual`, `academic`, `translate`) |
| `GET /v1/providers` | Bearer | Lists configured providers (`self-hosted`, `gemini`, `openai`, `claude`, `mistral`) |
| `GET /v1/routing` | Bearer | Returns non-secret active server Per-Action Routing (`default_provider`, `fix`, `rewrite`, `translate`) |
| `POST /v1/check` | Bearer | Offline deep grammar check via optional LanguageTool (EN+DE) or host `harper-cli` (EN) |
| `POST /v1/rewrite` | Bearer | JSON rewrite/translate returning `rewritten_text`, `diffs`, optional `explanations`, `provider`, `fallback_from`, `latency_ms` |
| `POST /v1/rewrite/stream` | Bearer | Pre-validated Server-Sent Events (`event: chunk` / `done` / `error`) streaming rewrite |
| `POST /v1/rewrite/plain` | Bearer | Plain-text body & response (`?mode=&language=&formality=&instruction=`) powering 1-click `Lektor.shortcut` on iPhone/iPad |
| `GET /v1/languages` | Bearer | Lists all 11 supported languages with capability flags (`supports_deepl`, `supports_languagetool`, `supports_harper`) |
| `GET /v1/models` | Bearer | OpenAI-compatible model listing (virtual writing modes + optional passthrough) |
| `POST /v1/chat/completions` | Bearer | OpenAI-compatible writing endpoint (JSON & SSE) |
| `POST /mcp` | Bearer | Model Context Protocol JSON-RPC 2.0 endpoint (`lektor_rewrite`, `lektor_list_modes`, `lektor_list_providers`, `lektor_list_languages`) |

---

## 4. Recommended Local / Self-Hosted Models

Verified via `make benchmark` across English + German (`Sie`/`du`) cases:
- **Best All-Round Speed & Bilingual Accuracy (8 GB VRAM / 16–18 GB Apple Silicon):** `qwen2.5:7b-instruct` (`734 ms` warm median direct Ollama)
- **Higher Nuance (16+ GB VRAM / 32+ GB RAM):** `qwen2.5:14b-instruct` or `gemma3:12b`

See [`ROADMAP.md`](../ROADMAP.md) for the live project compass and upcoming milestones.
