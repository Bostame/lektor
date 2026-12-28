const SVG_NS = "http://www.w3.org/2000/svg";

const DEFAULTS = {
  connectionMode: "direct",
  gatewayUrl: "http://127.0.0.1:8090",
  apiKey: "",
  directPreset: "ollama",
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

const PRESET_DEFAULTS = {
  ollama: { baseUrl: "http://127.0.0.1:11434/v1", model: "qwen2.5:7b-instruct" },
  custom: { baseUrl: "http://127.0.0.1:1234/v1", model: "local-model" },
  gemini: { baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-flash-lite-latest" },
  claude: { baseUrl: "https://api.anthropic.com", model: "claude-3-5-haiku-latest" },
  openai: { baseUrl: "https://api.openai.com/v1", model: "gpt-4o-mini" },
  mistral: { baseUrl: "https://api.mistral.ai/v1", model: "mistral-small-latest" },
};

const ROUTE_META = {
  gateway: { label: "Self-Hosted Gateway", placeholder: "Bearer API Key…", needsKey: true, needsUrl: true, defaultUrl: "http://127.0.0.1:8090" },
  deepl: { label: "DeepL API (Free :fx or Pro)", placeholder: "Paste DeepL auth key…", needsKey: true, needsUrl: false },
  gemini: { label: "Gemini", placeholder: "Paste Gemini API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.gemini.baseUrl, defaultModel: PRESET_DEFAULTS.gemini.model },
  claude: { label: "Claude", placeholder: "Paste Claude API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.claude.baseUrl, defaultModel: PRESET_DEFAULTS.claude.model },
  openai: { label: "OpenAI", placeholder: "Paste OpenAI API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.openai.baseUrl, defaultModel: PRESET_DEFAULTS.openai.model },
  mistral: { label: "Mistral", placeholder: "Paste Mistral API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.mistral.baseUrl, defaultModel: PRESET_DEFAULTS.mistral.model },
  ollama: { label: "Local AI", placeholder: "http://127.0.0.1:11434/v1", needsKey: false, needsUrl: true, defaultUrl: PRESET_DEFAULTS.ollama.baseUrl, defaultModel: PRESET_DEFAULTS.ollama.model },
  custom: { label: "Custom Server", placeholder: "Optional Bearer key…", needsKey: true, needsUrl: true, defaultUrl: PRESET_DEFAULTS.custom.baseUrl, defaultModel: PRESET_DEFAULTS.custom.model },
};

const fields = Object.keys(DEFAULTS).filter(
  (k) =>
    k !== "protectedTerms" &&
    k !== "rememberPerSiteTone" &&
    k !== "inlineUnderlines" &&
    k !== "selectionQuickButton" &&
    k !== "autoCheckUpdates" &&
    k !== "siteProfiles" &&
    k !== "pausedAll" &&
    k !== "pausedSites" &&
    k !== "deeplApiKey" &&
    k !== "providerKeys" &&
    k !== "routeBaseUrls" &&
    k !== "routeModels" &&
    k !== "verifiedStatuses" &&
    k !== "fetchedModelsByRoute" &&
    k !== "gatewayProviders"
);

const primaryLangSel = document.getElementById("primaryLanguage");
const secondaryLangSel = document.getElementById("secondaryLanguage");
const swapLangPairBtn = document.getElementById("swapLangPairBtn");
if (primaryLangSel && secondaryLangSel) {
  let prevPrimary = primaryLangSel.value || "en";
  let prevSecondary = secondaryLangSel.value || "de";
  primaryLangSel.addEventListener("change", () => {
    if (primaryLangSel.value === secondaryLangSel.value) {
      secondaryLangSel.value = prevPrimary !== primaryLangSel.value ? prevPrimary : (primaryLangSel.value === "de" ? "en" : "de");
    }
    prevPrimary = primaryLangSel.value;
    prevSecondary = secondaryLangSel.value;
    syncVisibility();
  });
  secondaryLangSel.addEventListener("change", () => {
    if (secondaryLangSel.value === primaryLangSel.value) {
      primaryLangSel.value = prevSecondary !== secondaryLangSel.value ? prevSecondary : (secondaryLangSel.value === "en" ? "de" : "en");
    }
    prevPrimary = primaryLangSel.value;
    prevSecondary = secondaryLangSel.value;
    syncVisibility();
  });
  swapLangPairBtn?.addEventListener("click", () => {
    const tmp = primaryLangSel.value;
    primaryLangSel.value = secondaryLangSel.value;
    secondaryLangSel.value = tmp;
    prevPrimary = primaryLangSel.value;
    prevSecondary = secondaryLangSel.value;
    syncVisibility();
  });
}

const statusEl = document.getElementById("status");
const modeSel = document.getElementById("connectionMode");
const defaultEngineSel = document.getElementById("defaultEngine");
const defaultConnBadge = document.getElementById("defaultConnBadge");
const directPresetSel = document.getElementById("directPreset");
const gatewayUrlInput = document.getElementById("gatewayUrl");
const gatewayApiKeyInput = document.getElementById("apiKey");
const directBaseUrlWrap = document.getElementById("directBaseUrlWrap");
const directApiKeyWrap = document.getElementById("directApiKeyWrap");
const directApiKeyLabel = document.getElementById("directApiKeyLabel");
const gatewayFields = document.getElementById("gatewayFields");
const directFields = document.getElementById("directFields");
const protectedTermsInput = document.getElementById("protectedTermsInput");
const protectedTermsSub = document.getElementById("protectedTermsSub");
const addTermBtn = document.getElementById("addTermBtn");
const clearTermsBtn = document.getElementById("clearTermsBtn");
const termsChipsRow = document.getElementById("termsChipsRow");
const rememberPerSiteTone = document.getElementById("rememberPerSiteTone");
const inlineUnderlines = document.getElementById("inlineUnderlines");
const selectionQuickButton = document.getElementById("selectionQuickButton");
const autoCheckUpdatesToggle = document.getElementById("autoCheckUpdates");
const updateHeaderPill = document.getElementById("updateHeaderPill");
const checkUpdateBtn = document.getElementById("checkUpdateBtn");
const extVersionLabel = document.getElementById("extVersionLabel");
const siteProfilesSub = document.getElementById("siteProfilesSub");
const resetSitesBtn = document.getElementById("resetSitesBtn");
const siteChipsRow = document.getElementById("siteChipsRow");
const detectLocalBtn = document.getElementById("detectLocalBtn");
const detectedModelsWrap = document.getElementById("detectedModelsWrap");
const detectedModelSelect = document.getElementById("detectedModelSelect");
const fixRouteSel = document.getElementById("fixRoute");
const rewriteRouteSel = document.getElementById("rewriteRoute");
const translateRouteSel = document.getElementById("translateRoute");
const routingCustomBadge = document.getElementById("routingCustomBadge");
const routingOptionalHint = document.getElementById("routingOptionalHint");
const resetRoutesBtn = document.getElementById("resetRoutesBtn");
const routingDetails = document.getElementById("routingDetails");
const routedCredentialsWrap = document.getElementById("routedCredentialsWrap");
const directApiKeyInput = document.getElementById("directApiKey");
const directBaseUrlInput = document.getElementById("directBaseUrl");
const directModelInput = document.getElementById("directModel");

const tabGeneralBtn = document.getElementById("tabGeneral");
const tabAiBtn = document.getElementById("tabAi");
const panelGeneral = document.getElementById("panelGeneral");
const panelAi = document.getElementById("panelAi");

const quickPauseBtn = document.getElementById("quickPauseBtn");
const pausePopover = document.getElementById("pausePopover");
const quickPauseIcon = document.getElementById("quickPauseIcon");
const quickPauseLabel = document.getElementById("quickPauseLabel");
const pauseSiteRow = document.getElementById("pauseSiteRow");
const pauseSiteTitle = document.getElementById("pauseSiteTitle");
const pauseSiteToggle = document.getElementById("pauseSiteToggle");
const pauseAllToggle = document.getElementById("pauseAllToggle");
const pausedSitesSub = document.getElementById("pausedSitesSub");
const clearPausedBtn = document.getElementById("clearPausedBtn");
const pausedChipsRow = document.getElementById("pausedChipsRow");

let currentSiteProfiles = {};
let currentProtectedTerms = [];
let currentPausedSites = [];
let currentPausedAll = false;
let currentProviderKeys = {};
let currentRouteBaseUrls = {};
let currentRouteModels = {};
let currentVerifiedStatuses = {};
let fetchedModelsByRoute = {};
let routeTestResults = {};
let activeTabId = null;
let activeTabHost = "";

/** Non-secret 64-bit FNV-1a fingerprint of normalized (url | key) so persistent Connected badges invalidate on any credential edit. */
function credFingerprint(url, key) {
  const normUrl = String(url || "").trim().toLowerCase().replace(/\/+$/, "");
  const normKey = String(key || "").trim();
  const s = `${normUrl}|${normKey}`;
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    h1 ^= c;
    h1 = Math.imul(h1, 0x01000193) >>> 0;
    h2 ^= c ^ (i & 0xff);
    h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, "0")}${h2.toString(16).padStart(8, "0")}`;
}

function getEffectiveUrlAndKey(providerKey) {
  if (providerKey === "gateway") {
    return {
      url: (gatewayUrlInput?.value || DEFAULTS.gatewayUrl).trim(),
      key: (gatewayApiKeyInput?.value || "").trim(),
    };
  }
  if (providerKey === "deepl") {
    return {
      url: (currentRouteBaseUrls.deepl || "").trim(),
      key: (currentProviderKeys.deepl || "").trim(),
    };
  }
  const isDefaultDirect = modeSel?.value === "direct" && directPresetSel?.value === providerKey;
  const url = (
    (isDefaultDirect ? directBaseUrlInput?.value : currentRouteBaseUrls[providerKey]) ||
    currentRouteBaseUrls[providerKey] ||
    PRESET_DEFAULTS[providerKey]?.baseUrl ||
    ""
  ).trim();
  const key = (
    (isDefaultDirect ? directApiKeyInput?.value : currentProviderKeys[providerKey]) ||
    currentProviderKeys[providerKey] ||
    ""
  ).trim();
  return { url, key };
}

function saveVerifiedStatusesToStorage() {
  chrome.storage.local.set({ verifiedStatuses: currentVerifiedStatuses }, () => {
    void chrome.runtime.lastError;
  });
}

function recordVerified(providerKey, message, urlOverride = null, keyOverride = null) {
  const eff = getEffectiveUrlAndKey(providerKey);
  const fp = credFingerprint(urlOverride !== null ? urlOverride : eff.url, keyOverride !== null ? keyOverride : eff.key);
  currentVerifiedStatuses[providerKey] = { message, fingerprint: fp };
  saveVerifiedStatusesToStorage();
  routeTestResults[providerKey] = { ok: true, text: message };
  renderDefaultConnBadge();
}

function clearVerified(providerKey) {
  let changed = false;
  if (currentVerifiedStatuses[providerKey]) {
    delete currentVerifiedStatuses[providerKey];
    changed = true;
  }
  delete routeTestResults[providerKey];
  if (changed) saveVerifiedStatusesToStorage();
  renderDefaultConnBadge();
}

function getActiveVerifiedMessage(providerKey) {
  const rec = currentVerifiedStatuses?.[providerKey];
  if (!rec || !rec.message || !rec.fingerprint) return "";
  const eff = getEffectiveUrlAndKey(providerKey);
  return rec.fingerprint === credFingerprint(eff.url, eff.key) ? rec.message : "";
}

function renderDefaultConnBadge() {
  if (!defaultConnBadge) return;
  const activeKey = modeSel?.value === "gateway" ? "gateway" : (directPresetSel?.value || "ollama");
  const verified = getActiveVerifiedMessage(activeKey);
  const transient = routeTestResults[activeKey];
  defaultConnBadge.classList.remove("err", "muted");
  if (transient?.testing) {
    defaultConnBadge.textContent = transient.text || "Testing…";
    defaultConnBadge.classList.add("muted");
  } else if (transient && !transient.ok && transient.text) {
    defaultConnBadge.textContent = `✕ ${transient.text}`;
    defaultConnBadge.classList.add("err");
  } else if (verified) {
    defaultConnBadge.textContent = `● ${verified}`;
  } else {
    defaultConnBadge.textContent = "";
  }
}

function setStatus(text, isError = false) {
  if (!statusEl) return;
  statusEl.textContent = text;
  statusEl.style.color = isError ? "#f87171" : "#34d399";
}

function setActiveTab(tab) {
  const isAi = tab === "ai";
  tabGeneralBtn?.classList.toggle("active", !isAi);
  tabAiBtn?.classList.toggle("active", isAi);
  tabGeneralBtn?.setAttribute("aria-selected", String(!isAi));
  tabAiBtn?.setAttribute("aria-selected", String(isAi));
  panelGeneral?.classList.toggle("hidden", isAi);
  panelAi?.classList.toggle("hidden", !isAi);
}

function setSvgShapes(svgNode, shapes) {
  if (!svgNode) return;
  const nodes = shapes.map(([tag, attrs]) => {
    const el = document.createElementNS(SVG_NS, tag);
    for (const [k, v] of Object.entries(attrs)) {
      el.setAttribute(k, String(v));
    }
    return el;
  });
  svgNode.replaceChildren(...nodes);
}

function safeHostFromUrl(rawUrl) {
  try {
    const u = new URL(rawUrl || "");
    if (u.protocol !== "http:" && u.protocol !== "https:") return "";
    return (u.hostname || "").toLowerCase().slice(0, 128);
  } catch {
    return "";
  }
}

function getUniqueRoutedProviders() {
  const routes = [];
  for (const r of [fixRouteSel?.value, rewriteRouteSel?.value, translateRouteSel?.value]) {
    if (!r || r === "default" || r === "offline" || !ROUTE_META[r]) continue;
    if (!routes.includes(r)) routes.push(r);
  }
  return routes;
}

function makeResetIconBtn(titleText, onClick) {
  const rb = document.createElement("button");
  rb.type = "button";
  rb.className = "icon-reset-btn";
  rb.title = titleText;
  rb.setAttribute("aria-label", titleText);
  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.6");
  svg.setAttribute("stroke-linecap", "round");
  svg.setAttribute("stroke-linejoin", "round");
  setSvgShapes(svg, [
    ["path", { d: "M3 8a5 5 0 1 0 1.4-3.5L3 6" }],
    ["path", { d: "M3 2.8V6h3.2" }],
  ]);
  rb.appendChild(svg);
  rb.addEventListener("click", onClick);
  return rb;
}

function makeLabeledField(labelText, controlEl) {
  const wrap = document.createElement("div");
  wrap.className = "field";
  const l = document.createElement("label");
  l.textContent = labelText;
  wrap.appendChild(l);
  wrap.appendChild(controlEl);
  return wrap;
}

function saveFetchedModelsToStorage() {
  chrome.storage.local.set({ fetchedModelsByRoute }, () => {
    void chrome.runtime.lastError;
  });
}

function renderRoutedCredentials() {
  if (!routedCredentialsWrap) return;
  const routes = getUniqueRoutedProviders();
  const defaultStoreKey = modeSel?.value === "gateway" ? "gateway" : (directPresetSel?.value || "ollama");
  let prunedVerified = false;
  for (const key of Object.keys(routeTestResults)) {
    if (!routes.includes(key) && key !== defaultStoreKey) {
      delete routeTestResults[key];
      if (currentVerifiedStatuses[key]) {
        delete currentVerifiedStatuses[key];
        prunedVerified = true;
      }
    }
  }
  if (prunedVerified) saveVerifiedStatusesToStorage();
  routedCredentialsWrap.replaceChildren();
  routedCredentialsWrap.classList.toggle("hidden", routes.length === 0);

  for (const route of routes) {
    const meta = ROUTE_META[route];
    const isSameAsDefault =
      (route === "gateway" && modeSel?.value === "gateway") ||
      (route !== "gateway" && modeSel?.value === "direct" && directPresetSel?.value === route);

    if (isSameAsDefault) {
      const linked = document.createElement("div");
      linked.className = "route-linked-row";
      const left = document.createElement("span");
      left.className = "route-linked-left";
      const titleStrong = document.createElement("strong");
      titleStrong.style.color = "var(--lk-text)";
      titleStrong.textContent = route === "gateway" ? "Self-Hosted" : meta.label;
      left.appendChild(titleStrong);
      left.appendChild(document.createTextNode(" · Default above"));
      const badge = document.createElement("span");
      badge.className = "route-cred-status";
      const verifiedMsg = getActiveVerifiedMessage(route);
      if (verifiedMsg) {
        badge.textContent = `● ${verifiedMsg}`;
        badge.style.color = "var(--lk-suggestion)";
      }
      linked.appendChild(left);
      linked.appendChild(badge);
      routedCredentialsWrap.appendChild(linked);
      continue;
    }

    if (meta.needsUrl && route !== "gateway" && currentRouteBaseUrls[route] === undefined) {
      const sameAsDirect = route === directPresetSel?.value && directBaseUrlInput?.value?.trim();
      currentRouteBaseUrls[route] = sameAsDirect || meta.defaultUrl || "";
    }
    const card = document.createElement("div");
    card.className = "route-card";

    const head = document.createElement("div");
    head.className = "route-cred-head";
    const titleSpan = document.createElement("span");
    titleSpan.className = "route-title";
    titleSpan.textContent = route === "deepl" ? "DeepL API" : meta.label;

    const headActions = document.createElement("div");
    headActions.className = "route-head-actions";
    const statusSpan = document.createElement("span");
    statusSpan.className = "route-cred-status";
    const verifiedMsg = getActiveVerifiedMessage(route);
    const st = routeTestResults[route];
    if (st?.testing) {
      statusSpan.textContent = st.text;
      statusSpan.style.color = "var(--lk-muted)";
    } else if (st && !st.ok) {
      statusSpan.textContent = `✕ ${st.text}`;
      statusSpan.style.color = "var(--lk-spelling)";
    } else if (verifiedMsg) {
      statusSpan.textContent = `● ${verifiedMsg}`;
      statusSpan.style.color = "var(--lk-suggestion)";
    } else if (st?.ok) {
      statusSpan.textContent = `● ${st.text}`;
      statusSpan.style.color = "var(--lk-suggestion)";
    }

    const runRouteTest = () => {
      const keyVal = route === "gateway"
        ? (gatewayApiKeyInput?.value || "").trim()
        : (currentProviderKeys[route] || "").trim();
      const urlVal = route === "gateway"
        ? (gatewayUrlInput?.value || DEFAULTS.gatewayUrl).trim()
        : (currentRouteBaseUrls[route] ?? (meta.needsUrl ? "" : meta.defaultUrl || "")).trim();
      if (meta.needsUrl && !urlVal) {
        routeTestResults[route] = { ok: false, text: "Enter Base URL first" };
        statusSpan.textContent = "✕ Enter Base URL first";
        statusSpan.style.color = "var(--lk-spelling)";
        return;
      }
      const originsToReq = [];
      if (route === "deepl") {
        const customOrigin = urlVal ? extractOriginPattern(urlVal) : "";
        originsToReq.push(customOrigin || (keyVal.endsWith(":fx") ? "https://api-free.deepl.com/*" : "https://api.deepl.com/*"));
      } else if (urlVal) {
        const pat = extractOriginPattern(urlVal);
        if (pat) originsToReq.push(pat);
      }
      const executeTest = () => {
        routeTestResults[route] = { ok: false, testing: true, text: "Testing…" };
        statusSpan.textContent = "Testing…";
        statusSpan.style.color = "#9ca3af";
        chrome.runtime.sendMessage(
          { type: "LEKTOR_TEST_ROUTE", route, apiKey: keyVal, baseUrl: urlVal },
          (resp) => {
            if (chrome.runtime.lastError || !resp) {
              clearVerified(route);
              routeTestResults[route] = { ok: false, text: "Test failed" };
            } else {
              if (Array.isArray(resp.models) && resp.models.length) {
                fetchedModelsByRoute[route] = resp.models;
                const cur = String(currentRouteModels[route] || "").trim();
                const nonChatRe = /(?:embed|bge-|minilm|rerank|whisper|(?:^|[-_])tts(?:$|[-_])|dall-e|imagen|veo|lyria|sora|moderation|audio|realtime|transcribe|text-embedding|image-generation|-image(?:-|$)|computer-use|robotics|deep-research|aqa)/i;
                if (!cur || nonChatRe.test(cur)) {
                  const def = String(meta.defaultModel || "").trim().toLowerCase();
                  const exact = def ? resp.models.find((m) => m.toLowerCase() === def) : null;
                  const stable = resp.models.filter((m) => !/preview|exp/i.test(m));
                  const pool = stable.length ? stable : resp.models;
                  const preferred = exact
                    || pool.find((m) => /flash-lite|flash|gpt-4o-mini|gpt-4\.1-mini|haiku|mistral-small/i.test(m))
                    || pool[0];
                  currentRouteModels[route] = preferred;
                }
                saveFetchedModelsToStorage();
              }
              if (resp.ok) {
                recordVerified(route, resp.message || "Connected", urlVal, keyVal);
              } else {
                clearVerified(route);
                routeTestResults[route] = { ok: false, text: resp.message || "Failed" };
              }
            }
            renderRoutedCredentials();
          }
        );
      };
      if (originsToReq.length && chrome.permissions?.request) {
        chrome.permissions.request({ origins: originsToReq }, (granted) => {
          if (chrome.runtime.lastError || granted === false) {
            routeTestResults[route] = { ok: false, text: "Permission declined" };
            statusSpan.textContent = "✕ Permission declined";
            statusSpan.style.color = "#f87171";
            return;
          }
          executeTest();
        });
      } else {
        executeTest();
      }
    };

    const runRouteReset = () => {
      if (route === "gateway") {
        if (gatewayUrlInput) gatewayUrlInput.value = DEFAULTS.gatewayUrl;
        if (gatewayApiKeyInput) gatewayApiKeyInput.value = "";
        const prov = document.getElementById("provider");
        if (prov) prov.value = "";
        clearVerified("gateway");
        renderRoutedCredentials();
        return;
      }
      delete currentProviderKeys[route];
      delete currentRouteModels[route];
      if (meta.needsUrl) currentRouteBaseUrls[route] = meta.defaultUrl || "";
      else delete currentRouteBaseUrls[route];
      delete fetchedModelsByRoute[route];
      saveFetchedModelsToStorage();
      clearVerified(route);
      if (route === directPresetSel?.value) {
        if (directApiKeyInput) directApiKeyInput.value = "";
        if (directBaseUrlInput) directBaseUrlInput.value = PRESET_DEFAULTS[route]?.baseUrl || "";
        if (directModelInput) directModelInput.value = PRESET_DEFAULTS[route]?.model || "";
      }
      renderRoutedCredentials();
    };

    const testBtn = document.createElement("button");
    testBtn.type = "button";
    testBtn.className = "secondary btn-compact";
    testBtn.textContent = "Test";
    testBtn.addEventListener("click", runRouteTest);

    headActions.appendChild(statusSpan);
    headActions.appendChild(testBtn);
    headActions.appendChild(makeResetIconBtn(`Reset ${meta.label} fields to defaults`, runRouteReset));
    head.appendChild(titleSpan);
    head.appendChild(headActions);
    card.appendChild(head);

    const makeModelControl = () => {
      const liveList = fetchedModelsByRoute[route] || [];
      if (liveList.length) {
        const selWrap = document.createElement("div");
        selWrap.className = "select-wrap";
        const sel = document.createElement("select");
        const curVal = currentRouteModels[route] || meta.defaultModel || "";
        const opts = liveList.includes(curVal) || !curVal ? liveList : [curVal, ...liveList];
        for (const m of opts) {
          const o = document.createElement("option");
          o.value = m;
          o.textContent = m;
          sel.appendChild(o);
        }
        sel.value = curVal || opts[0];
        sel.addEventListener("change", () => {
          currentRouteModels[route] = sel.value;
          if (route === directPresetSel?.value && directModelInput) {
            directModelInput.value = sel.value;
          }
        });
        selWrap.appendChild(sel);
        return selWrap;
      }
      const modInput = document.createElement("input");
      modInput.type = "text";
      const hasKey = !meta.needsKey || route === "custom" || Boolean((currentProviderKeys[route] || "").trim());
      modInput.placeholder = hasKey ? (meta.defaultModel || "Model ID") : "Add API key & click Test…";
      modInput.value = currentRouteModels[route] || (hasKey && route === "ollama" ? (meta.defaultModel || "") : "");
      modInput.addEventListener("input", () => {
        currentRouteModels[route] = modInput.value.trim();
        if (route === directPresetSel?.value && directModelInput) {
          directModelInput.value = modInput.value;
        }
      });
      return modInput;
    };

    if (route === "gateway") {
      const pairRow = document.createElement("div");
      pairRow.className = "route-pair-row";
      const urlInput = document.createElement("input");
      urlInput.type = "url";
      urlInput.placeholder = DEFAULTS.gatewayUrl;
      urlInput.value = gatewayUrlInput?.value || DEFAULTS.gatewayUrl;
      urlInput.addEventListener("input", () => {
        if (gatewayUrlInput) gatewayUrlInput.value = urlInput.value;
        clearVerified("gateway");
        statusSpan.textContent = "";
      });
      const keyInput = document.createElement("input");
      keyInput.type = "password";
      keyInput.placeholder = "LEKTOR_API_KEY";
      keyInput.value = gatewayApiKeyInput?.value || "";
      keyInput.addEventListener("input", () => {
        if (gatewayApiKeyInput) gatewayApiKeyInput.value = keyInput.value;
        clearVerified("gateway");
        statusSpan.textContent = "";
      });
      pairRow.appendChild(makeLabeledField("Gateway URL", urlInput));
      pairRow.appendChild(makeLabeledField("Bearer API Key", keyInput));
      card.appendChild(pairRow);
    } else if (route === "deepl") {
      const pairRow = document.createElement("div");
      pairRow.className = "route-pair-row";
      const epInput = document.createElement("input");
      epInput.type = "url";
      epInput.placeholder = "Auto (:fx / Pro)";
      epInput.value = currentRouteBaseUrls.deepl || "";
      epInput.addEventListener("input", () => {
        currentRouteBaseUrls.deepl = epInput.value.trim();
        clearVerified("deepl");
        statusSpan.textContent = "";
      });
      const keyInput = document.createElement("input");
      keyInput.type = "password";
      keyInput.placeholder = "Paste DeepL auth key…";
      keyInput.value = currentProviderKeys.deepl || "";
      keyInput.addEventListener("input", () => {
        currentProviderKeys.deepl = keyInput.value.trim();
        clearVerified("deepl");
        statusSpan.textContent = "";
      });
      pairRow.appendChild(makeLabeledField("Endpoint (optional)", epInput));
      pairRow.appendChild(makeLabeledField("API Key (:fx or Pro)", keyInput));
      card.appendChild(pairRow);
    } else if (route === "ollama") {
      const pairRow = document.createElement("div");
      pairRow.className = "route-pair-row";
      const urlInput = document.createElement("input");
      urlInput.type = "url";
      urlInput.placeholder = meta.defaultUrl;
      urlInput.value = currentRouteBaseUrls.ollama ?? meta.defaultUrl;
      urlInput.addEventListener("input", () => {
        currentRouteBaseUrls.ollama = urlInput.value.trim();
        clearVerified("ollama");
        statusSpan.textContent = "";
        if (directPresetSel?.value === "ollama" && directBaseUrlInput) {
          directBaseUrlInput.value = urlInput.value;
        }
      });
      pairRow.appendChild(makeLabeledField("Base URL", urlInput));
      pairRow.appendChild(makeLabeledField("Model", makeModelControl()));
      card.appendChild(pairRow);
    } else {
      const pairRow = document.createElement("div");
      pairRow.className = "route-pair-row";
      const urlInput = document.createElement("input");
      urlInput.type = "url";
      urlInput.placeholder = meta.defaultUrl || "https://…";
      urlInput.value = currentRouteBaseUrls[route] || meta.defaultUrl || "";
      urlInput.addEventListener("input", () => {
        currentRouteBaseUrls[route] = urlInput.value.trim();
        clearVerified(route);
        statusSpan.textContent = "";
        if (route === directPresetSel?.value && directBaseUrlInput) {
          directBaseUrlInput.value = urlInput.value;
        }
      });
      pairRow.appendChild(makeLabeledField("Base URL", urlInput));
      pairRow.appendChild(makeLabeledField("Model", makeModelControl()));
      card.appendChild(pairRow);

      const keyInput = document.createElement("input");
      keyInput.type = "password";
      keyInput.placeholder = meta.placeholder;
      keyInput.value = currentProviderKeys[route] || "";
      keyInput.addEventListener("input", () => {
        currentProviderKeys[route] = keyInput.value.trim();
        clearVerified(route);
        statusSpan.textContent = "";
        if (route === directPresetSel?.value && directApiKeyInput) {
          directApiKeyInput.value = keyInput.value;
        }
      });
      card.appendChild(makeLabeledField(route === "custom" ? "API Key (optional)" : `${meta.label} API Key`, keyInput));
    }

    routedCredentialsWrap.appendChild(card);
  }
}

function syncVisibility() {
  const isDirect = modeSel.value === "direct";
  if (defaultEngineSel) {
    defaultEngineSel.value = isDirect ? (directPresetSel?.value || "ollama") : "gateway";
  }
  gatewayFields?.classList.toggle("hidden", isDirect);
  directFields?.classList.toggle("hidden", !isDirect);
  const hasCustomRoute =
    (fixRouteSel?.value && fixRouteSel.value !== "default") ||
    (rewriteRouteSel?.value && rewriteRouteSel.value !== "default") ||
    (translateRouteSel?.value && translateRouteSel.value !== "default");
  routingCustomBadge?.classList.toggle("hidden", !hasCustomRoute);
  resetRoutesBtn?.classList.toggle("hidden", !hasCustomRoute);
  routingOptionalHint?.classList.toggle("hidden", hasCustomRoute);
  const capHint = document.getElementById("langCapabilityHint");
  if (capHint) {
    const pOpt = primaryLangSel?.selectedOptions?.[0];
    const sOpt = secondaryLangSel?.selectedOptions?.[0];
    const unsupportedOpt = [pOpt, sOpt].find((o) => o?.dataset?.noDeepl === "1");
    if (translateRouteSel?.value === "deepl" && unsupportedOpt) {
      capHint.textContent = `DeepL API doesn't support ${unsupportedOpt.textContent} yet — switch Translate to an AI engine.`;
      capHint.classList.remove("hidden");
    } else {
      capHint.classList.add("hidden");
      capHint.textContent = "";
    }
  }
  renderRoutedCredentials();
  renderDefaultConnBadge();

  const preset = directPresetSel?.value || "ollama";
  const showsApiKey = preset !== "ollama";
  if (detectLocalBtn) {
    detectLocalBtn.classList.toggle("hidden", !(isDirect && preset === "ollama"));
  }
  // Always expose Base URL for every provider so endpoints are 100% dynamic
  directBaseUrlWrap?.classList.remove("hidden");
  if (directBaseUrlInput) {
    directBaseUrlInput.placeholder = PRESET_DEFAULTS[preset]?.baseUrl || "https://…";
    if (!directBaseUrlInput.value.trim()) {
      directBaseUrlInput.value = currentRouteBaseUrls[preset] || PRESET_DEFAULTS[preset]?.baseUrl || "";
    }
  }
  if (directModelInput) {
    directModelInput.placeholder = PRESET_DEFAULTS[preset]?.model || "Model ID";
    if (!directModelInput.value.trim()) {
      directModelInput.value = currentRouteModels[preset] || (preset === "ollama" ? "" : (PRESET_DEFAULTS[preset]?.model || ""));
    }
  }
  directApiKeyWrap?.classList.toggle("hidden", !showsApiKey);
  if (directApiKeyLabel) {
    directApiKeyLabel.textContent =
      preset === "custom" ? "API Key (optional)" : `${preset.charAt(0).toUpperCase() + preset.slice(1)} API Key`;
  }
  if (isDirect && detectedModelSelect && detectedModelsWrap) {
    const cached = fetchedModelsByRoute[preset] || [];
    if (cached.length > 1) {
      const resolvedUrl = (directBaseUrlInput?.value || PRESET_DEFAULTS[preset]?.baseUrl || "").trim();
      const curModel = (directModelInput?.value || PRESET_DEFAULTS[preset]?.model || "").trim();
      const opts = cached.map((m) => {
        const opt = document.createElement("option");
        opt.value = `${preset}|${resolvedUrl}|${m}`;
        opt.textContent = m;
        return opt;
      });
      detectedModelSelect.replaceChildren(...opts);
      const matchVal = `${preset}|${resolvedUrl}|${curModel}`;
      if (cached.includes(curModel)) detectedModelSelect.value = matchVal;
      detectedModelsWrap.classList.remove("hidden");
    } else {
      detectedModelsWrap.classList.add("hidden");
    }
  }
}

function renderPauseUI() {
  const isSitePaused = Boolean(activeTabHost && currentPausedSites.includes(activeTabHost));
  const isEffectivePaused = currentPausedAll || isSitePaused;

  if (pauseSiteRow) {
    pauseSiteRow.classList.remove("hidden");
    pauseSiteRow.classList.toggle("disabled", !activeTabHost);
  }
  const pauseSiteDivider = document.getElementById("pauseSiteDivider");
  if (pauseSiteDivider) {
    pauseSiteDivider.classList.remove("hidden");
  }
  if (pauseSiteTitle) {
    pauseSiteTitle.textContent = activeTabHost
      ? popupT("settings.pauseOnSite", { host: activeTabHost })
      : popupT("settings.pauseBrowserPage");
  }
  const pauseSiteSub = document.getElementById("pauseSiteSub");
  if (pauseSiteSub) {
    pauseSiteSub.textContent = activeTabHost
      ? popupT("settings.pauseThisSiteSub")
      : popupT("settings.pauseBrowserPageSub");
  }
  if (pauseSiteToggle) {
    pauseSiteToggle.disabled = !activeTabHost;
    pauseSiteToggle.checked = isSitePaused;
  }
  if (pauseAllToggle) {
    pauseAllToggle.checked = currentPausedAll;
  }

  if (quickPauseBtn && quickPauseLabel) {
    quickPauseBtn.classList.toggle("paused", isEffectivePaused);
    quickPauseLabel.textContent = isEffectivePaused ? popupT("btn.paused") : popupT("btn.pause");
    quickPauseBtn.title = currentPausedAll
      ? "Paused on all sites — click to resume"
      : isSitePaused
        ? `Paused on ${activeTabHost} — click to resume`
        : activeTabHost
          ? `Pause Lektor on ${activeTabHost}`
          : "Pause Lektor on all sites";
    if (isEffectivePaused) {
      setSvgShapes(quickPauseIcon, [["path", { d: "M4.5 2.8l8.8 5.2-8.8 5.2V2.8z" }]]);
    } else {
      setSvgShapes(quickPauseIcon, [
        ["rect", { x: "3.5", y: "2.5", width: "3", height: "11", rx: "1" }],
        ["rect", { x: "9.5", y: "2.5", width: "3", height: "11", rx: "1" }],
      ]);
    }
  }

  const pausedCount = currentPausedSites.length;
  if (pausedSitesSub) {
    pausedSitesSub.textContent = currentPausedAll
      ? "Automatic checks paused everywhere"
      : pausedCount
        ? `${pausedCount} site${pausedCount === 1 ? "" : "s"} paused (hostname only)`
        : "Temporarily hide underlines & corner pill everywhere";
  }
  clearPausedBtn?.classList.toggle("hidden", !currentPausedAll && pausedCount === 0);

  if (pausedChipsRow) {
    pausedChipsRow.replaceChildren();
    pausedChipsRow.classList.toggle("hidden", pausedCount === 0);
    for (const host of currentPausedSites.slice(0, 8)) {
      const chip = document.createElement("span");
      chip.className = "chip";
      const label = document.createElement("span");
      label.textContent = host;
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "chip-x";
      btn.textContent = "×";
      btn.title = `Resume on ${host}`;
      btn.addEventListener("click", () => {
        currentPausedSites = currentPausedSites.filter((h) => h !== host);
        persistPauseState(`Resumed on ${host}`);
      });
      chip.appendChild(label);
      chip.appendChild(btn);
      pausedChipsRow.appendChild(chip);
    }
  }
}

function notifyActiveTabSettings(patch) {
  if (!activeTabId || !chrome.tabs?.sendMessage) return;
  chrome.tabs.sendMessage(
    activeTabId,
    { type: "LEKTOR_SETTINGS_UPDATED", ...patch },
    () => { void chrome.runtime.lastError; }
  );
}

function persistPauseState(message) {
  chrome.storage.local.set(
    { pausedAll: currentPausedAll, pausedSites: currentPausedSites },
    () => {
      if (chrome.runtime.lastError) return;
      renderPauseUI();
      setStatus(message);
      notifyActiveTabSettings({
        pausedAll: currentPausedAll,
        pausedSites: currentPausedSites,
      });
      chrome.runtime.sendMessage(
        { type: "LEKTOR_SYNC_BADGE" },
        () => { void chrome.runtime.lastError; }
      );
    }
  );
}

function summarizeSiteProfile(prof) {
  const parts = [];
  if (prof?.language && prof.language !== "auto") parts.push(prof.language.toUpperCase());
  if (prof?.formality === "formal") parts.push("Formal");
  else if (prof?.formality === "informal") parts.push("Casual");
  else if (prof?.rewriteStyle && prof.rewriteStyle !== "rephrase") {
    const map = {
      improve_clarity: "Clarity",
      concise: "Concise",
      professional: "Formal",
      casual: "Casual",
      academic: "Academic",
    };
    parts.push(map[prof.rewriteStyle] || prof.rewriteStyle);
  }
  return parts.length ? parts.join(" · ") : "Auto";
}

function persistProtectedTerms(message) {
  chrome.storage.local.set({ protectedTerms: currentProtectedTerms }, () => {
    if (chrome.runtime.lastError) return;
    renderProtectedTerms();
    if (message) setStatus(message);
    notifyActiveTabSettings({ protectedTerms: currentProtectedTerms });
  });
}

function renderProtectedTerms() {
  if (protectedTermsSub) {
    protectedTermsSub.textContent = popupT("settings.protectedTermsCount", {
      count: currentProtectedTerms.length,
    });
  }
  clearTermsBtn?.classList.toggle("hidden", currentProtectedTerms.length === 0);
  if (!termsChipsRow) return;
  termsChipsRow.replaceChildren();
  termsChipsRow.classList.toggle("hidden", currentProtectedTerms.length === 0);
  for (const term of currentProtectedTerms) {
    const chip = document.createElement("span");
    chip.className = "chip";
    const label = document.createElement("span");
    label.textContent = term;
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "chip-x";
    btn.textContent = "×";
    btn.title = `Remove ${term}`;
    btn.addEventListener("click", () => {
      currentProtectedTerms = currentProtectedTerms.filter((t) => t.toLowerCase() !== term.toLowerCase());
      persistProtectedTerms(`Removed "${term}"`);
    });
    chip.appendChild(label);
    chip.appendChild(btn);
    termsChipsRow.appendChild(chip);
  }
}

function addProtectedTermsFromInput() {
  if (!protectedTermsInput) return;
  const incoming = parseProtectedTerms(protectedTermsInput.value);
  if (!incoming.length) return;
  const merged = parseProtectedTerms([...currentProtectedTerms, ...incoming].join(","));
  protectedTermsInput.value = "";
  currentProtectedTerms = merged;
  persistProtectedTerms(`Added ${incoming.length === 1 ? `"${incoming[0]}"` : `${incoming.length} terms`}`);
}

function renderSiteProfiles() {
  const hosts = Object.keys(currentSiteProfiles || {}).sort();
  if (siteProfilesSub) {
    siteProfilesSub.textContent = hosts.length
      ? `${hosts.length} site${hosts.length === 1 ? "" : "s"} remembered (hostname only)`
      : "Auto-recalls Formal/Casual & language (hostname only)";
  }
  resetSitesBtn?.classList.toggle("hidden", hosts.length === 0);
  if (!siteChipsRow) return;
  siteChipsRow.replaceChildren();
  siteChipsRow.classList.toggle("hidden", hosts.length === 0);
  for (const host of hosts.slice(0, 6)) {
    const chip = document.createElement("span");
    chip.className = "chip";
    const label = document.createElement("span");
    label.textContent = `${host} · ${summarizeSiteProfile(currentSiteProfiles[host])}`;
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "chip-x";
    btn.textContent = "×";
    btn.title = `Forget ${host}`;
    btn.addEventListener("click", () => {
      delete currentSiteProfiles[host];
      chrome.storage.local.set({ siteProfiles: currentSiteProfiles }, () => {
        if (chrome.runtime.lastError) return;
        renderSiteProfiles();
        setStatus(`Cleared ${host}`);
      });
    });
    chip.appendChild(label);
    chip.appendChild(btn);
    siteChipsRow.appendChild(chip);
  }
}

function flashButtonState(btnId, kind, label, fallbackLabel, ms = 1250) {
  const btn = document.getElementById(btnId);
  if (!btn) return;
  const target = btnId === "saveBtn" ? (document.getElementById("saveBtnLabel") || btn) : btn;
  btn.classList.remove("btn-ok", "btn-err");
  btn.classList.add(kind === "ok" ? "btn-ok" : "btn-err");
  target.textContent = label;
  clearTimeout(btn.__flashTimer);
  btn.__flashTimer = setTimeout(() => {
    btn.classList.remove("btn-ok", "btn-err");
    target.textContent = btnId === "saveBtn" ? popupT("btn.save") : fallbackLabel;
  }, ms);
}

function loadProviders(selectedProvider = "", fromTest = false) {
  chrome.runtime.sendMessage({ type: "LEKTOR_FETCH_PROVIDERS" }, (resp) => {
    if (chrome.runtime.lastError || !resp || !resp.ok) {
      if (fromTest) {
        clearVerified("gateway");
        routeTestResults.gateway = { ok: false, text: resp?.error || "Unreachable" };
        renderDefaultConnBadge();
        setStatus(`Backend unreachable (${resp?.error || "check URL/key"})`, true);
        flashButtonState("testBtn", "err", "✕ Failed", "Test");
      }
      return;
    }
    const sel = document.getElementById("provider");
    const provWrap = document.getElementById("providerWrap");
    const list = Array.isArray(resp.data) ? resp.data : [];
    if (provWrap) {
      provWrap.classList.toggle("hidden", list.length <= 1);
    }
    if (sel) {
      const defOpt = document.createElement("option");
      defOpt.value = "";
      defOpt.textContent = "Default Provider";
      sel.replaceChildren(defOpt);
      for (const p of list) {
        const opt = document.createElement("option");
        opt.value = p.id;
        const key = String(p.id || "").trim().toLowerCase();
        const label =
          key === "homelab" || key === "self-hosted" || key === "self_hosted" || key.startsWith("self-hosted:")
            ? "Self-Hosted AI"
            : p.label;
        opt.textContent = `${label} (${p.model})`;
        sel.appendChild(opt);
      }
      sel.value = selectedProvider;
    }
    const cachedProviders = list
      .filter((p) => p && typeof p.id === "string")
      .slice(0, 12)
      .map((p) => ({
        id: String(p.id),
        label: String(p.label || p.id),
        model: String(p.model || ""),
        is_default: Boolean(p.is_default),
        translate_only: Boolean(p.translate_only || String(p.id).toLowerCase() === "deepl"),
      }));
    chrome.storage.local.set({ gatewayProviders: cachedProviders }, () => {
      void chrome.runtime.lastError;
    });
    if (modeSel?.value === "gateway") {
      const count = Array.isArray(resp.data) ? resp.data.length : 0;
      recordVerified("gateway", `Connected · ${count} ${count === 1 ? "provider" : "providers"}`);
    }
    if (fromTest) {
      setStatus("");
      flashButtonState("testBtn", "ok", "✓ OK", "Test");
    }
  });
}

function parseProtectedTerms(raw) {
  const seen = new Set();
  const out = [];
  for (const part of String(raw || "").split(",")) {
    const item = part
      .replace(/[\x00-\x1f\x7f<>]+/g, "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 48);
    if (!item) continue;
    const key = item.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(item);
    if (out.length >= 50) break;
  }
  return out;
}

const BUILTIN_HOST_ORIGINS = new Set([
  "http://127.0.0.1",
  "http://localhost",
  "https://generativelanguage.googleapis.com",
  "https://api.anthropic.com",
  "https://api.openai.com",
  "https://api.mistral.ai",
]);

function extractOriginPattern(rawUrl) {
  try {
    const u = new URL(rawUrl || "");
    if (u.protocol !== "http:" && u.protocol !== "https:") return "";
    const baseOrigin = `${u.protocol}//${u.hostname}`;
    if (BUILTIN_HOST_ORIGINS.has(baseOrigin)) return "";
    // MV3 match patterns forbid ports (use hostname-only baseOrigin/*)
    return `${baseOrigin}/*`;
  } catch {
    return "";
  }
}

function saveSettings(andTest = false) {
  const payload = {};
  for (const id of fields) {
    const el = document.getElementById(id);
    if (el) payload[id] = el.value.trim();
  }
  if (protectedTermsInput && protectedTermsInput.value.trim()) {
    const incoming = parseProtectedTerms(protectedTermsInput.value);
    if (incoming.length) {
      currentProtectedTerms = parseProtectedTerms([...currentProtectedTerms, ...incoming].join(","));
    }
    protectedTermsInput.value = "";
    renderProtectedTerms();
  }
  payload.protectedTerms = [...currentProtectedTerms];
  if (rememberPerSiteTone) {
    payload.rememberPerSiteTone = Boolean(rememberPerSiteTone.checked);
  }
  if (inlineUnderlines) {
    payload.inlineUnderlines = Boolean(inlineUnderlines.checked);
  }
  if (selectionQuickButton) {
    payload.selectionQuickButton = Boolean(selectionQuickButton.checked);
  }
  if (autoCheckUpdatesToggle) {
    payload.autoCheckUpdates = autoCheckUpdatesToggle.getAttribute("aria-pressed") !== "false";
  }
  payload.pausedAll = currentPausedAll;
  payload.pausedSites = currentPausedSites;

  const cleanKeys = {};
  for (const [k, v] of Object.entries(currentProviderKeys || {})) {
    const t = String(v || "").trim();
    if (t) cleanKeys[k] = t;
  }
  if (payload.directPreset && payload.directApiKey) {
    cleanKeys[payload.directPreset] = payload.directApiKey;
  }
  payload.providerKeys = cleanKeys;
  payload.deeplApiKey = cleanKeys.deepl || "";
  const cleanUrls = {};
  for (const [k, v] of Object.entries(currentRouteBaseUrls || {})) {
    const t = String(v || "").trim();
    if (t) cleanUrls[k] = t;
  }
  if (payload.directPreset && payload.directBaseUrl) {
    cleanUrls[payload.directPreset] = payload.directBaseUrl;
  }
  payload.routeBaseUrls = cleanUrls;
  const cleanModels = {};
  for (const [k, v] of Object.entries(currentRouteModels || {})) {
    const t = String(v || "").trim();
    if (t) cleanModels[k] = t;
  }
  if (payload.directPreset && payload.directModel) {
    cleanModels[payload.directPreset] = payload.directModel;
  }
  payload.routeModels = cleanModels;

  const activeUrl = payload.connectionMode === "direct" ? payload.directBaseUrl : payload.gatewayUrl;
  const checkUrlValid = (raw, requireHttpsCloud = false) => {
    try {
      const parsed = new URL(raw);
      if (!["http:", "https:"].includes(parsed.protocol) || !parsed.hostname) return "Enter a valid http:// or https:// URL.";
      if (parsed.username || parsed.password) return "Credentials inside URLs are not allowed.";
      if (parsed.search || parsed.hash) return "Endpoint URLs cannot include query parameters or fragments.";
      if (requireHttpsCloud && parsed.protocol === "http:") {
        const h = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, "");
        const isLocal =
          h === "localhost" ||
          h === "127.0.0.1" ||
          h === "::1" ||
          h.endsWith(".local") ||
          h.startsWith("192.168.") ||
          h.startsWith("10.") ||
          /^172\.(1[6-9]|2\d|3[0-1])\./.test(h) ||
          /^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(h);
        if (!isLocal) return "Use https:// when sending API keys to a public host.";
      }
      return "";
    } catch {
      return "Enter a valid http:// or https:// URL.";
    }
  };
  if (activeUrl) {
    const activeKey = payload.connectionMode === "direct" ? (payload.directApiKey || "").trim() : (payload.apiKey || "").trim();
    const needsHttps =
      Boolean(activeKey) ||
      (payload.connectionMode === "direct" && !["ollama", "custom"].includes(payload.directPreset));
    const err = checkUrlValid(activeUrl, needsHttps);
    if (err) {
      setStatus(err, true);
      flashButtonState("saveBtn", "err", "✕ Invalid URL", "Save Settings", 1500);
      return;
    }
  }
  const isDE = resolvePopupLocale(payload.uiLanguage || "auto") === "de";
  const validateRouteComplete = (route, labelPrefix, isActionRoute) => {
    if (!route || route === "default" || route === "offline") return "";
    const meta = ROUTE_META[route];
    const provLabel = meta?.label || route;
    const suffix = isActionRoute
      ? (isDE ? " oder Route auf Standard zurücksetzen." : ", or switch the route back to Default.")
      : (isDE ? " oder Standard-Engine wechseln." : ", or switch Default Engine.");
    if (route === "gateway") {
      const gwUrl = String(payload.gatewayUrl || "").trim();
      const gwKey = String(payload.apiKey || "").trim();
      const gwErr = checkUrlValid(gwUrl, Boolean(gwKey));
      return gwErr
        ? `${labelPrefix} (${provLabel}): ${gwErr}${isActionRoute ? (isDE ? " Oder Route auf Standard zurücksetzen." : " Or switch the route back to Default.") : ""}`
        : "";
    }
    if (route === "deepl") {
      const key = String(cleanKeys.deepl || "").trim();
      if (!key) {
        return isDE
          ? `${labelPrefix} (${provLabel}): API-Schlüssel eingeben${suffix}`
          : `${labelPrefix} (${provLabel}): Enter an API key${suffix}`;
      }
      if (cleanUrls.deepl) {
        const uErr = checkUrlValid(cleanUrls.deepl, true);
        if (uErr) return `${labelPrefix} (${provLabel}): ${uErr}`;
      }
      return "";
    }
    const effectiveUrl = String(
      (isActionRoute ? cleanUrls[route] : (payload.directBaseUrl || cleanUrls[route])) ||
      PRESET_DEFAULTS[route]?.baseUrl ||
      ""
    ).trim();
    const effectiveModel = String(
      (isActionRoute ? cleanModels[route] : (payload.directModel || cleanModels[route])) ||
      PRESET_DEFAULTS[route]?.model ||
      ""
    ).trim();
    const key = String(
      (isActionRoute ? cleanKeys[route] : (payload.directApiKey || cleanKeys[route])) || ""
    ).trim();
    const needsHttps = !["ollama", "custom"].includes(route) || Boolean(key);
    const uErr = checkUrlValid(effectiveUrl, needsHttps);
    if (uErr) {
      return `${labelPrefix} (${provLabel}): ${uErr}${isActionRoute ? (isDE ? " Oder Route auf Standard zurücksetzen." : " Or switch the route back to Default.") : ""}`;
    }
    if (!effectiveModel) {
      return isDE
        ? `${labelPrefix} (${provLabel}): Modellname eingeben${suffix}`
        : `${labelPrefix} (${provLabel}): Enter a Model name${suffix}`;
    }
    if (["gemini", "claude", "openai", "mistral"].includes(route) && !key) {
      return isDE
        ? `${labelPrefix} (${provLabel}): API-Schlüssel eingeben${suffix}`
        : `${labelPrefix} (${provLabel}): Enter an API key${suffix}`;
    }
    return "";
  };

  const defaultEngineLabel = isDE ? "Standard-Engine" : "Default Engine";
  if (payload.connectionMode === "gateway") {
    const defErr = validateRouteComplete("gateway", defaultEngineLabel, false);
    if (defErr) {
      setStatus(defErr, true);
      flashButtonState("saveBtn", "err", isDE ? "✕ Unvollständig" : "✕ Incomplete", popupT("btn.save"), 1500);
      return;
    }
  } else if (payload.connectionMode === "direct") {
    const defErr = validateRouteComplete(
      payload.directPreset || "ollama",
      defaultEngineLabel,
      false
    );
    if (defErr) {
      setStatus(defErr, true);
      flashButtonState("saveBtn", "err", isDE ? "✕ Unvollständig" : "✕ Incomplete", popupT("btn.save"), 1500);
      return;
    }
  }

  for (const [rVal, rLabel] of [
    [payload.fixRoute, isDE ? "Prüfen" : "Fix"],
    [payload.rewriteRoute, isDE ? "Umformulieren" : "Rewrite"],
    [payload.translateRoute, isDE ? "Übersetzen" : "Translate"],
  ]) {
    const rErr = validateRouteComplete(rVal, rLabel, true);
    if (rErr) {
      setStatus(rErr, true);
      flashButtonState("saveBtn", "err", isDE ? "✕ Unvollständig" : "✕ Incomplete", popupT("btn.save"), 1500);
      return;
    }
  }

  const customOrigins = [];
  const customOrigin = extractOriginPattern(activeUrl);
  if (customOrigin) customOrigins.push(customOrigin);
  if (payload.translateRoute === "deepl") {
    const customDeepL = cleanUrls.deepl ? extractOriginPattern(cleanUrls.deepl) : "";
    const isFree = String(payload.deeplApiKey || "").endsWith(":fx");
    customOrigins.push(customDeepL || (isFree ? "https://api-free.deepl.com/*" : "https://api.deepl.com/*"));
  }
  for (const route of getUniqueRoutedProviders()) {
    if (route === "gateway") {
      const gwErr = checkUrlValid(payload.gatewayUrl || DEFAULTS.gatewayUrl, false);
      if (gwErr) {
        setStatus(`Gateway: ${gwErr}`, true);
        flashButtonState("saveBtn", "err", "✕ Invalid URL", "Save Settings", 1500);
        return;
      }
      const pat = extractOriginPattern(payload.gatewayUrl || DEFAULTS.gatewayUrl);
      if (pat && !customOrigins.includes(pat)) customOrigins.push(pat);
      continue;
    }
    if (cleanUrls[route]) {
      const needsHttps = !["ollama", "custom"].includes(route);
      const err = checkUrlValid(cleanUrls[route], needsHttps);
      if (err) {
        setStatus(`${route}: ${err}`, true);
        flashButtonState("saveBtn", "err", "✕ Invalid URL", "Save Settings", 1500);
        return;
      }
      const pat = extractOriginPattern(cleanUrls[route]);
      if (pat && !customOrigins.includes(pat)) customOrigins.push(pat);
    }
  }
  const runAfterSave = () => {
    setStatus("");
    if (!andTest) {
      flashButtonState("saveBtn", "ok", popupT("btn.saved"), popupT("btn.save"));
      return;
    }
    if (payload.connectionMode === "direct") {
      const preset = payload.directPreset || "ollama";
      const resolvedUrl = payload.directBaseUrl || PRESET_DEFAULTS[preset]?.baseUrl || "";
      routeTestResults[preset] = { ok: false, testing: true, text: "Testing…" };
      renderDefaultConnBadge();
      chrome.runtime.sendMessage(
        {
          type: "LEKTOR_TEST_ROUTE",
          route: preset,
          apiKey: payload.directApiKey || "",
          baseUrl: resolvedUrl,
        },
        (resp) => {
          if (chrome.runtime.lastError || !resp || !resp.ok) {
            clearVerified(preset);
            routeTestResults[preset] = { ok: false, text: resp?.message || "Connection failed" };
            renderDefaultConnBadge();
            setStatus(resp?.message || "Connection failed", true);
            flashButtonState("testBtn", "err", "✕ Failed", "Test");
            return;
          }
          if (Array.isArray(resp.models) && resp.models.length) {
            fetchedModelsByRoute[preset] = resp.models;
            saveFetchedModelsToStorage();
            if (detectedModelSelect && detectedModelsWrap) {
              const opts = resp.models.map((m) => {
                const opt = document.createElement("option");
                opt.value = `${preset}|${resolvedUrl}|${m}`;
                opt.textContent = m;
                return opt;
              });
              detectedModelSelect.replaceChildren(...opts);
              const curModel = (document.getElementById("directModel")?.value || "").trim();
              if (curModel && resp.models.includes(curModel)) {
                detectedModelSelect.value = `${preset}|${resolvedUrl}|${curModel}`;
              }
              detectedModelsWrap.classList.remove("hidden");
            }
          }
          recordVerified(preset, resp.message || "Connected", resolvedUrl, payload.directApiKey || "");
          renderRoutedCredentials();
          setStatus(resp.message || "Connected");
          flashButtonState("testBtn", "ok", "✓ OK", "Test");
        }
      );
    } else {
      routeTestResults.gateway = { ok: false, testing: true, text: "Testing…" };
      renderDefaultConnBadge();
      loadProviders(payload.provider, true);
    }
  };
  const persist = (afterSave) => {
    chrome.storage.local.set(payload, () => {
      if (chrome.runtime.lastError) {
        setStatus("Could not save settings.", true);
        flashButtonState("saveBtn", "err", "✕ Failed", "Save Settings", 1500);
        return;
      }
      if (typeof afterSave === "function") afterSave();
    });
  };
  if (customOrigins.length && chrome.permissions?.request) {
    // Persist settings BEFORE calling chrome.permissions.request because Chrome
    // closes the extension popup when showing the native host-permission dialog,
    // which would otherwise discard unsaved inputs and drop the callback.
    chrome.storage.local.set(payload, () => {
      void chrome.runtime.lastError;
    });
    chrome.permissions.request({ origins: customOrigins }, (granted) => {
      if (chrome.runtime.lastError) return;
      if (granted === false) {
        setStatus("Saved, but host permission was declined.", true);
        flashButtonState("saveBtn", "err", "✕ Declined", "Save Settings", 1500);
        return;
      }
      runAfterSave();
    });
  } else {
    persist(runAfterSave);
  }
}

// Query active tab hostname for "Pause on <hostname>"
if (chrome.tabs?.query) {
  chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
    if (chrome.runtime.lastError || !tabs?.[0]) return;
    activeTabId = tabs[0].id ?? null;
    activeTabHost = safeHostFromUrl(tabs[0].url || tabs[0].pendingUrl || "");
    renderPauseUI();
    if (!activeTabHost && activeTabId != null && chrome.tabs?.sendMessage) {
      chrome.tabs.sendMessage(activeTabId, { type: "LEKTOR_PING_HOST" }, (resp) => {
        if (chrome.runtime.lastError || !resp?.host) return;
        activeTabHost = String(resp.host || "").toLowerCase().slice(0, 128);
        renderPauseUI();
      });
    }
  });
}

