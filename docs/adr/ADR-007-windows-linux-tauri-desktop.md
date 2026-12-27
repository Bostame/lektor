# ADR-007: Native Windows & Linux Desktop App (Rust + Tauri v2)

- **Status:** Accepted
- **Date:** 2026-12-23

## Context
Lektor ships a native SwiftUI/AppKit client (`clients/macos/`) for macOS alongside a cross-browser Manifest V3 extension and `/app` mobile PWA. Windows and Linux users need an equally lightweight, private, local-first system-tray desktop companion without Electron's ~120 MB runtime overhead or a sprawling `node_modules` supply chain.

## Decisions
1. **macOS Remains 100% Native Swift (`Lektor.app`):** `clients/desktop/` targets **Windows (10/11)** and **Linux (X11 & Wayland)** exclusively so macOS retains its native AppKit/SwiftUI integration (`NSStatusItem`, Apple Keychain, Accessibility Selection Quick Button, `NSServices`).
2. **Pure, `#![forbid(unsafe_code)]` Rust Domain Crate (`crates/lektor-core`):** All deterministic `0 ms` EN/DE spelling/formatting rules, embedded `harper-core` offline English linting (`~4 ms`, zero subprocesses), bounded `250k`-cell LCS `WordDiff`, 11-language detection, 3-layer OWASP LLM01 prompt-injection & `strip_chat_preamble` guards, URL validation, and SHA-256 release verification live in a pure Rust library crate with zero network or filesystem I/O (matching `LektorCore` and `lektor_gateway/domain/`).
3. **Hardened Tauri v2 Trust Boundary (`src-tauri/`):**
   - **Deny-by-default capabilities:** The WebView has zero `fs`, `shell`, `process`, or `http` permissions and runs under a strict `script-src 'self'; connect-src 'self'; object-src 'none'; frame-ancestors 'none'` CSP.
   - **Write-only OS secret vault:** API keys are stored via `keyring` (Windows Credential Manager / Linux Secret Service `libsecret` / KWallet) and wiped from RAM with `zeroize::Zeroizing<String>`. Keys never round-trip back to the WebView.
   - **Rust-side network I/O:** All Direct AI, DeepL API v2, loopback `127.0.0.1` Local AI auto-discovery, and Self-Hosted Gateway calls execute in Rust (`reqwest` + `rustls`), mirroring MV3 `background.js` isolation.
4. **Zero-Framework Pure-DOM UI (`ui/`):** Vanilla HTML, CSS (`Editorial Ink & Teal` tokens), and ES modules using pure DOM APIs (`createElement` / `textContent` / `replaceChildren`, zero `.innerHTML`) with shared `locales/en.json` and `locales/de.json` catalogs.
5. **Honest Wayland Handling on Linux:** Full global shortcuts (`Ctrl+Alt+L / R / T`) and clipboard capture/apply run on Windows and X11. On Wayland, Lektor detects `XDG_SESSION_TYPE=wayland` and falls back cleanly to XDG GlobalShortcuts / 1-click Copy Result without fragile synthetic-input or root-daemon hacks (`ydotool`).
6. **Supply-Chain & License Hygiene:** Commit `Cargo.lock` and enforce `cargo clippy -- -D warnings`, `cargo test`, `cargo audit`, and `cargo deny check licenses` (Apache-2.0 / MIT / BSD / ISC allowlist; zero GPL/AGPL contagion).

## Consequences
- Windows and Linux users gain a tiny (~5–8 MB), audited, local-first desktop app with full feature and visual parity to `Lektor.app`.
- Private development and testing happen behind internal branches/PRs; no public `v0.8.0` release or website/README download links ship until full HITL testing is approved.
