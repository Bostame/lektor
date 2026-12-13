#!/usr/bin/env bash
# Fetch and SHA-256 verify the minimal Harper slim WebAssembly engine (Apache-2.0)
# for offline (<15 ms) English grammar & spelling in Lektor's MV3 Browser Extension.
set -euo pipefail

HARPER_VERSION="3.2.0"
TARBALL_URL="https://registry.npmjs.org/harper.js/-/harper.js-${HARPER_VERSION}.tgz"
EXPECTED_WASM_SHA256="af3652cd616d5c1b7833c3cafb4879b613474f8efc0f4b548296e5b1bdd77ece"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/clients/browser/vendor/harper"

verify_existing() {
  local wasm="${TARGET_DIR}/harper_wasm_slim_bg.wasm"
  if [[ -f "${wasm}" && -f "${TARGET_DIR}/index.js" && -f "${TARGET_DIR}/slimBinary.js" ]]; then
    local actual
    actual="$(shasum -a 256 "${wasm}" | awk '{print $1}')"
    if [[ "${actual}" == "${EXPECTED_WASM_SHA256}" ]]; then
      echo "✓ Harper WASM v${HARPER_VERSION} already verified in clients/browser/vendor/harper/"
      return 0
    fi
  fi
  return 1
}

if verify_existing; then
  exit 0
fi

echo "==> Fetching harper.js v${HARPER_VERSION} slim WASM (Apache-2.0)..."
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

curl -fsSL "${TARBALL_URL}" -o "${TMP_DIR}/harper.tgz"
tar -xzf "${TMP_DIR}/harper.tgz" -C "${TMP_DIR}"

WASM_SRC="${TMP_DIR}/package/dist/harper_wasm_slim_bg.wasm"
ACTUAL_SHA256="$(shasum -a 256 "${WASM_SRC}" | awk '{print $1}')"
if [[ "${ACTUAL_SHA256}" != "${EXPECTED_WASM_SHA256}" ]]; then
  echo "ERROR: SHA-256 mismatch for harper_wasm_slim_bg.wasm!" >&2
  echo "  Expected: ${EXPECTED_WASM_SHA256}" >&2
  echo "  Actual:   ${ACTUAL_SHA256}" >&2
  exit 1
fi

rm -rf "${TARGET_DIR}"
mkdir -p "${TARGET_DIR}"
cp "${TMP_DIR}/package/dist/harper_wasm_slim_bg.wasm" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist/slimBinary.js" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist/index.js" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist"/BinaryModule-*.js "${TARGET_DIR}/"
cp "${TMP_DIR}/package/LICENSE" "${TARGET_DIR}/LICENSE"

echo "✓ Installed & SHA-256 verified Harper WASM v${HARPER_VERSION} in clients/browser/vendor/harper/"
