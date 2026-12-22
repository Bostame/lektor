#!/usr/bin/env bash
set -euo pipefail

# Packages dist/Lektor.app into a clean drag-to-Applications macOS .dmg installer.
# Uses macOS built-in hdiutil (zero external dependencies).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${DIST_DIR}/Lektor.app"
VERSION="${1:-0.7.5}"
ARCH_LABEL="arm64"
if [[ -f "${APP_BUNDLE}/Contents/MacOS/LektorMac" ]] && lipo -archs "${APP_BUNDLE}/Contents/MacOS/LektorMac" 2>/dev/null | grep -q "x86_64" && lipo -archs "${APP_BUNDLE}/Contents/MacOS/LektorMac" 2>/dev/null | grep -q "arm64"; then
  ARCH_LABEL="Universal"
fi
DMG_PATH="${DIST_DIR}/Lektor-macOS-${ARCH_LABEL}-v${VERSION}.dmg"
STAGE_DIR="$(mktemp -d)"

trap 'rm -rf "${STAGE_DIR}"' EXIT

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "ERROR: ${APP_BUNDLE} not found. Run 'make macos-bundle' first." >&2
  exit 1
fi

echo "==> Staging drag-to-Applications DMG..."
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/Lektor.app"
ln -s /Applications "${STAGE_DIR}/Applications"
if [[ -f "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" ]]; then
  cp "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" "${STAGE_DIR}/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "${STAGE_DIR}" 2>/dev/null || true
  fi
fi

rm -f "${DMG_PATH}"
hdiutil create \
  -volname "Lektor v${VERSION}" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}" >/dev/null

echo "✓ Created ${DMG_PATH} ($(du -h "${DMG_PATH}" | awk '{print $1}'))"
