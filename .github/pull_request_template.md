## Linked Issue
<!-- Non-trivial PRs require an approved Issue first (see CONTRIBUTING.md). Drive-by or unreviewed spam PRs will be closed. -->
Closes #

## Summary
<!-- Briefly describe what this PR changes and why. Keep PRs focused on a single concern. -->

## Cross-Surface & Architecture Checklist
- [ ] Follows all invariants in `AGENTS.md` (Zero PII logging, pure `domain/` & `LektorCore`, local-first `0 ms` UX, OWASP LLM01 guards)
- [ ] Preserves cross-surface Editorial Ink & Teal parity across affected clients (`Lektor.app`, Browser Extension, `/app` PWA, Website)
- [ ] Zero unsafe DOM HTML sinks (`innerHTML`, `outerHTML`, `insertAdjacentHTML`, `DOMParser`) in `clients/browser/*.js`
- [ ] Updated affected documentation (`README.md`, `AGENTS.md`, `ROADMAP.md`, `CHANGELOG.md`, `docs/`, `site/index.html`, MCP schema) in the same PR

## Verification (All Applicable Gates Must Pass Locally)
- [ ] `make gateway-test` (`pytest`) passes
- [ ] `make gateway-lint` (`ruff`) passes
- [ ] `make browser-test` (`node --test`) passes
- [ ] `make macos-test` (`LektorCoreTests`) & `make macos-build` pass
- [ ] No `.env`, secrets, or personal credentials staged

## Human Review Attestation
- [ ] I have personally read, understood, and manually tested every line of this PR (including any AI-assisted edits).
