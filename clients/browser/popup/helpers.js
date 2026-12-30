/**
 * Pure popup constants, SVG/DOM helpers, URL origin helpers, and credential fingerprinting.
 */

import { DIRECT_PRESETS } from "../shared/defaults.js";

export const SVG_NS = "http://www.w3.org/2000/svg";

export const PRESET_DEFAULTS = DIRECT_PRESETS;

export const ROUTE_META = {
  gateway: { label: "Self-Hosted Gateway", placeholder: "Bearer API Key…", needsKey: true, needsUrl: true, defaultUrl: "http://127.0.0.1:8090" },
  deepl: { label: "DeepL API (Free :fx or Pro)", placeholder: "Paste DeepL auth key…", needsKey: true, needsUrl: false },
  gemini: { label: "Gemini", placeholder: "Paste Gemini API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.gemini.baseUrl, defaultModel: PRESET_DEFAULTS.gemini.model },
  claude: { label: "Claude", placeholder: "Paste Claude API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.claude.baseUrl, defaultModel: PRESET_DEFAULTS.claude.model },
  openai: { label: "OpenAI", placeholder: "Paste OpenAI API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.openai.baseUrl, defaultModel: PRESET_DEFAULTS.openai.model },
  mistral: { label: "Mistral", placeholder: "Paste Mistral API key…", needsKey: true, needsUrl: false, defaultUrl: PRESET_DEFAULTS.mistral.baseUrl, defaultModel: PRESET_DEFAULTS.mistral.model },
  ollama: { label: "Local AI", placeholder: "http://127.0.0.1:11434/v1", needsKey: false, needsUrl: true, defaultUrl: PRESET_DEFAULTS.ollama.baseUrl, defaultModel: PRESET_DEFAULTS.ollama.model },
  custom: { label: "Custom Server", placeholder: "Optional Bearer key…", needsKey: true, needsUrl: true, defaultUrl: PRESET_DEFAULTS.custom.baseUrl, defaultModel: PRESET_DEFAULTS.custom.model },
};

export const BUILTIN_HOST_ORIGINS = new Set([
  "http://127.0.0.1",
  "http://localhost",
  "https://generativelanguage.googleapis.com",
  "https://api.anthropic.com",
  "https://api.openai.com",
  "https://api.mistral.ai",
]);

/** Non-secret 64-bit FNV-1a fingerprint of normalized (url | key) so persistent Connected badges invalidate on any credential edit. */
export function credFingerprint(url, key) {
  const normUrl = String(url || "").trim().toLowerCase().replace(/\/+$/, "");
  const normKey = String(key || "").trim();
  const s = `${normUrl}|${normKey}`;
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    h1 ^= c;
    h1 = Math.imul(h1, 0x01000193) >>> 0;
    h2 ^= c ^ (i & 0xff);
    h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, "0")}${h2.toString(16).padStart(8, "0")}`;
}

export function setSvgShapes(svgNode, shapes) {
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

export function safeHostFromUrl(rawUrl) {
  try {
    const u = new URL(rawUrl || "");
    if (u.protocol !== "http:" && u.protocol !== "https:") return "";
    return (u.hostname || "").toLowerCase().slice(0, 128);
  } catch {
    return "";
  }
}

export function makeResetIconBtn(titleText, onClick) {
  const rb = document.createElement("button");
  rb.type = "button";
  rb.className = "icon-reset-btn";
  rb.title = titleText;
  rb.setAttribute("aria-label", titleText);
  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.6");
  svg.setAttribute("stroke-linecap", "round");
  svg.setAttribute("stroke-linejoin", "round");
  setSvgShapes(svg, [
    ["path", { d: "M3 8a5 5 0 1 0 1.4-3.5L3 6" }],
    ["path", { d: "M3 2.8V6h3.2" }],
  ]);
  rb.appendChild(svg);
  rb.addEventListener("click", onClick);
  return rb;
}

export function makeLabeledField(labelText, controlEl) {
  const wrap = document.createElement("div");
  wrap.className = "field";
  const l = document.createElement("label");
  l.textContent = labelText;
  wrap.appendChild(l);
  wrap.appendChild(controlEl);
  return wrap;
}

export function summarizeSiteProfile(prof) {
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

export function parseProtectedTerms(raw) {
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

export function extractOriginPattern(rawUrl) {
  try {
    const u = new URL(rawUrl || "");
    if (u.protocol !== "http:" && u.protocol !== "https:") return "";
    const baseOrigin = `${u.protocol}//${u.hostname}`;
    if (BUILTIN_HOST_ORIGINS.has(baseOrigin)) return "";
    // MV3 match patterns forbid ports (use hostname-only baseOrigin/*)
    return `${baseOrigin}/*`;
  } catch {
    return "";
  }
}
