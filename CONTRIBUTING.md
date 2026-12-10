# Contributing to Lektor

Thank you for your interest in contributing to **Lektor**!

## Core Engineering Principles
Before making changes, please read [AGENTS.md](AGENTS.md) and the Architecture Decision Records in [docs/adr/](docs/adr/).
- **Privacy First:** Never log user text or LLM outputs in application logs, metrics, or error payloads.
- **Local-First UX:** Deterministic grammar/formatting rules belong in `LektorCore` (`0 ms`, offline); reserve LLM calls for semantic rewrites and tone adjustments.
- **Keep Layers Decoupled:** `domain/` and `LektorCore` must remain pure (no I/O). REST, MCP, and SwiftUI are thin adapters.

## Development Setup

### Gateway (Python 3.11+)
```bash
make gateway-install
cp .env.example .env
make gateway-test
make gateway-lint
```

### macOS Client (Swift 5.10+, macOS 13+)
```bash
make macos-test
make macos-build
make macos-run
```

## Pull Request Checklist
- [ ] All gateway tests pass (`make gateway-test`)
- [ ] Ruff linter passes with zero errors (`make gateway-lint`)
- [ ] Swift core unit tests & build pass (`make macos-test && make macos-build`)
- [ ] New architectural decisions include an ADR in `docs/adr/`
- [ ] No secrets or `.env` files are staged
