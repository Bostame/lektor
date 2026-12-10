const DEFAULTS = {
  gatewayUrl: "http://127.0.0.1:8090",
  apiKey: "",
  mode: "fix_grammar",
  language: "auto",
  formality: "auto",
  provider: "",
};

const fields = ["gatewayUrl", "apiKey", "mode", "language", "formality", "provider"];
const statusEl = document.getElementById("status");

function setStatus(text, isError = false) {
  statusEl.textContent = text;
  statusEl.style.color = isError ? "#ff6961" : "#30d158";
}

function loadProviders(selectedProvider = "") {
  chrome.runtime.sendMessage({ type: "LEKTOR_FETCH_PROVIDERS" }, (resp) => {
    if (!resp || !resp.ok) {
      setStatus(`Gateway unreachable (${resp?.error || "check URL/key"})`, true);
      return;
    }
    const sel = document.getElementById("provider");
    sel.innerHTML = `<option value="">Default Provider</option>`;
    for (const p of resp.data) {
      const opt = document.createElement("option");
      opt.value = p.id;
      opt.textContent = `${p.label} (${p.model})`;
      sel.appendChild(opt);
    }
    sel.value = selectedProvider;
    setStatus(`Connected • ${resp.data.length} provider(s) ready`);
  });
}

function saveSettings(andTest = false) {
  const payload = {};
  for (const id of fields) {
    payload[id] = document.getElementById(id).value.trim();
  }
  chrome.storage.local.set(payload, () => {
    setStatus("Saved!");
    if (andTest) loadProviders(payload.provider);
  });
}

chrome.storage.local.get(DEFAULTS, (cfg) => {
  for (const id of fields) {
    document.getElementById(id).value = cfg[id] ?? "";
  }
  loadProviders(cfg.provider || "");
});

document.getElementById("saveBtn").addEventListener("click", () => saveSettings(false));
document.getElementById("testBtn").addEventListener("click", () => saveSettings(true));
