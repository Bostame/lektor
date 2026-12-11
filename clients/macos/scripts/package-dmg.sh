#!/usr/bin/env bash
set -euo pipefail

# Packages dist/Lektor.app into a clean drag-to-Applications macOS .dmg installer.
# Uses macOS built-in hdiutil (zero external dependencies).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${DIST_DIR}/Lektor.app"
VERSION="${1:-0.2.0}"
DMG_PATH="${DIST_DIR}/Lektor-macOS-arm64-v${VERSION}.dmg"
STAGE_DIR="$(mktemp -d)"

trap 'rm -rf "${STAGE_DIR}"' EXIT

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "ERROR: ${APP_BUNDLE} not found. Run 'make macos-bundle' first." >&2
  exit 1
fi

echo "==> Staging drag-to-Applications DMG..."
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/Lektor.app"
ln -s /Applications "${STAGE_DIR}/Applications"

rm -f "${DMG_PATH}"
hdiutil create \
  -volname "Lektor v${VERSION}" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}" >/dev/null

echo "✓ Created ${DMG_PATH} ($(du -h "${DMG_PATH}" | awk '{print $1}'))"
