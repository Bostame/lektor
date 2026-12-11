## Summary
<!-- Briefly describe what this PR changes and why. -->

## Architectural Alignment
- [ ] Follows invariants in `AGENTS.md` (Zero PII logging, pure `domain/` & `LektorCore`, local-first UX)
- [ ] Updated `docs/APP_BLUEPRINT.md`, `docs/INFRASTRUCTURE_BLUEPRINT.md`, or added an ADR in `docs/adr/` if applicable

## Verification
- [ ] `make gateway-test` (pytest) passes
- [ ] `make gateway-lint` (ruff) passes
- [ ] `make macos-test` (`LektorCoreTests`) passes
- [ ] `make macos-build` compiles cleanly
- [ ] No `.env` or secret keys staged
