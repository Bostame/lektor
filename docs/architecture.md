# Lektor Enterprise Architecture

## 1. Design Principles

1. **Separation of Concerns (Two-Layer Writing Stack)**
   - **Keystroke-level checking** belongs locally in a deterministic parser (Harper, <10ms, zero network).
   - **Semantic correction & rewriting** belongs in an LLM behind a stateless, authenticated gateway.
2. **Privacy by Design**
   - Structured JSON logs record request ID, mode, latency, character counts, and status code.
   - **User text is never logged** in application logs, error payloads, or metrics.
3. **Zero Vendor Lock-In**
   - The gateway abstracts inference behind `LLMProvider` and defaults to the OpenAI `/v1/chat/completions` contract, working seamlessly with **Ollama**, **vLLM**, **llama.cpp server**, or external APIs.
4. **Defense in Depth**
   - Network layer: Private WireGuard tunnel (bind Docker port to your WireGuard interface IP when deploying).
   - Application layer: Constant-time Bearer token verification (`hmac.compare_digest`), per-client token-bucket rate limiting, strict input length guardrails, and hardened non-root read-only Docker container (`cap_drop: [ALL]`, `no-new-privileges`).
5. **Client Simplicity**
   - Rich JSON API (`POST /v1/rewrite`) with structured word-level diffs for desktop/browser UIs.
   - Plain-text API (`POST /v1/rewrite/plain`) for low-code clients like Apple Shortcuts on iPhone.

---

## 2. Gateway Internal Architecture

```
gateway/src/lektor_gateway/
├── main.py                  # FastAPI app factory, lifespan, middleware, RFC 7807 error handlers
├── config.py                # Typed Pydantic Settings (12-factor env configuration)
├── core/
│   ├── logging.py           # JSON structured logger + request_id contextvar (zero PII)
│   ├── middleware.py        # RequestID, Process-Time header, Token-Bucket Rate Limiter
│   └── errors.py            # RFC 7807 Problem Details exceptions
├── domain/
│   ├── models.py            # Strict Pydantic v2 contracts (RewriteMode, DiffOp, Request/Response)
│   └── prompts.py           # Versioned, deterministic system prompts per RewriteMode
├── services/
│   ├── llm_client.py        # Abstract LLMProvider + resilient httpx OpenAICompatibleProvider
│   ├── diff_engine.py       # Word-level diff calculator for inline visual hints
│   └── rewriter.py          # Orchestration service combining validation, LLM, and diffing
└── api/
    ├── deps.py              # Dependency injection & constant-time Bearer auth
    ├── routes_health.py     # /healthz (liveness) and /readyz (upstream LLM readiness)
    └── routes_rewrite.py    # /v1/modes, /v1/rewrite, /v1/rewrite/plain
```

---

## 3. API Contract

### `GET /healthz`
Liveness probe. Returns `200 OK` when the gateway process is healthy.

### `GET /readyz`
Readiness probe. Actively checks upstream LLM reachability (`GET /models`). Returns `200 OK` or `503 Service Unavailable`.

### `GET /v1/modes`
Returns available writing modes (`fix_grammar`, `improve_clarity`, `concise`, `professional`, `casual`) with descriptions.

### `POST /v1/rewrite`
Headers: `Authorization: Bearer <LEKTOR_API_KEY>`

Request:
```json
{
  "text": "I has went to the store yesterday and buyed milk.",
  "mode": "fix_grammar",
  "preserve_formatting": true
}
```

Response:
```json
{
  "request_id": "9f2a...",
  "mode": "fix_grammar",
  "model": "qwen2.5:7b-instruct",
  "original_text": "I has went to the store yesterday and buyed milk.",
  "rewritten_text": "I went to the store yesterday and bought milk.",
  "changed": true,
  "diffs": [
    {"op": "equal", "text": "I "},
    {"op": "delete", "text": "has "},
    {"op": "equal", "text": "went to the store yesterday and "},
    {"op": "delete", "text": "buyed"},
    {"op": "insert", "text": "bought"},
    {"op": "equal", "text": " milk."}
  ],
  "latency_ms": 412
}
```

### `POST /v1/rewrite/plain?mode=fix_grammar`
Headers: `Authorization: Bearer <LEKTOR_API_KEY>`, `Content-Type: text/plain`
Body: raw text
Response: `200 OK`, `Content-Type: text/plain; charset=utf-8` containing only the rewritten text. Designed for hassle-free iOS Shortcuts integration.

---

## 4. Recommended Homelab Models

For fast, accurate grammar & rewrite quality on consumer GPUs / Apple Silicon:
- **Fastest (8 GB VRAM):** `qwen2.5:7b-instruct` or `gemma3:4b`
- **Highest Quality (16+ GB VRAM):** `qwen2.5:14b-instruct` or `gemma3:12b`

Set `temperature: 0.1` for `fix_grammar` (deterministic) and `0.3` for stylistic rewrites.

---

## 5. Open-Source Roadmap

- [ ] Phase 1: Homelab Gateway + macOS Menu Bar App + iOS Shortcuts (Current)
- [ ] Phase 2: Global macOS hotkey registration + Accessibility API direct selection (no clipboard hop)
- [ ] Phase 3: Optional Browser Extension (Chrome/Safari/Firefox) using the same `/v1/rewrite` contract
- [ ] Phase 4: Optional SwiftUI iOS Keyboard Extension + local Harper engine bridge
