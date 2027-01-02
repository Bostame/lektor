import { DEFAULTS } from "./shared/defaults.js";
import {
  PRESET_DEFAULTS,
  ROUTE_META,
  credFingerprint,
  extractOriginPattern,
  makeLabeledField,
  makeResetIconBtn,
  parseProtectedTerms,
  safeHostFromUrl,
  setSvgShapes,
  summarizeSiteProfile,
} from "./popup/helpers.js";
import {
  POPUP_I18N,
  applyPopupTheme,
  getActivePopupLocale,
  popupT,
  resolvePopupLocale,
  setActivePopupLocale,
} from "./popup/i18n.js";
import { createUpdateChecker } from "./popup/updater.js";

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

const tabEnginesBtn = document.getElementById("tabEngines");
const tabWritingBtn = document.getElementById("tabWriting");
const tabGeneralBtn = document.getElementById("tabGeneral");
const panelEngines = document.getElementById("panelEngines");
const panelWriting = document.getElementById("panelWriting");
const panelGeneral = document.getElementById("panelGeneral");
const popupScrollBody = document.getElementById("popupScrollBody");
const siteDrawerToggleBtn = document.getElementById("siteDrawerToggleBtn");
const siteDrawerCount = document.getElementById("siteDrawerCount");
const termsDrawerToggleBtn = document.getElementById("termsDrawerToggleBtn");
const termsDrawerCount = document.getElementById("termsDrawerCount");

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
let siteDrawerOpen = false;
let termsDrawerOpen = false;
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
  statusEl.style.color = isError ? "var(--lk-spelling)" : "var(--lk-suggestion)";
}

const updateChecker = createUpdateChecker({
  extVersionLabel,
  checkUpdateBtn,
  updateHeaderPill,
  autoCheckUpdatesToggle,
  setStatus,
  popupT,
});
const initExtensionUpdateChecker = updateChecker.initExtensionUpdateChecker;

const POPUP_DRAFT_KEY = "lektor_popup_draft";
const isTabMode = new URLSearchParams(window.location.search).get("tab") === "1";
if (isTabMode) {
  document.documentElement.classList.add("is-tab-mode");
  document.body.classList.add("is-tab-mode");
}
let activeTabName = "engines";

function savePopupDraft(onDone) {
  const session = chrome.storage?.session;
  if (!session) {
    if (typeof onDone === "function") onDone();
    return;
  }
  // RAM-only non-secret draft so switching to a password manager never loses tab, engine, or URL.
  const draft = {
    tab: activeTabName,
    defaultEngine: defaultEngineSel?.value || "",
    gatewayUrl: gatewayUrlInput?.value || "",
    directBaseUrl: directBaseUrlInput?.value || "",
    directModel: directModelInput?.value || "",
  };
  try {
    session.set({ [POPUP_DRAFT_KEY]: draft }, () => {
      void chrome.runtime.lastError;
      if (typeof onDone === "function") onDone();
    });
  } catch {
    if (typeof onDone === "function") onDone();
  }
}

function clearPopupDraft() {
  const session = chrome.storage?.session;
  if (!session) return;
  try {
    session.remove(POPUP_DRAFT_KEY, () => {
      void chrome.runtime.lastError;
    });
  } catch {}
}

function restorePopupDraft(onRestored) {
  const session = chrome.storage?.session;
  if (!session) {
    if (typeof onRestored === "function") onRestored();
    return;
  }
  try {
    session.get(POPUP_DRAFT_KEY, (res) => {
      if (chrome.runtime.lastError || !res || !res[POPUP_DRAFT_KEY]) {
        if (typeof onRestored === "function") onRestored();
        return;
      }
      const d = res[POPUP_DRAFT_KEY];
      if (d.tab === "engines" || d.tab === "ai" || d.tab === "writing" || d.tab === "general") {
        setActiveTab(d.tab === "ai" ? "engines" : d.tab, { persistDraft: false });
      }
      if (d.defaultEngine && defaultEngineSel) {
        if (d.defaultEngine === "gateway") {
          modeSel.value = "gateway";
        } else {
          modeSel.value = "direct";
          if (directPresetSel) directPresetSel.value = d.defaultEngine;
          if (directApiKeyInput) {
            directApiKeyInput.value = currentProviderKeys[d.defaultEngine] || "";
          }
          if (directBaseUrlInput) {
            directBaseUrlInput.value =
              d.directBaseUrl ||
              currentRouteBaseUrls[d.defaultEngine] ||
              PRESET_DEFAULTS[d.defaultEngine]?.baseUrl ||
              "";
          }
          if (directModelInput) {
            const hasKey =
              d.defaultEngine === "ollama" ||
              d.defaultEngine === "custom" ||
              Boolean((currentProviderKeys[d.defaultEngine] || "").trim());
            directModelInput.placeholder = hasKey
              ? PRESET_DEFAULTS[d.defaultEngine]?.model || "Model ID"
              : "Add API key & click Test…";
            directModelInput.value =
              typeof d.directModel === "string"
                ? d.directModel
                : currentRouteModels[d.defaultEngine] || "";
          }
        }
        defaultEngineSel.value = d.defaultEngine;
      } else {
        if (typeof d.directBaseUrl === "string" && d.directBaseUrl && directBaseUrlInput) {
          directBaseUrlInput.value = d.directBaseUrl;
        }
        if (typeof d.directModel === "string" && d.directModel && directModelInput) {
          directModelInput.value = d.directModel;
        }
      }
      if (typeof d.gatewayUrl === "string" && d.gatewayUrl && gatewayUrlInput) {
        gatewayUrlInput.value = d.gatewayUrl;
      }
      if (typeof onRestored === "function") onRestored();
    });
  } catch {
    if (typeof onRestored === "function") onRestored();
  }
}

