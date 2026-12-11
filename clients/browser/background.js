/**
 * Lektor Background Service Worker (Manifest V3)
 *
 * Security boundary: All authenticated HTTP requests to the Lektor Gateway happen
 * exclusively inside this service worker so web pages and content scripts never
 * see the user's Bearer API key.
 */

const DEFAULTS = {
  gatewayUrl: "http://127.0.0.1:8090",
  apiKey: "",
  mode: "fix_grammar",
  language: "auto",
  formality: "auto",
  provider: "",
};

const MENU_MODES = [
  { id: "lektor-fix_grammar", mode: "fix_grammar", title: "Fix Grammar" },
  { id: "lektor-improve_clarity", mode: "improve_clarity", title: "Improve Clarity" },
  { id: "lektor-concise", mode: "concise", title: "Make Concise" },
  { id: "lektor-professional", mode: "professional", title: "Professional" },
  { id: "lektor-casual", mode: "casual", title: "Casual" },
  { id: "lektor-academic", mode: "academic", title: "Academic" },
];

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: "lektor-root",
      title: "Lektor",
      contexts: ["selection"],
    });
    for (const item of MENU_MODES) {
      chrome.contextMenus.create({
        id: item.id,
        parentId: "lektor-root",
        title: item.title,
        contexts: ["selection"],
      });
    }
  });
});

async function getConfig() {
  return new Promise((resolve) => {
    chrome.storage.local.get(DEFAULTS, (items) => resolve(items));
  });
}

async function callGatewayRewrite(text, modeOverride = null) {
  const cfg = await getConfig();
  const baseUrl = (cfg.gatewayUrl || DEFAULTS.gatewayUrl).replace(/\/+$/, "");
  const headers = { "Content-Type": "application/json" };
  if (cfg.apiKey) {
    headers["Authorization"] = `Bearer ${cfg.apiKey}`;
  }

  const body = {
    text,
    mode: modeOverride || cfg.mode || "fix_grammar",
    language: cfg.language || "auto",
    formality: cfg.formality || "auto",
    preserve_formatting: true,
  };
  if (cfg.provider) {
    body.provider = cfg.provider;
  }

  const resp = await fetch(`${baseUrl}/v1/rewrite`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });

  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Gateway HTTP ${resp.status}: ${errText.slice(0, 180)}`);
  }
  return resp.json();
}

async function fetchProviders() {
  const cfg = await getConfig();
  const baseUrl = (cfg.gatewayUrl || DEFAULTS.gatewayUrl).replace(/\/+$/, "");
  const headers = {};
  if (cfg.apiKey) {
    headers["Authorization"] = `Bearer ${cfg.apiKey}`;
  }
  const resp = await fetch(`${baseUrl}/v1/providers`, { headers });
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status}`);
  }
  return resp.json();
}

// Context menu click -> ask active tab's content script to rewrite current selection
chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (!tab?.id) return;
  const matched = MENU_MODES.find((m) => m.id === info.menuItemId);
  if (!matched) return;
  chrome.tabs.sendMessage(tab.id, {
    type: "LEKTOR_TRIGGER_SELECTION",
    mode: matched.mode,
  });
});

// Keyboard shortcut (Alt+Shift+L)
chrome.commands.onCommand.addListener(async (command) => {
  if (command !== "lektor-rewrite") return;
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (tab?.id) {
    chrome.tabs.sendMessage(tab.id, { type: "LEKTOR_TRIGGER_SELECTION", mode: null });
  }
});

// Message bus for content script and popup
chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg.type === "LEKTOR_REWRITE") {
    callGatewayRewrite(msg.text, msg.mode)
      .then((data) => sendResponse({ ok: true, data }))
      .catch((err) => sendResponse({ ok: false, error: err.message }));
    return true;
  }
  if (msg.type === "LEKTOR_FETCH_PROVIDERS") {
    fetchProviders()
      .then((data) => sendResponse({ ok: true, data }))
      .catch((err) => sendResponse({ ok: false, error: err.message }));
    return true;
  }
  return false;
});