chrome.storage.local.get(DEFAULTS, (cfg) => {
  if (chrome.runtime.lastError || !cfg) return;
  for (const id of fields) {
    const el = document.getElementById(id);
    if (el) el.value = cfg[id] ?? "";
  }
  currentProtectedTerms = Array.isArray(cfg.protectedTerms)
    ? parseProtectedTerms(cfg.protectedTerms.join(","))
    : [];
  if (protectedTermsInput) {
    protectedTermsInput.value = "";
  }
  if (rememberPerSiteTone) {
    rememberPerSiteTone.checked = cfg.rememberPerSiteTone !== false;
  }
  if (inlineUnderlines) {
    inlineUnderlines.checked = cfg.inlineUnderlines !== false;
  }
  if (selectionQuickButton) {
    selectionQuickButton.checked = cfg.selectionQuickButton !== false;
  }
  if (autoCheckUpdatesToggle) {
    autoCheckUpdatesToggle.setAttribute("aria-pressed", cfg.autoCheckUpdates !== false ? "true" : "false");
  }
  currentSiteProfiles =
    cfg.siteProfiles && typeof cfg.siteProfiles === "object" ? { ...cfg.siteProfiles } : {};
  currentPausedAll = Boolean(cfg.pausedAll);
  currentPausedSites = Array.isArray(cfg.pausedSites)
    ? cfg.pausedSites.map((s) => String(s).toLowerCase()).filter(Boolean)
    : [];
  currentProviderKeys =
    cfg.providerKeys && typeof cfg.providerKeys === "object" ? { ...cfg.providerKeys } : {};
  if (cfg.directPreset && cfg.directApiKey && !currentProviderKeys[cfg.directPreset]) {
    currentProviderKeys[cfg.directPreset] = cfg.directApiKey;
  }
  if (cfg.deeplApiKey && !currentProviderKeys.deepl) {
    currentProviderKeys.deepl = cfg.deeplApiKey;
  }
  if (directApiKeyInput && cfg.directPreset && currentProviderKeys[cfg.directPreset]) {
    directApiKeyInput.value = currentProviderKeys[cfg.directPreset];
  }
  currentRouteBaseUrls =
    cfg.routeBaseUrls && typeof cfg.routeBaseUrls === "object" ? { ...cfg.routeBaseUrls } : {};
  currentRouteModels =
    cfg.routeModels && typeof cfg.routeModels === "object" ? { ...cfg.routeModels } : {};
  currentVerifiedStatuses =
    cfg.verifiedStatuses && typeof cfg.verifiedStatuses === "object" ? { ...cfg.verifiedStatuses } : {};
  fetchedModelsByRoute =
    cfg.fetchedModelsByRoute && typeof cfg.fetchedModelsByRoute === "object" ? { ...cfg.fetchedModelsByRoute } : {};
  renderSiteProfiles();
  renderProtectedTerms();
  renderPauseUI();
  if (routingDetails) routingDetails.open = false;
  syncVisibility();
  if (cfg.connectionMode === "gateway") {
    loadProviders(cfg.provider || "");
  }
  applyPopupTheme(cfg.themeMode || "auto");
  applyPopupI18n(cfg.uiLanguage || "auto");
  initExtensionUpdateChecker(cfg.autoCheckUpdates !== false);
});

