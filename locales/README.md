# Lektor UI Localizations (`locales/`)

Lektor ships with **English (`en`)** and **German (`de`)** interface localizations built in across macOS (`Lektor.app`), Windows & Linux Desktop (`clients/desktop/`), the Browser Extension (Chrome/Firefox `_locales/` + runtime switcher), and the Phone `/app` PWA.

> **Writing Languages vs. UI Language**
> - **Writing & Translation Languages (11 built-in):** `EN`, `DE`, `FR`, `ES`, `IT`, `NL`, `PT`, `PL`, `SV`, `TR`, `BN` (বাংলা) — configurable in **Settings → Language Pair**.
> - **Interface Language (`i18n`):** `Auto (System)`, `English`, `Deutsch` — plus community packs below.

## How to Contribute a New UI Language

1. Copy [`en.json`](./en.json) to `<lang>.json` (e.g. `fr.json`, `es.json`, `tr.json`).
2. Translate every value while keeping:
   - Placeholder tokens intact (`{app}`, `{count}`, `{host}`, `{pair}`, `{l1}`, `{l2}`, `{version}`).
   - Compact pill labels short (`tab.*`, `style.*`, `btn.*`) so buttons never clip or wrap inside the `552 pt` macOS HUD or `444 px` Browser Extension popup.
3. Optionally add a matching WebExtension store metadata file at `clients/browser/_locales/<lang>/messages.json`.
4. Run `python3 scripts/check-locales.py` to verify 1:1 key and `{placeholder}` parity against `locales/en.json`.
5. Open a pull request against `main` — both the Windows/Linux desktop app (`clients/desktop/src-tauri/build.rs`) and `Lektor.app` (`bundle-app.sh` + `L10n.swift`) automatically discover and bundle any validated `locales/<lang>.json` pack! Maintainers will verify layout widths across all surfaces.
