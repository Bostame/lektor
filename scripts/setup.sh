#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# Lektor Guided Interactive Installer (Cross-Platform Open-Source Setup)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OS_NAME="$(uname -s)"

bold() { printf "\033[1m%s\033[0m\n" "$1"; }
info() { printf "\033[36m%s\033[0m\n" "$1"; }
ok()   { printf "\033[32m✓ %s\033[0m\n" "$1"; }
warn() { printf "\033[33m! %s\033[0m\n" "$1"; }

ask_yn() {
  local prompt="$1"
  local default="${2:-Y}"
  local reply
  if [[ "$default" == "Y" ]]; then
    read -r -p "${prompt} [Y/n]: " reply
    reply="${reply:-Y}"
  else
    read -r -p "${prompt} [y/N]: " reply
    reply="${reply:-N}"
  fi
  [[ "$reply" =~ ^[Yy]$ ]]
}

clear 2>/dev/null || true
bold "=================================================================="
bold "  Lektor — Guided Open-Source Setup"
bold "=================================================================="
echo ""
info "PRIVACY & PERMISSIONS DISCLOSURE"
cat << 'EOF'
  1. Zero Telemetry: Lektor NEVER collects, tracks, or logs your text
     or usage data anywhere.
  2. Local-First (0 ms): Spelling, formatting, indentation, and basic
     grammar checks run 100% offline on your device.
  3. On-Demand AI: When you trigger AI Rewrite, the text you submit is
     sent ONLY to the AI backend YOU choose:
       - Self-Hosted (Ollama/vLLM): 100% private on your own network.
       - Cloud API (Gemini/OpenAI/Claude/Mistral/DeepL): sent to that API so
         the model can return the rewritten text under its privacy policy.
  4. Permissions: Every OS/browser permission is optional and explained
     before you enable it (full details in PRIVACY.md).
EOF
echo ""

if ! ask_yn "Do you acknowledge this data flow and want to continue?" "Y"; then
  echo "Setup cancelled."
  exit 0
fi

# -----------------------------------------------------------------------------
# Step 1: Configure .env (AI Provider + Local Bearer Token)
# -----------------------------------------------------------------------------
echo ""
bold "Step 1/4 — Configure AI Provider (.env)"
ENV_FILE="${REPO_ROOT}/.env"
WRITE_ENV=true
if [[ -f "${ENV_FILE}" ]]; then
  warn "An existing .env file was found at ${ENV_FILE}."
  if ! ask_yn "Overwrite existing .env?" "N"; then
    WRITE_ENV=false
    ok "Keeping existing .env"
  fi
fi

GENERATED_KEY=""
if [[ "${WRITE_ENV}" == true ]]; then
  echo "Choose your default AI provider (you can add more anytime in .env):"
  echo "  1) Self-Hosted AI (Ollama / vLLM / llama.cpp — 100% local & private)"
  echo "  2) Google Gemini API (Free tier available via Google AI Studio)"
  echo "  3) OpenAI / Codex API"
  echo "  4) Anthropic Claude API"
  echo "  5) Mistral AI API (strong for European languages & German)"
  read -r -p "Select [1-5] (default 1): " PROVIDER_CHOICE
  PROVIDER_CHOICE="${PROVIDER_CHOICE:-1}"

  if command -v openssl >/dev/null 2>&1; then
    GENERATED_KEY="lektor-$(openssl rand -hex 16)"
  else
    GENERATED_KEY="lektor-$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
  fi

  DEFAULT_PROVIDER="self-hosted"
  LLM_BASE_URL="http://127.0.0.1:11434/v1"
  LLM_MODEL="qwen2.5:7b-instruct"
  EXTRA_KEY_NAME=""
  EXTRA_KEY_VALUE=""
  EXTRA_MODEL_LINE=""

  case "${PROVIDER_CHOICE}" in
    1)
      DEFAULT_PROVIDER="self-hosted"
      read -r -p "Self-Hosted OpenAI-compatible URL [http://127.0.0.1:11434/v1]: " input_url
      LLM_BASE_URL="${input_url:-http://127.0.0.1:11434/v1}"
      read -r -p "Self-Hosted model name [qwen2.5:7b-instruct]: " input_model
      LLM_MODEL="${input_model:-qwen2.5:7b-instruct}"
      ;;
    2)
      DEFAULT_PROVIDER="gemini"
      read -r -s -p "Google AI Studio API key: " api_secret; echo ""
      EXTRA_KEY_NAME="LEKTOR_GEMINI_API_KEY"
      EXTRA_KEY_VALUE="${api_secret}"
      EXTRA_MODEL_LINE="LEKTOR_GEMINI_MODEL=gemini-flash-lite-latest"
      ;;
    3)
      DEFAULT_PROVIDER="openai"
      read -r -s -p "OpenAI API key: " api_secret; echo ""
      EXTRA_KEY_NAME="LEKTOR_OPENAI_API_KEY"
      EXTRA_KEY_VALUE="${api_secret}"
      EXTRA_MODEL_LINE="LEKTOR_OPENAI_MODEL=gpt-4o-mini"
      ;;
    4)
      DEFAULT_PROVIDER="claude"
      read -r -s -p "Anthropic API key: " api_secret; echo ""
      EXTRA_KEY_NAME="LEKTOR_ANTHROPIC_API_KEY"
      EXTRA_KEY_VALUE="${api_secret}"
      EXTRA_MODEL_LINE="LEKTOR_ANTHROPIC_MODEL=claude-3-5-haiku-latest"
      ;;
    5)
      DEFAULT_PROVIDER="mistral"
      read -r -s -p "Mistral API key: " api_secret; echo ""
      EXTRA_KEY_NAME="LEKTOR_MISTRAL_API_KEY"
      EXTRA_KEY_VALUE="${api_secret}"
      EXTRA_MODEL_LINE="LEKTOR_MISTRAL_MODEL=mistral-small-latest"
      ;;
  esac

  {
    printf '%s\n' "LEKTOR_HOST=127.0.0.1"
    printf '%s\n' "LEKTOR_PORT=8090"
    printf '%s\n' "LEKTOR_LOG_LEVEL=INFO"
    printf 'LEKTOR_API_KEY=%s\n' "${GENERATED_KEY}"
    printf 'LEKTOR_DEFAULT_PROVIDER=%s\n' "${DEFAULT_PROVIDER}"
    printf 'LEKTOR_LLM_BASE_URL=%s\n' "${LLM_BASE_URL}"
    printf '%s\n' "LEKTOR_LLM_API_KEY=ollama"
    printf 'LEKTOR_LLM_MODEL=%s\n' "${LLM_MODEL}"
    if [[ -n "${EXTRA_KEY_NAME}" ]]; then
      printf '%s=%s\n' "${EXTRA_KEY_NAME}" "${EXTRA_KEY_VALUE}"
      printf '%s\n' "${EXTRA_MODEL_LINE}"
    fi
  } > "${ENV_FILE}"
  chmod 600 "${ENV_FILE}"
  ok "Created ${ENV_FILE} (chmod 600, gitignored)"
