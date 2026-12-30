/**
 * Shared Browser Extension defaults and built-in provider presets (ESM).
 * Imported by both `background.js` and `popup.js` so settings defaults never drift.
 */

export const DEFAULTS = {
  connectionMode: "direct", // "direct" | "gateway"
  gatewayUrl: "http://127.0.0.1:8090",
  apiKey: "",
  directPreset: "ollama", // "ollama" | "custom" | "gemini" | "claude" | "openai" | "mistral"
  directBaseUrl: "",
  directApiKey: "",
  directModel: "",
  mode: "fix_grammar",
  language: "auto",
  primaryLanguage: "en",
  secondaryLanguage: "de",
  uiLanguage: "auto",
  themeMode: "auto",
  formality: "auto",
  provider: "",
  protectedTerms: [],
  rememberPerSiteTone: true,
  inlineUnderlines: true,
  selectionQuickButton: true,
  autoCheckUpdates: true,
  siteProfiles: {},
  pausedAll: false,
  pausedSites: [],
  fixRoute: "default",
  rewriteRoute: "default",
  translateRoute: "default",
  deeplApiKey: "",
  providerKeys: {},
  routeBaseUrls: {},
  routeModels: {},
  verifiedStatuses: {},
  fetchedModelsByRoute: {},
  gatewayProviders: [],
};

export const DIRECT_PRESETS = {
  ollama: {
    baseUrl: "http://127.0.0.1:11434/v1",
    model: "qwen2.5:7b-instruct",
  },
  custom: {
    baseUrl: "http://127.0.0.1:1234/v1",
    model: "local-model",
  },
  gemini: {
    baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai",
    model: "gemini-flash-lite-latest",
  },
  claude: {
    baseUrl: "https://api.anthropic.com",
    model: "claude-3-5-haiku-latest",
  },
  openai: {
    baseUrl: "https://api.openai.com/v1",
    model: "gpt-4o-mini",
  },
  mistral: {
    baseUrl: "https://api.mistral.ai/v1",
    model: "mistral-small-latest",
  },
};

export const MAX_AI_INPUT_CHARS = 8000;

export const CONTENT_SCRIPT_FILES = [
  "local_checker.js",
  "content/layout.js",
  "content/dom.js",
  "content/editable.js",
  "content/popover_styles.js",
  "content/index.js",
];
