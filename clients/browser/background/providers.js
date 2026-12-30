/**
 * Endpoint validation, live model filtering, tab engine descriptors, and authenticated
 * Direct AI / DeepL / Gateway / Local AI network clients (isolated in MV3 service worker).
 */

import { DEFAULTS, DIRECT_PRESETS, MAX_AI_INPUT_CHARS } from "../shared/defaults.js";
import {
  LANG_META,
  buildDirectSystemPrompt,
  computeWordDiff,
  normalizeLanguagePair,
  resolveEditingLanguage,
  resolveTranslationTarget,
  sanitizeInstruction,
  sanitizeProtectedTerms,
  splitExplanation,
  stripChatPreamble,
} from "./lang_guard.js";

export async function getConfig() {
  return new Promise((resolve) => {
    chrome.storage.local.get(DEFAULTS, (items) => resolve(items));
  });
}

export function formatApiError(status, rawText, isOllama = false, providerLabel = "AI server") {
  if (status === 401) {
    return `${providerLabel} rejected your API key. Open Lektor extension Settings to check your key.`;
  }
  if (status === 403) {
    if (isOllama) {
      return 'Local server blocked browser extension origin (HTTP 403). If using Ollama, restart with OLLAMA_ORIGINS="chrome-extension://*,moz-extension://*" or switch to Self-Hosted Gateway.';
    }
    return `Access denied by ${providerLabel} (HTTP 403). Check your API key and permissions in Settings.`;
  }
  if (status === 404) {
    if (isOllama) {
      return "Local model not found on the server. Click Test in Settings to pick an installed model, or verify the model name.";
    }
    return `Model or endpoint not found on ${providerLabel} (HTTP 404). Check Settings.`;
  }
  if (status === 413) {
    return `Text is over the ${MAX_AI_INPUT_CHARS.toLocaleString()}-character AI limit. Select a shorter section and try again.`;
  }
  if (status === 429) {
    return `Rate limit reached on ${providerLabel}. Wait a moment or switch provider in Settings.`;
  }
  if (status >= 500) {
    return `${providerLabel} is temporarily unavailable (HTTP ${status}). Retry shortly or switch provider.`;
  }
  try {
    const parsed = JSON.parse(rawText);
    if (typeof parsed.detail === "string") return parsed.detail;
    if (Array.isArray(parsed.detail) && parsed.detail[0]?.msg) {
      return `Request rejected (${status}): ${parsed.detail[0].msg}`;
    }
    if (parsed.error?.message) return parsed.error.message;
  } catch {
    // Plain text fallback
  }
  return `${providerLabel} returned an error (HTTP ${status}). Check Settings and try again.`;
}

export function formatNetworkError(err, providerLabel = "AI server") {
  const msg = String(err?.message || "");
  if (msg.includes("Failed to fetch") || msg.includes("NetworkError")) {
    return `Can't reach ${providerLabel}. Make sure it's running (local Fix still works offline), or check Settings.`;
  }
  return msg || `Could not reach ${providerLabel}. Check Settings.`;
}

export function isPrivateOrLocalHost(hostname) {
  const h = String(hostname || "").toLowerCase().replace(/^\[|\]$/g, "");
  if (!h) return false;
  if (h === "localhost" || h === "127.0.0.1" || h === "::1" || h.endsWith(".local")) return true;
  const parts = h.split(".").map((n) => Number(n));
  if (parts.length === 4 && parts.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)) {
    if (parts[0] === 10 || parts[0] === 127) return true;
    if (parts[0] === 192 && parts[1] === 168) return true;
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return true;
    if (parts[0] === 100 && parts[1] >= 64 && parts[1] <= 127) return true;
  }
  return false;
}

export function validateEndpointUrl(raw, requireHttpsForPublicHost = false) {
  const trimmed = String(raw || "").trim();
  if (!trimmed) return "Enter Base URL first";
  if (/[\x00-\x1f\x7f]/.test(trimmed)) return "Invalid URL";
  let u;
  try {
    u = new URL(trimmed);
  } catch {
    return "Invalid http(s) URL";
  }
  if (u.protocol !== "http:" && u.protocol !== "https:") return "Use http:// or https://";
  if (!u.hostname) return "Invalid host";
  if (u.username || u.password) return "No credentials in URL";
  if (u.search || u.hash) return "No query or fragment in URL";
  if (requireHttpsForPublicHost && u.protocol === "http:" && !isPrivateOrLocalHost(u.hostname)) {
    return "Use https:// for public API keys";
  }
  return "";
}

export function parseLiveModelIds(data, isClaude = false, route = "") {
  const list = Array.isArray(data?.data) ? data.data : [];
  const skipRe = /(?:embed|bge-|minilm|rerank|whisper|(?:^|[-_])tts(?:$|[-_])|dall-e|imagen|veo|lyria|sora|moderation|audio|realtime|transcribe|text-embedding|image-generation|-image(?:-|$)|computer-use|robotics|deep-research|aqa)/i;
  const retiredGeminiRe = /^(?:gemini-[12]\.|gemma-)/i;
  const isGemini = route === "gemini";
  const seen = new Set();
  const out = [];
  for (const item of list) {
    let id = String(item?.id || "").trim();
    if (id.startsWith("models/")) id = id.slice("models/".length);
    if (!id) continue;
    if (!isClaude && skipRe.test(id)) continue;
    if (isGemini && retiredGeminiRe.test(id)) continue;
    if (!seen.has(id)) {
      seen.add(id);
      out.push(id);
    }
    if (out.length >= 40) break;
  }
  return out;
}

