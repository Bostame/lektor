# Lektor Browser Extension (Chrome, Brave, Edge, Arc & Firefox)

A zero-dependency, pure-DOM **Manifest V3** browser extension bringing offline grammar checks, inline underlines, and 3-pillar AI writing polish to **macOS, Windows, and Linux** across Gmail, GitHub, Slack, Notion, LinkedIn, and any web editor.

## Highlights
- **Offline ~4 ms English Grammar (Bundled Harper WASM):** Runs `local_checker.js` (`0 ms` EN/DE rules) + SHA-256-verified **Harper WASM** directly inside the extension with zero server required.
- **Zero-DOM-Mutation Inline Underlines & 1-Click Hover Fix:** Toggleable flat `2 px` Shadow DOM bars (`#EF4444` spelling, `#F59E0B` grammar, `#0EA5E9` format) with surgical `Range` replacement (preserves Gmail/Notion formatting, signatures, and Undo stack).
- **Optional Floating Selection Quick Button:** Toggleable subtle pen icon appears beside highlighted text (≥ 4 chars) on any webpage to open the HUD in 1 click.
- **Side-by-Side Non-Overlapping 3-Pillar HUD:** Automatically docks beside your text field (5-quadrant placement + draggable header) with **Fix**, **Rewrite** (6 styles + 1-line Custom Instruction), **Translate (EN ⇄ DE `Sie`/`du`)**, opt-in **Why** bullets, and **Diff / Clean** view.
- **3-Tab Dashboard (`Engines` | `Writing` | `General`):** Collapsible `N sites ▾` / `N terms ▾` chip drawers, per-site and global **Pause** controls (with amber `II` toolbar badge), 1-click `127.0.0.1` **Detect Local** (Ollama / LM Studio / MLX), **Per-Action Routing** (including native **DeepL API v2**), **Protected Terms** glossary, and hostname-only tone memory.

## Security & Store Compliance
- All authenticated API calls run exclusively inside `background.js`; host web pages never see your API keys.
- Least-privilege `host_permissions` with on-demand `optional_host_permissions` for custom remote servers and DeepL.
- Zero `.innerHTML`, `.outerHTML`, `insertAdjacentHTML`, or `DOMParser` usage (enforced by `make browser-test` for 0-warning Firefox AMO validation).

## Test, Package & Install Locally
```bash
# From repo root:
make browser-harper          # Fetch & SHA-256 verify Harper WASM + JS glue
make browser-test            # Run 16+ Node.js unit & compliance tests
make browser-package         # Build dist/lektor-browser-extension.zip (Chromium)
make browser-package-firefox # Build dist/lektor-browser-extension-firefox.zip (Firefox)
```

To load unpacked in Chromium browsers: open `chrome://extensions` → enable **Developer mode** → **Load unpacked** → select `clients/browser/`.