tabGeneralBtn?.addEventListener("click", () => setActiveTab("general"));
tabAiBtn?.addEventListener("click", () => setActiveTab("ai"));

defaultEngineSel?.addEventListener("change", () => {
  const val = defaultEngineSel.value;
  if (val === "gateway") {
    modeSel.value = "gateway";
  } else {
    modeSel.value = "direct";
    if (directPresetSel) directPresetSel.value = val;
    if (directApiKeyInput) {
      directApiKeyInput.value = currentProviderKeys[val] || "";
    }
    if (directBaseUrlInput) {
      directBaseUrlInput.value = currentRouteBaseUrls[val] || PRESET_DEFAULTS[val]?.baseUrl || "";
    }
    if (directModelInput) {
      const hasKey = val === "ollama" || val === "custom" || Boolean((currentProviderKeys[val] || "").trim());
      directModelInput.placeholder = hasKey ? (PRESET_DEFAULTS[val]?.model || "Model ID") : "Add API key & click Test…";
      directModelInput.value = currentRouteModels[val] || "";
    }
    detectedModelsWrap?.classList.add("hidden");
  }
  syncVisibility();
});
gatewayUrlInput?.addEventListener("input", () => {
  clearVerified("gateway");
});
gatewayApiKeyInput?.addEventListener("input", () => {
  clearVerified("gateway");
});
directApiKeyInput?.addEventListener("input", () => {
  const preset = directPresetSel?.value;
  if (preset) {
    currentProviderKeys[preset] = directApiKeyInput.value.trim();
    clearVerified(preset);
  }
});
directBaseUrlInput?.addEventListener("input", () => {
  const preset = directPresetSel?.value;
  if (preset) {
    currentRouteBaseUrls[preset] = directBaseUrlInput.value.trim();
    clearVerified(preset);
  }
});
directModelInput?.addEventListener("input", () => {
  const preset = directPresetSel?.value;
  if (preset) currentRouteModels[preset] = directModelInput.value.trim();
});
resetRoutesBtn?.addEventListener("click", (e) => {
  e.preventDefault();
  e.stopPropagation();
  if (fixRouteSel) fixRouteSel.value = "default";
  if (rewriteRouteSel) rewriteRouteSel.value = "default";
  if (translateRouteSel) translateRouteSel.value = "default";
  syncVisibility();
  setStatus("Per-Action Routing reset (click Save)");
});
document.getElementById("resetConnBtn")?.addEventListener("click", () => {
  if (modeSel.value === "gateway") {
    const prov = document.getElementById("provider");
    if (gatewayUrlInput) gatewayUrlInput.value = "http://127.0.0.1:8090";
    if (gatewayApiKeyInput) gatewayApiKeyInput.value = "";
    if (prov) prov.value = "";
    clearVerified("gateway");
    setStatus("Gateway reset to default (click Save)");
  } else {
    const preset = directPresetSel?.value || "ollama";
    delete currentProviderKeys[preset];
    delete currentRouteBaseUrls[preset];
    delete currentRouteModels[preset];
    if (directApiKeyInput) directApiKeyInput.value = "";
    if (directBaseUrlInput) directBaseUrlInput.value = PRESET_DEFAULTS[preset]?.baseUrl || "";
    if (directModelInput) directModelInput.value = PRESET_DEFAULTS[preset]?.model || "";
    detectedModelsWrap?.classList.add("hidden");
    clearVerified(preset);
    setStatus("Provider reset to default (click Save)");
  }
  renderRoutedCredentials();
});
fixRouteSel?.addEventListener("change", syncVisibility);
rewriteRouteSel?.addEventListener("change", syncVisibility);
translateRouteSel?.addEventListener("change", syncVisibility);

