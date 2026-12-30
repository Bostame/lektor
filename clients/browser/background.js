/**
 * Lektor Background Service Worker (Manifest V3)
 *
 * Security boundary: All authenticated HTTP requests (both Lektor Gateway mode
 * and Zero-Terminal Direct AI API mode) happen exclusively inside this service
 * worker so web pages and content scripts never see the user's API key.
 */

import { CONTENT_SCRIPT_FILES } from "./shared/defaults.js";
import { callGatewayCheck } from "./background/harper.js";
import {
  LANG_META,
  normalizeLanguagePair,
  safeHostnameFromUrl,
  sanitizeProtectedTerms,
} from "./background/lang_guard.js";
import {
  callGatewayRewrite,
  describeTabEngines,
  detectLocalAIServers,
  fetchProviders,
  getConfig,
  listAvailableTabEngines,
  testRouteProvider,
} from "./background/providers.js";

const MENU_MODES = [
  { id: "lektor-fix_grammar", mode: "fix_grammar", title: "Fix Grammar" },
  { id: "lektor-rephrase", mode: "rephrase", title: "Rephrase" },
  { id: "lektor-improve_clarity", mode: "improve_clarity", title: "Improve Clarity" },
  { id: "lektor-concise", mode: "concise", title: "Make Concise" },
  { id: "lektor-professional", mode: "professional", title: "Professional" },
  { id: "lektor-casual", mode: "casual", title: "Casual" },
  { id: "lektor-academic", mode: "academic", title: "Academic" },
  { id: "lektor-translate", mode: "translate", title: "Translate" },
];

chrome.runtime.onInstalled.addListener(() => {
  if (!chrome.contextMenus?.removeAll) return;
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

async function triggerTabSafely(tabId, mode) {
  if (!tabId) return;
  const payload = { type: "LEKTOR_TRIGGER_SELECTION", mode };
  try {
    await chrome.tabs.sendMessage(tabId, payload);
  } catch {
    // Tab was likely open before extension install/reload — inject scripts on demand and retry.
    try {
      await chrome.scripting.executeScript({
        target: { tabId },
        files: CONTENT_SCRIPT_FILES,
      });
      await chrome.tabs.sendMessage(tabId, payload);
    } catch {
      // Restricted browser page (chrome://, about:, Web Store) — silently ignore.
    }
  }
}

chrome.contextMenus?.onClicked?.addListener((info, tab) => {
  if (!tab?.id) return;
  const matched = MENU_MODES.find((m) => m.id === info.menuItemId);
  if (!matched) return;
  triggerTabSafely(tab.id, matched.mode);
});

chrome.commands?.onCommand?.addListener(async (command) => {
  if (command !== "lektor-rewrite") return;
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (tab?.id) {
    triggerTabSafely(tab.id, null);
  }
});

async function syncPauseBadgeForTab(tabId, tabUrl) {
  if (!chrome.action?.setBadgeText) return;
  try {
    const cfg = await getConfig();
    const host = safeHostnameFromUrl(tabUrl || "");
    const pausedSites = Array.isArray(cfg.pausedSites) ? cfg.pausedSites : [];
    const isPaused = Boolean(cfg.pausedAll || (host && pausedSites.includes(host)));
    const target = tabId ? { tabId } : {};
    await chrome.action.setBadgeText({ ...target, text: isPaused ? "II" : "" });
    if (isPaused && chrome.action.setBadgeBackgroundColor) {
      await chrome.action.setBadgeBackgroundColor({ ...target, color: "#d97706" });
    }
  } catch {
    // Ignore restricted/closed tabs
  }
}

async function syncActiveTabPauseBadge() {
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tab?.id) await syncPauseBadgeForTab(tab.id, tab.url || "");
  } catch {
    // Ignore
  }
}

chrome.tabs?.onActivated?.addListener(async ({ tabId }) => {
  try {
    const tab = await chrome.tabs.get(tabId);
    await syncPauseBadgeForTab(tabId, tab?.url || "");
  } catch {
    // Ignore
  }
});

