/**
 * Lektor Content Script — Local-First 0ms Corner Pill + Shadow-DOM Diff Popover
 *
 * - Runs 0ms local grammar/formatting checks on focused text fields (zero AI calls).
 * - Shows a minimalistic corner badge ("Lektor · N") when local fixes exist.
 * - Supports reliable in-place text replacement for native inputs, React/Vue
 *   controlled textareas, and contenteditable editors (Gmail, GitHub, Slack, Notion).
 */

(() => {
  if (window.__lektorContentLoaded) return;
  window.__lektorContentLoaded = true;

  const SVG_NS = "http://www.w3.org/2000/svg";

  function dom(tag, attrs, ...children) {
    const node = document.createElement(tag);
    if (attrs) {
      for (const [k, v] of Object.entries(attrs)) {
        if (v === undefined || v === null || v === false) continue;
        if (k === "class") node.className = v;
        else if (k === "style" && typeof v === "string") node.style.cssText = v;
        else if (k === "value") node.value = v;
        else node.setAttribute(k, String(v));
      }
    }
    for (const child of children) {
      if (child === undefined || child === null || child === false) continue;
      if (Array.isArray(child)) {
        for (const item of child) {
          if (item !== undefined && item !== null && item !== false) {
            node.appendChild(typeof item === "string" ? document.createTextNode(item) : item);
          }
        }
      } else {
        node.appendChild(typeof child === "string" ? document.createTextNode(child) : child);
      }
    }
    return node;
  }

  function styleNode(css) {
    const st = document.createElement("style");
    st.textContent = css;
    return st;
  }

  function svgEl(attrs, shapes) {
    const svg = document.createElementNS(SVG_NS, "svg");
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v !== undefined && v !== null) svg.setAttribute(k, String(v));
    }
    for (const [tag, shapeAttrs] of shapes) {
      const sh = document.createElementNS(SVG_NS, tag);
      for (const [k, v] of Object.entries(shapeAttrs)) {
        sh.setAttribute(k, String(v));
      }
      svg.appendChild(sh);
    }
    return svg;
  }

  function boltSvg(styleCss, cls) {
    return svgEl(
      { viewBox: "0 0 16 16", fill: "currentColor", class: cls, style: styleCss },
      [["path", { d: "M9.2 1.4L3.4 9.1h4.2l-.8 5.5 5.8-7.7H8.4l.8-5.5z" }]]
    );
  }

  let brandGradCounter = 0;
  function brandMarkSvg(cls = "brand-icon") {
    const gid = `lk-ul-${++brandGradCounter}`;
    const svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("viewBox", "0 0 32 32");
    svg.setAttribute("fill", "none");
    svg.setAttribute("class", cls);
    svg.setAttribute("aria-hidden", "true");

    const defs = document.createElementNS(SVG_NS, "defs");
    const grad = document.createElementNS(SVG_NS, "linearGradient");
    grad.setAttribute("id", gid);
    grad.setAttribute("x1", "0%");
    grad.setAttribute("y1", "0%");
    grad.setAttribute("x2", "100%");
    grad.setAttribute("y2", "0%");
    const s1 = document.createElementNS(SVG_NS, "stop");
    s1.setAttribute("offset", "0%");
    s1.setAttribute("stop-color", "#38BDF8");
    const s2 = document.createElementNS(SVG_NS, "stop");
    s2.setAttribute("offset", "100%");
    s2.setAttribute("stop-color", "#34D399");
    grad.appendChild(s1);
    grad.appendChild(s2);
    defs.appendChild(grad);
    svg.appendChild(defs);

    const shapes = [
      ["path", { d: "M16 3.5L23 15.2L19.4 23.8H12.6L9 15.2L16 3.5Z", fill: "currentColor" }],
      ["path", { d: "M16 3.5V14.2", stroke: "var(--lk-nib-cut, #14161A)", "stroke-width": "1.7", "stroke-linecap": "round" }],
      ["circle", { cx: "16", cy: "15.2", r: "1.8", fill: "var(--lk-nib-cut, #14161A)" }],
      ["rect", { x: "7.5", y: "26.3", width: "17", height: "2.4", rx: "1.2", fill: `url(#${gid})` }],
    ];
    for (const [tag, attrs] of shapes) {
      const sh = document.createElementNS(SVG_NS, tag);
      for (const [k, v] of Object.entries(attrs)) sh.setAttribute(k, v);
      svg.appendChild(sh);
    }
    return svg;
  }

  let popoverHost = null;
  let popoverAnchor = null;
  let badgeHost = null;
  let underlineHost = null;
  let wordFixHost = null;
  let selectionBtnHost = null;
  let selectionBtnTimer = null;
  let inlineUnderlinesEnabled = true;
  let selectionQuickButtonEnabled = true;
  let isPausedAll = false;
  let isPausedSite = false;
  let aiRequestSeq = 0;
  const currentPageHost = (window.location?.hostname || "").toLowerCase();
  function isCheckingPaused() {
    return isPausedAll || isPausedSite;
  }
  let lastRenderedHints = [];
  let renderedUnderlineItems = [];
  let hoveredUnderlineIdx = -1;
  let wordHoverOpenTimer = null;
  let wordHoverCloseTimer = null;
  let wordFixPointerInside = false;
  let mouseMoveRaf = 0;
  let badgePillWidth = 116;
  let badgeShowingConfirmation = false;
  let badgeFadeTimer = null;
  let badgeRemoveTimer = null;
  let badgeHoverOpenTimer = null;
  let badgeHoverCloseTimer = null;
  let focusOutTimer = null;
  let activeTarget = null;
  let focusedEditable = null;
  let uiPillar = "fix"; // "fix" | "rewrite" | "translate"
  let uiRewriteStyle = "rephrase";
  let uiTranslateLang = "auto";
  let uiLanguagePair = ["en", "de"];
  let uiLangPref = "auto";
  let uiThemePref = "auto";
  let uiTranslateTone = "auto";

  function isHudLightMode() {
    if (uiThemePref === "light") return true;
    if (uiThemePref === "dark") return false;
    return Boolean(window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches);
  }

  const HUD_I18N = {
    en: {
      "tab.fix": "Fix",
      "tab.rewrite": "Rewrite",
      "tab.translate": "Translate",
      "style.rephrase": "Rephrase",
      "style.clarity": "Clarity",
      "style.concise": "Concise",
      "style.formal": "Formal",
      "style.casual": "Casual",
      "style.academic": "Academic",
      "tone.auto": "Auto",
      "tone.formal": "Formal",
      "tone.casual": "Casual",
      "btn.aiFix": "AI Fix",
      "btn.fix": "Fix",
      "btn.fixAll": "Fix All ({count})",
      "btn.accept": "Accept (Replace)",
      "btn.copy": "Copy",
      "btn.diff": "Diff",
      "btn.clean": "Clean",
      "btn.run": "Run",
      "btn.why": "Why",
      "btn.openLektor": "Open Lektor",
      "placeholder.ask": 'Optional instruction (e.g. "turn into 3 bullets")…',
      "local.hints": "Instant Hints (Local • 0 ms)",
      "local.hintsEngine": "Instant Hints (Local + {engine})",
      "local.clean": "Local · No local issues",
      "local.cleanEngine": "Local + {engine} · No local issues",
      "engine.autoDefault": "Auto (Default)",
      "status.translating": "Translating…",
      "status.polishing": "Polishing…",
      "status.copied": "Copied!",
      "status.fixed": "Fixed",
      "kind.spelling": "Spelling",
      "kind.grammar": "Grammar",
      "kind.formatting": "Formatting",
      "btn.remove": "Remove",
      "badge.fix": "Fix ({count})",
      "badge.instantOne": "1 instant fix",
      "badge.instantMany": "{count} instant fixes",
      "badge.more": "+{count} more",
    },
    de: {
      "tab.fix": "Prüfen",
      "tab.rewrite": "Umformulieren",
      "tab.translate": "Übersetzen",
      "style.rephrase": "Neu",
      "style.clarity": "Klarer",
      "style.concise": "Kürzer",
      "style.formal": "Formell",
      "style.casual": "Locker",
      "style.academic": "Akademisch",
      "tone.auto": "Auto",
      "tone.formal": "Formell",
      "tone.casual": "Locker",
      "btn.aiFix": "KI Prüfen",
      "btn.fix": "Prüfen",
      "btn.fixAll": "Alle ({count})",
      "btn.accept": "Übernehmen",
      "btn.copy": "Kopieren",
      "btn.diff": "Diff",
      "btn.clean": "Text",
      "btn.run": "Start",
      "btn.why": "Warum",
      "btn.openLektor": "Lektor öffnen",
      "placeholder.ask": "Optionale Anweisung (z. B. ‚3 Stichpunkte‘)…",
      "local.hints": "Sofort-Hinweise (Lokal • 0 ms)",
      "local.hintsEngine": "Sofort-Hinweise (Lokal + {engine})",
      "local.clean": "Lokal · Keine lokalen Fehler",
      "local.cleanEngine": "Lokal + {engine} · Keine lokalen Fehler",
      "engine.autoDefault": "Auto (Standard)",
      "status.translating": "Übersetzt…",
      "status.polishing": "Formuliert…",
      "status.copied": "Kopiert!",
      "status.fixed": "Korrigiert",
      "kind.spelling": "Rechtschreibung",
      "kind.grammar": "Grammatik",
      "kind.formatting": "Formatierung",
      "btn.remove": "Entfernen",
      "badge.fix": "Prüfen ({count})",
      "badge.instantOne": "1 Sofort-Korrektur",
      "badge.instantMany": "{count} Sofort-Korrekturen",
      "badge.more": "+{count} weitere",
    },
  };

  let sessionTabOverride = { fix: null, rewrite: null, translate: null };

  function uiT(key, params = null) {
    const code =
      uiLangPref === "de" || uiLangPref === "en"
        ? uiLangPref
        : (navigator.language || "en").toLowerCase().startsWith("de")
          ? "de"
          : "en";
    let str = (HUD_I18N[code] && HUD_I18N[code][key]) || HUD_I18N.en[key] || key;
    if (params) {
      for (const [k, v] of Object.entries(params)) {
        str = str.replaceAll(`{${k}}`, String(v));
      }
    }
    return str;
  }
  let uiCustomInstruction = "";
  let uiExplain = false;
  let lastAIParams = null;
  let uiViewMode = "diff"; // "diff" | "clean"
  let protectedTermsSet = new Set();
  let tabEngines = { fix: "", rewrite: "", translate: "" };
  let tabEngineOptions = { fix: [], rewrite: [], translate: [] };
  let engineMenuOpen = false;

  function filterProtectedHints(hints) {
    if (!protectedTermsSet.size || !Array.isArray(hints)) return hints || [];
    return hints.filter((h) => !protectedTermsSet.has(String(h.original || "").trim().toLowerCase()));
  }

  function loadSiteContext() {
    if (!isRuntimeAlive()) return;
    try {
      chrome.runtime.sendMessage({ type: "LEKTOR_GET_SITE_CONTEXT" }, (resp) => {
        if (chrome.runtime.lastError || !resp || !resp.ok) return;
        if (Array.isArray(resp.protectedTerms)) {
          protectedTermsSet = new Set(resp.protectedTerms.map((t) => String(t).toLowerCase()));
        }
        if (typeof resp.inlineUnderlines === "boolean") {
          inlineUnderlinesEnabled = resp.inlineUnderlines;
        }
        if (typeof resp.selectionQuickButton === "boolean") {
          selectionQuickButtonEnabled = resp.selectionQuickButton;
        }
        if (typeof resp.pausedAll === "boolean") {
          isPausedAll = resp.pausedAll;
        }
        if (typeof resp.pausedSite === "boolean") {
          isPausedSite = resp.pausedSite;
        }
        if (resp.tabEngines && typeof resp.tabEngines === "object") {
          tabEngines = {
            fix: String(resp.tabEngines.fix || ""),
            rewrite: String(resp.tabEngines.rewrite || ""),
            translate: String(resp.tabEngines.translate || ""),
          };
        }
        if (resp.engineOptions && typeof resp.engineOptions === "object") {
          tabEngineOptions = {
            fix: Array.isArray(resp.engineOptions.fix) ? resp.engineOptions.fix : [],
            rewrite: Array.isArray(resp.engineOptions.rewrite) ? resp.engineOptions.rewrite : [],
            translate: Array.isArray(resp.engineOptions.translate) ? resp.engineOptions.translate : [],
          };
        }
        if (Array.isArray(resp.languagePair) && resp.languagePair.length === 2) {
          uiLanguagePair = [String(resp.languagePair[0] || "en"), String(resp.languagePair[1] || "de")];
          if (uiTranslateLang !== "auto" && !uiLanguagePair.includes(uiTranslateLang)) {
            uiTranslateLang = "auto";
          }
        }
        if (typeof resp.uiLanguage === "string") {
          uiLangPref = resp.uiLanguage;
        }
        if (typeof resp.themeMode === "string") {
          uiThemePref = resp.themeMode;
        }
        if (isCheckingPaused()) {
          removeBadge();
          removeSelectionButton();
        }
        if (resp.profile) {
          if (resp.profile.language) uiTranslateLang = resp.profile.language;
          if (resp.profile.formality) uiTranslateTone = resp.profile.formality;
          if (resp.profile.rewriteStyle) uiRewriteStyle = resp.profile.rewriteStyle;
        }
        if (uiTranslateLang !== "auto" && !uiLanguagePair.includes(uiTranslateLang)) {
          uiTranslateLang = "auto";
        }
      });
    } catch {
      // Ignore invalidated extension context
    }
  }

  function saveSiteProfile() {
    if (!isRuntimeAlive()) return;
    try {
      chrome.runtime.sendMessage({
        type: "LEKTOR_SAVE_SITE_PROFILE",
        language: uiTranslateLang,
        formality: uiTranslateTone,
        rewriteStyle: uiRewriteStyle,
      });
    } catch {
      // Ignore invalidated extension context
    }
  }

  loadSiteContext();

  function isRuntimeAlive() {
    try {
      return Boolean(typeof chrome !== "undefined" && chrome.runtime && chrome.runtime.id);
    } catch {
      return false;
    }
  }

  function clearPopoverDOM() {
    if (popoverHost) {
      popoverHost.remove();
      popoverHost = null;
    }
  }

  function removePopover() {
    aiRequestSeq++;
    clearPopoverDOM();
    popoverAnchor = null;
    activeTarget = null;
    uiExplain = false;
    uiCustomInstruction = "";
    engineMenuOpen = false;
    lastAIParams = null;
  }

  function removeSelectionButton() {
    if (selectionBtnTimer) {
      clearTimeout(selectionBtnTimer);
      selectionBtnTimer = null;
    }
    if (selectionBtnHost) {
      selectionBtnHost.remove();
      selectionBtnHost = null;
    }
  }

  function getActiveTextSelection() {
    const activeEl = document.activeElement;
    if (
      activeEl &&
      (activeEl.tagName === "TEXTAREA" || activeEl.tagName === "INPUT") &&
      isEditableElement(activeEl)
    ) {
      const start = activeEl.selectionStart ?? 0;
      const end = activeEl.selectionEnd ?? 0;
      if (end > start) {
        const text = (activeEl.value || "").slice(start, end);
        if (text.trim().length >= 4) {
          const rect = activeEl.getBoundingClientRect();
          if (rect.width > 0 && rect.height > 0) {
            return { text, rect };
          }
        }
      }
      return null;
    }

    const sel = window.getSelection();
    if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
    const text = sel.toString();
    if (text.trim().length < 4) return null;
    const range = sel.getRangeAt(0);
    const rects = range.getClientRects();
    const anchorRect = (rects && rects.length ? rects[rects.length - 1] : null) || range.getBoundingClientRect();
    if (!anchorRect || (anchorRect.width < 2 && anchorRect.height < 2)) return null;
    return { text, rect: anchorRect };
  }

  function showSelectionButton(anchorRect) {
    if (!selectionQuickButtonEnabled || isCheckingPaused() || popoverHost || !isRuntimeAlive()) {
      removeSelectionButton();
      return;
    }
    const size = 26;
    const gap = 6;
    let left = anchorRect.right + gap;
    let top = anchorRect.top + (anchorRect.height - size) / 2;
    if (left + size > window.innerWidth - 10) {
      left = Math.max(10, anchorRect.right - size);
      top = anchorRect.bottom + gap;
    }
    if (top + size > window.innerHeight - 10) {
      top = Math.max(10, anchorRect.top - size - gap);
    }
    left = Math.max(8, Math.min(window.innerWidth - size - 8, left));
    top = Math.max(8, Math.min(window.innerHeight - size - 8, top));

    if (!selectionBtnHost) {
      selectionBtnHost = document.createElement("div");
      selectionBtnHost.id = "lektor-selection-btn-host";
      selectionBtnHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(selectionBtnHost);
    }

    const lightSel = isHudLightMode();
    const selStyle = styleNode(`
      * { box-sizing: border-box; }
      @keyframes selIn {
        from { opacity: 0; transform: scale(0.92) translateY(2px); }
        to   { opacity: 1; transform: scale(1) translateY(0); }
      }
      .sel-btn {
        position: fixed;
        top: ${top.toFixed(1)}px;
        left: ${left.toFixed(1)}px;
        width: ${size}px;
        height: ${size}px;
        padding: 0;
        border-radius: 7px;
        color: ${lightSel ? "#14161a" : "#f8fafc"};
        --lk-nib-cut: ${lightSel ? "#f7f7f5" : "#14161a"};
        border: 1px solid ${lightSel ? "rgba(15, 23, 42, 0.16)" : "rgba(255, 255, 255, 0.14)"};
        background: ${lightSel ? "rgba(247, 247, 245, 0.96)" : "rgba(20, 22, 26, 0.95)"};
        backdrop-filter: blur(14px);
        -webkit-backdrop-filter: blur(14px);
        box-shadow: ${lightSel ? "0 6px 18px rgba(15, 23, 42, 0.16)" : "0 6px 18px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.06)"};
        display: inline-flex;
        align-items: center;
        justify-content: center;
        cursor: pointer;
        z-index: 2147483645;
        outline: none;
        animation: selIn 0.12s cubic-bezier(0.22, 1, 0.36, 1) forwards;
        transition: background 0.14s ease, border-color 0.14s ease, transform 0.12s ease;
      }
      .sel-btn:hover {
        background: ${lightSel ? "#ffffff" : "rgba(28, 31, 37, 0.98)"};
        border-color: rgba(13, 148, 136, 0.55);
        transform: translateY(-1px);
      }
      .sel-btn:focus-visible {
        border-color: rgba(45, 212, 191, 0.65);
      }
      .sel-icon {
        width: 15px;
        height: 15px;
        display: block;
      }
    `);

    const btn = dom(
      "button",
      {
        class: "sel-btn",
        id: "lektor-sel-trigger",
        type: "button",
        title: "Open Lektor on selection (Alt+Shift+L)",
        "aria-label": "Open Lektor on selected text",
      },
      brandMarkSvg("sel-icon")
    );
    selectionBtnHost.shadowRoot.replaceChildren(selStyle, btn);

    btn.addEventListener("mousedown", (e) => {
      e.preventDefault();
      e.stopPropagation();
    });
    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      removeSelectionButton();
      triggerAIRewrite(null);
    });
  }

  function scheduleSelectionButtonCheck() {
    if (selectionBtnTimer) {
      clearTimeout(selectionBtnTimer);
      selectionBtnTimer = null;
    }
    if (!selectionQuickButtonEnabled || isCheckingPaused() || popoverHost || !isRuntimeAlive()) {
      removeSelectionButton();
      return;
    }
    selectionBtnTimer = setTimeout(() => {
      selectionBtnTimer = null;
      if (!selectionQuickButtonEnabled || isCheckingPaused() || popoverHost) {
        removeSelectionButton();
        return;
      }
      const sel = getActiveTextSelection();
      if (!sel) {
        removeSelectionButton();
        return;
      }
      showSelectionButton(sel.rect);
    }, 130);
  }

  function clearBadgeTimers() {
    if (badgeFadeTimer) {
      clearTimeout(badgeFadeTimer);
      badgeFadeTimer = null;
    }
    if (badgeRemoveTimer) {
      clearTimeout(badgeRemoveTimer);
      badgeRemoveTimer = null;
    }
    if (badgeHoverOpenTimer) {
      clearTimeout(badgeHoverOpenTimer);
      badgeHoverOpenTimer = null;
    }
    if (badgeHoverCloseTimer) {
      clearTimeout(badgeHoverCloseTimer);
      badgeHoverCloseTimer = null;
    }
  }

  function clearWordHoverTimers() {
    if (wordHoverOpenTimer) {
      clearTimeout(wordHoverOpenTimer);
      wordHoverOpenTimer = null;
    }
    if (wordHoverCloseTimer) {
      clearTimeout(wordHoverCloseTimer);
      wordHoverCloseTimer = null;
    }
  }

  function removeWordFixCard() {
    clearWordHoverTimers();
    hoveredUnderlineIdx = -1;
    wordFixPointerInside = false;
    if (wordFixHost) {
      wordFixHost.remove();
      wordFixHost = null;
    }
    if (underlineHost?.shadowRoot) {
      underlineHost.shadowRoot.querySelectorAll(".hl").forEach((n) => n.remove());
      underlineHost.shadowRoot.querySelectorAll(".u.hot").forEach((n) => n.classList.remove("hot"));
    }
  }

  function removeUnderlines() {
    removeWordFixCard();
    lastRenderedHints = [];
    renderedUnderlineItems = [];
    if (underlineHost) {
      underlineHost.remove();
      underlineHost = null;
    }
  }

  function removeBadge() {
    clearBadgeTimers();
    badgeShowingConfirmation = false;
    removeUnderlines();
    if (badgeHost) {
      badgeHost.remove();
      badgeHost = null;
    }
  }

  function collectContentEditableRects(el, hints) {
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const segments = [];
    let offset = 0;
    let node;
    while ((node = walker.nextNode())) {
      const len = node.nodeValue ? node.nodeValue.length : 0;
      if (len > 0) {
        segments.push({ node, start: offset, end: offset + len });
        offset += len;
      }
    }
    if (!segments.length) return [];
    const results = [];
    const range = document.createRange();
    const slice = hints.slice(0, 40);
    for (let idx = 0; idx < slice.length; idx++) {
      const h = slice[idx];
      if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start) continue;
      let sOff = h.start;
      let eOff = h.end;
      const startSeg = segments.find((seg) => sOff >= seg.start && sOff < seg.end);
      const endSeg = segments.find((seg) => eOff > seg.start && eOff <= seg.end);
      if (!startSeg || !endSeg) continue;
      try {
        range.setStart(startSeg.node, sOff - startSeg.start);
        range.setEnd(endSeg.node, eOff - endSeg.start);
        const rangeStr = range.toString();
        if (h.original && rangeStr !== h.original && !h.original.startsWith(rangeStr)) continue;
        for (const r of range.getClientRects()) {
          if (r.width >= 3 && r.height >= 6) {
            results.push({ rect: r, kind: h.kind || "grammar", hint: h, hintIdx: idx });
          }
        }
      } catch {
        // Ignore stale DOM range
      }
    }
    return results;
  }

  function collectTextareaRects(el, hints) {
    const value = el.value || "";
    if (!value || !hints.length) return [];
    const cs = window.getComputedStyle(el);
    const elRect = el.getBoundingClientRect();
    const mirror = document.createElement("div");
    mirror.style.position = "fixed";
    mirror.style.top = `${elRect.top}px`;
    mirror.style.left = `${elRect.left}px`;
    mirror.style.width = `${elRect.width}px`;
    mirror.style.height = `${elRect.height}px`;
    mirror.style.overflow = "hidden";
    mirror.style.visibility = "hidden";
    mirror.style.pointerEvents = "none";
    mirror.style.boxSizing = cs.boxSizing;
    mirror.style.padding = cs.padding;
    mirror.style.border = cs.border;
    mirror.style.font = cs.font;
    mirror.style.fontFamily = cs.fontFamily;
    mirror.style.fontSize = cs.fontSize;
    mirror.style.fontWeight = cs.fontWeight;
    mirror.style.letterSpacing = cs.letterSpacing;
    mirror.style.lineHeight = cs.lineHeight;
    mirror.style.textAlign = cs.textAlign;
    mirror.style.tabSize = cs.tabSize;
    mirror.style.whiteSpace = el.tagName === "INPUT" ? "pre" : "pre-wrap";
    mirror.style.wordWrap = "break-word";
    mirror.style.overflowWrap = "break-word";
    const textNode = document.createTextNode(value);
    mirror.appendChild(textNode);
    document.documentElement.appendChild(mirror);

    const results = [];
    try {
      const range = document.createRange();
      const sLeft = el.scrollLeft || 0;
      const sTop = el.scrollTop || 0;
      const slice = hints.slice(0, 40);
      for (let idx = 0; idx < slice.length; idx++) {
        const h = slice[idx];
        if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start || h.end > value.length) {
          continue;
        }
        range.setStart(textNode, h.start);
        range.setEnd(textNode, h.end);
        for (const r of range.getClientRects()) {
          if (r.width >= 3 && r.height >= 6) {
            results.push({
              rect: {
                left: r.left - sLeft,
                top: r.top - sTop,
                right: r.right - sLeft,
                bottom: r.bottom - sTop,
                width: r.width,
                height: r.height,
              },
              kind: h.kind || "grammar",
              hint: h,
              hintIdx: idx,
            });
          }
        }
      }
    } catch {
      // Ignore range errors
    } finally {
      mirror.remove();
    }
    return results;
  }

  function showWordFixCard(itemIdx) {
    const item = renderedUnderlineItems[itemIdx];
    if (!item || !focusedEditable || !focusedEditable.isConnected || popoverHost) {
      removeWordFixCard();
      return;
    }
    hoveredUnderlineIdx = itemIdx;
    const h = item.hint;
    const cls = item.kind === "spelling" ? "sp" : item.kind === "format" || item.kind === "formatting" ? "fm" : "gr";
    const kindLabel =
      cls === "sp"
        ? uiT("kind.spelling")
        : cls === "fm"
          ? uiT("kind.formatting")
          : uiT("kind.grammar");

    // Render soft Grammarly-style background tint behind the hovered word
    if (underlineHost?.shadowRoot) {
      underlineHost.shadowRoot.querySelectorAll(".hl").forEach((n) => n.remove());
      underlineHost.shadowRoot.querySelectorAll(".u.hot").forEach((n) => n.classList.remove("hot"));
      const hl = document.createElement("span");
      hl.className = `hl ${cls}`;
      hl.style.left = `${(item.left - 2).toFixed(1)}px`;
      hl.style.top = `${(item.boxTop - 1).toFixed(1)}px`;
      hl.style.width = `${(item.width + 4).toFixed(1)}px`;
      hl.style.height = `${(item.boxHeight + 2).toFixed(1)}px`;
      underlineHost.shadowRoot.appendChild(hl);
      const bar = underlineHost.shadowRoot.querySelector(`.u[data-uidx="${itemIdx}"]`);
      if (bar) bar.classList.add("hot");
    }

    if (!wordFixHost) {
      wordFixHost = document.createElement("div");
      wordFixHost.id = "lektor-word-fix-host";
      wordFixHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(wordFixHost);
    }

    const cardWidth = 224;
    const left = Math.max(8, Math.min(window.innerWidth - cardWidth - 8, item.left - 4));
    const showAbove = item.bottom + 84 > window.innerHeight && item.boxTop > 90;
    const top = showAbove ? Math.max(8, item.boxTop - 74) : Math.min(window.innerHeight - 76, item.bottom + 6);
    const suggDisplay = displayHintToken(h.suggestion) || uiT("btn.remove");
    const origDisplay = displayHintToken(h.original);
    const lightWf = isHudLightMode();

    const wfStyle = styleNode(`
      * { box-sizing: border-box; }
      @keyframes wfIn {
        from { opacity: 0; transform: translateY(${showAbove ? "3px" : "-3px"}) scale(0.98); }
        to   { opacity: 1; transform: translateY(0) scale(1); }
      }
      .wf {
        position: fixed;
        top: ${top.toFixed(1)}px;
        left: ${left.toFixed(1)}px;
        z-index: 2147483647;
        min-width: 168px;
        max-width: 248px;
        padding: 8px 9px;
        border-radius: 10px;
        background: ${lightWf ? "rgba(247, 247, 245, 0.98)" : "rgba(20, 22, 26, 0.97)"};
        backdrop-filter: blur(18px);
        -webkit-backdrop-filter: blur(18px);
        border: 1px solid ${lightWf ? "rgba(15, 23, 42, 0.14)" : "rgba(255, 255, 255, 0.13)"};
        box-shadow: ${lightWf ? "0 12px 28px rgba(15, 23, 42, 0.16)" : "0 12px 30px rgba(0, 0, 0, 0.48), inset 0 1px 0 rgba(255, 255, 255, 0.06)"};
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
        color: ${lightWf ? "#14161a" : "#f4f5f7"};
        animation: wfIn 0.12s cubic-bezier(0.22, 1, 0.36, 1) forwards;
      }
      .wf-head {
        display: flex;
        align-items: center;
        gap: 6px;
        font-size: 10.5px;
        font-weight: 600;
        color: ${lightWf ? "#5c6370" : "#9ca3af"};
        margin-bottom: 6px;
      }
      .wf-dot {
        width: 6px;
        height: 6px;
        border-radius: 50%;
        flex-shrink: 0;
      }
      .wf-dot.sp { background: ${lightWf ? "#b91c1c" : "#f87171"}; }
      .wf-dot.gr { background: ${lightWf ? "#b45309" : "#fbbf24"}; }
      .wf-dot.fm { background: ${lightWf ? "#0369a1" : "#38bdf8"}; }
      .wf-btn {
        width: 100%;
        border: 1px solid ${lightWf ? "rgba(13, 148, 136, 0.38)" : "rgba(45, 212, 191, 0.34)"};
        background: ${lightWf ? "#ffffff" : "rgba(255, 255, 255, 0.085)"};
        color: ${lightWf ? "#047857" : "#34d399"};
        border-radius: 7px;
        min-height: 28px;
        padding: 4px 10px;
        font: inherit;
        font-size: 12.5px;
        font-weight: 600;
        cursor: pointer;
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
        text-align: left;
        box-shadow: ${lightWf ? "0 1px 2px rgba(15, 23, 42, 0.06)" : "inset 0 1px 0 rgba(255, 255, 255, 0.08)"};
        transition: background 0.12s ease, border-color 0.12s ease;
      }
      .wf-btn:hover { background: ${lightWf ? "rgba(15, 23, 42, 0.05)" : "rgba(255, 255, 255, 0.14)"}; border-color: ${lightWf ? "rgba(13, 148, 136, 0.6)" : "rgba(45, 212, 191, 0.55)"}; }
      .wf-orig {
        font-size: 11px;
        font-weight: 500;
        opacity: 0.78;
        text-decoration: line-through;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .wf-sugg {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
    `);
    const wfCard = dom(
      "div",
      { class: "wf", id: "lektor-wf-card" },
      dom(
        "div",
        { class: "wf-head" },
        dom("span", { class: `wf-dot ${cls}` }),
        dom("span", null, kindLabel)
      ),
      dom(
        "button",
        {
          class: "wf-btn",
          id: "lektor-wf-apply",
          type: "button",
          title: h.reason || "Click to apply fix",
        },
        dom("span", { class: "wf-sugg" }, suggDisplay),
        dom("span", { class: "wf-orig" }, origDisplay)
      )
    );
    wordFixHost.shadowRoot.replaceChildren(wfStyle, wfCard);

    const card = wordFixHost.shadowRoot.getElementById("lektor-wf-card");
    const applyBtn = wordFixHost.shadowRoot.getElementById("lektor-wf-apply");
    card?.addEventListener("mouseenter", () => {
      wordFixPointerInside = true;
      clearWordHoverTimers();
    });
    card?.addEventListener("mouseleave", () => {
      wordFixPointerInside = false;
      clearWordHoverTimers();
      wordHoverCloseTimer = setTimeout(() => {
        if (!wordFixPointerInside) removeWordFixCard();
      }, 170);
    });
    applyBtn?.addEventListener("mousedown", (e) => e.preventDefault());
    applyBtn?.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      const el = focusedEditable;
      if (!el || !window.__lektorLocal) return;
      applyHintsInPlace(el, [h]);
      cachedDeepCheck = { text: "", engine: "none", hints: [] };
      removeWordFixCard();
      const nextBase = filterProtectedHints(window.__lektorLocal.checkLocalText(getElementText(el), "auto"));
      if (nextBase.length === 0) {
        showFixedConfirmation(el);
      } else {
        updateCornerBadge(el);
      }
    });
  }

  function renderInlineUnderlines(el, hints) {
    if (!inlineUnderlinesEnabled || !el || !el.isConnected || !hints || !hints.length) {
      removeUnderlines();
      return;
    }
    const elRect = getVisibleEditableRect(el);
    if (!elRect) {
      removeUnderlines();
      return;
    }
    lastRenderedHints = hints;
    const isInput = el.tagName === "TEXTAREA" || el.tagName === "INPUT";
    const rawItems = isInput ? collectTextareaRects(el, hints) : collectContentEditableRects(el, hints);
    const pad = 2;
    const clipped = [];
    for (const item of rawItems) {
      const r = item.rect;
      const left = Math.max(elRect.left + pad, r.left);
      const right = Math.min(elRect.right - pad, r.right);
      const bottom = r.bottom;
      if (right - left < 3 || bottom < elRect.top + 4 || bottom > elRect.bottom - 1) continue;
      clipped.push({
        left,
        top: bottom + 0.5,
        bottom,
        boxTop: r.top,
        boxHeight: r.height,
        width: right - left,
        kind: item.kind,
        hint: item.hint,
        hintIdx: item.hintIdx,
      });
    }
    renderedUnderlineItems = clipped;
    if (!clipped.length) {
      removeWordFixCard();
      if (underlineHost) {
        underlineHost.remove();
        underlineHost = null;
      }
      return;
    }
    if (!underlineHost) {
      underlineHost = document.createElement("div");
      underlineHost.id = "lektor-underline-host";
      underlineHost.style.cssText =
        "position:fixed;inset:0;pointer-events:none;z-index:2147483640;";
      underlineHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(underlineHost);
    }
    const ulStyle = styleNode(`
      .u {
        position: fixed;
        height: 2px;
        border-radius: 999px;
        pointer-events: none;
        opacity: 0.92;
        transition: height 0.12s ease, opacity 0.12s ease;
      }
      .u.hot {
        height: 2.5px;
        opacity: 1;
      }
      .u.sp { background: #ef4444; }
      .u.gr { background: #f59e0b; }
      .u.fm { background: #0ea5e9; }
      .hl {
        position: fixed;
        border-radius: 3px;
        pointer-events: none;
      }
      .hl.sp { background: rgba(239, 68, 68, 0.13); }
      .hl.gr { background: rgba(245, 158, 11, 0.14); }
      .hl.fm { background: rgba(14, 165, 233, 0.14); }
    `);
    const barNodes = clipped.map((u, idx) => {
      const cls = u.kind === "spelling" ? "sp" : u.kind === "format" || u.kind === "formatting" ? "fm" : "gr";
      return dom("span", {
        class: `u ${cls}`,
        "data-uidx": idx,
        style: `left:${u.left.toFixed(1)}px;top:${u.top.toFixed(1)}px;width:${u.width.toFixed(1)}px`,
      });
    });
    underlineHost.shadowRoot.replaceChildren(ulStyle, ...barNodes);
  }

  function getVisibleEditableRect(el) {
    if (!el || !el.isConnected || !isEditableElement(el)) return null;
    const rect = el.getBoundingClientRect();
    if (rect.width < 100 || rect.height < 36) return null;
    if (
      rect.bottom <= 24 ||
      rect.top >= window.innerHeight - 12 ||
      rect.right <= 24 ||
      rect.left >= window.innerWidth - 12
    ) {
      return null;
    }
    return rect;
  }

  function computeBadgePosition(rect, pillWidth) {
    const top = Math.max(8, Math.min(window.innerHeight - 36, rect.bottom - 32));
    const left = Math.max(8, Math.min(window.innerWidth - (pillWidth + 10), rect.right - (pillWidth + 8)));
    return { top, left };
  }

  function repositionBadge(el) {
    if (!badgeHost) return;
    if (!isRuntimeAlive()) {
      removeBadge();
      return;
    }
    const rect = getVisibleEditableRect(el);
    if (!rect) {
      removeBadge();
      return;
    }
    const anchor = badgeHost.shadowRoot?.querySelector(".badge-wrap, .pill");
    if (!anchor) return;
    const pos = computeBadgePosition(rect, badgePillWidth);
    anchor.style.top = `${pos.top}px`;
    anchor.style.left = `${pos.left}px`;
    if (inlineUnderlinesEnabled && lastRenderedHints.length) {
      renderInlineUnderlines(el, lastRenderedHints);
    }
  }

  function resolveEditableRoot(node) {
    if (!node) return null;
    const el = node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
    if (!el) return null;
    if (el.tagName === "TEXTAREA" || el.tagName === "INPUT") {
      return isEditableElement(el) ? el : null;
    }
    if (el.isContentEditable) {
      // Walk up to the outermost contenteditable root (critical for Gmail / Slack / Notion nested divs)
      let cur = el;
      while (cur.parentElement && cur.parentElement.isContentEditable) {
        cur = cur.parentElement;
      }
      return cur;
    }
    return null;
  }

  function isEditableElement(el) {
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return false;
    if (el.tagName === "TEXTAREA" && !el.readOnly && !el.disabled) return true;
    if (
      el.tagName === "INPUT" &&
      ["text", "search", "email", "url"].includes(el.type) &&
      !el.readOnly &&
      !el.disabled
    ) {
      return true;
    }
    if (el.isContentEditable) return true;
    return false;
  }

  function getElementText(el) {
    if (!el) return "";
    if (el.tagName === "TEXTAREA" || el.tagName === "INPUT") return el.value || "";
    return el.innerText || el.textContent || "";
  }

  function setNativeInputValue(el, value) {
    const proto =
      el.tagName === "TEXTAREA"
        ? HTMLTextAreaElement.prototype
        : HTMLInputElement.prototype;
    const descriptor = Object.getOwnPropertyDescriptor(proto, "value");
    if (descriptor && descriptor.set) {
      descriptor.set.call(el, value);
    } else {
      el.value = value;
    }
    el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
  }

  function findContentEditableRange(el, start, end, expectedOriginal) {
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const segments = [];
    let offset = 0;
    let node;
    while ((node = walker.nextNode())) {
      const len = node.nodeValue ? node.nodeValue.length : 0;
      if (len > 0) {
        segments.push({ node, start: offset, end: offset + len });
        offset += len;
      }
    }
    if (!segments.length) return null;
    const startSeg = segments.find((seg) => start >= seg.start && start < seg.end);
    const endSeg = segments.find((seg) => end > seg.start && end <= seg.end);
    if (!startSeg || !endSeg) return null;
    const range = document.createRange();
    range.setStart(startSeg.node, start - startSeg.start);
    range.setEnd(endSeg.node, end - endSeg.start);
    const rangeStr = range.toString();
    if (expectedOriginal && rangeStr !== expectedOriginal && !expectedOriginal.startsWith(rangeStr)) {
      return null;
    }
    return range;
  }

  // Surgical in-place hint replacement: preserves Gmail/Notion/Slack rich DOM, signatures,
  // undo stack, and scroll position (never adds trailing blank lines or jumps the viewport).
  function applyHintsInPlace(el, hintsToApply) {
    if (!el || !hintsToApply || !hintsToApply.length || !window.__lektorLocal) return false;
    const prevScrollTop = el.scrollTop || 0;
    const prevScrollLeft = el.scrollLeft || 0;
    const prevWinY = window.scrollY;
    const isInput = el.tagName === "TEXTAREA" || el.tagName === "INPUT";

    if (isInput) {
      const currentText = getElementText(el);
      const fixed = window.__lektorLocal.applyAllLocalFixes(currentText, hintsToApply);
      applyReplacement(
        { kind: "input", element: el, start: 0, end: currentText.length, replaceAll: true },
        fixed
      );
      el.scrollTop = prevScrollTop;
      el.scrollLeft = prevScrollLeft;
      return true;
    }

    el.focus({ preventScroll: true });
    const sorted = [...hintsToApply].sort((a, b) => b.start - a.start);
    let appliedCount = 0;
    const sel = window.getSelection();

    for (const h of sorted) {
      if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start) continue;
      const range = findContentEditableRange(el, h.start, h.end, h.original);
      if (!range) continue;
      const replacement = typeof h.suggestion === "string" ? h.suggestion : "";
      if (sel) {
        sel.removeAllRanges();
        sel.addRange(range);
      }
      if (document.execCommand("insertText", false, replacement)) {
        appliedCount++;
      } else {
        range.deleteContents();
        if (replacement) range.insertNode(document.createTextNode(replacement));
        el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        appliedCount++;
      }
    }

    // Rare fallback only if no hint could be mapped to a text-node range
    if (appliedCount === 0) {
      const currentText = getElementText(el);
      const fixed = window.__lektorLocal.applyAllLocalFixes(currentText, hintsToApply);
      applyReplacement(
        { kind: "contenteditable", editable: el, start: 0, end: currentText.length, replaceAll: true },
        fixed
      );
    }

    el.scrollTop = prevScrollTop;
    el.scrollLeft = prevScrollLeft;
    if (Math.abs(window.scrollY - prevWinY) > 2) {
      window.scrollTo(window.scrollX, prevWinY);
    }
    return true;
  }

  function applyReplacement(target, newText) {
    if (!target) return false;

    if (target.kind === "input") {
      const el = target.element;
      el.focus();
      const current = el.value || "";
      const start = target.replaceAll ? 0 : target.start;
      const end = target.replaceAll ? current.length : target.end;
      const updated = current.slice(0, start) + newText + current.slice(end);
      setNativeInputValue(el, updated);
      const caret = start + newText.length;
      try {
        el.setSelectionRange(caret, caret);
      } catch {
        // Some input types (e.g. email) don't support setSelectionRange
      }
      return true;
    }

    if (target.kind === "contenteditable") {
      const editable = target.editable;
      const prevScrollTop = editable?.scrollTop || 0;
      const prevScrollLeft = editable?.scrollLeft || 0;
      const prevWinY = window.scrollY;
      if (editable) editable.focus({ preventScroll: true });
      const sel = window.getSelection();
      if (sel) {
        sel.removeAllRanges();
        if (target.replaceAll && editable) {
          const r = document.createRange();
          r.selectNodeContents(editable);
          sel.addRange(r);
        } else if (target.range) {
          sel.addRange(target.range);
        }
      }
      const cleanNewText = target.replaceAll ? String(newText || "").replace(/\n+$/, "") : newText;
      let ok = false;
      if (document.execCommand("insertText", false, cleanNewText)) {
        ok = true;
      } else if (target.replaceAll && editable) {
        editable.textContent = cleanNewText;
        editable.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        ok = true;
      } else if (target.range) {
        target.range.deleteContents();
        target.range.insertNode(document.createTextNode(cleanNewText));
        editable?.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        ok = true;
      }
      if (editable) {
        editable.scrollTop = prevScrollTop;
        editable.scrollLeft = prevScrollLeft;
      }
      if (Math.abs(window.scrollY - prevWinY) > 2) {
        window.scrollTo(window.scrollX, prevWinY);
      }
      return ok;
    }
    return false;
  }

  function captureSelection() {
    const el = document.activeElement;
    if (el && (el.tagName === "TEXTAREA" || el.tagName === "INPUT") && isEditableElement(el)) {
      const start = el.selectionStart ?? 0;
      const end = el.selectionEnd ?? 0;
      if (end > start) {
        return {
          kind: "input",
          element: el,
          start,
          end,
          replaceAll: false,
          text: el.value.slice(start, end),
          rect: el.getBoundingClientRect(),
        };
      }
      if (el.value.trim()) {
        return {
          kind: "input",
          element: el,
          start: 0,
          end: el.value.length,
          replaceAll: true,
          text: el.value,
          rect: el.getBoundingClientRect(),
        };
      }
    }

    const sel = window.getSelection();
    if (sel && sel.rangeCount > 0 && !sel.isCollapsed) {
      const range = sel.getRangeAt(0).cloneRange();
      const text = sel.toString();
      if (text.trim()) {
        const container = range.commonAncestorContainer;
        const editable = resolveEditableRoot(container);
        return {
          kind: editable ? "contenteditable" : "readonly",
          range,
          editable,
          replaceAll: false,
          text,
          rect: range.getBoundingClientRect(),
        };
      }
    }

    if (focusedEditable && isEditableElement(focusedEditable)) {
      const text = getElementText(focusedEditable);
      if (text.trim()) {
        return {
          kind:
            focusedEditable.tagName === "TEXTAREA" || focusedEditable.tagName === "INPUT"
              ? "input"
              : "contenteditable",
          element: focusedEditable,
          editable: focusedEditable,
          start: 0,
          end: text.length,
          replaceAll: true,
          text,
          rect: focusedEditable.getBoundingClientRect(),
        };
      }
    }
    return null;
  }

  function buildDiffFragment(diffs) {
    const frag = document.createDocumentFragment();
    for (const op of diffs || []) {
      const txt = String(op.text || "");
      if (op.op === "delete") frag.appendChild(dom("span", { class: "del" }, txt));
      else if (op.op === "insert") frag.appendChild(dom("span", { class: "ins" }, txt));
      else frag.appendChild(document.createTextNode(txt));
    }
    return frag;
  }

  function pillarForMode(mode) {
    if (!mode || mode === "fix_grammar") return "fix";
    if (mode === "translate") return "translate";
    return "rewrite";
  }

  /**
   * Smart non-overlapping HUD placement:
   * 1) Side-by-side Right (centered emails, forms, docs)
   * 2) Side-by-side Left (Gmail bottom-right compose, right-docked panes)
   * 3) Below target (short top-of-page inputs with comfortable headroom)
   * 4) Above target (bottom chat inputs: Slack, WhatsApp, ChatGPT)
   * 5) Top-right floating HUD fallback (full-width editors, mirrors macOS Lektor.app)
   */
  function computePopoverPosition(rect, cardWidth, vw, vh) {
    const margin = 14;
    const gap = 12;
    const minComfortH = Math.min(400, vh - margin * 2);
    const clampTop = (y) => Math.round(Math.max(margin, Math.min(vh - minComfortH - margin, y)));
    const clampLeft = (x) => Math.round(Math.max(margin, Math.min(vw - cardWidth - margin, x)));

    const spaceRight = vw - rect.right - gap - margin;
    const spaceLeft = rect.left - gap - margin;
    const spaceBelow = vh - rect.bottom - gap - margin;
    const spaceAbove = rect.top - gap - margin;

    if (spaceRight >= cardWidth) {
      return { top: clampTop(rect.top), left: Math.round(rect.right + gap) };
    }
    if (spaceLeft >= cardWidth) {
      return { top: clampTop(rect.top), left: Math.round(rect.left - cardWidth - gap) };
    }
    if (spaceBelow >= minComfortH) {
      return { top: Math.round(rect.bottom + gap), left: clampLeft(rect.left) };
    }
    if (spaceAbove >= minComfortH) {
      return {
        top: Math.max(margin, Math.round(rect.top - minComfortH - gap)),
        left: clampLeft(rect.left),
      };
    }
    return {
      top: 20,
      left: clampLeft(vw - cardWidth - 20),
    };
  }

  function renderPopover(rect, state) {
    const wasOpen = Boolean(popoverHost);
    clearPopoverDOM();
    popoverHost = document.createElement("div");
    popoverHost.id = "lektor-popover-host";
    const shadow = popoverHost.attachShadow({ mode: "open" });

    const cardWidth = Math.round(Math.min(540, Math.max(430, window.innerWidth * 0.34)));
    // Lock (top, left) once on initial open (or after user drag) so switching
    // Fix ↔ Rewrite ↔ Translate or loading AI results never jumps or clips the bottom actions.
    if (!popoverAnchor) {
      popoverAnchor = computePopoverPosition(rect, cardWidth, window.innerWidth, window.innerHeight);
    }
    const { top, left } = popoverAnchor;
    const isTranslate = uiPillar === "translate";
    const showingClean = uiViewMode === "clean" || state.isTranslation;
    if (!isRuntimeAlive()) {
      removePopover();
      return;
    }

    const popStyle = styleNode(`
        :host {
          color-scheme: dark;
          --lk-panel: rgba(20, 22, 26, 0.965);
          --lk-surface-quiet: rgba(255, 255, 255, 0.045);
          --lk-surface-elevated: rgba(255, 255, 255, 0.125);
          --lk-border-subtle: rgba(255, 255, 255, 0.08);
          --lk-border-control: rgba(255, 255, 255, 0.12);
          --lk-text: #f4f5f7;
          --lk-muted: #9ca3af;
          --lk-accent: #0d9488;
          --lk-accent-hover: #0f9f93;
          --lk-accent-ink: #2dd4bf;
          --lk-suggestion: #34d399;
          --lk-spelling: #f87171;
          --lk-grammar: #fbbf24;
          --lk-format: #38bdf8;
          --lk-nib-cut: #14161a;
          --lk-menu-bg: #1b1f27;
          --lk-explain-fg: #d1d5db;
          --lk-card-shadow: 0 22px 54px rgba(0, 0, 0, 0.52), inset 0 1px 0 rgba(255, 255, 255, 0.06);
          --lk-menu-shadow: 0 12px 28px rgba(0, 0, 0, 0.56);
          --lk-hover: rgba(255, 255, 255, 0.095);
          --lk-hover-border: rgba(255, 255, 255, 0.18);
          --lk-active-pill: rgba(255, 255, 255, 0.14);
          --lk-del-fg: #fca5a5;
          --lk-ins-fg: #6ee7b7;
          --lk-err-fg: #fca5a5;
        }
        ${
          isHudLightMode()
            ? `:host {
          color-scheme: light;
          --lk-panel: rgba(247, 247, 245, 0.975);
          --lk-surface-quiet: rgba(15, 23, 42, 0.045);
          --lk-surface-elevated: #ffffff;
          --lk-border-subtle: rgba(15, 23, 42, 0.09);
          --lk-border-control: rgba(15, 23, 42, 0.14);
          --lk-text: #14161a;
          --lk-muted: #5c6370;
          --lk-accent: #0d9488;
          --lk-accent-hover: #0f766e;
          --lk-accent-ink: #0f766e;
          --lk-suggestion: #047857;
          --lk-spelling: #b91c1c;
          --lk-grammar: #b45309;
          --lk-format: #0369a1;
          --lk-nib-cut: #f7f7f5;
          --lk-menu-bg: #ffffff;
          --lk-explain-fg: #1f2937;
          --lk-card-shadow: 0 18px 44px rgba(15, 23, 42, 0.16), 0 1px 2px rgba(15, 23, 42, 0.06);
          --lk-menu-shadow: 0 12px 30px rgba(15, 23, 42, 0.14);
          --lk-hover: rgba(15, 23, 42, 0.065);
          --lk-hover-border: rgba(15, 23, 42, 0.20);
          --lk-active-pill: #ffffff;
          --lk-del-fg: #b91c1c;
          --lk-ins-fg: #047857;
          --lk-err-fg: #b91c1c;
        }`
            : ""
        }
        @keyframes lektorPopIn {
          from { opacity: 0; transform: translateY(-5px) scale(0.985); }
          to   { opacity: 1; transform: translateY(0) scale(1); }
        }
        @keyframes lektorShimmer {
          0%   { background-position: -220px 0; }
          100% { background-position: 220px 0; }
        }
        * { box-sizing: border-box; }
        .card {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          width: ${cardWidth}px;
          max-width: calc(100vw - 24px);
          max-height: calc(100vh - ${Math.round(top) + 12}px);
          display: flex;
          flex-direction: column;
          overflow: hidden;
          background: var(--lk-panel);
          backdrop-filter: blur(22px);
          -webkit-backdrop-filter: blur(22px);
          color: var(--lk-text);
          border: 1px solid var(--lk-border-control);
          border-radius: 14px;
          box-shadow: var(--lk-card-shadow);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
          font-size: 13.5px;
          line-height: 1.5;
          padding: 14px 15px 15px;
          z-index: 2147483647;
          ${wasOpen ? "" : "animation: lektorPopIn 0.16s cubic-bezier(0.16, 1, 0.3, 1) forwards;"}
        }
        .header, .pillars, .rewrite-group, .utility-row, .explain-card, .actions, .err, .shimmer {
          flex-shrink: 0;
        }
        .header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          margin-bottom: 11px;
          cursor: grab;
          user-select: none;
          -webkit-user-select: none;
        }
        .header.dragging {
          cursor: grabbing;
        }
        .brand {
          font-weight: 640;
          font-size: 15px;
          letter-spacing: -0.015em;
          color: var(--lk-text);
          display: inline-flex;
          align-items: center;
          gap: 7px;
        }
        .brand-icon {
          width: 19px;
          height: 19px;
          border-radius: 5px;
          display: block;
        }
        .header-right {
          display: inline-flex;
          align-items: center;
          gap: 6px;
        }
        .meta {
          font-size: 11px;
          color: var(--lk-muted);
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          height: 24px;
          padding: 0 8px;
          border-radius: 7px;
          font-weight: 500;
          display: inline-flex;
          align-items: center;
          gap: 5px;
          white-space: nowrap;
        }
        .meta-btn {
          cursor: pointer;
          font-family: inherit;
          color: var(--lk-text);
          transition: background 0.14s ease, border-color 0.14s ease;
        }
        .meta-btn:hover {
          background: var(--lk-hover);
          border-color: var(--lk-hover-border);
        }
        .meta-dot {
          width: 5.5px;
          height: 5.5px;
          border-radius: 50%;
          background: var(--lk-suggestion);
          flex-shrink: 0;
        }
        .meta-dot.offline { background: rgba(156, 163, 175, 0.55); }
        .engine-wrap { position: relative; display: inline-flex; align-items: center; }
        .engine-menu {
          position: absolute;
          top: 29px;
          right: 0;
          min-width: 195px;
          max-width: 250px;
          background: var(--lk-menu-bg);
          backdrop-filter: blur(18px);
          -webkit-backdrop-filter: blur(18px);
          border: 1px solid var(--lk-border-control);
          border-radius: 9px;
          padding: 4px;
          box-shadow: var(--lk-menu-shadow);
          z-index: 30;
          display: flex;
          flex-direction: column;
          gap: 2px;
        }
        .engine-menu.hidden { display: none !important; }
        .engine-opt {
          border: none;
          background: transparent;
          color: var(--lk-text);
          font-family: inherit;
          font-size: 11.5px;
          font-weight: 500;
          text-align: left;
          padding: 6px 8px;
          border-radius: 6px;
          cursor: pointer;
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          white-space: nowrap;
        }
        .engine-opt:hover { background: var(--lk-hover); }
        .engine-opt.active { color: var(--lk-accent-ink); font-weight: 600; }
        .meta.fallback {
          color: var(--lk-grammar);
          background: rgba(251, 191, 36, 0.14);
          border-color: rgba(251, 191, 36, 0.28);
        }
        .close {
          border: 1px solid transparent;
          background: transparent;
          color: var(--lk-muted);
          width: 26px;
          height: 26px;
          border-radius: 6.5px;
          font-size: 13px;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          transition: background 0.14s ease, color 0.14s ease, border-color 0.14s ease;
        }
        .close:hover { background: rgba(248, 113, 113, 0.13); border-color: rgba(248, 113, 113, 0.28); color: var(--lk-spelling); }
        .utility-row {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 6px;
          margin-bottom: 10px;
          flex-wrap: wrap;
        }
        .utility-left {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          flex-wrap: wrap;
        }
        .why-btn {
          border: 1px solid var(--lk-border-subtle);
          background: var(--lk-surface-quiet);
          color: var(--lk-muted);
          min-width: 26px;
          height: 24px;
          padding: 0 7px;
          border-radius: 7px;
          font-size: 11px;
          font-weight: 600;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 4px;
          white-space: nowrap;
          transition: background 0.14s ease, color 0.14s ease, border-color 0.14s ease, padding 0.14s ease;
        }
        .why-btn svg { width: 11.5px; height: 11.5px; flex-shrink: 0; }
        .why-btn:hover { background: var(--lk-hover); color: var(--lk-text); }
        .why-btn.active {
          padding: 0 8.5px;
          background: rgba(13, 148, 136, 0.16);
          border-color: rgba(13, 148, 136, 0.34);
          color: var(--lk-accent-ink);
        }
        .why-btn.active:hover { background: rgba(13, 148, 136, 0.22); color: var(--lk-accent-ink); }
        .explain-card {
          background: rgba(13, 148, 136, 0.08);
          border: 1px solid rgba(13, 148, 136, 0.22);
          border-radius: 9px;
          padding: 9px 11px;
          margin-bottom: 10px;
          font-size: 12px;
          line-height: 1.5;
          color: var(--lk-explain-fg);
          white-space: pre-wrap;
        }
        .explain-head {
          display: flex;
          align-items: center;
          gap: 5px;
          font-size: 11px;
          font-weight: 600;
          color: var(--lk-accent-ink);
          margin-bottom: 4px;
        }
        .explain-head svg { width: 12px; height: 12px; flex-shrink: 0; }
        .pillars {
          display: grid;
          grid-template-columns: repeat(3, 1fr);
          gap: 3px;
          padding: 3px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 10px;
          margin-bottom: 10px;
        }
        .pillar {
          border: 1px solid transparent;
          border-radius: 7.5px;
          padding: 6.5px 8px;
          font-size: 12.5px;
          font-weight: 550;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: all 0.15s ease;
        }
        .pillar:hover { color: var(--lk-text); background: var(--lk-hover); }
        .pillar.active {
          color: var(--lk-text);
          background: var(--lk-surface-elevated);
          border-color: var(--lk-border-control);
          font-weight: 600;
          box-shadow: 0 1px 2px rgba(0, 0, 0, 0.20);
        }
        .pillar.active svg { color: var(--lk-accent-ink); }
        .rewrite-group {
          display: flex;
          flex-direction: column;
          gap: 6px;
          margin-bottom: 10px;
        }
        .substrip {
          display: grid;
          grid-template-columns: repeat(6, 1fr);
          gap: 3px;
          padding: 2.5px;
          background: var(--lk-surface-quiet);
          border-radius: 8px;
        }
        .sub-btn {
          border: 1px solid transparent;
          border-radius: 6px;
          padding: 4.5px 3px;
          font-size: 11px;
          font-weight: 500;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: all 0.14s ease;
        }
        .sub-btn:hover { color: var(--lk-text); }
        .sub-btn.active {
          color: var(--lk-text);
          font-weight: 600;
          background: var(--lk-active-pill);
          border-color: var(--lk-border-control);
        }
        .inst-wrap {
          display: flex;
          align-items: center;
          gap: 7px;
          height: 30px;
          padding: 0 5px 0 10px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 7px;
        }
        .inst-wrap:focus-within { border-color: rgba(13, 148, 136, 0.45); }
        .inst-wrap svg { width: 12px; height: 12px; color: var(--lk-muted); flex-shrink: 0; }
        .inst-input {
          flex: 1;
          min-width: 0;
          border: none;
          background: transparent;
          color: var(--lk-text);
          font-size: 12px;
          font-family: inherit;
          outline: none;
        }
        .inst-input::placeholder { color: var(--lk-muted); opacity: 0.72; }
        .inst-clear {
          border: none;
          background: transparent;
          color: var(--lk-muted);
          width: 18px;
          height: 18px;
          padding: 0;
          border-radius: 50%;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          flex-shrink: 0;
        }
        .inst-clear:hover { color: var(--lk-text); }
        .inst-clear.hidden { display: none; }
        .inst-go {
          border: 1px solid var(--lk-border-control);
          background: var(--lk-surface-elevated);
          color: var(--lk-text);
          border-radius: 5px;
          height: 20px;
          padding: 0 8px;
          font-size: 11px;
          font-weight: 600;
          cursor: pointer;
          flex-shrink: 0;
          transition: background 0.14s ease, border-color 0.14s ease;
        }
        .inst-go:hover { background: var(--lk-hover); border-color: var(--lk-hover-border); }
        .pill-group {
          display: inline-flex;
          align-items: center;
          gap: 2px;
          padding: 2px;
          height: 24px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 7px;
        }
        .mini-pill {
          border: none;
          border-radius: 5px;
          height: 20px;
          padding: 0 7.5px;
          font-size: 11px;
          font-weight: 500;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: background 0.14s ease, color 0.14s ease;
        }
        .mini-pill:hover { color: var(--lk-text); }
        .mini-pill.active {
          color: var(--lk-text);
          font-weight: 600;
          background: var(--lk-active-pill);
        }
        .shimmer {
          height: 3.5px;
          border-radius: 999px;
          background: linear-gradient(90deg, rgba(13,148,136,0.16) 0%, rgba(45,212,191,0.90) 50%, rgba(13,148,136,0.16) 100%);
          background-size: 220px 100%;
          animation: lektorShimmer 1.1s linear infinite;
          margin: 6px 0 4px;
        }
        .diff {
          flex: 1 1 auto;
          min-height: 54px;
          max-height: 220px;
          overflow-y: auto;
          scrollbar-width: thin;
          scrollbar-color: var(--lk-border-control) transparent;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 9px;
          padding: 11px 12px;
          white-space: pre-wrap;
          margin-bottom: 10px;
          font-size: 13.5px;
          line-height: 1.56;
        }
        .diff::-webkit-scrollbar { width: 5px; }
        .diff::-webkit-scrollbar-track { background: transparent; }
        .diff::-webkit-scrollbar-thumb {
          background: var(--lk-border-control);
          border-radius: 999px;
        }
        .diff::-webkit-scrollbar-thumb:hover {
          background: var(--lk-muted);
        }
        .del {
          color: var(--lk-del-fg);
          background: rgba(248, 113, 113, 0.13);
          text-decoration: line-through;
          padding: 0 3px;
          border-radius: 3px;
          margin-right: 3px;
        }
        .ins {
          color: var(--lk-ins-fg);
          background: rgba(52, 211, 153, 0.13);
          font-weight: 560;
          padding: 0 3px;
          border-radius: 3px;
        }
        .err {
          background: rgba(248, 113, 113, 0.10);
          border: 1px solid rgba(248, 113, 113, 0.24);
          color: var(--lk-err-fg);
          border-radius: 8px;
          padding: 9px 11px;
          font-size: 12.5px;
          margin-bottom: 8px;
          line-height: 1.45;
        }
        .actions {
          display: flex;
          gap: 8px;
          align-items: center;
          justify-content: space-between;
        }
        .action-left { display: inline-flex; gap: 7px; align-items: center; }
        .btn {
          border: 1px solid transparent;
          border-radius: 8px;
          height: 28px;
          padding: 0 12px;
          font-size: 12.5px;
          font-weight: 580;
          line-height: 1;
          cursor: pointer;
          outline: none;
          transition: opacity 0.14s ease, background 0.14s ease, border-color 0.14s ease;
        }
        .btn:focus-visible { outline: 2px solid var(--lk-accent-ink); outline-offset: 1px; }
        .btn-primary {
          background: var(--lk-surface-elevated);
          border-color: var(--lk-border-control);
          color: var(--lk-text);
          font-weight: 600;
        }
        .btn-primary:hover { background: var(--lk-hover); border-color: var(--lk-hover-border); }
        .btn-secondary {
          background: var(--lk-surface-quiet);
          border-color: var(--lk-border-control);
          color: var(--lk-text);
        }
        .btn-secondary:hover {
          background: var(--lk-hover);
          border-color: var(--lk-hover-border);
        }
        .seg {
          display: inline-flex;
          gap: 2px;
          padding: 2px;
          height: 24px;
          align-items: center;
          border-radius: 7px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
        }
        .seg-btn {
          border: none;
          background: transparent;
          color: var(--lk-muted);
          font-size: 11px;
          font-weight: 550;
          height: 20px;
          padding: 0 9px;
          border-radius: 5px;
          cursor: pointer;
          transition: background 0.14s ease, color 0.14s ease;
        }
        .seg-btn:hover { color: var(--lk-text); }
        .seg-btn.active { background: var(--lk-active-pill); color: var(--lk-text); font-weight: 600; }
        .pillar svg, .btn svg {
          width: 12.5px;
          height: 12.5px;
          flex-shrink: 0;
        }
        .mini-pill svg {
          width: 11px;
          height: 11px;
          flex-shrink: 0;
        }
        .pillar, .btn, .mini-pill, .sub-btn, .seg-btn {
          white-space: nowrap;
          flex-shrink: 0;
        }
        .pillar, .btn, .mini-pill {
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 5px;
        }
        .mini-pill { gap: 4px; }
        .local-panel {
          background: rgba(255, 255, 255, 0.035);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 9px;
          padding: 9px 11px;
          margin-bottom: 10px;
        }
        .local-panel:last-child { margin-bottom: 0; }
        .local-head {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          margin-bottom: 7px;
          font-size: 11.5px;
          font-weight: 600;
          color: var(--lk-muted);
        }
        .local-head-left {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          min-width: 0;
          flex: 1;
          line-height: 1.35;
        }
        .local-head .btn, .local-clean .btn {
          height: 26px;
          padding: 0 10px;
          font-size: 11.5px;
        }
        .hints-wrap {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
        }
        .hint-chip {
          display: inline-flex;
          align-items: center;
          gap: 4px;
          border: 1px solid var(--lk-border-subtle);
          background: var(--lk-surface-quiet);
          color: var(--lk-text);
          border-radius: 7px;
          padding: 3.5px 8.5px;
          font-size: 11.5px;
          cursor: pointer;
          transition: background 0.12s ease, border-color 0.12s ease;
        }
        .hint-chip:hover {
          background: rgba(255, 255, 255, 0.10);
          border-color: var(--lk-border-control);
        }
        .hint-orig { color: var(--lk-grammar); text-decoration: line-through; }
        .hint-orig.format { color: var(--lk-format); }
        .hint-orig.spelling { color: var(--lk-spelling); }
        .hint-sugg { color: var(--lk-suggestion); font-weight: 600; }
        .local-clean {
          font-size: 12px;
          color: var(--lk-muted);
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
        }
    `);

    const whyBtn = dom(
      "button",
      {
        class: `why-btn${uiExplain ? " active" : ""}`,
        id: "lektor-why",
        type: "button",
        title: "Explain key edits (Why)",
      },
      svgEl(
        { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.45", "stroke-linecap": "round", "stroke-linejoin": "round" },
        [
          ["path", { d: "M5.7 11.4c0-1.1-.6-1.8-1.2-2.6a4.5 4.5 0 1 1 7 0c-.6.8-1.2 1.5-1.2 2.6" }],
          ["path", { d: "M6 13.4h4M6.6 11.4h2.8" }],
        ]
      ),
      uiExplain ? uiT("btn.why") : null
    );
    const closeBtn = dom(
      "button",
      { class: "close", id: "lektor-close", title: "Close (Esc)" },
      svgEl(
        { style: "width:12px;height:12px", viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.8", "stroke-linecap": "round" },
        [["path", { d: "M4 4l8 8M12 4l-8 8" }]]
      )
    );
    const sessionOv = sessionTabOverride[uiPillar] || null;
    const activeEngineMeta = (sessionOv && sessionOv.label) || tabEngines[uiPillar] || state.meta || "";
    const curOptions = tabEngineOptions[uiPillar] || [];
    const isOfflineEngine = activeEngineMeta.toLowerCase().startsWith("offline");
    const isAutoSelected = !sessionOv;
    const engineControlEl = activeEngineMeta
      ? curOptions.length > 0
        ? dom(
            "div",
            { class: "engine-wrap" },
            dom(
              "button",
              {
                class: `meta meta-btn${state.isFallback ? " fallback" : ""}`,
                id: "lektor-engine-btn",
                type: "button",
                title: "Click to switch AI engine for this tab",
              },
              dom("span", { class: `meta-dot${isOfflineEngine ? " offline" : ""}` }),
              activeEngineMeta,
              svgEl(
                { style: "width:9px;height:9px;opacity:0.75", viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round" },
                [["path", { d: "M4 6l4 4 4-4" }]]
              )
            ),
            engineMenuOpen
              ? dom(
                  "div",
                  { class: "engine-menu", id: "lektor-engine-menu" },
                  dom(
                    "button",
                    {
                      class: `engine-opt${isAutoSelected ? " active" : ""}`,
                      type: "button",
                      "data-route": "default",
                      "data-model": "",
                      "data-label": "",
                    },
                    dom("span", null, uiT("engine.autoDefault")),
                    isAutoSelected ? dom("span", null, "✓") : null
                  ),
                  ...curOptions.map((opt) => {
                    const isOptActive =
                      !isAutoSelected &&
                      sessionOv.route === opt.route &&
                      (sessionOv.model || "") === (opt.model || "");
                    return dom(
                      "button",
                      {
                        class: `engine-opt${isOptActive ? " active" : ""}`,
                        type: "button",
                        "data-route": opt.route,
                        "data-model": opt.model || "",
                        "data-label": opt.label || "",
                      },
                      dom("span", null, opt.label),
                      isOptActive ? dom("span", null, "✓") : null
                    );
                  })
                )
              : null
          )
        : dom("span", { class: `meta${state.isFallback ? " fallback" : ""}` }, activeEngineMeta)
      : null;
    const headerEl = dom(
      "div",
      { class: "header" },
      dom("span", { class: "brand" }, brandMarkSvg("brand-icon"), "Lektor"),
      dom(
        "div",
        { class: "header-right" },
        engineControlEl,
        closeBtn
      )
    );

    const pillarsEl = dom(
      "div",
      { class: "pillars" },
      dom(
        "button",
        { class: `pillar${uiPillar === "fix" ? " active" : ""}`, "data-pillar": "fix" },
        svgEl(
          { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.6", "stroke-linecap": "round", "stroke-linejoin": "round" },
          [["circle", { cx: "8", cy: "8", r: "6.2" }], ["path", { d: "M5.4 8.2l1.8 1.8 3.5-3.8" }]]
        ),
        uiT("tab.fix")
      ),
      dom(
        "button",
        { class: `pillar${uiPillar === "rewrite" ? " active" : ""}`, "data-pillar": "rewrite" },
        svgEl(
          { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.5", "stroke-linecap": "round", "stroke-linejoin": "round" },
          [["path", { d: "M11.2 2.4l2.4 2.4-7.4 7.4-3 .6.6-3 7.4-7.4z" }], ["path", { d: "M9.6 4l2.4 2.4" }]]
        ),
        uiT("tab.rewrite")
      ),
      dom(
        "button",
        { class: `pillar${isTranslate ? " active" : ""}`, "data-pillar": "translate" },
        svgEl(
          { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.6", "stroke-linecap": "round", "stroke-linejoin": "round" },
          [["path", { d: "M3 5.5h10M10.5 3L13 5.5 10.5 8M13 10.5H3M5.5 8L3 10.5 5.5 13" }]]
        ),
        uiT("tab.translate")
      )
    );

    const rewriteGroupEl =
      uiPillar === "rewrite"
        ? dom(
            "div",
            { class: "rewrite-group" },
            dom(
              "div",
              { class: "substrip" },
              ...[
                ["rephrase", uiT("style.rephrase")],
                ["improve_clarity", uiT("style.clarity")],
                ["concise", uiT("style.concise")],
                ["professional", uiT("style.formal")],
                ["casual", uiT("style.casual")],
                ["academic", uiT("style.academic")],
              ].map(([key, label]) =>
                dom("button", { class: `sub-btn${uiRewriteStyle === key ? " active" : ""}`, "data-style": key }, label)
              )
            ),
            dom(
              "div",
              { class: "inst-wrap" },
              svgEl(
                { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.4", "stroke-linecap": "round", "stroke-linejoin": "round" },
                [["path", { d: "M2.5 3.5h11a1 1 0 0 1 1 1v6.2a1 1 0 0 1-1 1H6.5L3 14v-2.3h-.5a1 1 0 0 1-1-1V4.5a1 1 0 0 1 1-1z" }]]
              ),
              dom("input", {
                class: "inst-input",
                id: "lektor-instruction",
                type: "text",
                maxlength: "240",
                placeholder: uiT("placeholder.ask"),
                value: uiCustomInstruction,
              }),
              dom(
                "button",
                {
                  class: `inst-clear${uiCustomInstruction.trim() ? "" : " hidden"}`,
                  id: "lektor-instruction-clear",
                  type: "button",
                  title: "Clear instruction",
                },
                svgEl(
                  { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.8", "stroke-linecap": "round" },
                  [["path", { d: "M4.5 4.5l7 7M11.5 4.5l-7 7" }]]
                )
              ),
              dom("button", { class: "inst-go", id: "lektor-instruction-run", type: "button", title: "Apply instruction (Enter)" }, uiT("btn.run"))
            )
          )
        : null;

    // Unified Utility Row matching Lektor.app & /app PWA 1:1:
    // Left: [🌐 Auto | EN | DE] (+ [👥 Auto | Formal | Casual] on Translate) · Right: [💡] / [💡 Why]
    const utilityRowEl = dom(
      "div",
      { class: "utility-row" },
      dom(
        "div",
        { class: "utility-left" },
        dom(
          "div",
          {
            class: "pill-group",
            title: isTranslate
              ? `Target language (Auto flips ${uiLanguagePair[0].toUpperCase()} ⇄ ${uiLanguagePair[1].toUpperCase()})`
              : "Input language (Auto never translates)",
          },
          dom(
            "button",
            { class: `mini-pill${uiTranslateLang === "auto" ? " active" : ""}`, "data-tlang": "auto" },
            svgEl(
              { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.4", "stroke-linecap": "round" },
              [
                ["circle", { cx: "8", cy: "8", r: "6.2" }],
                ["path", { d: "M1.8 8h12.4M8 1.8c1.9 1.9 1.9 10.5 0 12.4M8 1.8c-1.9 1.9-1.9 10.5 0 12.4" }],
              ]
            ),
            "Auto"
          ),
          dom(
            "button",
            { class: `mini-pill${uiTranslateLang === uiLanguagePair[0] ? " active" : ""}`, "data-tlang": uiLanguagePair[0] },
            uiLanguagePair[0].toUpperCase()
          ),
          dom(
            "button",
            { class: `mini-pill${uiTranslateLang === uiLanguagePair[1] ? " active" : ""}`, "data-tlang": uiLanguagePair[1] },
            uiLanguagePair[1].toUpperCase()
          )
        ),
        isTranslate
          ? dom(
              "div",
              { class: "pill-group", title: "Translation tone: Auto, Formal, or Casual" },
              dom(
                "button",
                { class: `mini-pill${uiTranslateTone === "auto" ? " active" : ""}`, "data-ttone": "auto" },
                svgEl(
                  { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.4", "stroke-linecap": "round" },
                  [
                    ["circle", { cx: "6", cy: "5.5", r: "2.2" }],
                    ["path", { d: "M2.2 13c.4-2.1 1.9-3.2 3.8-3.2s3.4 1.1 3.8 3.2" }],
                    ["circle", { cx: "11.2", cy: "6.2", r: "1.7" }],
                    ["path", { d: "M10.8 9.8c1.4.2 2.5 1.1 2.9 2.7" }],
                  ]
                ),
                "Auto"
              ),
              dom("button", { class: `mini-pill${uiTranslateTone === "formal" ? " active" : ""}`, "data-ttone": "formal" }, uiT("tone.formal")),
              dom("button", { class: `mini-pill${uiTranslateTone === "informal" ? " active" : ""}`, "data-ttone": "informal" }, uiT("tone.casual"))
            )
          : null
      ),
      whyBtn
    );

    const localPanelEl =
      uiPillar === "fix" && !state.loading && state.rewrittenText === undefined && !state.error
        ? buildLocalFixPanel(state.localHints || [], state.localEngine || "")
        : null;

    let diffBoxEl = null;
    if (state.rewrittenText !== undefined) {
      diffBoxEl = dom("div", { class: "diff" });
      if (showingClean || !state.changed || !Array.isArray(state.diffs)) {
        diffBoxEl.textContent = String(state.rewrittenText || "");
      } else {
        diffBoxEl.appendChild(buildDiffFragment(state.diffs));
      }
    }

    const actionsEl =
      state.rewrittenText !== undefined
        ? dom(
            "div",
            { class: "actions" },
            dom(
              "div",
              { class: "action-left" },
              state.canReplace ? dom("button", { class: "btn btn-primary", id: "lektor-accept" }, uiT("btn.accept")) : null,
              dom("button", { class: "btn btn-secondary", id: "lektor-copy" }, uiT("btn.copy"))
            ),
            !state.isTranslation && state.changed
              ? dom(
                  "div",
                  { class: "seg" },
                  dom("button", { class: `seg-btn${uiViewMode === "diff" ? " active" : ""}`, "data-view": "diff" }, uiT("btn.diff")),
                  dom("button", { class: `seg-btn${uiViewMode === "clean" ? " active" : ""}`, "data-view": "clean" }, uiT("btn.clean"))
                )
              : null
          )
        : null;

    const explainList = Array.isArray(state.explanations)
      ? state.explanations.filter(Boolean)
      : state.explanation
        ? [String(state.explanation)]
        : [];
    const explainEl =
      uiExplain && explainList.length
        ? dom(
            "div",
            { class: "explain-card" },
            dom(
              "div",
              { class: "explain-head" },
              svgEl(
                { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.5", "stroke-linecap": "round", "stroke-linejoin": "round" },
                [
                  ["path", { d: "M5.7 11.4c0-1.1-.6-1.8-1.2-2.6a4.5 4.5 0 1 1 7 0c-.6.8-1.2 1.5-1.2 2.6" }],
                  ["path", { d: "M6 13.4h4M6.6 11.4h2.8" }],
                ]
              ),
              uiT("btn.why")
            ),
            ...explainList.map((line) => dom("div", null, `• ${line}`))
          )
        : null;

    const cardEl = dom(
      "div",
      { class: "card" },
      headerEl,
      pillarsEl,
      rewriteGroupEl,
      utilityRowEl,
      localPanelEl,
      state.loading ? dom("div", { class: "shimmer" }) : null,
      state.error ? dom("div", { class: "err" }, String(state.error)) : null,
      diffBoxEl,
      explainEl,
      actionsEl
    );

    shadow.replaceChildren(popStyle, cardEl);

    // Prevent buttons from stealing focus/selection from the webpage editor!
    shadow.querySelectorAll("button").forEach((btn) => {
      btn.addEventListener("mousedown", (e) => e.preventDefault());
    });

    shadow.getElementById("lektor-close")?.addEventListener("click", removePopover);

    shadow.getElementById("lektor-engine-btn")?.addEventListener("click", (e) => {
      e.stopPropagation();
      engineMenuOpen = !engineMenuOpen;
      renderPopover(rect, state);
    });

    if (engineMenuOpen) {
      cardEl.addEventListener("click", (e) => {
        if (e.target && e.target.closest && (e.target.closest("#lektor-engine-menu") || e.target.closest("#lektor-engine-btn"))) {
          return;
        }
        engineMenuOpen = false;
        renderPopover(rect, state);
      });
    }

    shadow.querySelectorAll(".engine-opt").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        const route = btn.getAttribute("data-route") || "default";
        const model = btn.getAttribute("data-model") || "";
        const label = btn.getAttribute("data-label") || "";
        engineMenuOpen = false;
        // Session-only HUD engine override: never mutate saved extension defaults in storage
        sessionTabOverride[uiPillar] = route === "default" ? null : { route, model, label };
        if (uiPillar === "rewrite") {
          runAIRewriteForActiveTarget(uiRewriteStyle || "rephrase", uiTranslateLang);
        } else if (uiPillar === "translate") {
          runAIRewriteForActiveTarget("translate", uiTranslateLang, uiTranslateTone);
        } else if (state.rewrittenText !== undefined && route !== "offline") {
          runAIRewriteForActiveTarget("fix_grammar", uiTranslateLang);
        } else {
          renderPopover(rect, { ...state, meta: label || tabEngines[uiPillar] || "" });
        }
      });
    });

    // Draggable header bar: lets users reposition the floating HUD anywhere on screen
    headerEl.title = "Drag to move";
    headerEl.addEventListener("pointerdown", (e) => {
      if (e.button !== 0) return;
      if (e.target && e.target.closest && e.target.closest("button")) return;
      e.preventDefault();
      headerEl.classList.add("dragging");
      try {
        headerEl.setPointerCapture(e.pointerId);
      } catch {
        // Ignore if pointer capture is unavailable
      }
      const startX = e.clientX;
      const startY = e.clientY;
      const origLeft = popoverAnchor ? popoverAnchor.left : left;
      const origTop = popoverAnchor ? popoverAnchor.top : top;

      const onMove = (mv) => {
        const w = cardEl.offsetWidth || cardWidth;
        const h = cardEl.offsetHeight || 360;
        const nextLeft = Math.round(
          Math.max(12, Math.min(window.innerWidth - w - 12, origLeft + (mv.clientX - startX)))
        );
        const nextTop = Math.round(
          Math.max(12, Math.min(window.innerHeight - h - 12, origTop + (mv.clientY - startY)))
        );
        popoverAnchor = { top: nextTop, left: nextLeft };
        cardEl.style.left = `${nextLeft}px`;
        cardEl.style.top = `${nextTop}px`;
        cardEl.style.maxHeight = `calc(100vh - ${nextTop + 12}px)`;
      };

      const onUp = (up) => {
        headerEl.classList.remove("dragging");
        headerEl.removeEventListener("pointermove", onMove);
        headerEl.removeEventListener("pointerup", onUp);
        headerEl.removeEventListener("pointercancel", onUp);
        try {
          headerEl.releasePointerCapture(up.pointerId);
        } catch {
          // Ignore
        }
      };

      headerEl.addEventListener("pointermove", onMove);
      headerEl.addEventListener("pointerup", onUp);
      headerEl.addEventListener("pointercancel", onUp);
    });

    shadow.getElementById("lektor-why")?.addEventListener("click", () => {
      uiExplain = !uiExplain;
      const hasExplain = Array.isArray(state.explanations) && state.explanations.length > 0;
      if (uiExplain && state.rewrittenText !== undefined && !hasExplain && lastAIParams) {
        runAIRewriteForActiveTarget(lastAIParams.mode, lastAIParams.language, lastAIParams.formality);
      } else {
        renderPopover(rect, state);
      }
    });

    shadow.querySelectorAll(".pillar").forEach((btn) => {
      btn.addEventListener("click", () => {
        const nextPillar = btn.getAttribute("data-pillar");
        uiPillar = nextPillar;
        engineMenuOpen = false;
        if (nextPillar === "fix") {
          openLocalFixInPopover();
        } else if (nextPillar === "rewrite") {
          // Matches Lektor.app: switching to Rewrite immediately runs Rephrase (or active style)!
          runAIRewriteForActiveTarget(uiRewriteStyle || "rephrase", uiTranslateLang);
        } else {
          // Matches Lektor.app: switching to Translate immediately runs Auto EN ⇄ DE translation!
          runAIRewriteForActiveTarget("translate", uiTranslateLang, uiTranslateTone);
        }
      });
    });

    shadow.querySelectorAll(".sub-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        uiRewriteStyle = btn.getAttribute("data-style");
        saveSiteProfile();
        runAIRewriteForActiveTarget(uiRewriteStyle, uiTranslateLang);
      });
    });

    const instInput = shadow.getElementById("lektor-instruction");
    const instClearBtn = shadow.getElementById("lektor-instruction-clear");
    if (instInput) {
      instInput.addEventListener("input", () => {
        uiCustomInstruction = instInput.value;
        if (instClearBtn) instClearBtn.classList.toggle("hidden", !uiCustomInstruction.trim());
      });
      instInput.addEventListener("keydown", (e) => {
        e.stopPropagation();
        if (e.key === "Enter" && !e.isComposing) {
          e.preventDefault();
          uiCustomInstruction = instInput.value;
          runAIRewriteForActiveTarget(uiRewriteStyle || "rephrase", uiTranslateLang);
        } else if (e.key === "Escape") {
          if (engineMenuOpen) {
            engineMenuOpen = false;
            const menuEl = popoverHost?.shadowRoot?.getElementById("lektor-engine-menu");
            if (menuEl) menuEl.classList.add("hidden");
            return;
          }
          removePopover();
        }
      });
    }
    instClearBtn?.addEventListener("click", () => {
      uiCustomInstruction = "";
      if (instInput) {
        instInput.value = "";
        instInput.focus();
      }
      instClearBtn.classList.add("hidden");
    });
    shadow.getElementById("lektor-instruction-run")?.addEventListener("click", () => {
      if (instInput) uiCustomInstruction = instInput.value;
      runAIRewriteForActiveTarget(uiRewriteStyle || "rephrase", uiTranslateLang);
    });

    shadow.querySelectorAll("[data-tlang]").forEach((btn) => {
      btn.addEventListener("click", () => {
        uiTranslateLang = btn.getAttribute("data-tlang");
        saveSiteProfile();
        if (uiPillar === "translate") {
          runAIRewriteForActiveTarget("translate", uiTranslateLang, uiTranslateTone);
        } else if (uiPillar === "rewrite") {
          runAIRewriteForActiveTarget(uiRewriteStyle || "rephrase", uiTranslateLang);
        } else if (state.rewrittenText !== undefined) {
          runAIRewriteForActiveTarget("fix_grammar", uiTranslateLang);
        } else {
          openLocalFixInPopover();
        }
      });
    });

    shadow.querySelectorAll("[data-ttone]").forEach((btn) => {
      btn.addEventListener("click", () => {
        uiTranslateTone = btn.getAttribute("data-ttone");
        saveSiteProfile();
        runAIRewriteForActiveTarget("translate", uiTranslateLang, uiTranslateTone);
      });
    });

    shadow.getElementById("lektor-run-ai-fix")?.addEventListener("click", () => {
      runAIRewriteForActiveTarget("fix_grammar", uiTranslateLang);
    });

    shadow.getElementById("lektor-popover-fix-all")?.addEventListener("click", () => {
      if (!activeTarget || !window.__lektorLocal) return;
      const hints = state.localHints || [];
      if (!hints.length) return;
      const targetEl = activeTarget.element || activeTarget.editable || focusedEditable;
      if (activeTarget.replaceAll && targetEl) {
        applyHintsInPlace(targetEl, hints);
      } else {
        const fixed = window.__lektorLocal.applyAllLocalFixes(activeTarget.text, hints);
        applyReplacement(activeTarget, fixed);
      }
      cachedDeepCheck = { text: "", engine: "none", hints: [] };
      removePopover();
      if (targetEl) showFixedConfirmation(targetEl);
    });

    shadow.querySelectorAll("[data-hint-idx]").forEach((btn) => {
      btn.addEventListener("click", () => {
        if (!activeTarget || !window.__lektorLocal) return;
        const idx = Number(btn.getAttribute("data-hint-idx"));
        const hint = (state.localHints || [])[idx];
        if (!hint) return;
        const targetEl = activeTarget.element || activeTarget.editable || focusedEditable;
        if (activeTarget.replaceAll && targetEl) {
          applyHintsInPlace(targetEl, [hint]);
        } else {
          const fixed = window.__lektorLocal.applyAllLocalFixes(activeTarget.text, [hint]);
          applyReplacement(activeTarget, fixed);
        }
        cachedDeepCheck = { text: "", engine: "none", hints: [] };
        if (targetEl) updateCornerBadge(targetEl);
        // Re-capture and refresh local Fix hints immediately
        const refreshed = captureSelection();
        if (refreshed) {
          activeTarget = refreshed;
          openLocalFixInPopover();
        } else {
          removePopover();
        }
      });
    });

    shadow.querySelectorAll(".seg-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        uiViewMode = btn.getAttribute("data-view");
        renderPopover(rect, state);
      });
    });

    shadow.getElementById("lektor-accept")?.addEventListener("click", () => {
      const targetEl = activeTarget?.element || activeTarget?.editable || focusedEditable;
      applyReplacement(activeTarget, state.rewrittenText);
      cachedDeepCheck = { text: "", engine: "none", hints: [] };
      removePopover();
      if (targetEl) showFixedConfirmation(targetEl);
    });

    shadow.getElementById("lektor-copy")?.addEventListener("click", async () => {
      const btn = shadow.getElementById("lektor-copy");
      try {
        await navigator.clipboard.writeText(state.rewrittenText);
        if (btn) btn.textContent = "Copied!";
        setTimeout(removePopover, 700);
      } catch {
        if (btn) btn.textContent = "Copy blocked";
      }
    });

    document.documentElement.appendChild(popoverHost);
  }

  let deepCheckTimer = null;
  let cachedDeepCheck = { text: "", engine: "none", hints: [] };

  function mergeDeepHints(baseHints, deepHints) {
    if (window.__lektorLocal && typeof window.__lektorLocal.mergeDeepHints === "function") {
      return window.__lektorLocal.mergeDeepHints(baseHints, deepHints);
    }
    return baseHints;
  }

  function scheduleBrowserDeepCheck(el, text) {
    if (deepCheckTimer) {
      clearTimeout(deepCheckTimer);
      deepCheckTimer = null;
    }
    const activeLang = uiTranslateLang || "auto";
    if (!text || text.trim().length < 8 || text.length > 8000) return;
    if (cachedDeepCheck.text === text && cachedDeepCheck.lang === activeLang) return;

    deepCheckTimer = setTimeout(() => {
      deepCheckTimer = null;
      if (focusedEditable !== el || getElementText(el) !== text) return;
      try {
        chrome.runtime.sendMessage(
          { type: "LEKTOR_DEEP_CHECK", text, language: activeLang },
          (resp) => {
            if (chrome.runtime.lastError || !resp || !resp.ok || !resp.data) return;
            const data = resp.data;
            const mapped = (data.hints || [])
              .filter((h) => h.is_auto_fixable && typeof h.utf16_offset === "number" && h.utf16_length > 0)
              .map((h) => ({
                start: h.utf16_offset,
                end: h.utf16_offset + h.utf16_length,
                original: h.original,
                suggestion: h.suggestion,
                kind: h.kind === "formatting" ? "format" : (h.kind || "grammar"),
                reason: h.message || "",
              }));
            cachedDeepCheck = {
              text,
              lang: activeLang,
              engine: data.engine || "none",
              hints: mapped,
            };
            if (focusedEditable === el && getElementText(el) === text && mapped.length > 0) {
              updateCornerBadge(el);
            }
          }
        );
      } catch {
        // Ignore if extension context was invalidated after reload
      }
    }, 350);
  }

  // Zero-clutter corner pill: appears only while an editable field is actively focused
  // AND has local/deep hints to fix. After fixing, flashes a brief ✓ Fixed confirmation
  // and fades out automatically; hides immediately when you leave the field or scroll away.
  function showFixedConfirmation(el) {
    if (!isRuntimeAlive()) {
      removeBadge();
      return;
    }
    const rect = getVisibleEditableRect(el);
    if (!rect || !window.__lektorLocal) {
      removeBadge();
      return;
    }
    const text = getElementText(el);
    const remaining = filterProtectedHints(window.__lektorLocal.checkLocalText(text, "auto"));
    if (remaining.length > 0) {
      updateCornerBadge(el);
      return;
    }
    clearBadgeTimers();
    removeUnderlines();
    badgeShowingConfirmation = true;
    badgePillWidth = 76;
    if (!badgeHost) {
      badgeHost = document.createElement("div");
      badgeHost.id = "lektor-badge-host";
      badgeHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(badgeHost);
    }
    const { top, left } = computeBadgePosition(rect, badgePillWidth);
    const lightDone = isHudLightMode();
    const doneStyle = styleNode(`
      @keyframes lektorDoneIn {
        from { opacity: 0; transform: translateY(3px) scale(0.95); }
        to   { opacity: 1; transform: translateY(0) scale(1); }
      }
      .pill {
        position: fixed;
        top: ${top}px;
        left: ${left}px;
        display: inline-flex;
        align-items: center;
        gap: 5px;
        background: ${lightDone ? "rgba(247, 247, 245, 0.97)" : "rgba(20, 22, 26, 0.955)"};
        backdrop-filter: blur(14px);
        -webkit-backdrop-filter: blur(14px);
        color: ${lightDone ? "#047857" : "#34d399"};
        border: 1px solid ${lightDone ? "rgba(4, 120, 87, 0.34)" : "rgba(52, 211, 153, 0.36)"};
        border-radius: 8px;
        padding: 4px 10px 4px 8px;
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
        font-size: 11.5px;
        font-weight: 600;
        box-shadow: ${lightDone ? "0 4px 14px rgba(15, 23, 42, 0.14)" : "0 4px 14px rgba(0, 0, 0, 0.36)"};
        z-index: 2147483646;
        pointer-events: none;
        animation: lektorDoneIn 0.14s ease-out forwards;
        transition: opacity 0.22s ease, transform 0.22s ease;
      }
      .pill.fading {
        opacity: 0;
        transform: translateY(2px) scale(0.96);
      }
      .check {
        width: 13px;
        height: 13px;
        display: block;
        flex-shrink: 0;
      }
    `);
    const donePill = dom(
      "div",
      { class: "pill", role: "status", "aria-live": "polite" },
      svgEl(
        { class: "check", viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "2.1", "stroke-linecap": "round", "stroke-linejoin": "round" },
        [["path", { d: "M3.2 8.4l3.1 3.1 6.5-6.8" }]]
      ),
      dom("span", null, uiT("status.fixed"))
    );
    badgeHost.shadowRoot.replaceChildren(doneStyle, donePill);
    badgeFadeTimer = setTimeout(() => {
      const pill = badgeHost?.shadowRoot?.querySelector(".pill");
      if (pill) pill.classList.add("fading");
      badgeRemoveTimer = setTimeout(() => {
        removeBadge();
      }, 240);
    }, 1050);
  }

  function updateCornerBadge(el) {
    if (!isRuntimeAlive() || isCheckingPaused()) {
      removeBadge();
      return;
    }
    const rect = getVisibleEditableRect(el);
    if (!rect || !window.__lektorLocal) {
      removeBadge();
      return;
    }
    const text = getElementText(el);
    if (text.trim().length < 3) {
      removeBadge();
      return;
    }
    const baseHints = filterProtectedHints(window.__lektorLocal.checkLocalText(text, "auto"));
    const deepHints = filterProtectedHints(cachedDeepCheck.text === text ? cachedDeepCheck.hints : []);
    const hints = mergeDeepHints(baseHints, deepHints);
    const engineSuffix =
      cachedDeepCheck.text === text && cachedDeepCheck.engine && cachedDeepCheck.engine !== "none"
        ? ` + ${cachedDeepCheck.engine === "languagetool" ? "LanguageTool" : "Harper"}`
        : "";

    scheduleBrowserDeepCheck(el, text);

    // Zero-clutter rule: only display the corner pill when actionable hints exist
    if (hints.length === 0) {
      removeUnderlines();
      if (!badgeShowingConfirmation) {
        removeBadge();
      }
      return;
    }

    renderInlineUnderlines(el, hints);

    clearBadgeTimers();
    badgeShowingConfirmation = false;

    if (!badgeHost) {
      badgeHost = document.createElement("div");
      badgeHost.id = "lektor-badge-host";
      badgeHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(badgeHost);
    }

    badgePillWidth = 116;
    const { top, left } = computeBadgePosition(rect, badgePillWidth);
    const openBelow = top < 220;
    const alignLeft = left + badgePillWidth < 308;
    const maxPreviewItems = 6;
    const previewSlice = hints.slice(0, maxPreviewItems);
    const overflowCount = Math.max(0, hints.length - previewSlice.length);
    const previewChips = previewSlice.map((h, i) => {
      const orig = displayHintToken(h.original);
      const sugg = displayHintToken(h.suggestion);
      const kindCls = h.kind === "format" ? "format" : h.kind === "spelling" ? "spelling" : "";
      return dom(
        "button",
        { class: "pv-chip", "data-pv-idx": i, title: h.reason || "Click to apply this fix" },
        dom("span", { class: `pv-orig${kindCls ? ` ${kindCls}` : ""}` }, orig),
        dom("span", { class: "pv-arr" }, "→"),
        dom("span", { class: "pv-sugg" }, sugg || "✕")
      );
    });

    const lightBadge = isHudLightMode();
    const badgeStyle = styleNode(`
        * { box-sizing: border-box; }
        .badge-wrap {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          z-index: 2147483646;
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
        }
        .pill {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          background: ${lightBadge ? "rgba(247, 247, 245, 0.97)" : "rgba(20, 22, 26, 0.955)"};
          backdrop-filter: blur(14px);
          -webkit-backdrop-filter: blur(14px);
          color: ${lightBadge ? "#14161a" : "#f4f5f7"};
          --lk-nib-cut: ${lightBadge ? "#f7f7f5" : "#14161a"};
          border: 1px solid ${lightBadge ? "rgba(15, 23, 42, 0.16)" : "rgba(255,255,255,0.16)"};
          border-radius: 8px;
          padding: 3.5px 8px 3.5px 9px;
          font-size: 11.5px;
          font-weight: 600;
          box-shadow: ${lightBadge ? "0 4px 14px rgba(15, 23, 42, 0.14)" : "0 4px 14px rgba(0,0,0,0.38)"};
        }
        .fix {
          background: transparent;
          border: none;
          color: ${lightBadge ? "#047857" : "#34d399"};
          font-weight: 600;
          font-size: 11.5px;
          cursor: pointer;
          padding: 0;
          white-space: nowrap;
        }
        .ai {
          background: transparent;
          border: none;
          color: ${lightBadge ? "#14161a" : "#f8fafc"};
          --lk-nib-cut: ${lightBadge ? "#f7f7f5" : "#14161a"};
          display: inline-flex;
          align-items: center;
          justify-content: center;
          cursor: pointer;
          padding: 0;
        }
        .badge-icon {
          width: 18px;
          height: 18px;
          border-radius: 4px;
          display: block;
        }
        .preview {
          position: absolute;
          ${openBelow ? "top: calc(100% + 8px);" : "bottom: calc(100% + 8px);"}
          ${alignLeft ? "left: 0;" : "right: 0;"}
          width: 296px;
          max-width: calc(100vw - 24px);
          background: ${lightBadge ? "rgba(247, 247, 245, 0.98)" : "rgba(20, 22, 26, 0.96)"};
          backdrop-filter: blur(20px);
          -webkit-backdrop-filter: blur(20px);
          color: ${lightBadge ? "#14161a" : "#f4f5f7"};
          border: 1px solid ${lightBadge ? "rgba(15, 23, 42, 0.14)" : "rgba(255, 255, 255, 0.10)"};
          border-radius: 12px;
          padding: 10px 11px;
          box-shadow: ${lightBadge ? "0 16px 36px rgba(15, 23, 42, 0.16)" : "0 16px 40px rgba(0, 0, 0, 0.50), inset 0 1px 0 rgba(255, 255, 255, 0.06)"};
          opacity: 0;
          pointer-events: none;
          transform: translateY(${openBelow ? "-4px" : "4px"}) scale(0.98);
          transition: opacity 0.15s ease, transform 0.15s ease;
        }
        .preview::after {
          content: "";
          position: absolute;
          left: 0;
          right: 0;
          height: 12px;
          ${openBelow ? "top: -12px;" : "bottom: -12px;"}
        }
        .preview.open {
          opacity: 1;
          pointer-events: auto;
          transform: translateY(0) scale(1);
        }
        .pv-head {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 6px;
          font-size: 11px;
          font-weight: 600;
          color: ${lightBadge ? "#5c6370" : "#9ca3af"};
          margin-bottom: 8px;
        }
        .pv-head-left {
          display: inline-flex;
          align-items: center;
          gap: 5px;
        }
        .bolt { width: 11.5px; height: 11.5px; color: ${lightBadge ? "#b45309" : "#fbbf24"}; flex-shrink: 0; }
        .pv-list {
          display: flex;
          flex-wrap: wrap;
          gap: 5px;
          margin-bottom: 9px;
        }
        .pv-chip {
          display: inline-flex;
          align-items: center;
          gap: 4px;
          border: 1px solid ${lightBadge ? "rgba(15, 23, 42, 0.12)" : "rgba(255, 255, 255, 0.08)"};
          background: ${lightBadge ? "#ffffff" : "rgba(255, 255, 255, 0.045)"};
          color: ${lightBadge ? "#14161a" : "#f4f5f7"};
          border-radius: 7px;
          padding: 3px 8px;
          font-size: 11.5px;
          cursor: pointer;
          max-width: 100%;
          transition: background 0.12s ease, border-color 0.12s ease;
        }
        .pv-chip:hover {
          background: ${lightBadge ? "rgba(15, 23, 42, 0.06)" : "rgba(255, 255, 255, 0.10)"};
          border-color: ${lightBadge ? "rgba(15, 23, 42, 0.22)" : "rgba(255, 255, 255, 0.16)"};
        }
        .pv-orig { color: ${lightBadge ? "#b45309" : "#fbbf24"}; text-decoration: line-through; }
        .pv-orig.spelling { color: ${lightBadge ? "#b91c1c" : "#f87171"}; }
        .pv-orig.format { color: ${lightBadge ? "#0369a1" : "#38bdf8"}; }
        .pv-arr { color: ${lightBadge ? "#5c6370" : "#9ca3af"}; }
        .pv-sugg { color: ${lightBadge ? "#047857" : "#34d399"}; font-weight: 600; }
        .pv-more {
          font-size: 11px;
          color: ${lightBadge ? "#5c6370" : "#9ca3af"};
          align-self: center;
          padding: 0 3px;
        }
        .pv-actions {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 7px;
        }
        .pv-btn {
          border: 1px solid transparent;
          border-radius: 8px;
          height: 28px;
          padding: 0 11px;
          font-size: 11.5px;
          font-weight: 580;
          cursor: pointer;
          white-space: nowrap;
          flex-shrink: 0;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 5px;
          transition: background 0.14s ease, border-color 0.14s ease;
        }
        .pv-btn-primary {
          background: ${lightBadge ? "#ffffff" : "rgba(255, 255, 255, 0.13)"};
          border-color: ${lightBadge ? "rgba(15, 23, 42, 0.16)" : "rgba(255, 255, 255, 0.18)"};
          color: ${lightBadge ? "#14161a" : "#f4f5f7"};
          font-weight: 600;
        }
        .pv-btn-primary:hover { background: ${lightBadge ? "rgba(15, 23, 42, 0.06)" : "rgba(255, 255, 255, 0.18)"}; }
        .pv-btn-secondary {
          background: ${lightBadge ? "rgba(15, 23, 42, 0.04)" : "rgba(255, 255, 255, 0.08)"};
          border-color: ${lightBadge ? "rgba(15, 23, 42, 0.12)" : "rgba(255, 255, 255, 0.12)"};
          color: ${lightBadge ? "#14161a" : "#f4f5f7"};
        }
        .pv-btn-secondary:hover {
          background: ${lightBadge ? "rgba(15, 23, 42, 0.08)" : "rgba(255, 255, 255, 0.14)"};
          border-color: ${lightBadge ? "rgba(15, 23, 42, 0.2)" : "rgba(255, 255, 255, 0.18)"};
        }
    `);

    const instantSummary = hints.length === 1
      ? uiT("badge.instantOne")
      : uiT("badge.instantMany", { count: hints.length });
    const badgeWrapEl = dom(
      "div",
      { class: "badge-wrap", id: "lektor-badge-wrap" },
      dom(
        "div",
        { class: "preview", id: "lektor-badge-preview", role: "dialog", "aria-label": "Lektor fix preview" },
        dom(
          "div",
          { class: "pv-head" },
          dom(
            "span",
            { class: "pv-head-left" },
            boltSvg(null, "bolt"),
            dom("span", null, `${instantSummary} · Local${engineSuffix}`)
          )
        ),
        dom(
          "div",
          { class: "pv-list" },
          previewChips,
          overflowCount > 0 ? dom("span", { class: "pv-more" }, uiT("badge.more", { count: overflowCount })) : null
        ),
        dom(
          "div",
          { class: "pv-actions" },
          dom("button", { class: "pv-btn pv-btn-primary", id: "lektor-pv-fix-all" }, uiT("btn.fixAll", { count: hints.length })),
          dom("button", { class: "pv-btn pv-btn-secondary", id: "lektor-pv-open" }, uiT("btn.openLektor"))
        )
      ),
      dom(
        "div",
        { class: "pill" },
        dom("button", { class: "fix", id: "lektor-fix-local" }, uiT("badge.fix", { count: hints.length })),
        dom(
          "button",
          { class: "ai", id: "lektor-ai-btn", title: "Open Lektor (Option+Shift+L)" },
          brandMarkSvg("badge-icon")
        )
      )
    );
    badgeHost.shadowRoot.replaceChildren(badgeStyle, badgeWrapEl);

    badgeHost.shadowRoot.querySelectorAll("button").forEach((b) => {
      b.addEventListener("mousedown", (e) => e.preventDefault());
    });

    const wrap = badgeHost.shadowRoot.getElementById("lektor-badge-wrap");
    const preview = badgeHost.shadowRoot.getElementById("lektor-badge-preview");

    const scheduleOpenPreview = () => {
      if (badgeHoverCloseTimer) {
        clearTimeout(badgeHoverCloseTimer);
        badgeHoverCloseTimer = null;
      }
      if (popoverHost || !preview || preview.classList.contains("open")) return;
      if (badgeHoverOpenTimer) clearTimeout(badgeHoverOpenTimer);
      badgeHoverOpenTimer = setTimeout(() => {
        badgeHoverOpenTimer = null;
        if (!popoverHost) preview.classList.add("open");
      }, 170);
    };

    const scheduleClosePreview = () => {
      if (badgeHoverOpenTimer) {
        clearTimeout(badgeHoverOpenTimer);
        badgeHoverOpenTimer = null;
      }
      if (!preview) return;
      if (badgeHoverCloseTimer) clearTimeout(badgeHoverCloseTimer);
      badgeHoverCloseTimer = setTimeout(() => {
        badgeHoverCloseTimer = null;
        preview.classList.remove("open");
      }, 180);
    };

    wrap?.addEventListener("mouseenter", scheduleOpenPreview);
    wrap?.addEventListener("mouseleave", scheduleClosePreview);

    const applyAllCornerFixes = () => {
      const currentText = getElementText(el);
      const latestBase = filterProtectedHints(window.__lektorLocal.checkLocalText(currentText, "auto"));
      const latestDeep = cachedDeepCheck.text === currentText ? filterProtectedHints(cachedDeepCheck.hints) : [];
      const latestHints = mergeDeepHints(latestBase, latestDeep);
      applyHintsInPlace(el, latestHints);
      cachedDeepCheck = { text: "", engine: "none", hints: [] };
      removeWordFixCard();
      showFixedConfirmation(el);
    };

    badgeHost.shadowRoot.getElementById("lektor-fix-local")?.addEventListener("click", applyAllCornerFixes);
    badgeHost.shadowRoot.getElementById("lektor-pv-fix-all")?.addEventListener("click", applyAllCornerFixes);

    badgeHost.shadowRoot.querySelectorAll("[data-pv-idx]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const idx = Number(btn.getAttribute("data-pv-idx"));
        const hint = previewSlice[idx];
        if (!hint) return;
        applyHintsInPlace(el, [hint]);
        cachedDeepCheck = { text: "", engine: "none", hints: [] };
        removeWordFixCard();
        const nextBase = filterProtectedHints(window.__lektorLocal.checkLocalText(getElementText(el), "auto"));
        if (nextBase.length === 0) {
          showFixedConfirmation(el);
        } else {
          updateCornerBadge(el);
        }
      });
    });

    const openFullHud = () => {
      preview?.classList.remove("open");
      triggerAIRewrite(null);
    };

    badgeHost.shadowRoot.getElementById("lektor-ai-btn")?.addEventListener("click", openFullHud);
    badgeHost.shadowRoot.getElementById("lektor-pv-open")?.addEventListener("click", openFullHud);
  }

  function runAIRewriteForActiveTarget(mode, language = null, formality = null) {
    const target = activeTarget;
    if (!target) return;
    uiPillar = pillarForMode(mode);
    if (uiPillar === "rewrite") uiRewriteStyle = mode;

    if (target.text.length > 8000) {
      renderPopover(target.rect, {
        error: `Selection is ${target.text.length} chars (limit: 8,000). Select a shorter paragraph for fast, accurate AI polish.`,
      });
      return;
    }
    lastAIParams = { mode, language, formality };
    const reqId = ++aiRequestSeq;
    renderPopover(target.rect, {
      loading: true,
      meta: mode === "translate" ? uiT("status.translating") : uiT("status.polishing"),
    });

    if (!isRuntimeAlive()) {
      renderPopover(target.rect, {
        error: "Lektor extension was reloaded — refresh this tab to reconnect.",
      });
      return;
    }
    try {
      const ov = sessionTabOverride[uiPillar];
      chrome.runtime.sendMessage(
        {
          type: "LEKTOR_REWRITE",
          text: target.text,
          mode,
          language,
          formality,
          explain: uiExplain,
          instruction: uiPillar === "rewrite" ? uiCustomInstruction : "",
          engineOverride: ov ? { route: ov.route, model: ov.model || "" } : null,
        },
        (resp) => {
          if (reqId !== aiRequestSeq || !popoverHost) return;
          if (chrome.runtime.lastError || !resp || !resp.ok) {
            renderPopover(target.rect, {
              error:
                resp?.error ||
                chrome.runtime.lastError?.message ||
                "Could not reach AI backend. Check Lektor extension Settings.",
            });
            return;
          }
          const data = resp.data;
          const isFallback = Boolean(data.fallback_from);
          const shortModel = (() => {
            const base = String(data.model || "").trim().split("/").pop() || "";
            return base
              .replace(/(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$/gi, "")
              .trim();
          })();
          const provKey = String(data.provider || "").trim().toLowerCase();
          const prettyNames = {
            deepl: "DeepL API",
            ollama: "Local",
            gemini: "Gemini",
            claude: "Claude",
            openai: "OpenAI",
            mistral: "Mistral",
            custom: "Custom",
          };
          const baseProvider =
            provKey === "deepl"
              ? "DeepL API"
              : provKey === "self-hosted" || provKey === "self_hosted" || provKey === "homelab" || provKey.startsWith("self-hosted:")
                ? (shortModel ? `Self-Hosted (${shortModel})` : "Self-Hosted")
                : prettyNames[provKey]
                  ? (shortModel ? `${prettyNames[provKey]} (${shortModel})` : prettyNames[provKey])
                  : (shortModel ? `${data.provider} (${shortModel})` : data.provider);
          const providerTag = isFallback
            ? `${baseProvider} (fallback)`
            : baseProvider;
          const latText = data.latency_ms >= 1000
            ? `${(data.latency_ms / 1000).toFixed(1)} s`
            : `${data.latency_ms} ms`;
          const isTranslation = mode === "translate" || data.mode === "translate";
          uiViewMode = isTranslation ? "clean" : "diff";
          renderPopover(target.rect, {
            meta: `${providerTag} · ${latText}`,
            isFallback,
            isTranslation,
            changed: data.changed,
            diffs: data.diffs,
            explanations: Array.isArray(data.explanations) ? data.explanations : [],
            rewrittenText: data.rewritten_text,
            canReplace: target.kind === "input" || target.kind === "contenteditable",
          });
        }
      );
    } catch {
      removePopover();
      removeBadge();
    }
  }

  function displayHintToken(s) {
    if (!s) return "";
    if (!s.trim()) {
      if (s.includes("\n")) return "↵";
      if (s.includes("\t")) return "↹";
      return s.length >= 2 ? "␣␣" : "␣";
    }
    return s;
  }

  function buildLocalFixPanel(hints, engineName) {
    const isFixOffline = String(tabEngines.fix || "").toLowerCase().startsWith("offline");
    const label = engineName
      ? uiT("local.hintsEngine", { engine: engineName })
      : uiT("local.hints");
    const cleanLabel = engineName
      ? uiT("local.cleanEngine", { engine: engineName })
      : uiT("local.clean");
    const bolt = boltSvg("width:12px;height:12px;color:#fbbf24;flex-shrink:0", null);
    const aiBtn = isFixOffline
      ? null
      : dom(
          "button",
          { class: "btn btn-primary", id: "lektor-run-ai-fix" },
          svgEl(
            { viewBox: "0 0 16 16", fill: "none", stroke: "currentColor", "stroke-width": "1.5", "stroke-linecap": "round", "stroke-linejoin": "round" },
            [["path", { d: "M8 2l1.4 3.6L13 7l-3.6 1.4L8 12l-1.4-3.6L3 7l3.6-1.4L8 2z" }]]
          ),
          dom("span", null, uiT("btn.aiFix"))
        );
    if (!hints || !hints.length) {
      return dom(
        "div",
        { class: "local-panel" },
        dom(
          "div",
          { class: "local-clean" },
          dom("span", { class: "local-head-left" }, bolt, dom("span", null, cleanLabel)),
          aiBtn
        )
      );
    }
    const chips = hints.map((h, i) => {
      const orig = displayHintToken(h.original);
      const sugg = displayHintToken(h.suggestion);
      const kindCls = h.kind === "format" ? "format" : h.kind === "spelling" ? "spelling" : "";
      return dom(
        "button",
        { class: "hint-chip", "data-hint-idx": i, title: h.reason || "" },
        dom("span", { class: `hint-orig${kindCls ? ` ${kindCls}` : ""}` }, orig),
        dom("span", null, "→"),
        dom("span", { class: "hint-sugg" }, sugg || "✕")
      );
    });
    return dom(
      "div",
      { class: "local-panel" },
      dom(
        "div",
        { class: "local-head" },
        dom("span", { class: "local-head-left" }, bolt, dom("span", null, label)),
        dom(
          "div",
          { class: "action-left" },
          dom(
            "button",
            { class: `btn ${isFixOffline ? "btn-primary" : "btn-secondary"}`, id: "lektor-popover-fix-all" },
            uiT("btn.fixAll", { count: hints.length })
          ),
          aiBtn
        )
      ),
      dom("div", { class: "hints-wrap" }, chips)
    );
  }

  function openLocalFixInPopover() {
    const target = activeTarget;
    if (!target) return;
    aiRequestSeq += 1;
    uiPillar = "fix";
    const text = target.text || "";
    const activeLang = uiTranslateLang || "auto";
    const baseHints = filterProtectedHints(
      window.__lektorLocal ? window.__lektorLocal.checkLocalText(text, activeLang) : []
    );
    const cachedDeep = filterProtectedHints(
      cachedDeepCheck.text === text && cachedDeepCheck.lang === activeLang ? cachedDeepCheck.hints : []
    );
    const merged = mergeDeepHints(baseHints, cachedDeep);
    const cachedEngine =
      cachedDeepCheck.text === text &&
      cachedDeepCheck.lang === activeLang &&
      cachedDeepCheck.engine &&
      cachedDeepCheck.engine !== "none"
        ? cachedDeepCheck.engine === "languagetool" ? "LanguageTool" : "Harper"
        : "";

    renderPopover(target.rect, {
      meta: cachedEngine ? `Local + ${cachedEngine}` : "Local",
      localHints: merged,
      localEngine: cachedEngine,
    });

    // Asynchronously enrich with Gateway /v1/check (Harper / LanguageTool) if not cached yet
    if (
      text.trim().length >= 8 &&
      text.length <= 8000 &&
      (cachedDeepCheck.text !== text || cachedDeepCheck.lang !== activeLang)
    ) {
      try {
        chrome.runtime.sendMessage(
          { type: "LEKTOR_DEEP_CHECK", text, language: activeLang },
          (resp) => {
            if (chrome.runtime.lastError || !resp || !resp.ok || !resp.data) return;
            const data = resp.data;
            const mapped = (data.hints || [])
              .filter((h) => h.is_auto_fixable && typeof h.utf16_offset === "number" && h.utf16_length > 0)
              .map((h) => ({
                start: h.utf16_offset,
                end: h.utf16_offset + h.utf16_length,
                original: h.original,
                suggestion: h.suggestion,
                kind: h.kind === "formatting" || h.rule === "Spaces" ? "format" : (h.kind || "grammar"),
                reason: h.message || "",
              }));
            cachedDeepCheck = { text, lang: activeLang, engine: data.engine || "none", hints: mapped };
            if (popoverHost && uiPillar === "fix" && activeTarget?.text === text && data.engine !== "none") {
              const engLabel = data.engine === "languagetool" ? "LanguageTool" : "Harper";
              const nextMerged = mergeDeepHints(baseHints, mapped);
              renderPopover(target.rect, {
                meta: `Local + ${engLabel}`,
                localHints: nextMerged,
                localEngine: engLabel,
              });
            }
          }
        );
      } catch {
        // Ignore invalidated extension context
      }
    }
  }

  function triggerAIRewrite(mode) {
    removeSelectionButton();
    const target = captureSelection();
    if (!target) return;

    activeTarget = target;
    if (!mode) {
      // Matches Lektor.app: default to local-first Fix (0 ms + Harper, 0 AI tokens!)
      openLocalFixInPopover();
      return;
    }
    runAIRewriteForActiveTarget(mode);
  }

  document.addEventListener(
    "focusin",
    (e) => {
      if (focusOutTimer) {
        clearTimeout(focusOutTimer);
        focusOutTimer = null;
      }
      const root = resolveEditableRoot(e.target);
      if (root) {
        if (focusedEditable && focusedEditable !== root) {
          removeBadge();
        }
        focusedEditable = root;
        updateCornerBadge(focusedEditable);
      } else if (!popoverHost) {
        focusedEditable = null;
        removeBadge();
      }
    },
    true
  );

  document.addEventListener(
    "focusout",
    () => {
      if (focusOutTimer) clearTimeout(focusOutTimer);
      focusOutTimer = setTimeout(() => {
        focusOutTimer = null;
        if (popoverHost) return;
        const nextRoot = resolveEditableRoot(document.activeElement);
        if (!nextRoot || nextRoot !== focusedEditable) {
          if (deepCheckTimer) {
            clearTimeout(deepCheckTimer);
            deepCheckTimer = null;
          }
          focusedEditable = nextRoot || null;
          if (focusedEditable) {
            updateCornerBadge(focusedEditable);
          } else {
            removeBadge();
          }
        }
      }, 80);
    },
    true
  );

  document.addEventListener(
    "input",
    (e) => {
      const root = resolveEditableRoot(e.target);
      if (root) {
        if (e.isTrusted && badgeShowingConfirmation) {
          removeBadge();
        }
        focusedEditable = root;
        updateCornerBadge(focusedEditable);
      }
    },
    true
  );

  // Click-away auto-hide matching Lektor.app: closes popover when clicking outside it,
  // and immediately hides the corner badge when clicking outside the active text box.
  document.addEventListener(
    "mousedown",
    (e) => {
      const path = typeof e.composedPath === "function" ? e.composedPath() : [];
      const clickedPopover = popoverHost && path.includes(popoverHost);
      const clickedBadge = badgeHost && path.includes(badgeHost);
      const clickedWordFix = wordFixHost && path.includes(wordFixHost);
      const clickedSelBtn = selectionBtnHost && path.includes(selectionBtnHost);

      if (selectionBtnHost && !clickedSelBtn) {
        removeSelectionButton();
      }
      if (popoverHost && !clickedPopover && !clickedBadge) {
        removePopover();
      }
      if (wordFixHost && !clickedWordFix) {
        removeWordFixCard();
      }
      if (
        badgeHost &&
        !clickedBadge &&
        !clickedPopover &&
        !clickedWordFix &&
        (!focusedEditable || !path.includes(focusedEditable))
      ) {
        removeBadge();
      }
    },
    true
  );

  document.addEventListener(
    "mouseup",
    (e) => {
      const path = typeof e.composedPath === "function" ? e.composedPath() : [];
      if (
        (popoverHost && path.includes(popoverHost)) ||
        (badgeHost && path.includes(badgeHost)) ||
        (selectionBtnHost && path.includes(selectionBtnHost))
      ) {
        return;
      }
      scheduleSelectionButtonCheck();
    },
    true
  );

  document.addEventListener(
    "keyup",
    (e) => {
      if (e.key === "Shift" || e.shiftKey || e.key === "a" || e.key === "A") {
        scheduleSelectionButtonCheck();
      } else if (selectionBtnHost) {
        removeSelectionButton();
      }
    },
    true
  );

  document.addEventListener(
    "mousemove",
    (e) => {
      if (!inlineUnderlinesEnabled || !renderedUnderlineItems.length || popoverHost) return;
      if (wordFixPointerInside) return;
      if (mouseMoveRaf) return;
      const cx = e.clientX;
      const cy = e.clientY;
      mouseMoveRaf = window.requestAnimationFrame(() => {
        mouseMoveRaf = 0;
        if (wordFixPointerInside || !renderedUnderlineItems.length || popoverHost) return;
        let hitIdx = -1;
        for (let i = 0; i < renderedUnderlineItems.length; i++) {
          const u = renderedUnderlineItems[i];
          if (cx >= u.left - 3 && cx <= u.left + u.width + 3 && cy >= u.boxTop - 2 && cy <= u.bottom + 6) {
            hitIdx = i;
            break;
          }
        }
        if (hitIdx !== -1) {
          if (wordHoverCloseTimer) {
            clearTimeout(wordHoverCloseTimer);
            wordHoverCloseTimer = null;
          }
          if (hitIdx !== hoveredUnderlineIdx) {
            if (wordHoverOpenTimer) clearTimeout(wordHoverOpenTimer);
            wordHoverOpenTimer = setTimeout(() => showWordFixCard(hitIdx), 115);
          }
        } else if (hoveredUnderlineIdx !== -1 || wordHoverOpenTimer) {
          if (wordHoverOpenTimer) {
            clearTimeout(wordHoverOpenTimer);
            wordHoverOpenTimer = null;
          }
          if (hoveredUnderlineIdx !== -1 && !wordHoverCloseTimer) {
            wordHoverCloseTimer = setTimeout(() => {
              if (!wordFixPointerInside) removeWordFixCard();
            }, 190);
          }
        }
      });
    },
    true
  );

  window.addEventListener(
    "scroll",
    () => {
      removeWordFixCard();
      removeSelectionButton();
      if (badgeHost) repositionBadge(focusedEditable);
    },
    true
  );

  window.addEventListener("resize", () => {
    removeSelectionButton();
    if (badgeHost) repositionBadge(focusedEditable);
  });

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      removeBadge();
      removeSelectionButton();
    }
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      if (selectionBtnHost) removeSelectionButton();
      if (popoverHost) {
        e.preventDefault();
        e.stopPropagation();
        if (engineMenuOpen) {
          engineMenuOpen = false;
          const menuEl = popoverHost.shadowRoot?.getElementById("lektor-engine-menu");
          if (menuEl) menuEl.classList.add("hidden");
          return;
        }
        removePopover();
        return;
      }
    }
    // Reliable in-page fallback for Alt+Shift+L (even if Chrome didn't bind chrome.commands)
    if (e.altKey && e.shiftKey && (e.code === "KeyL" || e.key.toLowerCase() === "l")) {
      const sel = captureSelection();
      if (sel) {
        e.preventDefault();
        e.stopPropagation();
        triggerAIRewrite(null);
      }
    }
  }, true);

  if (isRuntimeAlive()) {
    chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
      if (sender?.id !== chrome.runtime.id) return;
      if (msg.type === "LEKTOR_PING_HOST") {
        sendResponse({ host: currentPageHost || "" });
        return;
      }
      if (msg.type === "LEKTOR_TRIGGER_SELECTION") {
        triggerAIRewrite(msg.mode);
      } else if (msg.type === "LEKTOR_SETTINGS_UPDATED") {
        if (typeof msg.inlineUnderlines === "boolean") {
          inlineUnderlinesEnabled = msg.inlineUnderlines;
        }
        if (typeof msg.selectionQuickButton === "boolean") {
          selectionQuickButtonEnabled = msg.selectionQuickButton;
          if (!selectionQuickButtonEnabled) removeSelectionButton();
        }
        if (typeof msg.pausedAll === "boolean") {
          isPausedAll = msg.pausedAll;
        }
        if (Array.isArray(msg.pausedSites)) {
          isPausedSite = Boolean(currentPageHost && msg.pausedSites.includes(currentPageHost));
        }
        if (Array.isArray(msg.languagePair) && msg.languagePair.length === 2) {
          uiLanguagePair = [String(msg.languagePair[0] || "en"), String(msg.languagePair[1] || "de")];
          if (uiTranslateLang !== "auto" && !uiLanguagePair.includes(uiTranslateLang)) {
            uiTranslateLang = "auto";
          }
        }
        if (typeof msg.uiLanguage === "string") {
          uiLangPref = msg.uiLanguage;
        }
        if (typeof msg.themeMode === "string") {
          uiThemePref = msg.themeMode;
        }
        if (isCheckingPaused()) {
          removeBadge();
          removeSelectionButton();
        } else if (!inlineUnderlinesEnabled) {
          removeUnderlines();
        } else if (focusedEditable) {
          updateCornerBadge(focusedEditable);
        }
      }
    });
    chrome.storage?.onChanged?.addListener((changes, area) => {
      if (area !== "local") return;
      if (changes.pausedAll) {
        isPausedAll = Boolean(changes.pausedAll.newValue);
      }
      if (changes.pausedSites) {
        const list = Array.isArray(changes.pausedSites.newValue) ? changes.pausedSites.newValue : [];
        isPausedSite = Boolean(currentPageHost && list.includes(currentPageHost));
      }
      if (changes.inlineUnderlines) {
        inlineUnderlinesEnabled = changes.inlineUnderlines.newValue !== false;
      }
      if (changes.selectionQuickButton) {
        selectionQuickButtonEnabled = changes.selectionQuickButton.newValue !== false;
        if (!selectionQuickButtonEnabled) removeSelectionButton();
      }
      if (changes.protectedTerms) {
        const nextTerms = changes.protectedTerms.newValue;
        protectedTermsSet = new Set(
          Array.isArray(nextTerms) ? nextTerms.map((t) => String(t).toLowerCase()) : []
        );
      }
      if (changes.uiLanguage) {
        uiLangPref = String(changes.uiLanguage.newValue || "auto");
      }
      if (changes.themeMode) {
        uiThemePref = String(changes.themeMode.newValue || "auto");
      }
      if (changes.primaryLanguage || changes.secondaryLanguage) {
        const p1 = changes.primaryLanguage ? String(changes.primaryLanguage.newValue || "en") : uiLanguagePair[0];
        const p2 = changes.secondaryLanguage ? String(changes.secondaryLanguage.newValue || "de") : uiLanguagePair[1];
        uiLanguagePair = p1 === p2 ? [p1, p1 === "de" ? "en" : "de"] : [p1, p2];
        if (uiTranslateLang !== "auto" && !uiLanguagePair.includes(uiTranslateLang)) {
          uiTranslateLang = "auto";
        }
      }
      if (
        changes.connectionMode ||
        changes.directPreset ||
        changes.directModel ||
        changes.provider ||
        changes.gatewayUrl ||
        changes.gatewayProviders ||
        changes.fixRoute ||
        changes.rewriteRoute ||
        changes.translateRoute ||
        changes.routeModels ||
        changes.providerKeys ||
        changes.deeplApiKey
      ) {
        loadSiteContext();
      }
      if (
        changes.pausedAll ||
        changes.pausedSites ||
        changes.inlineUnderlines ||
        changes.protectedTerms ||
        changes.themeMode ||
        changes.uiLanguage
      ) {
        if (isCheckingPaused()) {
          removeBadge();
          removeSelectionButton();
        } else if (!inlineUnderlinesEnabled) {
          removeUnderlines();
        } else if (focusedEditable) {
          updateCornerBadge(focusedEditable);
        }
      }
    });
  }
})();