function setPausePopoverOpen(open) {
  if (!pausePopover || !quickPauseBtn) return;
  pausePopover.classList.toggle("hidden", !open);
  quickPauseBtn.setAttribute("aria-expanded", open ? "true" : "false");
}

quickPauseBtn?.addEventListener("click", (e) => {
  e.stopPropagation();
  const isOpen = pausePopover && !pausePopover.classList.contains("hidden");
  setPausePopoverOpen(!isOpen);
});

document.addEventListener("click", (e) => {
  if (!pausePopover || pausePopover.classList.contains("hidden")) return;
  if (pausePopover.contains(e.target) || quickPauseBtn?.contains(e.target)) return;
  setPausePopoverOpen(false);
});

document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && pausePopover && !pausePopover.classList.contains("hidden")) {
    e.preventDefault();
    e.stopPropagation();
    setPausePopoverOpen(false);
  }
});

pauseSiteToggle?.addEventListener("change", () => {
  if (!activeTabHost) return;
  if (pauseSiteToggle.checked) {
    if (!currentPausedSites.includes(activeTabHost)) {
      currentPausedSites = [...currentPausedSites, activeTabHost].slice(-100);
    }
    persistPauseState(`Paused on ${activeTabHost}`);
  } else {
    currentPausedSites = currentPausedSites.filter((h) => h !== activeTabHost);
    persistPauseState(`Resumed on ${activeTabHost}`);
  }
});