else
  GENERATED_KEY="$(grep -E '^LEKTOR_API_KEY=' "${ENV_FILE}" | cut -d= -f2- || true)"
fi

# -----------------------------------------------------------------------------
# Step 2: Install Isolated Gateway Environment (+ Optional Background Service)
# -----------------------------------------------------------------------------
echo ""
bold "Step 2/4 — Install Lektor Gateway (Isolated Python .venv)"
if ask_yn "Install/update the isolated gateway virtual environment?" "Y"; then
  (cd "${REPO_ROOT}" && make gateway-install)
  ok "Gateway installed in gateway/.venv"
fi

if [[ "${OS_NAME}" == "Darwin" ]]; then
  if ask_yn "Install Lektor Gateway as a silent macOS background service (auto-starts at login)?" "Y"; then
    bash "${REPO_ROOT}/gateway/scripts/install-macos-service.sh"
  else
    info "You can start it anytime with: make gateway-dev (or docker compose up -d)"
  fi
else
  info "Start the gateway anytime with: docker compose up -d --build (or make gateway-dev)"
fi

# -----------------------------------------------------------------------------
# Step 3: Optional macOS Menu Bar App (Lektor.app)
# -----------------------------------------------------------------------------
if [[ "${OS_NAME}" == "Darwin" ]]; then
  echo ""
  bold "Step 3/4 — Native macOS App (Lektor.app)"
  if ask_yn "Build and install Lektor.app into /Applications?" "Y"; then
    bash "${REPO_ROOT}/clients/macos/scripts/bundle-app.sh"
    rm -rf /Applications/Lektor.app
    cp -R "${REPO_ROOT}/dist/Lektor.app" /Applications/Lektor.app
    ok "Installed /Applications/Lektor.app"
    echo ""
    info "Optional macOS Accessibility Permission:"
    echo "  Only needed if you want global hotkey (⌥⌘L) auto-capture and one-click Apply."
    echo "  Lektor never monitors keystrokes in the background."
    if ask_yn "Open macOS Accessibility Settings & launch Lektor.app now?" "Y"; then
      open /Applications/Lektor.app
      open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    fi
  fi
fi

# -----------------------------------------------------------------------------
# Step 4: Optional Browser Extension (Chrome / Brave / Edge / Arc / Firefox)
# -----------------------------------------------------------------------------
echo ""
bold "Step 4/4 — Browser Extension (Chrome, Brave, Edge, Arc, Firefox)"
if ask_yn "Do you want instructions to install the Browser Extension?" "Y"; then
  EXT_PATH="${REPO_ROOT}/clients/browser"
  echo ""
  echo "  1. Open chrome://extensions (or brave:// / edge:// / arc://extensions)"
  echo "  2. Toggle 'Developer mode' ON and click 'Load unpacked'"
  echo "  3. Select folder: ${EXT_PATH}"
  echo "  4. Click the Lektor extension icon and enter:"
  echo "       Gateway URL: http://127.0.0.1:8090"
  if [[ -n "${GENERATED_KEY}" ]]; then
    echo "       API Key:     ${GENERATED_KEY}"
  fi
  if [[ "${OS_NAME}" == "Darwin" ]] && ask_yn "Reveal clients/browser in Finder?" "N"; then
    open "${EXT_PATH}"
  fi
fi

echo ""
bold "=================================================================="
ok "Lektor setup complete!"
echo "  • Gateway health:  http://127.0.0.1:8090/healthz"
echo "  • Web App (PWA):   http://127.0.0.1:8090/app"
echo "  • iOS Shortcuts:   clients/ios-shortcuts/README.md"
echo "  • Privacy policy:  PRIVACY.md"
bold "=================================================================="
