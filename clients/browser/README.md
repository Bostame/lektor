# Lektor Browser Extension (Chrome, Edge, Brave, Arc, Firefox)

A zero-dependency, minimalistic **Manifest V3** browser extension that brings Lektor inline rewrites & word-level diffs to **macOS, Windows, and Linux** in any web app (Gmail, GitHub, Slack Web, Notion, LinkedIn, etc.).

## Security Architecture
- All authenticated gateway requests run exclusively inside the **background service worker** (`background.js`), so web pages never see your `LEKTOR_API_KEY`.
- The inline diff popover renders inside an isolated **Shadow DOM** so it never clashes with host website CSS.

## Install Locally (30 Seconds)
1. Open `chrome://extensions` (or `edge://extensions` / `brave://extensions` / `arc://extensions`).
2. Toggle **Developer mode** ON.
3. Click **Load unpacked** and select `clients/browser/`.
4. Click the **Lektor** extension icon → enter your Gateway URL (e.g., `http://127.0.0.1:8090` or your WireGuard IP) and `LEKTOR_API_KEY` → **Test Connection**.

## Usage
- Select text in any text field or page and either:
  - Press **`Alt+Shift+L`**, or
  - **Right-click → Lektor → Fix Grammar / Improve Clarity / Make Concise / Professional / Casual**.
- Review the red/green inline diff and click **Accept (Replace)** to replace your text in place (preserving Undo!), **Copy**, or press **`Esc`** to dismiss.