pauseAllToggle?.addEventListener("change", () => {
  currentPausedAll = Boolean(pauseAllToggle.checked);
  persistPauseState(currentPausedAll ? "Paused on all sites" : "Resumed");
});

clearPausedBtn?.addEventListener("click", () => {
  currentPausedAll = false;
  currentPausedSites = [];
  persistPauseState("Resumed on all sites");
});

inlineUnderlines?.addEventListener("change", () => {
  const enabled = Boolean(inlineUnderlines.checked);
  chrome.storage.local.set({ inlineUnderlines: enabled }, () => {
    if (chrome.runtime.lastError) return;
    setStatus(enabled ? "Inline underlines on" : "Inline underlines off");
  });
  notifyActiveTabSettings({ inlineUnderlines: enabled });
});

selectionQuickButton?.addEventListener("change", () => {
  const enabled = Boolean(selectionQuickButton.checked);
  chrome.storage.local.set({ selectionQuickButton: enabled }, () => {
    if (chrome.runtime.lastError) return;
    setStatus(enabled ? "Selection button on" : "Selection button off");
  });
  notifyActiveTabSettings({ selectionQuickButton: enabled });
});

rememberPerSiteTone?.addEventListener("change", () => {
  const enabled = Boolean(rememberPerSiteTone.checked);
  chrome.storage.local.set({ rememberPerSiteTone: enabled }, () => {
    if (chrome.runtime.lastError) return;
    renderSiteProfiles();
  });
  notifyActiveTabSettings({ rememberPerSiteTone: enabled });
});

