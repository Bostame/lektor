---
name: maintainer-hitl-pass
description: >-
  Run a thorough maintainer-style Artificial HITL (Human-in-the-Loop) pass across
  Lektor's surfaces before opening/merging any non-trivial PR or cutting a release.
  Encodes real-world UX, Electron/clipboard, Wayland/GTK3, Gmail SPA, Light/Dark
  theme, German localization, and cross-surface parity checks distilled from
  maintainer HITL reviews.
---

# Lektor Maintainer-Style Artificial HITL Pass

Use this skill whenever running a pre-merge independent audit or the **HITL Regression & Functional Expert** role in the 5-Expert Pre-Release Gate (`docs/AUDIT_PLAYBOOK.md`).

## Mindset
- **Think like a daily multi-platform user, not a unit test:** Trace real workflows end-to-end across cold launch, hot re-summon, rapid switching, cancelled streams, and third-party apps (Electron editors like VS Code / eM Client, Gmail side-by-side compose, Ubuntu GNOME Wayland, Windows 11 MSIX, Chrome/Firefox/Edge).
- **Check sibling surfaces in lockstep:** Every UX, Settings, Onboarding, shortcut, or error-banner fix on Windows/Linux (`clients/desktop/`) MUST be checked against macOS (`clients/macos/`) and vice versa (`AGENTS.md` Invariant #9).
- **Never trust stale artifacts:** Before handing off to the human maintainer, verify fresh `dist/Lektor.app` and browser `.zip`s are rebuilt after the final edit.

---

## Mandatory Artificial HITL Checklist

### 1. Clipboard, Capture & Apply Integrity
- **Electron & non-AX apps (macOS):** After **Apply** (`pasteInto`) or **Copy**, verify `GlobalHotkeyManager.lastLektorPasteboardChangeCount` updates both synchronously and after async clipboard restore (guarded by `writtenChangeCount`), so the next `⌥⌘L` never mistakes the restored clipboard for a fresh user `⌘C`.
- **Selection Quick Button (macOS):** Clicking the quick button in Electron/non-AX apps must pass `allowClipboardFallback: false` so it captures the *highlighted* text instead of an older `⌘C` entry.
- **Desktop clipboard guard:** Clearing, editing, running `Fix All`, or clicking `Use as Input` must reset `lastSummonClipboard` so re-summoning never resurrects stale text.
- **Screenshot URI & secret safety:** Raw `file://` screenshot paths are ignored on auto-capture (UTF-8 safe); stored Lektor API keys in the clipboard are never pasted into the editor.

### 2. Shortcuts, Tab Switching & Hint Lifecycle
- **Fix shortcut (`⌥⌘L` / `Ctrl+Alt+L` / `Alt+Shift+L`):** Must switch back to the `Fix` tab on both hot and cold summon and clear stale Rewrite/Translate results so `Instant Hints` appear cleanly.
- **Instant Hints discipline:** Hints appear strictly on the `Fix` tab, hide while AI results or streaming are active, and restore cleanly if the result is dismissed or an AI Fix fails. Deletion hints format cleanly (`word ✕`).
- **Stream cancellation:** Cancelling or superseding an in-flight AI request must invalidate late deltas and never clobber a newer request's flush timer (`activeRewriteGeneration` / `activeRequestId`).

### 3. Settings, Routing & Engine Switcher UX
- **Completeness validation & pinned banner:** Saving incomplete Default Engine or Per-Action Routing credentials must be blocked with a clear validation message (pinned full-width above scrolled cards on Desktop) and explicit `Save` / `Cancel` draft rollback.
- **Collapsed routing & clean labels:** Per-Action Routing stays collapsed by default; provider badges render `Self-Hosted (<short-model>)` / `Ollama (<model>)` / `DeepL API` (never raw internal keys like `"homelab"`).
- **Session-only HUD Engine Switcher:** Switching engines from the HUD pill applies only to the active tab/session without mutating saved Settings defaults.
- **Ask Lektor & streaming:** Custom instructions preserve surrounding greetings/sign-offs while blocking off-topic/code-gen hijacks; streaming stalls time out cleanly without leaving the UI stuck.

### 4. Visual, Theme & Editorial Ink & Teal Parity
- **Color discipline:** Editorial Teal (`#0D9488` / `#2DD4BF` dark, `#0F766E` light) ONLY on active tab icons, toggles, and precision accents; calm neutral glass on ALL action buttons (zero solid green fill rectangles); Crimson Red (`#F87171` / `#B91C1C`) ONLY on Quit/Close & spelling/error states; Emerald (`#34D399` / `#047857`) + `✓` ONLY on Save/Done/Test success & Settings footer status icons.
- **Geometry, scroll & zero bounce:** Screen-adaptive widths `584 / 604 / 640` synced across macOS & Desktop; `0.75 pt` top-header hairline divider, bounded 3-zone Settings scroll clamped above the Dock, and wrapping `FlowWrapLayout` hints (`+N more`) on macOS; zero height-animating `withAnimation` or `animator().setFrame` on macOS top-anchored panels; Settings footer `[Check updates | ● Auto] vX.Y.Z` + icons and `Chrome · Edge · Firefox` onboarding links in parity.
- **Light & Dark themes:** Zero hardcoded dark-only colors (`#fff`, `#e5e7eb`, `rgba(255,255,255,...)`) without Light Mode overrides; zero native Aqua/OS blue dropdowns; cold launch with zero theme flash.

### 5. Multilingual & German (`Deutsch`) Realism
- **Zero clipping in German:** Check ~25–35% longer German labels (`Beheben`, Wayland Pin tooltip, Settings rows, footers) for zero truncation or unintended 2-line wrapping, and retain macOS-specific copy (`"menu bar"` / `"Menüleiste"`).
- **No unwanted translation:** `Fix` and `Rewrite` in `Auto` mode must NEVER translate; quoted foreign titles or mixed-language prose stay in the primary language.
- **1:1 catalog & spec parity:** `scripts/check-locales.py` and `scripts/check-spec-parity.py` must both pass.

### 6. Browser Extension Real-World Web Apps
- **Gmail / SPA layout shifts & surgical edits:** Closing a sibling Gmail compose window or toggling a sidebar must realign inline underlines and corner badge cleanly (`ResizeObserver` / `IntersectionObserver` + `rAF` scroll throttling + `isRuntimeAlive()`); surgical `Range` replacement must add zero extra spacing or scroll jumps; HUD opens side-by-side without covering the draft.
- **Keyboard & context-menu cold triggers:** Pressing `Alt+Shift+L`, using right-click context menu, or selecting with `Shift+Arrow`/`Ctrl+A` on a fresh page must trigger `ensureSiteContextLoaded()` so theme, language pair, engine switcher, and `selectionQuickButtonEnabled` are respected immediately.
- **Popup `?tab=1` pop-out & footer:** Properly centered (`html.is-tab-mode` + `body.is-tab-mode`) with RAM-only `chrome.storage.session` draft containing ZERO API keys/secrets; single-line footer (`white-space: nowrap`) and clean header `[|| Pause]` popover.

### 7. Platform, iOS Gateway & Performance Guardrails
- **Linux Wayland / GTK3:** Window height stays unlocked, keyring probes run off the GUI thread with RAM `Zeroizing` cache, and `libayatana-appindicator3` absence never panics.
- **macOS TCC & hot paths:** Post-update Accessibility refresh banner + detached post-quit `tccutil` reset stay intact; zero per-keystroke regex recompilation, zero idle global `scrollWheel` monitors while hidden, zero `@State` in AppKit panels.
- **iOS / Gateway & Rust CI parity:** `/v1/rewrite/plain` preserves iOS Live Text (`bplist00`/RTF/UTF-16) pasteboard decoding; when `cargo` is not local, visually inspect modified Rust lines for `cargo fmt` (`max_width = 100`), `clippy -D warnings`, `#![forbid(unsafe_code)]`, and zero non-test `.unwrap()`.

---

## Output Format
Report a concise, high-signal verdict:
- **PASS** with concrete verified behaviors per touched surface, OR
- **FAIL / CONDITIONAL PASS** listing each concrete defect with **severity**, **exact `file:line`**, **repro scenario**, and **recommended fix**.
