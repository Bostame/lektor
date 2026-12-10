# ADR-005: Decoupled MCP Server Interface

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Lektor should be usable not only by humans (macOS / iPhone) but also by AI agents and IDEs via the Model Context Protocol (MCP), while remaining completely decoupled from any user's personal homelab MCP server.

## Decision
Expose a thin, self-contained MCP JSON-RPC 2.0 adapter in `lektor_gateway/mcp/` sharing the exact same `RewriteService` and `ProviderRegistry`:
- **HTTP transport:** Mounted at `POST /mcp` (protected by the same Bearer auth & rate limiter).
- **Stdio transport:** Runnable locally via `python -m lektor_gateway.mcp.stdio`.
- **Tools:** `lektor_rewrite`, `lektor_list_modes`, `lektor_list_providers`.

## Consequences
- Zero duplicated business logic.
- External homelab MCP aggregators can cleanly proxy Lektor's `/mcp` endpoint without merging codebases.