detectLocalBtn?.addEventListener("click", () => {
  detectLocalBtn.disabled = true;
  detectLocalBtn.textContent = "Scanning…";
  chrome.runtime.sendMessage({ type: "LEKTOR_DETECT_LOCAL_AI" }, (resp) => {
    detectLocalBtn.disabled = false;
    detectLocalBtn.textContent = "Detect Local";
    if (chrome.runtime.lastError) return;
    const servers = resp?.ok && Array.isArray(resp.servers) ? resp.servers : [];
    if (!servers.length) {
      detectedModelsWrap?.classList.add("hidden");
      setStatus("No local Ollama / LM Studio / MLX found on 127.0.0.1", true);
      return;
    }
    const primary = servers[0];
    if (modeSel) modeSel.value = "direct";
    if (directPresetSel) directPresetSel.value = primary.preset;
    if (directBaseUrlInput) directBaseUrlInput.value = primary.baseUrl;
    if (directModelInput && primary.recommendedModel) directModelInput.value = primary.recommendedModel;
    currentRouteBaseUrls[primary.preset] = primary.baseUrl;
    if (primary.recommendedModel) currentRouteModels[primary.preset] = primary.recommendedModel;
    if (Array.isArray(primary.models) && primary.models.length) {
      fetchedModelsByRoute[primary.preset] = primary.models;
    }
    saveFetchedModelsToStorage();
    const count = primary.models.length;
    recordVerified(primary.preset, `Connected (${count} model${count === 1 ? "" : "s"})`, primary.baseUrl, "");
    syncVisibility();

    if (detectedModelSelect && detectedModelsWrap) {
      const opts = [];
      for (const srv of servers) {
        for (const m of srv.models) {
          const opt = document.createElement("option");
          opt.value = `${srv.preset}|${srv.baseUrl}|${m}`;
          opt.textContent = `${srv.label} · ${m}`;
          opts.push(opt);
        }
      }
      detectedModelSelect.replaceChildren(...opts);
      if (primary.recommendedModel) {
        detectedModelSelect.value = `${primary.preset}|${primary.baseUrl}|${primary.recommendedModel}`;
      }
      detectedModelsWrap.classList.toggle("hidden", opts.length === 0);
    }
    setStatus(
      `Found ${primary.label} (${primary.models.length} model${primary.models.length === 1 ? "" : "s"})`
    );
  });
});

