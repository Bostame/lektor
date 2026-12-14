const DEFAULTS = {
  connectionMode: "gateway",
  gatewayUrl: "http://127.0.0.1:8090",
  apiKey: "",
  directPreset: "gemini",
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
  siteProfiles: {},
  fixRoute: "default",
  rewriteRoute: "default",
  translateRoute: "default",
  deeplApiKey: "",
};

const fields = Object.keys(DEFAULTS).filter(
  (k) =>
    k !== "protectedTerms" &&
    k !== "rememberPerSiteTone" &&
    k !== "inlineUnderlines" &&
    k !== "siteProfiles"
);
const statusEl = document.getElementById("status");
const modeSel = document.getElementById("connectionMode");
const gatewayFields = document.getElementById("gatewayFields");
const directFields = document.getElementById("directFields");
const providerWrap = document.getElementById("providerWrap");
const protectedTermsInput = document.getElementById("protectedTermsInput");
const rememberPerSiteTone = document.getElementById("rememberPerSiteTone");
const inlineUnderlines = document.getElementById("inlineUnderlines");
const siteProfilesSub = document.getElementById("siteProfilesSub");
const resetSitesBtn = document.getElementById("resetSitesBtn");
const siteChipsRow = document.getElementById("siteChipsRow");
const detectLocalBtn = document.getElementById("detectLocalBtn");
const detectedModelsWrap = document.getElementById("detectedModelsWrap");
const detectedModelSelect = document.getElementById("detectedModelSelect");
const translateRouteSel = document.getElementById("translateRoute");
const deeplKeyWrap = document.getElementById("deeplKeyWrap");

let currentSiteProfiles = {};

function setStatus(text, isError = false) {
  statusEl.textContent = text;
  statusEl.style.color = isError ? "#f87171" : "#34d399";
}

function syncVisibility() {
  const isDirect = modeSel.value === "direct";
  gatewayFields?.classList.toggle("hidden", isDirect);
  directFields?.classList.toggle("hidden", !isDirect);
  providerWrap?.classList.toggle("hidden", isDirect);
  deeplKeyWrap?.classList.toggle("hidden", translateRouteSel?.value !== "deepl");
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
  for (const host of hosts.slice(0, 8)) {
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
      setStatus(`Gateway unreachable (${resp?.error || "check URL/key"})`, true);
      if (fromTest) flashButtonState("testBtn", "err", "✕ Failed", "Test");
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
        opt.textContent = `${p.label} (${p.model})`;
        sel.appendChild(opt);
      }
      sel.value = selectedProvider;
    }
    setStatus(`Ready • ${resp.data.length} provider(s)`);
    if (fromTest) flashButtonState("testBtn", "ok", "✓ OK", "Test");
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
  // Least-privilege host access: request optional origin permission only when user configures
  // a custom remote/LAN Gateway or OpenAI-compatible server outside the 6 built-in endpoints.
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
  const persist = () => {
    chrome.storage.local.set(payload, () => {
      if (chrome.runtime.lastError) {
        setStatus("Could not save settings.", true);
        flashButtonState("saveBtn", "err", "✕ Failed", "Save Settings", 1500);
        return;
      }
      setStatus("Saved!");
      if (!andTest) flashButtonState("saveBtn", "ok", "✓ Saved", "Save Settings");
      if (andTest) loadProviders(payload.provider, true);
    });
  };
  if (customOrigins.length && chrome.permissions?.request) {
    chrome.permissions.request({ origins: customOrigins }, (granted) => {
      void chrome.runtime.lastError;
      if (granted === false) {
        setStatus("Host permission declined for custom URL.", true);
        flashButtonState("saveBtn", "err", "✕ Declined", "Save Settings", 1500);
        return;
      }
      persist();
    });
  } else {
    persist();
  }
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
  currentSiteProfiles = cfg.siteProfiles && typeof cfg.siteProfiles === "object"
    ? { ...cfg.siteProfiles }
    : {};
  renderSiteProfiles();
  syncVisibility();
  loadProviders(cfg.provider || "");
});

inlineUnderlines?.addEventListener("change", () => {
  const enabled = Boolean(inlineUnderlines.checked);
  chrome.storage.local.set({ inlineUnderlines: enabled }, () => {
    if (chrome.runtime.lastError) return;
    setStatus(enabled ? "Inline underlines on" : "Inline underlines off");
  });
  chrome.tabs?.query({ active: true, currentWindow: true }, (tabs) => {
    if (chrome.runtime.lastError || !tabs?.[0]?.id) return;
    chrome.tabs.sendMessage(
      tabs[0].id,
      { type: "LEKTOR_SETTINGS_UPDATED", inlineUnderlines: enabled },
      () => { void chrome.runtime.lastError; }
    );
  });
});
modeSel.addEventListener("change", syncVisibility);
translateRouteSel?.addEventListener("change", syncVisibility);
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
    setStatus(`Found ${primary.label} (${primary.models.length} model${primary.models.length === 1 ? "" : "s"})`);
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
document.getElementById("saveBtn").addEventListener("click", () => saveSettings(false));
document.getElementById("testBtn").addEventListener("click", () => saveSettings(true));
