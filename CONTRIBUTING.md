# Contributing to Lektor

Thank you for your interest in contributing to **Lektor**! We welcome thoughtful, well-tested contributions — especially bug fixes, deterministic grammar rules, and future community language packs.

## Issue First, Pull Request Second (Anti-Spam Policy)

To keep review quality high and avoid wasted effort:
1. **Open or comment on an Issue first** before writing code for any feature, refactor, or non-trivial change (only tiny typo/doc fixes may skip an issue).
2. **Stay aligned with [ROADMAP.md](ROADMAP.md):** We finish and stabilize flagship milestones in sequence rather than mixing unrelated phases in one PR.
3. **Zero low-effort / unreviewed AI-slop PRs:** AI coding tools are welcome as assistants, **provided you personally review, understand, and locally test every line** you submit. Unsolicited, mass-generated, or unverified drive-by PRs that skip our issue process or fail CI will be closed without review.
4. **One focused concern per PR:** Keep diffs tight, readable, and easy to audit.

## Core Engineering Principles

Before making changes, please read [AGENTS.md](AGENTS.md), [docs/APP_BLUEPRINT.md](docs/APP_BLUEPRINT.md), [docs/AUDIT_PLAYBOOK.md](docs/AUDIT_PLAYBOOK.md), and the Architecture Decision Records in [docs/adr/](docs/adr/):
- **Privacy First:** Never log raw user text or LLM outputs in logs, metrics, or error payloads. Zero telemetry, zero analytics.
- **Local-First UX:** Deterministic grammar/formatting rules belong in `LektorCore` / `local_checker.js` (`0 ms`, offline); reserve LLM calls for semantic rewrites and translation.
- **Keep Layers Decoupled:** `lektor_gateway/domain/` and `LektorCore` must remain pure (no network or filesystem I/O). REST, MCP, SwiftUI, and Browser adapters stay thin.
- **Browser Store Security Parity:** Never introduce `.innerHTML`, `.outerHTML`, `insertAdjacentHTML`, or `DOMParser` in `clients/browser/*.js`; keep MV3 `host_permissions` least-privilege.
- **Cross-Surface Parity & Docs Sync:** UI tokens (`Editorial Ink & Teal`: `#0D9488` / `#2DD4BF`), icons, and features must remain consistent across `Lektor.app`, Browser Extension, `/app` PWA, MCP, and docs in the same PR.
- **UI Localizations (`locales/`):** To contribute a new interface language pack (e.g., `fr`, `es`, `tr`), start from [`locales/en.json`](locales/en.json) and follow [`locales/README.md`](locales/README.md).

## Local Development & Required Verification Gates

Every PR must pass all applicable local checks before review:

```bash
# Gateway (Python 3.12+ isolated .venv)
make gateway-install
cp .env.example .env && chmod 600 .env
make gateway-lint
make gateway-test

# Browser Extension (Node.js built-in test runner + manifest & DOM security guards)
make browser-test

# macOS Native Client (Swift 5.10+, macOS 13+)
make macos-test
make macos-build
```

## Code of Conduct

Participation in this repository is governed by our [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