detectedModelSelect?.addEventListener("change", () => {
  const parts = String(detectedModelSelect.value || "").split("|");
  if (parts.length === 3) {
    const [preset, baseUrl, model] = parts;
    const presetEl = document.getElementById("directPreset");
    const urlEl = document.getElementById("directBaseUrl");
    const modelEl = document.getElementById("directModel");
    if (presetEl) presetEl.value = preset;
    if (urlEl) urlEl.value = baseUrl;
    if (modelEl) modelEl.value = model;
    currentRouteBaseUrls[preset] = baseUrl;
    currentRouteModels[preset] = model;
    syncVisibility();
  }
});

resetSitesBtn?.addEventListener("click", () => {
  currentSiteProfiles = {};
  chrome.storage.local.set({ siteProfiles: {} }, () => {
    if (chrome.runtime.lastError) return;
    renderSiteProfiles();
    setStatus("Cleared remembered sites");
  });
});

addTermBtn?.addEventListener("click", addProtectedTermsFromInput);
protectedTermsInput?.addEventListener("keydown", (e) => {
  if (e.key === "Enter" && !e.isComposing) {
    e.preventDefault();
    addProtectedTermsFromInput();
  }
});
clearTermsBtn?.addEventListener("click", () => {
  currentProtectedTerms = [];
  persistProtectedTerms("Cleared protected terms");
});

document.getElementById("saveBtn")?.addEventListener("click", () => saveSettings(false));
document.getElementById("testBtn")?.addEventListener("click", () => saveSettings(true));

// ---------------------------------------------------------------------------
// Privacy-First GitHub Releases Update Checker (zero telemetry, CORS-friendly)
// ---------------------------------------------------------------------------
const LEKTOR_LATEST_RELEASE_API = "https://api.github.com/repos/Bostame/lektor/releases/latest";
const LEKTOR_TRUSTED_RELEASE_PREFIX = "https://github.com/Bostame/lektor/releases/";
const UPDATE_CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000;
let availableReleaseInfo = null;
let updateCheckInFlight = false;

function semverParts(raw) {
  const cleaned = String(raw || "")
    .trim()
    .replace(/^[vV]/, "")
    .split(/[-+]/)[0];
  const parts = cleaned
    .split(".")
    .map((p) => Number.parseInt(p, 10))
    .filter((n) => Number.isFinite(n));
  return parts.length ? parts : [0, 0, 0];
}

function isNewerSemver(latest, current) {
  const a = semverParts(latest);
  const b = semverParts(current);
  const len = Math.max(a.length, b.length);
  for (let i = 0; i < len; i++) {
    const av = i < a.length ? a[i] : 0;
    const bv = i < b.length ? b[i] : 0;
    if (av !== bv) return av > bv;
  }
  return false;
}

function parseTrustedRelease(payload) {
  if (!payload || typeof payload !== "object") return null;
  if (payload.draft === true || payload.prerelease === true) return null;
  const tag = String(payload.tag_name || "").trim();
  const url = String(payload.html_url || "").trim();
  if (!tag || !url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX)) return null;
  const version = tag.replace(/^[vV]/, "");
  return { version, url };
}

function getExtensionVersion() {
  try {
    const v = chrome.runtime?.getManifest?.()?.version;
    if (v) return String(v);
  } catch {
    // ignore
  }
  return "0.8.1";
}

function renderUpdateUI(state, info = null) {
  if (extVersionLabel) {
    extVersionLabel.textContent = `v${getExtensionVersion()}`;
  }
  if (!checkUpdateBtn) return;
  checkUpdateBtn.classList.remove("has-update", "up-to-date");
  if (state === "available" && info) {
    availableReleaseInfo = info;
    checkUpdateBtn.textContent = popupT("btn.updateVersion", { version: info.version });
    checkUpdateBtn.classList.add("has-update");
    checkUpdateBtn.title = `Open Lektor v${info.version} on GitHub Releases`;
    if (updateHeaderPill) {
      updateHeaderPill.href = info.url;
      updateHeaderPill.textContent = `↓ v${info.version}`;
      updateHeaderPill.title = `Update available: Lektor v${info.version} — open GitHub Releases`;
      updateHeaderPill.classList.remove("hidden");
    }
    return;
  }
  availableReleaseInfo = null;
  updateHeaderPill?.classList.add("hidden");
  if (state === "checking") {
    checkUpdateBtn.textContent = popupT("btn.checking");
  } else if (state === "up-to-date") {
    checkUpdateBtn.textContent = popupT("btn.upToDate");
    checkUpdateBtn.classList.add("up-to-date");
    checkUpdateBtn.title = "You are on the latest Lektor release (click to re-check)";
  } else if (state === "error") {
    checkUpdateBtn.textContent = popupT("btn.retryUpdate");
    checkUpdateBtn.title = "Could not reach GitHub Releases (click to retry)";
  } else {
    checkUpdateBtn.textContent = popupT("btn.checkUpdatesShort");
    checkUpdateBtn.title = "Check GitHub Releases for a newer Lektor version (zero telemetry)";
  }
}

async function checkForExtensionUpdates({ silent = false } = {}) {
  if (updateCheckInFlight) return;
  updateCheckInFlight = true;
  if (!silent) renderUpdateUI("checking");
  const current = getExtensionVersion();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const resp = await fetch(LEKTOR_LATEST_RELEASE_API, {
      method: "GET",
      cache: "no-store",
      credentials: "omit",
      headers: { Accept: "application/vnd.github+json" },
      signal: controller.signal,
    });
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    const data = await resp.json();
    const parsed = parseTrustedRelease(data);
    if (!parsed) throw new Error("Invalid release payload");
    const now = Date.now();
    if (isNewerSemver(parsed.version, current)) {
      chrome.storage?.local?.set?.({
        lektorUpdateLastCheckAt: now,
        lektorUpdateAvailable: parsed,
      });
      renderUpdateUI("available", parsed);
    } else {
      chrome.storage?.local?.set?.({
        lektorUpdateLastCheckAt: now,
        lektorUpdateAvailable: null,
      });
      if (!silent) renderUpdateUI("up-to-date");
    }
  } catch {
    if (!silent) renderUpdateUI("error");
  } finally {
    clearTimeout(timer);
    updateCheckInFlight = false;
  }
}

