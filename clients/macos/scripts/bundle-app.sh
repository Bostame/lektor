#!/usr/bin/env bash
set -euo pipefail

# Builds a clean, minimalistic macOS menu-bar app bundle: dist/Lektor.app
# Runs with LSUIElement=true (no Dock clutter, no terminal window required).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${MACOS_DIR}/../.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${DIST_DIR}/Lektor.app"
APP_VERSION="${LEKTOR_VERSION:-0.9.1}"

echo "==> Building LektorMac Universal Binary (arm64 + x86_64, release)..."
cd "${MACOS_DIR}"
swift build -c release --arch arm64 --arch x86_64 "$@"

BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 "$@" --show-bin-path 2>/dev/null || true)"
BIN_PATH=""
for candidate in \
  "${BIN_DIR}/LektorMac" \
  "${MACOS_DIR}/.build/out/Products/Release/LektorMac" \
  "${MACOS_DIR}/.build/apple/Products/Release/LektorMac" \
  "${MACOS_DIR}/.build/release/LektorMac"; do
  if [[ -n "${candidate}" && -f "${candidate}" ]]; then
    BIN_PATH="${candidate}"
    break
  fi
done
if [[ -z "${BIN_PATH}" || ! -f "${BIN_PATH}" ]]; then
  echo "ERROR: Could not locate compiled LektorMac binary." >&2
  exit 1
fi
echo "    Binary: ${BIN_PATH}"
echo "    Architectures: $(lipo -archs "${BIN_PATH}")"

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"
cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/LektorMac"
chmod +x "${APP_BUNDLE}/Contents/MacOS/LektorMac"
if [[ -f "${REPO_ROOT}/assets/AppIcon.icns" ]]; then
  cp "${REPO_ROOT}/assets/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi
if [[ -f "${REPO_ROOT}/assets/MenuBarIcon.png" ]]; then
  cp "${REPO_ROOT}/assets/MenuBarIcon.png" "${APP_BUNDLE}/Contents/Resources/MenuBarIcon.png"
fi
cp "${REPO_ROOT}/LICENSE" "${APP_BUNDLE}/Contents/Resources/LICENSE"
cp "${REPO_ROOT}/NOTICE" "${APP_BUNDLE}/Contents/Resources/NOTICE"
cp "${REPO_ROOT}/THIRD_PARTY_LICENSES.md" "${APP_BUNDLE}/Contents/Resources/THIRD_PARTY_LICENSES.md"
if [[ -d "${REPO_ROOT}/locales" ]]; then
  mkdir -p "${APP_BUNDLE}/Contents/Resources/locales"
  cp "${REPO_ROOT}/locales/"*.json "${APP_BUNDLE}/Contents/Resources/locales/" 2>/dev/null || true
fi

cat > "${APP_BUNDLE}/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Lektor</string>
    <key>CFBundleDisplayName</key>
    <string>Lektor</string>
    <key>CFBundleIdentifier</key>
    <string>dev.lektor.mac</string>
    <key>CFBundleVersion</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Md Bayazid Bostame and Lektor Contributors. Apache-2.0 License.</string>
    <key>CFBundleExecutable</key>
    <string>LektorMac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Lektor: Fix</string>
            </dict>
            <key>NSMessage</key>
            <string>lektorFixService</string>
            <key>NSPortName</key>
            <string>Lektor</string>
            <key>NSRequiredContext</key>
            <dict/>
            <key>NSSendTypes</key>
            <array>
                <string>public.utf8-plain-text</string>
                <string>NSStringPboardType</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Lektor: Rewrite</string>
            </dict>
            <key>NSMessage</key>
            <string>lektorRewriteService</string>
            <key>NSPortName</key>
            <string>Lektor</string>
            <key>NSRequiredContext</key>
            <dict/>
            <key>NSSendTypes</key>
            <array>
                <string>public.utf8-plain-text</string>
                <string>NSStringPboardType</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Lektor: Translate</string>
            </dict>
            <key>NSMessage</key>
            <string>lektorTranslateService</string>
            <key>NSPortName</key>
            <string>Lektor</string>
            <key>NSRequiredContext</key>
            <dict/>
            <key>NSSendTypes</key>
            <array>
                <string>public.utf8-plain-text</string>
                <string>NSStringPboardType</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

SIGN_IDENTITY="${LEKTOR_SIGN_IDENTITY:--}"
echo "==> Code-signing ${APP_BUNDLE} (identity: ${SIGN_IDENTITY})..."
codesign --force --deep --sign "${SIGN_IDENTITY}" --identifier dev.lektor.mac "${APP_BUNDLE}"

echo "==> Done! Launch with:"
echo "    open \"${APP_BUNDLE}\""
echo "    (Or drag ${APP_BUNDLE} into /Applications)"
