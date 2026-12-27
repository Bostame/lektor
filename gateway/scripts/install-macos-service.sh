#!/usr/bin/env bash
set -euo pipefail

# Installs lektor-gateway as a silent macOS LaunchAgent (~40 MB RAM).
# Starts automatically at login with zero terminal windows required.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATEWAY_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${GATEWAY_DIR}/.." && pwd)"
UVICORN_BIN="${GATEWAY_DIR}/.venv/bin/uvicorn"

if [[ ! -x "${UVICORN_BIN}" ]]; then
  echo "ERROR: ${UVICORN_BIN} not found. Run 'make gateway-install' first." >&2
  exit 1
fi

LABEL="dev.lektor.gateway"
AGENTS_DIR="${HOME}/Library/LaunchAgents"
LOGS_DIR="${HOME}/Library/Logs"
PLIST_PATH="${AGENTS_DIR}/${LABEL}.plist"
LOG_PATH="${LOGS_DIR}/lektor-gateway.log"

mkdir -p "${AGENTS_DIR}" "${LOGS_DIR}"

cat > "${PLIST_PATH}" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${UVICORN_BIN}</string>
        <string>lektor_gateway.main:create_app</string>
        <string>--factory</string>
        <string>--host</string>
        <string>127.0.0.1</string>
        <string>--port</string>
        <string>8090</string>
        <string>--no-access-log</string>
    </array>
    <key>WorkingDirectory</key>
    <string>${REPO_ROOT}</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${LOG_PATH}</string>
    <key>StandardErrorPath</key>
    <string>${LOG_PATH}</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
launchctl bootout "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
launchctl bootstrap "gui/${UID_NUM}" "${PLIST_PATH}"
launchctl kickstart -k "gui/${UID_NUM}/${LABEL}"

echo "✓ Lektor Gateway background service installed & started (${LABEL})"
echo "  Plist: ${PLIST_PATH}"
echo "  Logs:  ${LOG_PATH}"