function setActiveTab(tab, { persistDraft = true } = {}) {
  const normalized = tab === "writing" || tab === "general" ? tab : "engines";
  activeTabName = normalized;
  tabEnginesBtn?.classList.toggle("active", normalized === "engines");
  tabWritingBtn?.classList.toggle("active", normalized === "writing");
  tabGeneralBtn?.classList.toggle("active", normalized === "general");
  tabEnginesBtn?.setAttribute("aria-selected", String(normalized === "engines"));
  tabWritingBtn?.setAttribute("aria-selected", String(normalized === "writing"));
  tabGeneralBtn?.setAttribute("aria-selected", String(normalized === "general"));
  panelEngines?.classList.toggle("hidden", normalized !== "engines");
  panelWriting?.classList.toggle("hidden", normalized !== "writing");
  panelGeneral?.classList.toggle("hidden", normalized !== "general");
  if (popupScrollBody) popupScrollBody.scrollTop = 0;
  if (persistDraft) savePopupDraft();
}

function getUniqueRoutedProviders() {
  const routes = [];
  for (const r of [fixRouteSel?.value, rewriteRouteSel?.value, translateRouteSel?.value]) {
    if (!r || r === "default" || r === "offline" || !ROUTE_META[r]) continue;
    if (!routes.includes(r)) routes.push(r);
  }
  return routes;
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

function persistProtectedTerms(message) {
  chrome.storage.local.set({ protectedTerms: currentProtectedTerms }, () => {
    if (chrome.runtime.lastError) return;
    renderProtectedTerms();
    if (message) setStatus(message);
    notifyActiveTabSettings({ protectedTerms: currentProtectedTerms });
  });
}

function renderProtectedTerms() {
  const count = currentProtectedTerms.length;
  if (protectedTermsSub) {
    protectedTermsSub.textContent = popupT("settings.protectedTermsCount", { count });
  }
  if (count === 0) termsDrawerOpen = false;
  if (termsDrawerToggleBtn && termsDrawerCount) {
    termsDrawerToggleBtn.classList.toggle("hidden", count === 0);
    termsDrawerToggleBtn.setAttribute("aria-expanded", String(Boolean(termsDrawerOpen && count > 0)));
    termsDrawerCount.textContent =
      count === 1 ? popupT("settings.termsCountOne") : popupT("settings.termsCount", { count });
  }
  clearTermsBtn?.classList.toggle("hidden", count === 0);
  if (!termsChipsRow) return;
  termsChipsRow.replaceChildren();
  termsChipsRow.classList.toggle("hidden", count === 0 || !termsDrawerOpen);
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
  termsDrawerOpen = true;
  persistProtectedTerms(`Added ${incoming.length === 1 ? `"${incoming[0]}"` : `${incoming.length} terms`}`);
}

function renderSiteProfiles() {
  const hosts = Object.keys(currentSiteProfiles || {}).sort();
  const enabled = rememberPerSiteTone ? Boolean(rememberPerSiteTone.checked) : true;
  if (siteProfilesSub) {
    siteProfilesSub.textContent = popupT("settings.rememberToneSiteSub");
  }
  if (!enabled || hosts.length === 0) siteDrawerOpen = false;
  if (siteDrawerToggleBtn && siteDrawerCount) {
    siteDrawerToggleBtn.classList.toggle("hidden", !enabled || hosts.length === 0);
    siteDrawerToggleBtn.setAttribute("aria-expanded", String(Boolean(enabled && siteDrawerOpen && hosts.length > 0)));
    siteDrawerCount.textContent =
      hosts.length === 1 ? popupT("settings.sitesCountOne") : popupT("settings.sitesCount", { count: hosts.length });
  }
  resetSitesBtn?.classList.toggle("hidden", !enabled || hosts.length === 0);
  if (!siteChipsRow) return;
  siteChipsRow.replaceChildren();
  siteChipsRow.classList.toggle("hidden", !enabled || hosts.length === 0 || !siteDrawerOpen);
  for (const host of hosts) {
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
        flashButtonState("testBtn", "err", "✕ Failed", popupT("btn.test"));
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
      flashButtonState("testBtn", "ok", "✓ OK", popupT("btn.test"));
    }
  });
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
      setActiveTab("engines", { persistDraft: false });
      setStatus(err, true);
      flashButtonState("saveBtn", "err", "✕ Invalid URL", popupT("btn.save"), 1500);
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
      setActiveTab("engines", { persistDraft: false });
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
      setActiveTab("engines", { persistDraft: false });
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
      setActiveTab("engines", { persistDraft: false });
      if (routingDetails) routingDetails.open = true;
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
        setActiveTab("engines", { persistDraft: false });
        if (routingDetails) routingDetails.open = true;
        setStatus(`Gateway: ${gwErr}`, true);
        flashButtonState("saveBtn", "err", "✕ Invalid URL", popupT("btn.save"), 1500);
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
        setActiveTab("engines", { persistDraft: false });
        if (routingDetails) routingDetails.open = true;
        setStatus(`${route}: ${err}`, true);
        flashButtonState("saveBtn", "err", "✕ Invalid URL", popupT("btn.save"), 1500);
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
            flashButtonState("testBtn", "err", "✕ Failed", popupT("btn.test"));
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
          flashButtonState("testBtn", "ok", "✓ OK", popupT("btn.test"));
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
        flashButtonState("saveBtn", "err", isDE ? "✕ Fehler" : "✕ Failed", popupT("btn.save"), 1500);
        return;
      }
      clearPopupDraft();
      if (typeof afterSave === "function") afterSave();
    });
  };
  if (customOrigins.length && chrome.permissions?.request) {
    // Persist settings BEFORE calling chrome.permissions.request because Chrome
    // closes the extension popup when showing the native host-permission dialog,
    // which would otherwise discard unsaved inputs and drop the callback.
    chrome.storage.local.set(payload, () => {
      void chrome.runtime.lastError;
      clearPopupDraft();
    });
    chrome.permissions.request({ origins: customOrigins }, (granted) => {
      if (chrome.runtime.lastError) return;
      if (granted === false) {
        setStatus("Saved, but host permission was declined.", true);
        flashButtonState("saveBtn", "err", isDE ? "✕ Abgelehnt" : "✕ Declined", popupT("btn.save"), 1500);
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
  restorePopupDraft(() => {
    syncVisibility();
    if (modeSel?.value === "gateway") {
      loadProviders(cfg.provider || "");
    }
  });
  applyPopupTheme(cfg.themeMode || "auto");
  applyPopupI18n(cfg.uiLanguage || "auto");
  initExtensionUpdateChecker(cfg.autoCheckUpdates !== false);
});

document.getElementById("openInTabBtn")?.addEventListener("click", () => {
  savePopupDraft(() => {
    const url = chrome.runtime.getURL("popup.html?tab=1");
    if (chrome.tabs?.create) {
      chrome.tabs.create({ url }, () => {
        void chrome.runtime.lastError;
        window.close();
      });
    } else {
      window.open(url, "_blank", "noopener");
    }
  });
});

gatewayUrlInput?.addEventListener("input", () => savePopupDraft());
directBaseUrlInput?.addEventListener("input", () => savePopupDraft());
directModelInput?.addEventListener("input", () => savePopupDraft());

tabEnginesBtn?.addEventListener("click", () => setActiveTab("engines"));
tabWritingBtn?.addEventListener("click", () => setActiveTab("writing"));
tabGeneralBtn?.addEventListener("click", () => setActiveTab("general"));

siteDrawerToggleBtn?.addEventListener("click", () => {
  siteDrawerOpen = !siteDrawerOpen;
  renderSiteProfiles();
});

termsDrawerToggleBtn?.addEventListener("click", () => {
  termsDrawerOpen = !termsDrawerOpen;
  renderProtectedTerms();
});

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
  savePopupDraft();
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

function applyPopupI18n(pref) {
  const locale = setActivePopupLocale(pref);
  const dict = POPUP_I18N[locale] || POPUP_I18N.en;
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
  if (checkUpdateBtn && !updateChecker.hasAvailableRelease() && !updateChecker.isCheckInFlight()) {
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
    if (btn.dataset.val === "dark") btn.textContent = getActivePopupLocale() === "de" ? "Dunkel" : "Dark";
    if (btn.dataset.val === "light") btn.textContent = getActivePopupLocale() === "de" ? "Hell" : "Light";
  });
  renderSiteProfiles();
  renderProtectedTerms();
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
