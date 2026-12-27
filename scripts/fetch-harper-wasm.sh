#!/usr/bin/env bash
# Fetch and SHA-256 verify the minimal Harper slim WebAssembly engine (Apache-2.0)
# for offline (<15 ms) English grammar & spelling in Lektor's MV3 Browser Extension.
set -euo pipefail

HARPER_VERSION="3.2.0"
TARBALL_URL="https://registry.npmjs.org/harper.js/-/harper.js-${HARPER_VERSION}.tgz"
EXPECTED_WASM_SHA256="af3652cd616d5c1b7833c3cafb4879b613474f8efc0f4b548296e5b1bdd77ece"
EXPECTED_INDEX_SHA256="c7fb5d3cab31ef4a1443ff6867acc69a2ac3b56d02e6f017051a4ce1cd9149c5"
EXPECTED_SLIM_SHA256="7468ee5fd91725110cd0e989aac386bf0c3d136990249ecc193a0b4fba339818"
EXPECTED_BINMOD_NAME="BinaryModule-DMhzYB6c.js"
EXPECTED_BINMOD_SHA256="77a73fbcc2cad3b04535a12cd03675c3be8ba20b896aba3821d99d4307f416b3"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/clients/browser/vendor/harper"

verify_file_sha256() {
  local file="$1"
  local expected="$2"
  [[ -f "${file}" ]] || return 1
  local actual
  if command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "${file}" | awk '{print $1}')"
  else
    actual="$(sha256sum "${file}" | awk '{print $1}')"
  fi
  [[ "${actual}" == "${expected}" ]]
}

verify_existing() {
  if verify_file_sha256 "${TARGET_DIR}/harper_wasm_slim_bg.wasm" "${EXPECTED_WASM_SHA256}" \
    && verify_file_sha256 "${TARGET_DIR}/index.js" "${EXPECTED_INDEX_SHA256}" \
    && verify_file_sha256 "${TARGET_DIR}/slimBinary.js" "${EXPECTED_SLIM_SHA256}" \
    && verify_file_sha256 "${TARGET_DIR}/${EXPECTED_BINMOD_NAME}" "${EXPECTED_BINMOD_SHA256}"; then
    echo "✓ Harper WASM + JS glue v${HARPER_VERSION} already SHA-256 verified in clients/browser/vendor/harper/"
    return 0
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

for entry in \
  "harper_wasm_slim_bg.wasm:${EXPECTED_WASM_SHA256}" \
  "index.js:${EXPECTED_INDEX_SHA256}" \
  "slimBinary.js:${EXPECTED_SLIM_SHA256}" \
  "${EXPECTED_BINMOD_NAME}:${EXPECTED_BINMOD_SHA256}"; do
  fname="${entry%%:*}"
  expected="${entry#*:}"
  src="${TMP_DIR}/package/dist/${fname}"
  if ! verify_file_sha256 "${src}" "${expected}"; then
    echo "ERROR: SHA-256 mismatch for ${fname}!" >&2
    exit 1
  fi
done

rm -rf "${TARGET_DIR}"
mkdir -p "${TARGET_DIR}"
cp "${TMP_DIR}/package/dist/harper_wasm_slim_bg.wasm" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist/slimBinary.js" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist/index.js" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/dist/${EXPECTED_BINMOD_NAME}" "${TARGET_DIR}/"
cp "${TMP_DIR}/package/LICENSE" "${TARGET_DIR}/LICENSE"

echo "✓ Installed & SHA-256 verified Harper WASM + JS glue v${HARPER_VERSION} in clients/browser/vendor/harper/"
