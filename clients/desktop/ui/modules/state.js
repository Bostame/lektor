// Shared state, Tauri IPC bridge, provider metadata, and pure DOM/formatting helpers.

export const invoke = (cmd, args = {}) => {
  const api = window.__TAURI__?.core?.invoke;
  if (typeof api !== "function") {
    return Promise.reject(new Error("Tauri IPC bridge unavailable."));
  }
  return api(cmd, args);
};

export const BUILTIN_PRESETS = [
  { id: "de-email", label: "German Email (Sie)", pillar: "rewrite", tone: "professional", lang: "de", formality: "formal" },
  { id: "de-chat", label: "German Chat (du)", pillar: "rewrite", tone: "casual", lang: "de", formality: "informal" },
  { id: "en-concise", label: "Concise Update (EN)", pillar: "rewrite", tone: "concise", lang: "en", formality: "auto" },
  { id: "academic", label: "Academic Paper", pillar: "rewrite", tone: "academic", lang: "auto", formality: "formal" },
];

export const SVG_NS = "http://www.w3.org/2000/svg";

export const ROUTE_PROVIDER_META = {
  gateway: {
    label: "Self-Hosted Gateway",
    defaultUrl: "",
    defaultModel: "",
    urlField: "gateway_url",
    modelField: null,
    slot: "gateway",
    urlLabel: "Gateway URL",
    urlPlaceholder: "https://your-gateway.example.com",
    keyLabel: "Bearer API Key",
    keyPlaceholderKey: "placeholder.gatewayKey",
    keyPlaceholderFallback: "Paste LEKTOR_API_KEY…",
  },
  local: {
    label: "Local AI",
    defaultUrl: "",
    defaultModel: "",
    urlField: "local_base_url",
    modelField: "local_model",
    slot: null,
    urlLabel: "Base URL",
    urlPlaceholder: "http://127.0.0.1:11434/v1",
    modelPlaceholder: "qwen2.5:7b-instruct",
  },
  deepl: {
    label: "DeepL API",
    defaultUrl: "",
    defaultModel: "",
    urlField: "deepl_base_url",
    modelField: null,
    slot: "deepl",
    urlLabel: "Endpoint (optional)",
    urlPlaceholder: "Auto (Free :fx / Pro)",
    keyLabel: "API Key (Free :fx or Pro)",
    keyPlaceholderKey: "placeholder.deeplKey",
    keyPlaceholderFallback: "Paste DeepL API key…",
  },
  gemini: {
    label: "Gemini",
    defaultUrl: "https://generativelanguage.googleapis.com/v1beta/openai",
    defaultModel: "gemini-flash-lite-latest",
    urlField: "gemini_base_url",
    modelField: "gemini_model",
    slot: "gemini",
    urlLabel: "Base URL",
    urlPlaceholder: "https://generativelanguage.googleapis.com/v1beta/openai",
    modelPlaceholder: "gemini-flash-lite-latest",
    keyLabel: "Gemini API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Gemini API key…",
  },
  claude: {
    label: "Claude",
    defaultUrl: "https://api.anthropic.com",
    defaultModel: "claude-3-5-haiku-latest",
    urlField: "claude_base_url",
    modelField: "claude_model",
    slot: "claude",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.anthropic.com",
    modelPlaceholder: "claude-3-5-haiku-latest",
    keyLabel: "Claude API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Claude API key…",
  },
  openai: {
    label: "OpenAI",
    defaultUrl: "https://api.openai.com/v1",
    defaultModel: "gpt-4o-mini",
    urlField: "openai_base_url",
    modelField: "openai_model",
    slot: "openai",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.openai.com/v1",
    modelPlaceholder: "gpt-4o-mini",
    keyLabel: "OpenAI API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste OpenAI API key…",
  },
  mistral: {
    label: "Mistral",
    defaultUrl: "https://api.mistral.ai/v1",
    defaultModel: "mistral-small-latest",
    urlField: "mistral_base_url",
    modelField: "mistral_model",
    slot: "mistral",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.mistral.ai/v1",
    modelPlaceholder: "mistral-small-latest",
    keyLabel: "Mistral API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Mistral API key…",
  },
  custom: {
    label: "Custom API",
    defaultUrl: "",
    defaultModel: "",
    urlField: "custom_base_url",
    modelField: "custom_model",
    slot: "custom",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.example.com/v1",
    modelPlaceholder: "Model ID",
    keyLabel: "API Key (optional)",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Optional Bearer key…",
  },
};

