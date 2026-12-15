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
  formality: "auto",
  provider: "",
  protectedTerms: [],
  rememberPerSiteTone: true,
  inlineUnderlines: true,
  selectionQuickButton: true,
  siteProfiles: {},
  pausedAll: false,
  pausedSites: [],
  fixRoute: "default",
  rewriteRoute: "default",
  translateRoute: "default",
  deeplApiKey: "",
  providerKeys: {},
  routeBaseUrls: {},
};

const ROUTE_META = {
  deepl: { label: "DeepL API Key (Free :fx or Pro)", placeholder: "Paste DeepL auth key…", needsKey: true, needsUrl: false },
  gemini: { label: "Gemini API Key", placeholder: "Paste Gemini API key…", needsKey: true, needsUrl: false },
  claude: { label: "Claude API Key", placeholder: "Paste Claude API key…", needsKey: true, needsUrl: false },
  openai: { label: "OpenAI API Key", placeholder: "Paste OpenAI API key…", needsKey: true, needsUrl: false },
  mistral: { label: "Mistral API Key", placeholder: "Paste Mistral API key…", needsKey: true, needsUrl: false },
  ollama: { label: "Local Ollama Base URL", placeholder: "http://127.0.0.1:11434/v1", needsKey: false, needsUrl: true, defaultUrl: "http://127.0.0.1:11434/v1" },
  custom: { label: "Custom Server URL & Key", placeholder: "Optional Bearer key…", needsKey: true, needsUrl: true, defaultUrl: "http://127.0.0.1:1234/v1" },
};

const fields = Object.keys(DEFAULTS).filter(
  (k) =>
    k !== "protectedTerms" &&
    k !== "rememberPerSiteTone" &&
    k !== "inlineUnderlines" &&
    k !== "selectionQuickButton" &&
    k !== "siteProfiles" &&
    k !== "pausedAll" &&
    k !== "pausedSites" &&
    k !== "deeplApiKey" &&
    k !== "providerKeys" &&
    k !== "routeBaseUrls"
);

const statusEl = document.getElementById("status");
const modeSel = document.getElementById("connectionMode");
const modeDirectBtn = document.getElementById("modeDirectBtn");
const modeGatewayBtn = document.getElementById("modeGatewayBtn");
const directPresetSel = document.getElementById("directPreset");
const directBaseUrlWrap = document.getElementById("directBaseUrlWrap");
const directApiKeyWrap = document.getElementById("directApiKeyWrap");
const directApiKeyLabel = document.getElementById("directApiKeyLabel");
const gatewayFields = document.getElementById("gatewayFields");
const directFields = document.getElementById("directFields");
const protectedTermsInput = document.getElementById("protectedTermsInput");
const rememberPerSiteTone = document.getElementById("rememberPerSiteTone");
const inlineUnderlines = document.getElementById("inlineUnderlines");
const selectionQuickButton = document.getElementById("selectionQuickButton");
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
const routingDetails = document.getElementById("routingDetails");
const routedCredentialsWrap = document.getElementById("routedCredentialsWrap");
const directApiKeyInput = document.getElementById("directApiKey");

const tabGeneralBtn = document.getElementById("tabGeneral");
const tabAiBtn = document.getElementById("tabAi");
const panelGeneral = document.getElementById("panelGeneral");
const panelAi = document.getElementById("panelAi");

const quickPauseBtn = document.getElementById("quickPauseBtn");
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
let currentPausedSites = [];
let currentPausedAll = false;
let currentProviderKeys = {};
let currentRouteBaseUrls = {};
let routeTestResults = {};
let activeTabId = null;
let activeTabHost = "";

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