chrome.tabs?.onUpdated?.addListener((tabId, changeInfo, tab) => {
  if (changeInfo.url || changeInfo.status === "complete") {
    syncPauseBadgeForTab(tabId, changeInfo.url || tab?.url || "");
  }
});

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (sender?.id !== chrome.runtime.id) {
    sendResponse({ ok: false, error: "Untrusted sender" });
    return false;
  }
  const isExtPage =
    !sender?.tab &&
    typeof sender?.url === "string" &&
    sender.url.startsWith(chrome.runtime.getURL(""));

  if (msg.type === "LEKTOR_TEST_ROUTE") {
    if (!isExtPage) {
      sendResponse({ ok: false, message: "Forbidden" });
      return false;
    }
    testRouteProvider(msg.route, msg.apiKey, msg.baseUrl)
      .then((res) => sendResponse(res))
      .catch(() => sendResponse({ ok: false, message: "Test failed" }));
    return true;
  }
  if (msg.type === "LEKTOR_REWRITE") {
    callGatewayRewrite(
      msg.text,
      msg.mode,
      msg.language || null,
      msg.formality || null,
      msg.instruction || null,
      Boolean(msg.explain),
      msg.engineOverride || null
    )
      .then((data) => sendResponse({ ok: true, data }))
      .catch((err) => sendResponse({ ok: false, error: err.message }));
    return true;
  }
  if (msg.type === "LEKTOR_FETCH_PROVIDERS") {
    if (!isExtPage) {
      sendResponse({ ok: false, error: "Forbidden" });
      return false;
    }
    fetchProviders()
      .then((data) => sendResponse({ ok: true, data }))
      .catch((err) => sendResponse({ ok: false, error: err.message }));
    return true;
  }
  if (msg.type === "LEKTOR_DETECT_LOCAL_AI") {
    if (!isExtPage) {
      sendResponse({ ok: false, servers: [] });
      return false;
    }
    detectLocalAIServers()
      .then((servers) => sendResponse({ ok: true, servers }))
      .catch(() => sendResponse({ ok: true, servers: [] }));
    return true;
  }
  if (msg.type === "LEKTOR_DEEP_CHECK") {
    callGatewayCheck(msg.text, msg.language || "auto")
      .then((data) => sendResponse({ ok: true, data }))
      .catch(() => sendResponse({ ok: true, data: { engine: "none", hints: [] } }));
    return true;
  }
  if (msg.type === "LEKTOR_SYNC_BADGE") {
    if (!isExtPage) {
      sendResponse({ ok: false });
      return false;
    }
    syncActiveTabPauseBadge()
      .then(() => sendResponse({ ok: true }))
      .catch(() => sendResponse({ ok: false }));
    return true;
  }
  if (msg.type === "LEKTOR_GET_SITE_CONTEXT") {
    const host = safeHostnameFromUrl(sender?.tab?.url || "");
    if (sender?.tab?.id) {
      syncPauseBadgeForTab(sender.tab.id, sender.tab.url || "");
    }
    getConfig()
      .then((cfg) => {
        const profiles = cfg.siteProfiles || {};
        const profile = cfg.rememberPerSiteTone && host ? profiles[host] || null : null;
        const pausedSites = Array.isArray(cfg.pausedSites) ? cfg.pausedSites : [];
        const pausedAll = Boolean(cfg.pausedAll);
        const pausedSite = Boolean(host && pausedSites.includes(host));
        sendResponse({
          ok: true,
          profile,
          protectedTerms: sanitizeProtectedTerms(cfg.protectedTerms),
          inlineUnderlines: cfg.inlineUnderlines !== false,
          selectionQuickButton: cfg.selectionQuickButton !== false,
          pausedAll,
          pausedSite,
          languagePair: normalizeLanguagePair(cfg),
          uiLanguage: cfg.uiLanguage || "auto",
          themeMode: cfg.themeMode || "auto",
          tabEngines: describeTabEngines(cfg),
          engineOptions: listAvailableTabEngines(cfg),
        });
      })
      .catch(() =>
        sendResponse({
          ok: true,
          profile: null,
          protectedTerms: [],
          inlineUnderlines: true,
          selectionQuickButton: true,
          pausedAll: false,
          pausedSite: false,
        })
      );
    return true;
  }
  if (msg.type === "LEKTOR_SAVE_SITE_PROFILE") {
    const host = safeHostnameFromUrl(sender?.tab?.url || "");
    if (!host) {
      sendResponse({ ok: false });
      return false;
    }
    const allowedStyles = new Set(["rephrase", "improve_clarity", "concise", "professional", "casual", "academic"]);
    getConfig()
      .then((cfg) => {
        if (!cfg.rememberPerSiteTone) {
          sendResponse({ ok: true });
          return;
        }
        const profiles = { ...(cfg.siteProfiles || {}) };
        const keys = Object.keys(profiles);
        if (keys.length >= 100 && !profiles[host]) {
          delete profiles[keys[0]];
        }
        profiles[host] = {
          language: msg.language === "auto" || LANG_META[msg.language] ? msg.language : "auto",
          formality: ["auto", "formal", "informal"].includes(msg.formality) ? msg.formality : "auto",
          rewriteStyle: allowedStyles.has(msg.rewriteStyle) ? msg.rewriteStyle : "rephrase",
        };
        chrome.storage.local.set({ siteProfiles: profiles }, () => sendResponse({ ok: true }));
      })
      .catch(() => sendResponse({ ok: false }));
    return true;
  }
  return false;
});
