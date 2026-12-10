#!/usr/bin/env bash
set -euo pipefail

GATEWAY_URL="${1:-http://127.0.0.1:8090}"
API_KEY="${2:-}"

AUTH_ARGS=()
if [[ -n "$API_KEY" ]]; then
  AUTH_ARGS=(-H "Authorization: Bearer ${API_KEY}")
fi

echo "==> 1. Liveness (/healthz)"
curl -fsS "${GATEWAY_URL}/healthz" && echo ""

echo "==> 2. Readiness (/readyz)"
curl -fsS "${GATEWAY_URL}/readyz" && echo ""

echo "==> 3. Configured Providers (/v1/providers)"
curl -fsS "${AUTH_ARGS[@]}" "${GATEWAY_URL}/v1/providers" && echo ""

echo "==> 4. Plain-Text Rewrite (iOS Shortcut simulation — English)"
curl -fsS -X POST "${AUTH_ARGS[@]}" \
  -H "Content-Type: text/plain" \
  --data-raw "I has went to the store yesterday and buyed milk." \
  "${GATEWAY_URL}/v1/rewrite/plain?mode=fix_grammar&language=auto"
echo ""

echo "==> 5. Plain-Text Rewrite (iOS Shortcut simulation — German Formal)"
curl -fsS -X POST "${AUTH_ARGS[@]}" \
  -H "Content-Type: text/plain" \
  --data-raw "hallo, ich wollte fragen ob sie mir die datei senden koennen." \
  "${GATEWAY_URL}/v1/rewrite/plain?mode=professional&language=de&formality=formal"
echo ""
