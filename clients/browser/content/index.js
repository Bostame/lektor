/**
 * Lektor Content Script — Local-First 0ms Corner Pill + Shadow-DOM Diff Popover
 *
 * - Runs 0ms local grammar/formatting checks on focused text fields (zero AI calls).
 * - Shows a minimalistic corner badge ("Lektor · N") when local fixes exist.
 * - Supports reliable in-place text replacement for native inputs, React/Vue
 *   controlled textareas, and contenteditable editors (Gmail, GitHub, Slack, Notion).
 *
 * Loaded last after `local_checker.js` and `content/{layout,dom,editable,popover_styles}.js`.
 */

(() => {
  if (window.__lektorContentLoaded) return;
  window.__lektorContentLoaded = true;

  const {
    pillarForMode,
    computePopoverPosition,
    computeBadgePosition,
    dom,
    styleNode,
    svgEl,
    boltSvg,
    brandMarkSvg,
    HUD_I18N,
    buildDiffFragment,
    displayHintToken,
    mergeDeepHints,
    isEditableElement,
    getVisibleEditableRect,
    resolveEditableRoot,
    getElementText,
    applyReplacement,
    applyHintsInPlace,
    captureSelection,
    collectContentEditableRects,
    collectTextareaRects,
    buildPopoverCss,
  } = globalThis.__lektorContent || {};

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

  let siteContextPromise = null;
  let siteContextLoaded = false;

  function loadSiteContext() {
    if (!isRuntimeAlive()) return Promise.resolve(false);
    return new Promise((resolve) => {
      try {
        chrome.runtime.sendMessage({ type: "LEKTOR_GET_SITE_CONTEXT" }, (resp) => {
          if (chrome.runtime.lastError || !resp || !resp.ok) {
            siteContextPromise = null;
            resolve(false);
            return;
          }
          siteContextLoaded = true;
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
          if (!selectionQuickButtonEnabled) {
            removeSelectionButton();
          }
          if (focusedEditable && focusedEditable.isConnected) {
            updateCornerBadge(focusedEditable);
          }
          resolve(true);
        });
      } catch {
        siteContextPromise = null;
        resolve(false);
      }
    });
  }

  function ensureSiteContextLoaded() {
    if (siteContextLoaded) return Promise.resolve(true);
    if (!siteContextPromise) {
      siteContextPromise = loadSiteContext();
    }
    return siteContextPromise;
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
    if (inputBadgeTimer) {
      clearTimeout(inputBadgeTimer);
      inputBadgeTimer = null;
    }
    if (scrollResizeRaf) {
      window.cancelAnimationFrame(scrollResizeRaf);
      scrollResizeRaf = 0;
    }
    stopLayoutShiftWatcher();
    badgeShowingConfirmation = false;
    removeUnderlines();
    if (badgeHost) {
      badgeHost.remove();
      badgeHost = null;
    }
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

  let layoutResizeObserver = null;
  let layoutIntersectionObserver = null;
  let lastTrackedRect = null;
  let inputBadgeTimer = null;
  let scrollResizeRaf = 0;

  function stopLayoutShiftWatcher() {
    if (layoutResizeObserver) {
      layoutResizeObserver.disconnect();
      layoutResizeObserver = null;
    }
    if (layoutIntersectionObserver) {
      layoutIntersectionObserver.disconnect();
      layoutIntersectionObserver = null;
    }
    lastTrackedRect = null;
  }

  function syncLayoutIfMoved() {
    if (!badgeHost || !focusedEditable) {
      stopLayoutShiftWatcher();
      return;
    }
    if (!isRuntimeAlive() || !focusedEditable.isConnected) {
      removeBadge();
      return;
    }
    const rect = getVisibleEditableRect(focusedEditable);
    if (!rect) {
      removeBadge();
      return;
    }
    if (
      !lastTrackedRect ||
      Math.abs(rect.left - lastTrackedRect.left) > 1 ||
      Math.abs(rect.top - lastTrackedRect.top) > 1 ||
      Math.abs(rect.width - lastTrackedRect.width) > 1 ||
      Math.abs(rect.height - lastTrackedRect.height) > 1
    ) {
      lastTrackedRect = { left: rect.left, top: rect.top, width: rect.width, height: rect.height };
      removeWordFixCard();
      repositionBadge(focusedEditable);
    }
  }

  function startLayoutShiftWatcher(el) {
    stopLayoutShiftWatcher();
    const rect = getVisibleEditableRect(el);
    lastTrackedRect = rect
      ? { left: rect.left, top: rect.top, width: rect.width, height: rect.height }
      : null;
    if (typeof ResizeObserver !== "undefined") {
      layoutResizeObserver = new ResizeObserver(() => {
        if (!scrollResizeRaf) {
          scrollResizeRaf = window.requestAnimationFrame(() => {
            scrollResizeRaf = 0;
            syncLayoutIfMoved();
          });
        }
      });
      try {
        layoutResizeObserver.observe(el);
        if (el.parentElement) layoutResizeObserver.observe(el.parentElement);
      } catch {
        // Ignore observer errors on detached nodes
      }
    }
    if (typeof IntersectionObserver !== "undefined") {
      layoutIntersectionObserver = new IntersectionObserver(() => {
        syncLayoutIfMoved();
      });
      try {
        layoutIntersectionObserver.observe(el);
      } catch {
        // Ignore observer errors
      }
    }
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
    lastTrackedRect = { left: rect.left, top: rect.top, width: rect.width, height: rect.height };
    const anchor = badgeHost.shadowRoot?.querySelector(".badge-wrap, .pill");
    if (!anchor) return;
    const pos = computeBadgePosition(rect, badgePillWidth);
    anchor.style.top = `${pos.top}px`;
    anchor.style.left = `${pos.left}px`;
    if (inlineUnderlinesEnabled && lastRenderedHints.length) {
      renderInlineUnderlines(el, lastRenderedHints);
    }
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

    const popStyle = styleNode(
      buildPopoverCss({ isLight: isHudLightMode(), top, left, cardWidth, wasOpen })
    );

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
        const refreshed = captureSelection(focusedEditable);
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
    startLayoutShiftWatcher(el);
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
    startLayoutShiftWatcher(el);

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

  async function triggerAIRewrite(mode) {
    removeSelectionButton();
    const target = captureSelection(focusedEditable);
    if (!target) return;

    if (!siteContextLoaded) {
      await Promise.race([
        ensureSiteContextLoaded(),
        new Promise((r) => setTimeout(r, 150)),
      ]);
    }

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
        ensureSiteContextLoaded();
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
        ensureSiteContextLoaded();
        if (e.isTrusted && badgeShowingConfirmation) {
          removeBadge();
        }
        focusedEditable = root;
        if (inputBadgeTimer) clearTimeout(inputBadgeTimer);
        inputBadgeTimer = setTimeout(() => {
          inputBadgeTimer = null;
          if (focusedEditable === root && root.isConnected) {
            updateCornerBadge(root);
          }
        }, 90);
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
      ensureSiteContextLoaded();
      scheduleSelectionButtonCheck();
    },
    true
  );

  document.addEventListener(
    "keyup",
    (e) => {
      if (e.key === "Shift" || e.shiftKey || e.key === "a" || e.key === "A") {
        ensureSiteContextLoaded();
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

  function scheduleBadgeReposition() {
    if (!badgeHost || !focusedEditable || scrollResizeRaf) return;
    scrollResizeRaf = window.requestAnimationFrame(() => {
      scrollResizeRaf = 0;
      if (badgeHost && focusedEditable) {
        repositionBadge(focusedEditable);
      }
    });
  }

  window.addEventListener(
    "scroll",
    (e) => {
      const target = e.target;
      const affectsFocused =
        target === document ||
        target === window ||
        (focusedEditable &&
          target instanceof Element &&
          (target === focusedEditable || target.contains(focusedEditable)));
      if (selectionBtnHost) removeSelectionButton();
      if (!affectsFocused) return;
      if (wordFixHost) removeWordFixCard();
      scheduleBadgeReposition();
    },
    { passive: true, capture: true }
  );

  window.addEventListener(
    "resize",
    () => {
      if (selectionBtnHost) removeSelectionButton();
      scheduleBadgeReposition();
    },
    { passive: true }
  );

  // Catch SPA layout shifts (e.g. closing a sibling Gmail compose window or collapsing a sidebar)
  // that move the active editor without firing window scroll/resize events.
  document.addEventListener(
    "click",
    () => {
      if (!badgeHost || !focusedEditable) return;
      requestAnimationFrame(syncLayoutIfMoved);
      setTimeout(syncLayoutIfMoved, 120);
    },
    true
  );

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
      const sel = captureSelection(focusedEditable);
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
