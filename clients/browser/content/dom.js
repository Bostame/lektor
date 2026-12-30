/**
 * Pure DOM/SVG builders, HUD i18n dictionary, and hint display helpers for Lektor content scripts.
 * Loaded as an ordered MV3 classic content script before `content/index.js`.
 */
(() => {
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

  function displayHintToken(s) {
    if (!s) return "";
    if (!s.trim()) {
      if (s.includes("\n")) return "↵";
      if (s.includes("\t")) return "↹";
      return s.length >= 2 ? "␣␣" : "␣";
    }
    return s;
  }

  function mergeDeepHints(baseHints, deepHints) {
    if (window.__lektorLocal && typeof window.__lektorLocal.mergeDeepHints === "function") {
      return window.__lektorLocal.mergeDeepHints(baseHints, deepHints);
    }
    return baseHints;
  }

  if (typeof globalThis !== "undefined") {
    globalThis.__lektorContent = Object.assign(globalThis.__lektorContent || {}, {
      SVG_NS,
      dom,
      styleNode,
      svgEl,
      boltSvg,
      brandMarkSvg,
      HUD_I18N,
      buildDiffFragment,
      displayHintToken,
      mergeDeepHints,
    });
  }
})();
