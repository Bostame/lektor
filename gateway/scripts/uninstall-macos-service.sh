#!/usr/bin/env bash
set -euo pipefail

LABEL="dev.lektor.gateway"
PLIST_PATH="${HOME}/Library/LaunchAgents/${LABEL}.plist"
UID_NUM="$(id -u)"

launchctl bootout "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
rm -f "${PLIST_PATH}"

echo "✓ Lektor Gateway background service stopped & removed (${LABEL})"