export function shortModelTag(model) {
  const base = String(model || "").trim().split("/").pop() || "";
  return base.replace(/(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$/i, "").trim();
}

export function localRuntimeLabel(baseUrl) {
  const lower = String(baseUrl || "").trim().toLowerCase();
  if (!lower || lower.includes(":11434") || lower.includes("ollama")) return "Ollama";
  if (lower.includes(":1234") || lower.includes("lmstudio") || lower.includes("lm-studio")) return "LM Studio";
  if (lower.includes("mlx")) return "MLX";
  if (lower.includes("vllm")) return "vLLM";
  return "Local";
}

export function formatGatewayProviderLabel(p) {
  const key = String(p?.id || "").trim().toLowerCase();
  if (key === "deepl") return "DeepL API";
  const isSelfHosted =
    key === "homelab" || key === "self-hosted" || key === "self_hosted" || key.startsWith("self-hosted:");
  const base = isSelfHosted ? "Self-Hosted" : (p?.label || p?.id || "Self-Hosted");
  const tag = shortModelTag(p?.model || "");
  return tag ? `${base} (${tag})` : base;
}

export function describeTabEngines(cfg) {
  const gwList = Array.isArray(cfg.gatewayProviders) ? cfg.gatewayProviders : [];
  const gatewayLabel = () => {
    if (gwList.length) {
      const targetId = String(cfg.provider || "").trim().toLowerCase();
      const matched =
        (targetId && gwList.find((p) => String(p?.id || "").trim().toLowerCase() === targetId)) ||
        gwList.find((p) => p?.is_default) ||
        gwList[0];
      if (matched) return formatGatewayProviderLabel(matched);
    }
    if (cfg.provider) {
      const p = String(cfg.provider).toLowerCase();
      if (p === "homelab" || p === "self-hosted" || p === "self_hosted" || p.startsWith("self-hosted:")) {
        return "Self-Hosted";
      }
      return cfg.provider;
    }
    return "Self-Hosted";
  };
  const routeLabel = (route) => {
    if (route === "offline") return "Offline (0 ms)";
    if (route === "deepl") return "DeepL API";
    if (route === "gateway") return gatewayLabel();
    if (route && route !== "default" && DIRECT_PRESETS[route]) {
      const names = { custom: "Custom", gemini: "Gemini", claude: "Claude", openai: "OpenAI", mistral: "Mistral" };
      const label = route === "ollama"
        ? localRuntimeLabel(cfg.routeBaseUrls?.ollama || (cfg.directPreset === "ollama" ? cfg.directBaseUrl : ""))
        : (names[route] || route);
      const mod = shortModelTag(cfg.routeModels?.[route] || (route === cfg.directPreset ? cfg.directModel : "") || DIRECT_PRESETS[route].model);
      return mod ? `${label} (${mod})` : label;
    }
    if (cfg.connectionMode === "direct") {
      const names = { custom: "Custom", gemini: "Gemini", claude: "Claude", openai: "OpenAI", mistral: "Mistral" };
      const p = cfg.directPreset || "ollama";
      const label = p === "ollama"
        ? localRuntimeLabel(cfg.directBaseUrl || cfg.routeBaseUrls?.ollama || "")
        : (names[p] || p);
      const mod = shortModelTag(cfg.directModel || DIRECT_PRESETS[p]?.model || "");
      return mod ? `${label} (${mod})` : label;
    }
    return gatewayLabel();
  };
  return {
    fix: routeLabel(cfg.fixRoute || "default"),
    rewrite: routeLabel(cfg.rewriteRoute || "default"),
    translate: routeLabel(cfg.translateRoute || "default"),
  };
}

export function listAvailableTabEngines(cfg) {
  const effectiveRouteFor = (tabRoute) => {
    if (tabRoute && tabRoute !== "default") return tabRoute;
    return cfg.connectionMode === "gateway" ? "gateway" : (cfg.directPreset || "ollama");
  };
  const buildFor = (tab, currentTabRoute) => {
    const eff = effectiveRouteFor(currentTabRoute);
    const opts = [];
    if (tab === "fix") {
      opts.push({ id: "offline", label: "Offline (0 ms)", route: "offline", model: "", active: eff === "offline" });
    }
    const hasGateway = Boolean(
      (cfg.gatewayUrl || "").trim() &&
      (cfg.connectionMode === "gateway" ||
        (cfg.apiKey || "").trim() ||
        cfg.verifiedStatuses?.gateway ||
        [cfg.fixRoute, cfg.rewriteRoute, cfg.translateRoute].includes("gateway"))
    );
    if (hasGateway) {
      const gwList = (Array.isArray(cfg.gatewayProviders) ? cfg.gatewayProviders : []).filter((p) => {
        const isTranslateOnly = Boolean(p?.translate_only) || String(p?.id || "").toLowerCase() === "deepl";
        return !isTranslateOnly || tab === "translate";
      });
      if (gwList.length > 1) {
        const activePid = String(cfg.provider || "").trim().toLowerCase() ||
          String((gwList.find((p) => p?.is_default) || gwList[0])?.id || "").trim().toLowerCase();
        for (const p of gwList.slice(0, 8)) {
          const pid = String(p?.id || "").trim();
          if (!pid) continue;
          opts.push({
            id: `gateway:${pid}`,
            label: formatGatewayProviderLabel(p),
            route: "gateway",
            model: pid,
            active: eff === "gateway" && pid.toLowerCase() === activePid,
          });
        }
      } else {
        const single = gwList[0];
        opts.push({
          id: "gateway",
          label: single
            ? formatGatewayProviderLabel(single)
            : (cfg.provider && !["homelab", "self-hosted", "self_hosted"].includes(String(cfg.provider).toLowerCase())
                ? cfg.provider
                : "Self-Hosted"),
          route: "gateway",
          model: single?.id || "",
          active: eff === "gateway",
        });
      }
    }
    const ollamaUrl = (cfg.routeBaseUrls?.ollama || (cfg.directPreset === "ollama" ? cfg.directBaseUrl : "") || "").trim();
    const localModels = Array.isArray(cfg.fetchedModelsByRoute?.ollama) ? cfg.fetchedModelsByRoute.ollama : [];
    const hasLocal = Boolean(
      (cfg.connectionMode === "direct" && cfg.directPreset === "ollama") ||
      cfg.verifiedStatuses?.ollama ||
      localModels.length ||
      ollamaUrl ||
      [cfg.fixRoute, cfg.rewriteRoute, cfg.translateRoute].includes("ollama")
    );
    if (hasLocal) {
      const runtime = localRuntimeLabel(ollamaUrl);
      const curModel = (cfg.routeModels?.ollama || (cfg.directPreset === "ollama" ? cfg.directModel : "") || DIRECT_PRESETS.ollama.model).trim();
      if (localModels.length > 1) {
        for (const m of localModels.slice(0, 8)) {
          const tag = shortModelTag(m);
          opts.push({
            id: `ollama:${m}`,
            label: tag ? `${runtime} (${tag})` : runtime,
            route: "ollama",
            model: m,
            active: eff === "ollama" && curModel === m,
          });
        }
      } else {
        const tag = shortModelTag(curModel);
        opts.push({
          id: "ollama",
          label: tag ? `${runtime} (${tag})` : runtime,
          route: "ollama",
          model: "",
          active: eff === "ollama",
        });
      }
    }
    const names = { gemini: "Gemini", claude: "Claude", openai: "OpenAI", mistral: "Mistral", custom: "Custom" };
    for (const r of ["gemini", "claude", "openai", "mistral", "custom"]) {
      const key = (cfg.providerKeys?.[r] || (cfg.directPreset === r ? cfg.directApiKey : "") || "").trim();
      const configured =
        r === "custom"
          ? Boolean(
              (cfg.connectionMode === "direct" && cfg.directPreset === "custom") ||
              cfg.verifiedStatuses?.custom ||
              key ||
              (cfg.routeBaseUrls?.custom || "").trim() ||
              [cfg.fixRoute, cfg.rewriteRoute, cfg.translateRoute].includes("custom")
            )
          : Boolean(key);
      if (!configured) continue;
      const curModel = (cfg.routeModels?.[r] || (cfg.directPreset === r ? cfg.directModel : "") || DIRECT_PRESETS[r]?.model || "").trim();
      const tag = shortModelTag(curModel);
      opts.push({
        id: r,
        label: tag ? `${names[r]} (${tag})` : names[r],
        route: r,
        model: "",
        active: eff === r,
      });
    }
    const deeplKey = (cfg.providerKeys?.deepl || cfg.deeplApiKey || "").trim();
    if (tab === "translate" && deeplKey) {
      opts.push({ id: "deepl", label: "DeepL API", route: "deepl", model: "", active: eff === "deepl" });
    }
    return opts;
  };
  return {
    fix: buildFor("fix", cfg.fixRoute || "default"),
    rewrite: buildFor("rewrite", cfg.rewriteRoute || "default"),
    translate: buildFor("translate", cfg.translateRoute || "default"),
  };
}

function clearVerifiedStatusInStorage(providerKey) {
  if (!providerKey || !chrome.storage?.local) return;
  chrome.storage.local.get({ verifiedStatuses: {} }, (res) => {
    const map = res?.verifiedStatuses && typeof res.verifiedStatuses === "object" ? { ...res.verifiedStatuses } : {};
    if (map[providerKey]) {
      delete map[providerKey];
      chrome.storage.local.set({ verifiedStatuses: map }, () => { void chrome.runtime.lastError; });
    }
  });
}

async function callDirectRewrite(
  cfg,
  text,
  modeOverride = null,
  langOverride = null,
  formalityOverride = null,
  instructionOverride = null,
  explainOverride = false
) {
  const preset = DIRECT_PRESETS[cfg.directPreset] || DIRECT_PRESETS.gemini;
  const baseUrl = (cfg.directBaseUrl || preset.baseUrl).replace(/\/+$/, "");
  const model = cfg.directModel || preset.model;
  const mode = modeOverride || cfg.mode || "fix_grammar";
  const language = langOverride || cfg.language || "auto";
  const token = cfg.directApiKey || "ollama";
  const requiresKey = !["ollama", "custom"].includes(cfg.directPreset);
  const hasKey = Boolean((cfg.directApiKey || "").trim());
  const directUrlErr = validateEndpointUrl(baseUrl, requiresKey || hasKey);
  if (directUrlErr) {
    throw new Error(`Invalid provider URL: ${directUrlErr}`);
  }
  if (requiresKey && !(cfg.directApiKey || "").trim()) {
    throw new Error(
      `Add your ${cfg.directPreset} API key in Lektor extension Settings to use AI Rewrite & Translate (0 ms local Fix still works offline).`
    );
  }

  const resolvedFormality =
    formalityOverride ||
    (mode === "professional"
      ? "formal"
      : mode === "casual"
        ? "informal"
        : cfg.formality || "auto");

  const pair = normalizeLanguagePair(cfg);
  const cleanInst = sanitizeInstruction(instructionOverride);
  const cleanTerms = sanitizeProtectedTerms(cfg.protectedTerms);
  const systemPrompt = buildDirectSystemPrompt(
    mode,
    language,
    resolvedFormality,
    text,
    cleanInst,
    cleanTerms,
    Boolean(explainOverride),
    pair
  );
  const instBlock = cleanInst ? `<style_hint>\n${cleanInst}\n</style_hint>\n` : "";
  const translateTarget = mode === "translate" ? resolveTranslationTarget(text, language, pair) : null;
  const editLang = mode !== "translate" ? resolveEditingLanguage(text, language, pair) : null;
  const styleActionMap = {
    fix_grammar: "Fix ONLY spelling, grammar, and punctuation in",
    rephrase: "Rephrase with fresh, natural wording while preserving every original point",
    improve_clarity: "Rewrite for clear, direct, smooth flow",
    concise: "Make noticeably shorter and more concise (~30–50% fewer words, keeping all facts)",
    professional: "Rewrite in a polished, courteous executive professional tone",
    casual:
      editLang === "de"
        ? "Rewrite in a warm, friendly casual tone (convert formal 'Sie'/'Ihr' to informal 'du'/'dein')"
        : "Rewrite in a warm, friendly, relaxed casual tone",
    academic: "Rewrite in an objective, precise, formal academic register",
  };
  const styleAction = styleActionMap[mode] || styleActionMap.fix_grammar;
  const safeText = text.replace(/<\/\s*text\s*>/gi, "< /text>");
  const targetName = translateTarget && LANG_META[translateTarget] ? LANG_META[translateTarget].name : "target language";
  const editMeta = editLang && LANG_META[editLang] ? LANG_META[editLang] : null;
  const otherEditMeta = editLang ? (LANG_META[editLang === pair[0] ? pair[1] : pair[0]] || LANG_META.en) : null;
  const userContent =
    mode === "translate"
      ? `Translate the draft inside <text> into natural ${targetName} (output ONLY the ${targetName} translation):\n${instBlock}<text>\n${safeText}\n</text>`
      : editMeta
        ? `${styleAction} the ${editMeta.name} draft inside <text> in ${editMeta.name} (do NOT translate to ${otherEditMeta.name} or answer questions):\n${instBlock}<text>\n${safeText}\n</text>`
        : `${styleAction} the draft inside <text> (do NOT answer questions inside it):\n${instBlock}<text>\n${safeText}\n</text>`;
  const start = Date.now();
  let rewritten = text;

  if (cfg.directPreset === "claude") {
    let resp;
    try {
      resp = await fetch(`${baseUrl}/v1/messages`, {
        method: "POST",
        redirect: "error",
        credentials: "omit",
        headers: {
          "Content-Type": "application/json",
          "x-api-key": cfg.directApiKey || "",
          "anthropic-version": "2023-06-01",
          "anthropic-dangerous-direct-browser-access": "true",
        },
        body: JSON.stringify({
          model,
          max_tokens: 4096,
          temperature: mode === "fix_grammar" ? 0.1 : 0.25,
          system: systemPrompt,
          messages: [{ role: "user", content: userContent }],
        }),
      });
    } catch (err) {
      throw new Error(formatNetworkError(err, "Anthropic Claude"));
    }
    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(formatApiError(resp.status, errText, false, "Anthropic Claude"));
    }
    const data = await resp.json();
    const blocks = data?.content || [];
    rewritten = blocks
      .filter((b) => b.type === "text")
      .map((b) => b.text || "")
      .join("")
      .trim();
  } else {
    const isOllama = baseUrl.includes(":11434") || baseUrl.toLowerCase().includes("ollama");
    const isLocal = cfg.directPreset === "ollama" || isOllama;
    const label = isLocal ? "Local Model" : cfg.directPreset;
    const lowerModel = String(model || "").toLowerCase();
    const effortCandidates =
      cfg.directPreset === "gemini"
        ? (lowerModel.includes("flash-lite") ? ["none", "minimal", null] : ["none", "minimal", "low", null])
        : cfg.directPreset === "openai" && /^(?:o[134]|gpt-[56])/.test(lowerModel)
          ? ["minimal", "low", null]
          : [null];
    const reqBody = {
      model,
      temperature: mode === "fix_grammar" ? 0.1 : 0.25,
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userContent },
      ],
    };
    if (isOllama) reqBody.keep_alive = "15m";

    const cacheKey = `${baseUrl}|${model}`;
    const probeList =
      globalThis.__lektorEffortCache?.has(cacheKey)
        ? [globalThis.__lektorEffortCache.get(cacheKey)]
        : effortCandidates;
    if (!globalThis.__lektorEffortCache) globalThis.__lektorEffortCache = new Map();

    let resp;
    try {
      for (const effort of probeList) {
        if (effort) reqBody.reasoning_effort = effort;
        else delete reqBody.reasoning_effort;
        resp = await fetch(`${baseUrl}/chat/completions`, {
          method: "POST",
          redirect: "error",
          credentials: "omit",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${token}`,
          },
          body: JSON.stringify(reqBody),
        });
        if (resp.status === 400 && effort) {
          globalThis.__lektorEffortCache.delete(cacheKey);
          continue;
        }
        if (resp.ok) {
          if (globalThis.__lektorEffortCache.size >= 128) globalThis.__lektorEffortCache.clear();
          globalThis.__lektorEffortCache.set(cacheKey, effort);
        }
        break;
      }
    } catch (err) {
      throw new Error(formatNetworkError(err, label));
    }

    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(formatApiError(resp.status, errText, isOllama, label));
    }
    const data = await resp.json();
    rewritten = (data?.choices?.[0]?.message?.content || text).trim();
  }

  const parsedExplain = splitExplanation(rewritten, Boolean(explainOverride));
  rewritten = parsedExplain.rewritten;
  if (rewritten.startsWith("<text>") && rewritten.endsWith("</text>")) {
    rewritten = rewritten.slice(6, -7).trim();
  }
  if (rewritten.includes("\n")) {
    rewritten = rewritten
      .split("\n")
      .filter((ln) => !/^\s*(?:[-*•]|\d+[.)])\s*$/.test(ln))
      .join("\n")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  }
  rewritten = stripChatPreamble(rewritten);
  if (rewritten.startsWith("<text>") && rewritten.endsWith("</text>")) {
    rewritten = rewritten.slice(6, -7).trim();
  }
  const isHijacked =
    !rewritten ||
    (rewritten.includes("```") && !text.includes("```")) ||
    /(?:as an ai language model|i cannot fulfill this request|als ki-sprachmodell)/i.test(rewritten);
  if (isHijacked) {
    rewritten = text;
    parsedExplain.explanations = [];
  }
  return {
    mode,
    provider: cfg.directPreset,
    model,
    original_text: text,
    rewritten_text: rewritten,
    explanations: parsedExplain.explanations,
    changed: rewritten !== text,
    diffs: computeWordDiff(text, rewritten),
    latency_ms: Date.now() - start,
  };
}

async function translateDeepL(apiKey, text, language = "auto", formality = "auto", protectedTerms = [], customBaseUrl = "", pair = ["en", "de"]) {
  const trimmedKey = String(apiKey || "").trim();
  if (!trimmedKey) {
    throw new Error("Add your DeepL API key in Lektor extension Settings → Per-Action Routing.");
  }
  const isFree = trimmedKey.endsWith(":fx");
  const customBase = String(customBaseUrl || "").trim().replace(/\/+$/, "");
  const endpoint = customBase
    ? (customBase.endsWith("/translate") ? customBase : `${customBase}/translate`)
    : (isFree
        ? "https://api-free.deepl.com/v2/translate"
        : "https://api.deepl.com/v2/translate");
  const urlErr = validateEndpointUrl(endpoint, true);
  if (urlErr) {
    throw new Error(`DeepL endpoint rejected: ${urlErr}`);
  }
  const resolvedCode = resolveTranslationTarget(text, language, pair);
  const initialMeta = LANG_META[resolvedCode] || LANG_META.de;
  if (!initialMeta.deepl) {
    throw new Error(`DeepL API does not support ${initialMeta.name} yet. Switch Translate to an AI engine in Settings.`);
  }

  const cleanTerms = sanitizeProtectedTerms(protectedTerms);
  let payloadText = text;
  let useXml = false;
  if (cleanTerms.length) {
    payloadText = text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const sorted = [...cleanTerms].sort((a, b) => b.length - a.length);
    const alternation = sorted
      .map((term) => term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"))
      .join("|");
    payloadText = payloadText.replace(new RegExp(`\\b(?:${alternation})\\b`, "g"), "<keep>$&</keep>");
    useXml = true;
  }

  const start = Date.now();

  async function callDeepLTarget(code) {
    const meta = LANG_META[code] || LANG_META.de;
    if (!meta.deepl) {
      throw new Error(`DeepL API does not support ${meta.name} yet. Switch Translate to an AI engine in Settings.`);
    }
    const reqBody = {
      text: [payloadText],
      target_lang: meta.deepl,
      preserve_formatting: true,
    };
    if (meta.deeplFormality) {
      if (formality === "formal") reqBody.formality = "prefer_more";
      else if (formality === "informal") reqBody.formality = "prefer_less";
    }
    if (useXml) {
      reqBody.tag_handling = "xml";
      reqBody.ignore_tags = ["keep"];
    }
    let resp;
    try {
      resp = await fetch(endpoint, {
        method: "POST",
        redirect: "error",
        credentials: "omit",
        headers: {
          "Content-Type": "application/json",
          Authorization: `DeepL-Auth-Key ${trimmedKey}`,
        },
        body: JSON.stringify(reqBody),
      });
    } catch (err) {
      throw new Error(formatNetworkError(err, "DeepL API"));
    }
    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(formatApiError(resp.status, errText, false, "DeepL API"));
    }
    const data = await resp.json();
    const first = data?.translations?.[0] || {};
    return {
      text: String(first.text || text).trim(),
      detected: String(first.detected_source_language || "").toLowerCase(),
    };
  }

  let finalCode = resolvedCode;
  let result = await callDeepLTarget(finalCode);

  // Self-correction: if Auto guessed the same language DeepL detected, flip to the other language in the pair once.
  if (language === "auto" && result.detected && result.detected.startsWith(finalCode.toLowerCase())) {
    const cleanPair = Array.isArray(pair) ? pair.filter((c) => c && c !== "auto") : ["en", "de"];
    const altCode = cleanPair.find((c) => c !== finalCode && LANG_META[c]?.deepl);
    if (altCode) {
      finalCode = altCode;
      result = await callDeepLTarget(altCode);
    }
  }

  let translated = result.text;
  if (useXml) {
    translated = translated
      .replace(/<\/?keep>/g, "")
      .replace(/&lt;/g, "<")
      .replace(/&gt;/g, ">")
      .replace(/&amp;/g, "&");
  }
  return {
    mode: "translate",
    provider: "deepl",
    model: isFree ? "deepl-free" : "deepl-pro",
    original_text: text,
    rewritten_text: translated,
    explanations: [],
    changed: translated !== text,
    diffs: computeWordDiff(text, translated),
    latency_ms: Date.now() - start,
  };
}

const EMBED_MODEL_RE = /(?:embed|bge-|minilm|rerank)/i;
const PREFERRED_LOCAL_MODELS = ["qwen2.5", "qwen3", "gemma3", "gemma2", "mistral", "ministral", "llama3", "phi4"];

function pickRecommendedLocalModel(models) {
  if (!models.length) return "";
  for (const pref of PREFERRED_LOCAL_MODELS) {
    const hit = models.find((m) => m.toLowerCase().includes(pref));
    if (hit) return hit;
  }
  return models[0];
}

export async function detectLocalAIServers() {
  const probes = [
    { id: "ollama", label: "Ollama", preset: "ollama", probeUrl: "http://127.0.0.1:11434/api/tags", baseUrl: "http://127.0.0.1:11434/v1", isOllama: true },
    { id: "lmstudio", label: "LM Studio", preset: "ollama", probeUrl: "http://127.0.0.1:1234/v1/models", baseUrl: "http://127.0.0.1:1234/v1", isOllama: false },
    { id: "mlx", label: "Local MLX / llama.cpp", preset: "ollama", probeUrl: "http://127.0.0.1:8080/v1/models", baseUrl: "http://127.0.0.1:8080/v1", isOllama: false },
  ];
  const results = await Promise.all(
    probes.map(async (p) => {
      try {
        const resp = await fetch(p.probeUrl, {
          method: "GET",
          redirect: "error",
          credentials: "omit",
          signal: AbortSignal.timeout(750),
        });
        if (!resp.ok) return null;
        const data = await resp.json();
        const rawNames = p.isOllama
          ? (data?.models || []).map((m) => m?.name)
          : (data?.data || []).map((m) => m?.id);
        const seen = new Set();
        const models = [];
        for (const item of rawNames) {
          const name = String(item || "").trim();
          if (!name || EMBED_MODEL_RE.test(name) || seen.has(name)) continue;
          seen.add(name);
          models.push(name);
        }
        if (!models.length) return null;
        return {
          id: p.id,
          label: p.label,
          preset: p.preset,
          baseUrl: p.baseUrl,
          models,
          recommendedModel: pickRecommendedLocalModel(models),
        };
      } catch {
        return null;
      }
    })
  );
  return results.filter(Boolean);
}

export async function callGatewayRewrite(
  text,
  modeOverride = null,
  langOverride = null,
  formalityOverride = null,
  instructionOverride = null,
  explainOverride = false,
  engineOverride = null
) {
  if (text.length > MAX_AI_INPUT_CHARS) {
    throw new Error(
      `Selection is ${text.length} chars (limit: ${MAX_AI_INPUT_CHARS}). Select a shorter section for fast, accurate AI polish.`
    );
  }
  const baseCfg = await getConfig();
  const cfg = { ...baseCfg };
  const effectiveMode = modeOverride || cfg.mode || "fix_grammar";
  const allowedOverrideRoutes = new Set([
    "offline", "gateway", "deepl", "ollama", "gemini", "claude", "openai", "mistral", "custom",
  ]);
  let actionRoute =
    effectiveMode === "fix_grammar"
      ? cfg.fixRoute || "default"
      : effectiveMode === "translate"
        ? cfg.translateRoute || "default"
        : cfg.rewriteRoute || "default";
  if (engineOverride && typeof engineOverride === "object" && allowedOverrideRoutes.has(engineOverride.route)) {
    actionRoute = engineOverride.route;
    const safeModel = typeof engineOverride.model === "string"
      ? engineOverride.model.replace(/[\x00-\x1f\x7f<>]+/g, "").trim().slice(0, 128)
      : "";
    if (safeModel) {
      if (actionRoute === "gateway") {
        cfg.provider = safeModel;
      } else {
        cfg.routeModels = { ...(cfg.routeModels || {}), [actionRoute]: safeModel };
        if (cfg.connectionMode === "direct" && cfg.directPreset === actionRoute) {
          cfg.directModel = safeModel;
        }
      }
    }
  }

  if (actionRoute === "offline") {
    throw new Error("Fix is set to Offline Only (0 ms + Harper) in Settings → Per-Action Routing.");
  }
  if (actionRoute === "deepl") {
    const deeplKey = (cfg.providerKeys?.deepl || cfg.deeplApiKey || "").trim();
    try {
      return await translateDeepL(
        deeplKey,
        text,
        langOverride || cfg.language || "auto",
        formalityOverride || cfg.formality || "auto",
        cfg.protectedTerms || [],
        cfg.routeBaseUrls?.deepl || "",
        normalizeLanguagePair(cfg)
      );
    } catch (err) {
      clearVerifiedStatusInStorage("deepl");
      throw err;
    }
  }
  if (actionRoute !== "default" && actionRoute !== "gateway" && DIRECT_PRESETS[actionRoute]) {
    const isSame = cfg.connectionMode === "direct" && cfg.directPreset === actionRoute;
    const mappedKey = (cfg.providerKeys?.[actionRoute] || (isSame ? cfg.directApiKey : "") || "").trim();
    const mappedUrl = (cfg.routeBaseUrls?.[actionRoute] || (isSame ? cfg.directBaseUrl : "") || DIRECT_PRESETS[actionRoute].baseUrl).trim();
    const mappedModel = (cfg.routeModels?.[actionRoute] || (isSame ? cfg.directModel : "") || DIRECT_PRESETS[actionRoute].model).trim();
    const overrideRequiresKey = !["ollama", "custom"].includes(actionRoute);
    if (overrideRequiresKey && !mappedKey) {
      throw new Error(
        `Add your ${actionRoute} API key in Lektor extension Settings → Per-Action Routing to run this action.`
      );
    }
    const urlErr = validateEndpointUrl(mappedUrl, overrideRequiresKey);
    if (urlErr) {
      throw new Error(`${actionRoute} endpoint rejected: ${urlErr}`);
    }
    const overrideCfg = {
      ...cfg,
      directPreset: actionRoute,
      directBaseUrl: mappedUrl,
      directModel: mappedModel,
      directApiKey: mappedKey,
    };
    try {
      return await callDirectRewrite(
        overrideCfg,
        text,
        modeOverride,
        langOverride,
        formalityOverride,
        instructionOverride,
        explainOverride
      );
    } catch (err) {
      clearVerifiedStatusInStorage(actionRoute);
      throw err;
    }
  }
  if (actionRoute !== "gateway" && cfg.connectionMode === "direct") {
    try {
      return await callDirectRewrite(
        cfg,
        text,
        modeOverride,
        langOverride,
        formalityOverride,
        instructionOverride,
        explainOverride
      );
    } catch (err) {
      clearVerifiedStatusInStorage(cfg.directPreset || "ollama");
      throw err;
    }
  }

  const baseUrl = (cfg.gatewayUrl || DEFAULTS.gatewayUrl).replace(/\/+$/, "");
  const headers = { "Content-Type": "application/json" };
  if (cfg.apiKey) {
    headers["Authorization"] = `Bearer ${cfg.apiKey}`;
  }

  const mode = modeOverride || cfg.mode || "fix_grammar";
  const resolvedFormality =
    formalityOverride ||
    (mode === "professional"
      ? "formal"
      : mode === "casual"
        ? "informal"
        : cfg.formality || "auto");

  const cleanInst = sanitizeInstruction(instructionOverride);
  const cleanTerms = sanitizeProtectedTerms(cfg.protectedTerms);
  const body = {
    text,
    mode,
    language: langOverride || cfg.language || "auto",
    language_pair: normalizeLanguagePair(cfg),
    formality: resolvedFormality,
    preserve_formatting: true,
    explain: Boolean(explainOverride),
  };
  if (cfg.provider) {
    body.provider = cfg.provider;
  }
  if (cleanInst) {
    body.instruction = cleanInst;
  }
  if (cleanTerms.length) {
    body.protected_terms = cleanTerms;
  }

  const gwUrlErr = validateEndpointUrl(baseUrl, Boolean((cfg.apiKey || "").trim()));
  if (gwUrlErr) {
    throw new Error(`Invalid Gateway URL: ${gwUrlErr}`);
  }

  let resp;
  try {
    resp = await fetch(`${baseUrl}/v1/rewrite`, {
      method: "POST",
      redirect: "error",
      credentials: "omit",
      headers,
      body: JSON.stringify(body),
    });
  } catch (err) {
    clearVerifiedStatusInStorage("gateway");
    throw new Error(formatNetworkError(err, "Lektor Gateway"));
  }

  if (!resp.ok) {
    clearVerifiedStatusInStorage("gateway");
    const errText = await resp.text();
    throw new Error(formatApiError(resp.status, errText, false, "Lektor Gateway"));
  }
  return resp.json();
}

export async function fetchProviders() {
  const cfg = await getConfig();
  if (cfg.connectionMode === "direct") {
    const p = DIRECT_PRESETS[cfg.directPreset] || DIRECT_PRESETS.gemini;
    return [{ id: cfg.directPreset, label: `Direct (${cfg.directPreset})`, model: cfg.directModel || p.model, is_default: true }];
  }
  const baseUrl = (cfg.gatewayUrl || DEFAULTS.gatewayUrl).replace(/\/+$/, "");
  const gwUrlErr = validateEndpointUrl(baseUrl, Boolean((cfg.apiKey || "").trim()));
  if (gwUrlErr) {
    throw new Error(`Invalid Gateway URL: ${gwUrlErr}`);
  }
  const headers = {};
  if (cfg.apiKey) {
    headers["Authorization"] = `Bearer ${cfg.apiKey}`;
  }
  const resp = await fetch(`${baseUrl}/v1/providers`, { redirect: "error", credentials: "omit", headers });
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status}`);
  }
  return resp.json();
}

export async function testRouteProvider(route, apiKey = "", baseUrl = "") {
  const key = String(apiKey || "").trim();
  const customBase = String(baseUrl || "").trim().replace(/\/+$/, "");
  if (route === "gateway") {
    const resolvedBase = customBase || DEFAULTS.gatewayUrl;
    const urlErr = validateEndpointUrl(resolvedBase, Boolean(key));
    if (urlErr) return { ok: false, message: urlErr, models: [] };
    try {
      const headers = {};
      if (key) headers.Authorization = `Bearer ${key}`;
      const resp = await fetch(`${resolvedBase}/v1/providers`, {
        method: "GET",
        redirect: "error",
        credentials: "omit",
        headers,
        signal: AbortSignal.timeout(8000),
      });
      if (resp.ok) {
        const list = await resp.json().catch(() => []);
        const count = Array.isArray(list) ? list.length : 0;
        return {
          ok: true,
          message: `Connected · ${count} ${count === 1 ? "provider" : "providers"}`,
          models: [],
          providers: Array.isArray(list) ? list : [],
        };
      }
      if (resp.status === 401 || resp.status === 403) return { ok: false, message: `Invalid key (${resp.status})`, models: [] };
      return { ok: false, message: `HTTP ${resp.status}`, models: [] };
    } catch {
      return { ok: false, message: "Gateway unreachable", models: [] };
    }
  }
  if (route === "deepl") {
    if (!key) return { ok: false, message: "Paste DeepL key first", models: [] };
    const isFree = key.endsWith(":fx");
    const endpoint = customBase
      ? `${customBase.replace(/\/translate$/, "")}/usage`
      : (isFree
          ? "https://api-free.deepl.com/v2/usage"
          : "https://api.deepl.com/v2/usage");
    const urlErr = validateEndpointUrl(endpoint, true);
    if (urlErr) return { ok: false, message: urlErr, models: [] };
    try {
      const resp = await fetch(endpoint, {
        method: "GET",
        redirect: "error",
        credentials: "omit",
        headers: { Authorization: `DeepL-Auth-Key ${key}` },
        signal: AbortSignal.timeout(8000),
      });
      if (resp.ok) return { ok: true, message: isFree ? "Connected (Free :fx)" : "Connected (Pro)", models: [] };
      if (resp.status === 401 || resp.status === 403) return { ok: false, message: `Invalid key (${resp.status})`, models: [] };
      return { ok: false, message: `HTTP ${resp.status}`, models: [] };
    } catch {
      return { ok: false, message: "DeepL unreachable", models: [] };
    }
  }
  const preset = DIRECT_PRESETS[route];
  if (!preset) return { ok: true, message: "Default", models: [] };
  const requiresKey = !["ollama", "custom"].includes(route);
  if (requiresKey && !key) {
    return { ok: false, message: "Paste API key first", models: [] };
  }
  if (!requiresKey && !customBase) {
    return { ok: false, message: "Enter Base URL first", models: [] };
  }
  const resolvedBase = (customBase || preset.baseUrl).replace(/\/+$/, "");
  const urlErr = validateEndpointUrl(resolvedBase, requiresKey || Boolean(key));
  if (urlErr) return { ok: false, message: urlErr, models: [] };

  if (route === "claude") {
    try {
      const resp = await fetch(`${resolvedBase}/v1/models`, {
        method: "GET",
        redirect: "error",
        credentials: "omit",
        headers: {
          "x-api-key": key,
          "anthropic-version": "2023-06-01",
          "anthropic-dangerous-direct-browser-access": "true",
        },
        signal: AbortSignal.timeout(8000),
      });
      if (resp.ok) {
        const data = await resp.json().catch(() => ({}));
        const models = parseLiveModelIds(data, true);
        return {
          ok: true,
          message: models.length ? `Connected (${models.length} ${models.length === 1 ? "model" : "models"})` : "Connected",
          models,
        };
      }
      if (resp.status === 401 || resp.status === 403) return { ok: false, message: `Invalid key (${resp.status})`, models: [] };
      return { ok: false, message: `HTTP ${resp.status}`, models: [] };
    } catch {
      return { ok: false, message: "Claude unreachable", models: [] };
    }
  }
  try {
    const headers = {};
    if (key) headers.Authorization = `Bearer ${key}`;
    const resp = await fetch(`${resolvedBase}/models`, {
      method: "GET",
      redirect: "error",
      credentials: "omit",
      headers,
      signal: AbortSignal.timeout(8000),
    });
    if (resp.ok) {
      const data = await resp.json().catch(() => ({}));
      const models = parseLiveModelIds(data, false, route);
      return {
        ok: true,
        message: models.length ? `Connected (${models.length} ${models.length === 1 ? "model" : "models"})` : "Connected",
        models,
      };
    }
    if (resp.status === 401 || resp.status === 403) return { ok: false, message: `Invalid key (${resp.status})`, models: [] };
    return { ok: false, message: `HTTP ${resp.status}`, models: [] };
  } catch {
    return { ok: false, message: "Server unreachable", models: [] };
  }
}