function initExtensionUpdateChecker(autoCheckEnabled) {
  if (extVersionLabel) {
    extVersionLabel.textContent = `v${getExtensionVersion()}`;
  }
  chrome.storage?.local?.get?.(
    { lektorUpdateLastCheckAt: 0, lektorUpdateAvailable: null },
    (cache) => {
      if (chrome.runtime?.lastError || !cache) return;
      const current = getExtensionVersion();
      const cached = cache.lektorUpdateAvailable;
      if (
        cached &&
        typeof cached.version === "string" &&
        typeof cached.url === "string" &&
        cached.url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX) &&
        isNewerSemver(cached.version, current)
      ) {
        renderUpdateUI("available", cached);
      } else if (cached) {
        chrome.storage.local.set({ lektorUpdateAvailable: null });
      }
      if (!autoCheckEnabled) return;
      const last = Number(cache.lektorUpdateLastCheckAt || 0);
      if (!last || Date.now() - last >= UPDATE_CHECK_INTERVAL_MS) {
        checkForExtensionUpdates({ silent: true });
      }
    }
  );
}

autoCheckUpdatesToggle?.addEventListener("click", () => {
  const next = autoCheckUpdatesToggle.getAttribute("aria-pressed") !== "true";
  autoCheckUpdatesToggle.setAttribute("aria-pressed", next ? "true" : "false");
  chrome.storage.local.set({ autoCheckUpdates: next }, () => {
    if (chrome.runtime.lastError) return;
    setStatus(next ? "Daily update check enabled" : "Automatic update check disabled");
  });
});

checkUpdateBtn?.addEventListener("click", () => {
  if (availableReleaseInfo && availableReleaseInfo.url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX)) {
    if (chrome.tabs?.create) {
      chrome.tabs.create({ url: availableReleaseInfo.url });
    } else {
      window.open(availableReleaseInfo.url, "_blank", "noopener,noreferrer");
    }
    return;
  }
  checkForExtensionUpdates({ silent: false });
});

// ---------------------------------------------------------------------------
// Popup UI Localization (Auto / English / Deutsch)
// ---------------------------------------------------------------------------
const POPUP_I18N = {
  en: {
    "settings.general": "General",
    "settings.aiRouting": "AI & Routing",
    "settings.sitePause": "Site & Pause",
    "settings.pauseThisSiteSub": "Hide inline underlines & corner pill on this hostname",
    "settings.pauseAllSites": "Pause on all sites",
    "settings.writingGlossary": "Writing & Glossary",
    "settings.languageAppearance": "Language & Appearance",
    "settings.inlineUnderlines": "Inline underlines",
    "settings.inlineUnderlinesSub": "Editorial bars & 1-click hover quick-fix inside fields",
    "settings.selectionQuickBtn": "Selection quick button",
    "settings.selectionQuickBtnSub": "Show a 1-click pen icon beside highlighted text",
    "settings.rememberToneSite": "Remember tone per site",
    "settings.rememberToneSiteSub": "Recalls Formal/Casual & language per host",
    "settings.protectedTerms": "Protected Terms (Glossary)",
    "settings.languagePair": "Language Pair",
    "settings.uiLanguage": "Interface Language",
    "settings.theme": "Theme",
    "settings.defaultTone": "Default Tone",
    "settings.formality": "Formality",
    "settings.pauseOnSite": "Pause on {host}",
    "settings.pauseBrowserPage": "This tab (browser page)",
    "settings.pauseBrowserPageSub": "Open any website to pause per-site",
    "footer.shortcutHint": "Alt+Shift+L or right-click",
    "placeholder.glossary": "Add brand or term (e.g. Ollama, WireGuard)…",
    "btn.add": "Add",
    "btn.auto": "Auto",
    "btn.save": "Save",
    "btn.saved": "Saved",
    "btn.resumeAll": "Resume All",
    "btn.saveSettings": "Save Settings",
    "btn.test": "Test",
    "btn.checkUpdatesShort": "Check updates",
    "btn.updateVersion": "Update v{version}",
    "btn.retryUpdate": "Retry update",
    "btn.upToDate": "Up to date",
    "btn.checking": "Checking…",
    "btn.pause": "Pause",
    "btn.paused": "Paused",
    "btn.detectLocal": "Detect Local",
    "tab.fix": "Fix",
    "tab.rewrite": "Rewrite",
    "tab.translate": "Translate",
    "settings.defaultEngine": "Default Engine",
    "settings.perActionRouting": "Per-Action Routing",
    "settings.custom": "Custom",
    "settings.optional": "Optional",
    "settings.protectedTermsCount": "Never flagged locally or altered/translated by AI ({count}/50)",
  },
  de: {
    "settings.general": "Allgemein",
    "settings.aiRouting": "KI & Routing",
    "settings.sitePause": "Website & Pause",
    "settings.pauseThisSiteSub": "Unterstreichungen & Symbol für diesen Host ausblenden",
    "settings.pauseAllSites": "Auf allen Websites pausieren",
    "settings.writingGlossary": "Schreiben & Glossar",
    "settings.languageAppearance": "Sprache & Design",
    "settings.inlineUnderlines": "Inline-Unterstreichungen",
    "settings.inlineUnderlinesSub": "Dezente Markierungen & 1-Klick-Korrektur im Textfeld",
    "settings.selectionQuickBtn": "Auswahl-Schnellbutton",
    "settings.selectionQuickBtnSub": "1-Klick-Füllfeder-Symbol neben markiertem Text anzeigen",
    "settings.rememberToneSite": "Ton pro Website merken",
    "settings.rememberToneSiteSub": "Merkt Formell/Locker & Sprache pro Hostname",
    "settings.protectedTerms": "Geschützte Begriffe (Glossar)",
    "settings.languagePair": "Sprachpaar",
    "settings.uiLanguage": "Oberflächensprache",
    "settings.theme": "Design",
    "settings.defaultTone": "Standard-Ton",
    "settings.formality": "Anrede",
    "settings.pauseOnSite": "Auf {host} pausieren",
    "settings.pauseBrowserPage": "Dieser Tab (Browser-Seite)",
    "settings.pauseBrowserPageSub": "Website öffnen, um pro Seite zu pausieren",
    "footer.shortcutHint": "Alt+Shift+L oder Rechtsklick",
    "placeholder.glossary": "Marke oder Begriff (z. B. Ollama, WireGuard)…",
    "btn.add": "Hinzufügen",
    "btn.auto": "Auto",
    "btn.save": "Speichern",
    "btn.saved": "Gespeichert",
    "btn.resumeAll": "Fortsetzen",
    "btn.saveSettings": "Speichern",
    "btn.test": "Testen",
    "btn.checkUpdatesShort": "Updates prüfen",
    "btn.updateVersion": "Update v{version}",
    "btn.retryUpdate": "Erneut prüfen",
    "btn.upToDate": "Aktuell",
    "btn.checking": "Prüft…",
    "btn.pause": "Pause",
    "btn.paused": "Pausiert",
    "btn.detectLocal": "Lokal suchen",
    "tab.fix": "Prüfen",
    "tab.rewrite": "Umformulieren",
    "tab.translate": "Übersetzen",
    "settings.defaultEngine": "Standard-Engine",
    "settings.perActionRouting": "Routing pro Aktion",
    "settings.custom": "Angepasst",
    "settings.optional": "Optional",
    "settings.protectedTermsCount": "Werden lokal nicht markiert und von der KI nicht verändert ({count}/50)",
  },
};

function applyPopupTheme(mode) {
  const normalized = mode === "dark" || mode === "light" ? mode : "auto";
  document.documentElement.setAttribute("data-theme", normalized);
}

let activePopupLocale = "en";

function popupT(key, params = null) {
  const dict = POPUP_I18N[activePopupLocale] || POPUP_I18N.en;
  let str = dict[key] || POPUP_I18N.en[key] || key;
  if (params && typeof params === "object") {
    for (const [k, v] of Object.entries(params)) {
      str = str.replaceAll(`{${k}}`, String(v));
    }
  }
  return str;
}

function resolvePopupLocale(pref) {
  if (pref === "de" || pref === "en") return pref;
  const nav = (navigator.language || "en").toLowerCase();
  return nav.startsWith("de") ? "de" : "en";
}

function applyPopupI18n(pref) {
  activePopupLocale = resolvePopupLocale(pref);
  const dict = POPUP_I18N[activePopupLocale] || POPUP_I18N.en;
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    if (key && dict[key]) el.textContent = dict[key];
  });
  document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
    const key = el.getAttribute("data-i18n-placeholder");
    if (key && dict[key]) el.setAttribute("placeholder", dict[key]);
  });
  if (protectedTermsSub) {
    protectedTermsSub.textContent = popupT("settings.protectedTermsCount", {
      count: currentProtectedTerms.length,
    });
  }
  if (checkUpdateBtn && !availableReleaseInfo && !updateCheckInFlight) {
    checkUpdateBtn.textContent = checkUpdateBtn.classList.contains("up-to-date")
      ? popupT("btn.upToDate")
      : popupT("btn.checkUpdatesShort");
  }
  if (quickPauseLabel) {
    const paused = quickPauseBtn?.classList.contains("paused");
    quickPauseLabel.textContent = paused ? popupT("btn.paused") : popupT("btn.pause");
  }
  const uiLangVal = document.getElementById("uiLanguage")?.value || pref || "auto";
  document.querySelectorAll("#uiLanguageSeg .seg-opt").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.val === uiLangVal);
  });
  const themeVal = document.getElementById("themeMode")?.value || "auto";
  document.querySelectorAll("#themeModeSeg .seg-opt").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.val === themeVal);
    if (btn.dataset.val === "auto") btn.textContent = "Auto";
    if (btn.dataset.val === "dark") btn.textContent = activePopupLocale === "de" ? "Dunkel" : "Dark";
    if (btn.dataset.val === "light") btn.textContent = activePopupLocale === "de" ? "Hell" : "Light";
  });
  renderPauseUI();
}

document.querySelectorAll("#uiLanguageSeg .seg-opt").forEach((btn) => {
  btn.addEventListener("click", () => {
    const val = btn.dataset.val || "auto";
    const hidden = document.getElementById("uiLanguage");
    if (hidden) hidden.value = val;
    applyPopupI18n(val);
    chrome.storage.local.set({ uiLanguage: val }, () => {
      if (chrome.runtime.lastError) return;
      notifyActiveTabSettings({ uiLanguage: val });
    });
  });
});

document.querySelectorAll("#themeModeSeg .seg-opt").forEach((btn) => {
  btn.addEventListener("click", () => {
    const val = btn.dataset.val || "auto";
    const hidden = document.getElementById("themeMode");
    if (hidden) hidden.value = val;
    document.querySelectorAll("#themeModeSeg .seg-opt").forEach((b) => {
      b.classList.toggle("active", b.dataset.val === val);
    });
    applyPopupTheme(val);
    chrome.storage.local.set({ themeMode: val }, () => {
      if (chrome.runtime.lastError) return;
      notifyActiveTabSettings({ themeMode: val });
    });
  });
});
