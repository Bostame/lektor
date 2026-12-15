#!/usr/bin/env bash
set -euo pipefail

# Prints copy-paste-ready iOS / iPadOS Shortcut URLs & headers using your host LAN IP
# (or a custom WireGuard IP passed as $1) and your local .env LEKTOR_API_KEY.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
ENV_FILE="${REPO_ROOT}/.env"

HOST_IP="${1:-}"
if [[ -z "${HOST_IP}" ]]; then
  HOST_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || echo "127.0.0.1")"
fi

API_KEY=""
if [[ -f "${ENV_FILE}" ]]; then
  API_KEY="$(grep -E '^LEKTOR_API_KEY=' "${ENV_FILE}" | cut -d= -f2- || true)"
fi

echo "=================================================================="
echo "  Lektor — iOS / iPadOS Shortcut Quick Setup"
echo "=================================================================="
echo ""
echo "Recommended (1-Click Zero-Secret Template):"
echo "  Download Lektor.shortcut from GitHub Releases or clients/ios-shortcuts/Lektor.shortcut."
echo "  When Apple Shortcuts prompts during import, enter:"
echo "    Gateway URL: https://lektor.yourdomain.com (or http://${HOST_IP}:8090 on LAN)"
if [[ -n "${API_KEY}" ]]; then
  echo "    API Key:     ${API_KEY}"
else
  echo "    API Key:     <your-LEKTOR_API_KEY>"
fi
echo ""
echo "Manual 3-Action Fallback (LAN / WireGuard):"
echo "Host Address: http://${HOST_IP}:8090"
echo ""
echo "1) Open Apple Shortcuts on your iPhone/iPad -> '+' -> Name: Lektor Fix"
echo "   Tap (i) -> Enable 'Show in Share Sheet' (accept Text)."
echo ""
echo "2) Add Action: 'Get Contents of URL'"
echo "   Method:  POST"
echo "   URL (Auto EN/DE Fix):"
echo "     http://${HOST_IP}:8090/v1/rewrite/plain?mode=fix_grammar&language=auto"
echo ""
echo "   Optional URL (German Formal Sie Email):"
echo "     http://${HOST_IP}:8090/v1/rewrite/plain?mode=professional&language=de&formality=formal"
echo ""
echo "   Optional URL (Rephrase):"
echo "     http://${HOST_IP}:8090/v1/rewrite/plain?mode=rephrase&language=auto"
echo ""
echo "   Optional URL (Translate EN <-> DE, auto-flip):"
echo "     http://${HOST_IP}:8090/v1/rewrite/plain?mode=translate&language=auto"
echo ""
echo "   Headers:"
echo "     Content-Type:  text/plain"
if [[ -n "${API_KEY}" ]]; then
  echo "     Authorization: Bearer ${API_KEY}"
else
  echo "     Authorization: Bearer <your-LEKTOR_API_KEY>"
fi
echo ""
echo "   Request Body: File -> select 'Shortcut Input' (or 'Clipboard' for Back Tap)"
echo ""
echo "3) Add Action: 'Copy to Clipboard' (Input: Contents of URL)"
echo "4) Add Action: 'Show Notification' ('Lektor: Ready to paste')"
echo "=================================================================="
