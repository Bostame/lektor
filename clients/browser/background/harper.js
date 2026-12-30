/**
 * Offline embedded Harper WASM (~4 ms EN) and optional Self-Hosted Gateway `/v1/check` bridge.
 */

import { DEFAULTS } from "../shared/defaults.js";
import {
  detectLanguageFromPair,
  looksLikelyGerman,
  normalizeLanguagePair,
  sanitizeProtectedTerms,
} from "./lang_guard.js";
import { getConfig, validateEndpointUrl } from "./providers.js";

let harperLinterPromise = null;
let harperWasmUnavailable = false;

async function getEmbeddedHarperLinter() {
  if (harperWasmUnavailable) return null;
  if (!harperLinterPromise) {
    harperLinterPromise = (async () => {
      try {
        const [{ LocalLinter }, { slimBinary }] = await Promise.all([
          import("../vendor/harper/index.js"),
          import("../vendor/harper/slimBinary.js"),
        ]);
        const linter = new LocalLinter({ binary: slimBinary });
        await linter.setup();
        return linter;
      } catch {
        harperWasmUnavailable = true;
        harperLinterPromise = null;
        return null;
      }
    })();
  }
  return harperLinterPromise;
}

function mapHarperLintKind(kindStr) {
  const k = String(kindStr || "").toLowerCase();
  if (k.includes("spell")) return "spelling";
  if (k.includes("format") || k.includes("space") || k.includes("whitespace")) return "formatting";
  return "grammar";
}

export async function runEmbeddedHarperCheck(text, language = "auto", protectedTerms = [], pair = ["en", "de"]) {
  if (!text || text.trim().length < 3 || text.length > 12000) return null;
  // Harper is English-only; skip non-English explicit selections, non-Latin scripts, and non-EN drafts.
  if (language !== "auto" && language !== "en") {
    return null;
  }
  if (language === "auto") {
    if (/[\u0980-\u09FF\u0400-\u04FF\u0600-\u06FF\u4E00-\u9FFF]/.test(text)) return null;
    if (looksLikelyGerman(text)) return null;
    const detected = detectLanguageFromPair(text, pair);
    if (detected && detected !== "en") return null;
  }
  const linter = await getEmbeddedHarperLinter();
  if (!linter) return null;

  const protectedSet = new Set(
    sanitizeProtectedTerms(protectedTerms).map((t) => t.toLowerCase())
  );
  const lints = await linter.lint(text);
  const hints = [];
  for (const lint of lints) {
    const span = lint.span();
    const start = span.start;
    const end = span.end;
    if (typeof start !== "number" || typeof end !== "number" || end <= start) continue;
    const original = text.slice(start, end);
    if (protectedSet.size && protectedSet.has(original.trim().toLowerCase())) continue;

    const sugs = lint.suggestions();
    let suggestion = "";
    let isAutoFixable = false;
    if (sugs && sugs.length > 0) {
      const first = sugs[0];
      const sKind = first.kind(); // 0=Replace, 1=Remove, 2=InsertAfter
      const rep = first.get_replacement_text() || "";
      if (sKind === 1) {
        suggestion = "";
        isAutoFixable = true;
      } else if (sKind === 2) {
        suggestion = original + rep;
        isAutoFixable = rep.length > 0;
      } else {
        suggestion = rep;
        isAutoFixable = rep !== original;
      }
    }
    hints.push({
      utf16_offset: start,
      utf16_length: end - start,
      original,
      suggestion,
      kind: mapHarperLintKind(lint.lint_kind()),
      message: lint.message() || "",
      rule: lint.lint_kind() || "Harper",
      is_auto_fixable: isAutoFixable,
    });
    if (hints.length >= 60) break;
  }
  return { engine: "harper", hints };
}

export async function callGatewayCheck(text, language = "auto") {
  const cfg = await getConfig();
  const effectiveLang = language || cfg.language || "auto";
  const cleanTerms = sanitizeProtectedTerms(cfg.protectedTerms);
  const pair = normalizeLanguagePair(cfg);
  const isDirect = cfg.connectionMode === "direct";

  // Direct Mode: strictly offline embedded Harper WASM (~4 ms, zero server calls).
  // Never probe or transmit drafts to a Gateway endpoint when the user selected Direct Mode.
  if (isDirect) {
    const embedded = await runEmbeddedHarperCheck(text, effectiveLang, cleanTerms, pair);
    return embedded || { engine: "none", hints: [] };
  }

  const baseUrl = (cfg.gatewayUrl || DEFAULTS.gatewayUrl).replace(/\/+$/, "");
  if (validateEndpointUrl(baseUrl, Boolean((cfg.apiKey || "").trim()))) {
    return (await runEmbeddedHarperCheck(text, effectiveLang, cleanTerms, pair)) || { engine: "none", hints: [] };
  }
  const headers = { "Content-Type": "application/json" };
  if (cfg.apiKey) {
    headers["Authorization"] = `Bearer ${cfg.apiKey}`;
  }
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 3000);
  try {
    const checkPayload = { text, language: effectiveLang };
    if (cleanTerms.length) checkPayload.protected_terms = cleanTerms;
    const resp = await fetch(`${baseUrl}/v1/check`, {
      method: "POST",
      redirect: "error",
      credentials: "omit",
      headers,
      body: JSON.stringify(checkPayload),
      signal: controller.signal,
    });
    if (!resp.ok) {
      return (await runEmbeddedHarperCheck(text, effectiveLang, cleanTerms, pair)) || { engine: "none", hints: [] };
    }
    const gwData = await resp.json();
    if (gwData && gwData.engine && gwData.engine !== "none") {
      return gwData;
    }
    return (await runEmbeddedHarperCheck(text, effectiveLang, cleanTerms, pair)) || gwData;
  } catch {
    return (await runEmbeddedHarperCheck(text, effectiveLang, cleanTerms, pair)) || { engine: "none", hints: [] };
  } finally {
    clearTimeout(timeoutId);
  }
}
