# ADR-002: Multi-Provider AI Routing Registry

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Users may run an energy-hungry AI homelab only part of the time, want to develop on a laptop without local GPU load, or prefer specific cloud models (e.g., Gemini Flash, Mistral for German, Claude, or OpenAI/Codex) for certain writing tasks.

## Decision
Implement a `ProviderRegistry` behind an abstract `LLMProvider` interface supporting:
- `OpenAICompatibleProvider` for **Homelab (Ollama / vLLM / llama.cpp)**, **Google Gemini**, **OpenAI / Codex**, and **Mistral**.
- `AnthropicProvider` for native **Claude** (`/v1/messages`).

Providers are enabled declaratively via environment variables, listed via `GET /v1/providers`, and selectable per request via `provider`.

## Consequences
- Zero vendor lock-in; switching between cloud testing and homelab production is a one-line `.env` change or a live UI dropdown toggle.