export const state = {
  pillar: "fix",
  tone: "rephrase",
  language: "auto",
  formality: "auto",
  explain: false,
  diffMode: "diff",
  isPinned: true,
  isLoading: false,
  activeRequestId: 0,
  updateAvailableUrl: "",
  lastSummonClipboard: "",
  settings: null,
  hasKeys: {},
  languages: [],
  availableEngines: [],
  gatewayProviders: [],
  savedGatewayProviders: null,
  engineOverride: { fix: null, rewrite: null, translate: null },
  platform: {
    os: "linux",
    is_wayland: false,
    version: "0.9.1",
    shortcut_prefix: "Alt+Shift",
    can_setup_gnome_shortcuts: false,
    gnome_shortcuts_installed: false,
    ocr_available: true,
    cli_command: "lektor-desktop",
  },
  currentImageFp: null,
  lastExtractedImageFp: null,
  lastResult: null,
  streamingText: "",
  lastLocalHints: [],
  undoStack: [],
  draftSettings: null,
  pendingRouteKeys: {},
  routeTestResults: {},
  onboardChoice: "offline",
  onboardStep: 0,
  onboardLocalDetected: false,
  onboardLocalServers: [],
  onboardLocalRuntime: "ollama",
  ollamaRunning: false,
  ollamaSystemRamGb: 0,
  ollamaPullingModel: null,
  activeView: "hudView",
  settingsTab: "engines",
  termsDrawerOpen: false,
  locale: {},
};

export const $ = (id) => document.getElementById(id);

export function t(key, fallback) {
  return (state.locale && state.locale[key]) || fallback;
}

export function setText(id, text) {
  const el = $(id);
  if (el) el.textContent = text;
}

export function formatConnectedProviders(count) {
  if (count === 1) return t("status.connectedProviderOne", "● Connected · 1 provider");
  return t("status.connectedProviders", "● Connected · {n} providers").replace("{n}", String(count));
}

export function formatConnectedModels(count) {
  if (count === 1) return t("status.connectedModelOne", "● Connected (1 model)");
  return t("status.connectedModels", "● Connected ({n} models)").replace("{n}", String(count));
}

export function formatLocalModels(name, count) {
  const tpl =
    count === 1
      ? t("status.localModelOne", "● {name} · 1 model")
      : t("status.localModels", "● {name} · {n} models");
  return tpl.replace("{name}", name).replace("{n}", String(count));
}

export function setStatus(id, text, kind = "") {
  const el = $(id);
  if (!el) return;
  el.textContent = text || "";
  el.classList.toggle("status-ok", kind === "ok");
  el.classList.toggle("status-err", kind === "err");
}

export function formatGatewayProviderLabel(p) {
  const base = (p.label || "").trim() || (p.id || "").trim();
  const model = (p.model || "").trim();
  if (!model || base.toLowerCase().includes(model.toLowerCase())) {
    return base;
  }
  return `${base} (${model})`;
}

export function syncPinButton() {
  const btn = $("pinBtn");
  if (!btn) return;
  btn.classList.toggle("active-accent", state.isPinned);
  btn.setAttribute("aria-pressed", String(state.isPinned));
  if (state.platform?.is_wayland) {
    btn.title = state.isPinned
      ? t(
          "tooltip.unpinWayland",
          "Kept open when clicking away — click to auto-hide (for Always on Top on Wayland, use Alt+Space)"
        )
      : t(
          "tooltip.pinWayland",
          "Auto-hides when clicking away — click to keep open (Wayland blocks Always on Top; use Alt+Space)"
        );
  } else {
    btn.title = state.isPinned
      ? t("tooltip.unpin", "Pinned on top — click to auto-hide when clicking another app")
      : t("tooltip.pin", "Auto-hides when clicking away — click to pin window on top");
  }
}

export function toggleHidden(id, hide) {
  const el = $(id);
  if (el) el.classList.toggle("hidden", Boolean(hide));
}

export function applyTheme(themeChoice) {
  const valid = themeChoice === "dark" || themeChoice === "light" ? themeChoice : "auto";
  document.documentElement.setAttribute("data-theme", valid);
}

export function activeMode() {
  if (state.pillar === "fix") return "fix_grammar";
  if (state.pillar === "translate") return "translate";
  return state.tone;
}

export function effectiveEngineId() {
  const ov = state.engineOverride[state.pillar];
  if (ov) return ov;
  const routed = state.settings?.routing?.[state.pillar];
  const base = routed && routed !== "default" ? routed : state.settings?.default_engine || "offline";
  if (base === "gateway" && state.gatewayProviders.length > 0) {
    const chosen = state.settings?.gateway_provider?.trim();
    if (chosen && state.gatewayProviders.some((p) => p.id === chosen)) {
      return `gateway:${chosen}`;
    }
    const def = state.gatewayProviders.find((p) => p.is_default) || state.gatewayProviders[0];
    if (def) return `gateway:${def.id}`;
  }
  return base;
}

export function createResetIconSvg() {
  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("class", "ico ico-xs");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.5");
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS(SVG_NS, "path");
  path.setAttribute("d", "M3.5 8a4.5 4.5 0 1 0 1.2-3.1L3 6.5M3 3.5v3h3");
  path.setAttribute("stroke-linecap", "round");
  path.setAttribute("stroke-linejoin", "round");
  svg.appendChild(path);
  return svg;
}
