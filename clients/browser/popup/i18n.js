/**
 * Popup UI Localization (Auto / English / Deutsch) & Theme helper.
 */

export const POPUP_I18N = {
  en: {
    "settings.tabEngines": "Engines",
    "settings.tabWriting": "Writing",
    "settings.tabGeneral": "General",
    "settings.general": "General",
    "settings.aiRouting": "AI & Routing",
    "settings.writing": "Writing",
    "settings.appearance": "Appearance",
    "settings.system": "System",
    "settings.sitesCountOne": "1 site",
    "settings.sitesCount": "{count} sites",
    "settings.termsCountOne": "1 term",
    "settings.termsCount": "{count} terms",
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
    "settings.tabEngines": "Engines",
    "settings.tabWriting": "Schreiben",
    "settings.tabGeneral": "Allgemein",
    "settings.general": "Allgemein",
    "settings.aiRouting": "KI & Routing",
    "settings.writing": "Schreiben",
    "settings.appearance": "Darstellung",
    "settings.system": "System",
    "settings.sitesCountOne": "1 Website",
    "settings.sitesCount": "{count} Websites",
    "settings.termsCountOne": "1 Begriff",
    "settings.termsCount": "{count} Begriffe",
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

let activePopupLocale = "en";

export function getActivePopupLocale() {
  return activePopupLocale;
}

export function applyPopupTheme(mode) {
  const normalized = mode === "dark" || mode === "light" ? mode : "auto";
  document.documentElement.setAttribute("data-theme", normalized);
}

export function popupT(key, params = null) {
  const dict = POPUP_I18N[activePopupLocale] || POPUP_I18N.en;
  let str = dict[key] || POPUP_I18N.en[key] || key;
  if (params && typeof params === "object") {
    for (const [k, v] of Object.entries(params)) {
      str = str.replaceAll(`{${k}}`, String(v));
    }
  }
  return str;
}

export function resolvePopupLocale(pref) {
  if (pref === "de" || pref === "en") return pref;
  const nav = (navigator.language || "en").toLowerCase();
  return nav.startsWith("de") ? "de" : "en";
}

export function setActivePopupLocale(pref) {
  activePopupLocale = resolvePopupLocale(pref);
  return activePopupLocale;
}