function renderRoutedCredentials() {
  if (!routedCredentialsWrap) return;
  const routes = getUniqueRoutedProviders();
  routedCredentialsWrap.replaceChildren();
  routedCredentialsWrap.classList.toggle("hidden", routes.length === 0);

  for (const route of routes) {
    const meta = ROUTE_META[route];
    const field = document.createElement("div");
    field.className = "field";

    const head = document.createElement("div");
    head.className = "route-cred-head";
    const lbl = document.createElement("label");
    lbl.textContent = meta.label;
    const statusSpan = document.createElement("span");
    statusSpan.className = "route-cred-status";
    const st = routeTestResults[route];
    if (st) {
      statusSpan.textContent = st.text;
      statusSpan.style.color = st.ok ? "#34d399" : st.testing ? "#9ca3af" : "#f87171";
    }
    head.appendChild(lbl);
    head.appendChild(statusSpan);
    field.appendChild(head);

    const runRouteTest = () => {
      const keyVal = (currentProviderKeys[route] || "").trim();
      const urlVal = (currentRouteBaseUrls[route] || meta.defaultUrl || "").trim();
      const originsToReq = [];
      if (route === "deepl") {
        originsToReq.push(keyVal.endsWith(":fx") ? "https://api-free.deepl.com/*" : "https://api.deepl.com/*");
      } else if (meta.needsUrl && urlVal) {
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
              routeTestResults[route] = { ok: false, text: "Test failed" };
            } else {
              routeTestResults[route] = { ok: Boolean(resp.ok), text: resp.message || (resp.ok ? "Connected" : "Failed") };
            }
            const res = routeTestResults[route];
            statusSpan.textContent = res.ok ? `✓ ${res.text}` : `✕ ${res.text}`;
            statusSpan.style.color = res.ok ? "#34d399" : "#f87171";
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

    if (meta.needsUrl) {
      const row = document.createElement("div");
      row.className = "route-cred-row";
      const urlInput = document.createElement("input");
      urlInput.type = "url";
      urlInput.placeholder = meta.defaultUrl || "http://127.0.0.1:11434/v1";
      urlInput.value = currentRouteBaseUrls[route] || "";
      urlInput.addEventListener("input", () => {
        currentRouteBaseUrls[route] = urlInput.value.trim();
        if (route === directPresetSel?.value) {
          const dUrl = document.getElementById("directBaseUrl");
          if (dUrl) dUrl.value = urlInput.value;
        }
      });
      const testBtn = document.createElement("button");
      testBtn.type = "button";
      testBtn.className = "secondary route-test-btn";
      testBtn.textContent = "Test";
      testBtn.addEventListener("click", runRouteTest);
      row.appendChild(urlInput);
      row.appendChild(testBtn);
      field.appendChild(row);
    }

    if (meta.needsKey) {
      const row = document.createElement("div");
      row.className = "route-cred-row";
      const keyInput = document.createElement("input");
      keyInput.type = "password";
      keyInput.placeholder = meta.placeholder;
      keyInput.value = currentProviderKeys[route] || "";
      keyInput.addEventListener("input", () => {
        currentProviderKeys[route] = keyInput.value.trim();
        if (route === directPresetSel?.value && directApiKeyInput) {
          directApiKeyInput.value = keyInput.value;
        }
      });
      row.appendChild(keyInput);
      if (!meta.needsUrl) {
        const testBtn = document.createElement("button");
        testBtn.type = "button";
        testBtn.className = "secondary route-test-btn";
        testBtn.textContent = "Test";
        testBtn.addEventListener("click", runRouteTest);
        row.appendChild(testBtn);
      }
      field.appendChild(row);
    }

    routedCredentialsWrap.appendChild(field);
  }
}

function syncVisibility() {
  const isDirect = modeSel.value === "direct";
  modeDirectBtn?.classList.toggle("active", isDirect);
  modeGatewayBtn?.classList.toggle("active", !isDirect);
  gatewayFields?.classList.toggle("hidden", isDirect);
  directFields?.classList.toggle("hidden", !isDirect);
  const hasCustomRoute =
    (fixRouteSel?.value && fixRouteSel.value !== "default") ||
    (rewriteRouteSel?.value && rewriteRouteSel.value !== "default") ||
    (translateRouteSel?.value && translateRouteSel.value !== "default");
  routingCustomBadge?.classList.toggle("hidden", !hasCustomRoute);
  renderRoutedCredentials();

  const preset = directPresetSel?.value || "ollama";
  const needsBaseUrl = preset === "ollama" || preset === "custom";
  const showsApiKey = preset !== "ollama";
  directBaseUrlWrap?.classList.toggle("hidden", !needsBaseUrl);
  directApiKeyWrap?.classList.toggle("hidden", !showsApiKey);
  if (directApiKeyLabel) {
    directApiKeyLabel.textContent =
      preset === "custom" ? "API Key (optional)" : "API Key";
  }
}

function renderPauseUI() {
  const isSitePaused = Boolean(activeTabHost && currentPausedSites.includes(activeTabHost));
  const isEffectivePaused = currentPausedAll || isSitePaused;

  if (pauseSiteRow) {
    pauseSiteRow.classList.toggle("hidden", !activeTabHost);
  }
  if (pauseSiteTitle) {
    pauseSiteTitle.textContent = activeTabHost
      ? `Pause on ${activeTabHost}`
      : "Pause on this site";
  }
  if (pauseSiteToggle) {
    pauseSiteToggle.checked = isSitePaused;
  }
  if (pauseAllToggle) {
    pauseAllToggle.checked = currentPausedAll;
  }

  if (quickPauseBtn && quickPauseLabel) {
    quickPauseBtn.classList.toggle("paused", isEffectivePaused);
    quickPauseLabel.textContent = isEffectivePaused ? "Paused" : "Pause";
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
  btn.classList.remove("btn-ok", "btn-err");
  btn.classList.add(kind === "ok" ? "btn-ok" : "btn-err");
  btn.textContent = label;
  clearTimeout(btn.__flashTimer);
  btn.__flashTimer = setTimeout(() => {
    btn.classList.remove("btn-ok", "btn-err");
    btn.textContent = fallbackLabel;
  }, ms);
}

function loadProviders(selectedProvider = "", fromTest = false) {
  chrome.runtime.sendMessage({ type: "LEKTOR_FETCH_PROVIDERS" }, (resp) => {
    if (chrome.runtime.lastError || !resp || !resp.ok) {
      if (fromTest) {
        setStatus(`Backend unreachable (${resp?.error || "check URL/key"})`, true);
        flashButtonState("testBtn", "err", "✕ Failed", "Test");
      }
      return;
    }
    const sel = document.getElementById("provider");
    if (sel) {
      const defOpt = document.createElement("option");
      defOpt.value = "";
      defOpt.textContent = "Default Provider";
      sel.replaceChildren(defOpt);
      for (const p of resp.data) {
        const opt = document.createElement("option");
        opt.value = p.id;
        const key = String(p.id || "").trim().toLowerCase();
        const label =
          key === "homelab" || key === "self-hosted" || key === "self_hosted"
            ? "Self-Hosted AI"
            : p.label;
        opt.textContent = `${label} (${p.model})`;
        sel.appendChild(opt);
      }
      sel.value = selectedProvider;
    }
    if (fromTest) {
      setStatus(`Ready • ${resp.data.length} provider(s)`);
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
    return `${u.origin}/*`;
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
  if (protectedTermsInput) {
    payload.protectedTerms = parseProtectedTerms(protectedTermsInput.value);
    protectedTermsInput.value = payload.protectedTerms.join(", ");
  }
  if (rememberPerSiteTone) {
    payload.rememberPerSiteTone = Boolean(rememberPerSiteTone.checked);
  }
  if (inlineUnderlines) {
    payload.inlineUnderlines = Boolean(inlineUnderlines.checked);
  }
  if (selectionQuickButton) {
    payload.selectionQuickButton = Boolean(selectionQuickButton.checked);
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
  payload.routeBaseUrls = cleanUrls;

  const activeUrl = payload.connectionMode === "direct" ? payload.directBaseUrl : payload.gatewayUrl;
  if (activeUrl) {
    try {
      const parsed = new URL(activeUrl);
      if (!["http:", "https:"].includes(parsed.protocol)) throw new Error("bad protocol");
    } catch {
      setStatus("Enter a valid http:// or https:// URL.", true);
      flashButtonState("saveBtn", "err", "✕ Invalid URL", "Save Settings", 1500);
      return;
    }
  }
  const customOrigins = [];
  const customOrigin = extractOriginPattern(activeUrl);
  if (customOrigin) customOrigins.push(customOrigin);
  if (payload.translateRoute === "deepl") {
    const isFree = String(payload.deeplApiKey || "").endsWith(":fx");
    customOrigins.push(isFree ? "https://api-free.deepl.com/*" : "https://api.deepl.com/*");
  }
  for (const route of getUniqueRoutedProviders()) {
    if (ROUTE_META[route]?.needsUrl && cleanUrls[route]) {
      const pat = extractOriginPattern(cleanUrls[route]);
      if (pat && !customOrigins.includes(pat)) customOrigins.push(pat);
    }
  }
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
      setStatus("Saved!");
      if (!andTest) flashButtonState("saveBtn", "ok", "✓ Saved", "Save Settings");
      if (andTest) loadProviders(payload.provider, true);
    });
  } else {
    persist(() => {
      setStatus("Saved!");
      if (!andTest) flashButtonState("saveBtn", "ok", "✓ Saved", "Save Settings");
      if (andTest) loadProviders(payload.provider, true);
    });
  }
}

// Query active tab hostname for "Pause on <hostname>"
if (chrome.tabs?.query) {
  chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
    if (chrome.runtime.lastError || !tabs?.[0]) return;
    activeTabId = tabs[0].id ?? null;
    activeTabHost = safeHostFromUrl(tabs[0].url || "");
    renderPauseUI();
  });
}

chrome.storage.local.get(DEFAULTS, (cfg) => {
  if (chrome.runtime.lastError || !cfg) return;
  for (const id of fields) {
    const el = document.getElementById(id);
    if (el) el.value = cfg[id] ?? "";
  }
  if (protectedTermsInput) {
    protectedTermsInput.value = Array.isArray(cfg.protectedTerms)
      ? cfg.protectedTerms.join(", ")
      : "";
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
  renderSiteProfiles();
  renderPauseUI();
  if (
    (cfg.fixRoute && cfg.fixRoute !== "default") ||
    (cfg.rewriteRoute && cfg.rewriteRoute !== "default") ||
    (cfg.translateRoute && cfg.translateRoute !== "default")
  ) {
    if (routingDetails) routingDetails.open = true;
  }
  syncVisibility();
  loadProviders(cfg.provider || "");
});

tabGeneralBtn?.addEventListener("click", () => setActiveTab("general"));
tabAiBtn?.addEventListener("click", () => setActiveTab("ai"));

modeDirectBtn?.addEventListener("click", () => {
  modeSel.value = "direct";
  syncVisibility();
});
modeGatewayBtn?.addEventListener("click", () => {
  modeSel.value = "gateway";
  syncVisibility();
});
directPresetSel?.addEventListener("change", () => {
  const preset = directPresetSel.value;
  if (directApiKeyInput) {
    directApiKeyInput.value = currentProviderKeys[preset] || "";
  }
  syncVisibility();
});
directApiKeyInput?.addEventListener("input", () => {
  const preset = directPresetSel?.value;
  if (preset) currentProviderKeys[preset] = directApiKeyInput.value.trim();
});
fixRouteSel?.addEventListener("change", syncVisibility);
rewriteRouteSel?.addEventListener("change", syncVisibility);
translateRouteSel?.addEventListener("change", syncVisibility);

quickPauseBtn?.addEventListener("click", () => {
  if (currentPausedAll) {
    currentPausedAll = false;
    persistPauseState("Resumed on all sites");
    return;
  }
  if (activeTabHost) {
    if (currentPausedSites.includes(activeTabHost)) {
      currentPausedSites = currentPausedSites.filter((h) => h !== activeTabHost);
      persistPauseState(`Resumed on ${activeTabHost}`);
    } else {
      currentPausedSites = [...currentPausedSites, activeTabHost].slice(-100);
      persistPauseState(`Paused on ${activeTabHost}`);
    }
  } else {
    currentPausedAll = !currentPausedAll;
    persistPauseState(currentPausedAll ? "Paused on all sites" : "Resumed");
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
    const presetEl = document.getElementById("directPreset");
    const urlEl = document.getElementById("directBaseUrl");
    const modelEl = document.getElementById("directModel");
    if (presetEl) presetEl.value = primary.preset;
    if (urlEl) urlEl.value = primary.baseUrl;
    if (modelEl && primary.recommendedModel) modelEl.value = primary.recommendedModel;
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

document.getElementById("saveBtn")?.addEventListener("click", () => saveSettings(false));
document.getElementById("testBtn")?.addEventListener("click", () => saveSettings(true));
