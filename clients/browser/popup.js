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
};

const fields = Object.keys(DEFAULTS);
const statusEl = document.getElementById("status");
const modeSel = document.getElementById("connectionMode");
const gatewayFields = document.getElementById("gatewayFields");
const directFields = document.getElementById("directFields");
const providerWrap = document.getElementById("providerWrap");

function setStatus(text, isError = false) {
  statusEl.textContent = text;
  statusEl.style.color = isError ? "#ff6961" : "#30d158";
}

function syncVisibility() {
  const isDirect = modeSel.value === "direct";
  gatewayFields?.classList.toggle("hidden", isDirect);
  directFields?.classList.toggle("hidden", !isDirect);
  providerWrap?.classList.toggle("hidden", isDirect);
}

function loadProviders(selectedProvider = "") {
  chrome.runtime.sendMessage({ type: "LEKTOR_FETCH_PROVIDERS" }, (resp) => {
    if (chrome.runtime.lastError || !resp || !resp.ok) {
      setStatus(`Gateway unreachable (${resp?.error || "check URL/key"})`, true);
      return;
    }
    const sel = document.getElementById("provider");
    if (sel) {
      sel.innerHTML = `<option value="">Default Provider</option>`;
      for (const p of resp.data) {
        const opt = document.createElement("option");
        opt.value = p.id;
        opt.textContent = `${p.label} (${p.model})`;
        sel.appendChild(opt);
      }
      sel.value = selectedProvider;
    }
    setStatus(`Ready • ${resp.data.length} provider(s)`);
  });
}

function saveSettings(andTest = false) {
  const payload = {};
  for (const id of fields) {
    const el = document.getElementById(id);
    if (el) payload[id] = el.value.trim();
  }
  chrome.storage.local.set(payload, () => {
    setStatus("Saved!");
    if (andTest) loadProviders(payload.provider);
  });
}

chrome.storage.local.get(DEFAULTS, (cfg) => {
  for (const id of fields) {
    const el = document.getElementById(id);
    if (el) el.value = cfg[id] ?? "";
  }
  syncVisibility();
  loadProviders(cfg.provider || "");
});

modeSel.addEventListener("change", syncVisibility);
document.getElementById("saveBtn").addEventListener("click", () => saveSettings(false));
document.getElementById("testBtn").addEventListener("click", () => saveSettings(true));
