// Main HUD controls, engine switcher, local 0 ms grammar hints, live streaming, and diff rendering.

import {
  $,
  BUILTIN_PRESETS,
  activeMode,
  effectiveEngineId,
  invoke,
  setText,
  state,
  t,
  toggleHidden,
} from "./state.js";
import { resizeWindowImmediate, scheduleWindowResize, showError } from "./window.js";

let hudCallbacks = {
  openSettings: () => {},
};

export function configureHudCallbacks(cbs) {
  hudCallbacks = { ...hudCallbacks, ...cbs };
}

let localScanTimer = null;
let localScanSeq = 0;
let liveAiTimer = null;
let controlTriggerTimer = null;

export function bumpLocalScanSeq() {
  localScanSeq += 1;
}

export function updateCounter() {
  const text = $("draftInput").value;
  const words = text.trim() ? text.trim().split(/\s+/).length : 0;
  setText("counterLabel", `${words}w · ${text.length}c`);
}

export function updateEngineBadge() {
  const id = effectiveEngineId();
  const dot = $("engineSwitcherBtn")?.querySelector(".status-dot");
  if (dot) dot.classList.toggle("dot-offline", id === "offline");
  if (id === "offline") {
    setText("engineBadge", t("engine.offlineOnly", "Offline Only (0 ms)"));
    return;
  }
  const found = state.availableEngines.find((e) => e.id === id);
  if (found) {
    setText("engineBadge", found.label);
    return;
  }
  const map = {
    offline: t("engine.offlineOnly", "Offline Only (0 ms)"),
    local: `Local (${state.settings?.local_model || "Ollama"})`,
    gateway: "Self-Hosted Gateway",
    gemini: `Gemini (${state.settings?.gemini_model || "gemini-flash-lite-latest"})`,
    claude: `Claude (${state.settings?.claude_model || "claude-3-5-haiku-latest"})`,
    openai: `OpenAI (${state.settings?.openai_model || "gpt-4o-mini"})`,
    mistral: `Mistral (${state.settings?.mistral_model || "mistral-small-latest"})`,
    deepl: "DeepL API",
    custom: t("route.custom", "Custom API"),
  };
  setText("engineBadge", map[id] || id);
}

export async function selectPillarEngineRoute(routeValue) {
  const menu = $("engineMenu");
  // Session-only override for this pillar: never mutate saved global Default Engine or Per-Action Routing on disk
  state.engineOverride[state.pillar] = routeValue === "default" ? null : routeValue;
  menu.classList.add("hidden");
  $("engineSwitcherBtn").setAttribute("aria-expanded", "false");
  updateEngineBadge();
  updatePillarUI();
  const hasText = Boolean($("draftInput")?.value.trim());
  const eff = effectiveEngineId();
  if (
    hasText &&
    eff !== "offline" &&
    (state.pillar !== "fix" || Boolean(state.lastResult) || Boolean(state.settings?.live_ai_enabled))
  ) {
    resetInFlightRequest();
    runPrimaryAction();
  }
}

export function renderEngineMenu() {
  const menu = $("engineMenu");
  menu.replaceChildren();
  const isAutoSelected = !state.engineOverride[state.pillar];
  const current = effectiveEngineId();

  const autoBtn = document.createElement("button");
  autoBtn.type = "button";
  autoBtn.className = `menu-item${isAutoSelected ? " active" : ""}`;
  autoBtn.setAttribute("role", "menuitem");
  const autoName = document.createElement("span");
  autoName.textContent = t("engine.autoDefault", "Auto (Default)");
  autoBtn.appendChild(autoName);
  if (isAutoSelected) {
    const mark = document.createElement("span");
    mark.textContent = "✓";
    autoBtn.appendChild(mark);
  }
  autoBtn.addEventListener("click", () => {
    selectPillarEngineRoute("default");
  });
  menu.appendChild(autoBtn);

  const autoSep = document.createElement("div");
  autoSep.className = "menu-sep";
  menu.appendChild(autoSep);

  const items = state.availableEngines.filter(
    (eng) =>
      (!eng.translate_only || state.pillar === "translate") &&
      (eng.id !== "offline" || state.pillar === "fix")
  );
  items.forEach((eng) => {
    const btn = document.createElement("button");
    btn.type = "button";
    const active = !isAutoSelected && eng.id === current;
    btn.className = `menu-item${active ? " active" : ""}`;
    btn.setAttribute("role", "menuitem");

    const name = document.createElement("span");
    name.textContent =
      eng.id === "offline" ? t("engine.offlineOnly", "Offline Only (0 ms)") : eng.label;
    btn.appendChild(name);

    if (active) {
      const mark = document.createElement("span");
      mark.textContent = "✓";
      btn.appendChild(mark);
    }

    btn.addEventListener("click", () => {
      // Update ONLY this pillar's per-action route — never overwrite the global Default Engine
      selectPillarEngineRoute(eng.id);
    });
    menu.appendChild(btn);
  });

  const sep = document.createElement("div");
  sep.className = "menu-sep";
  menu.appendChild(sep);

  const cfgBtn = document.createElement("button");
  cfgBtn.type = "button";
  cfgBtn.className = "menu-item";
  cfgBtn.setAttribute("role", "menuitem");
  cfgBtn.textContent = t("engine.configure", "Configure Engines…");
  cfgBtn.addEventListener("click", () => {
    menu.classList.add("hidden");
    $("engineSwitcherBtn").setAttribute("aria-expanded", "false");
    hudCallbacks.openSettings();
    const details = $("routingDetails");
    if (details) details.open = true;
    resizeWindowImmediate();
  });
  menu.appendChild(cfgBtn);
}

export function renderPresetsMenu() {
  const menu = $("presetsMenu");
  menu.replaceChildren();
  BUILTIN_PRESETS.forEach((preset) => {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "menu-item";
    btn.setAttribute("role", "menuitem");
    btn.textContent = preset.label;
    btn.addEventListener("click", () => {
      const pillarChanged = state.pillar !== preset.pillar;
      state.pillar = preset.pillar;
      state.tone = preset.tone;
      state.language = preset.lang;
      state.formality = preset.formality;
      syncControlSelections();
      updatePillarUI();
      if (state.settings?.remember_tone) {
        const next = structuredClone(state.settings);
        next.last_tone = state.tone;
        next.last_formality = state.formality;
        next.last_language = state.language;
        state.settings = next;
        invoke("lektor_save_settings", { nextSettings: next }).catch(() => {});
      }
      menu.classList.add("hidden");
      $("presetsBtn").setAttribute("aria-expanded", "false");
      handleControlChanged({ pillarChanged });
    });
    menu.appendChild(btn);
  });
}

export function syncControlSelections() {
  document.querySelectorAll(".subpill").forEach((b) => {
    b.classList.toggle("active", b.dataset.tone === state.tone);
  });
  document.querySelectorAll("#langSeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.lang === state.language);
  });
  document.querySelectorAll("#formalitySeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.formality === state.formality);
  });
}

export function updatePillarUI() {
  document.querySelectorAll("#hudView .pillar").forEach((btn) => {
    const active = btn.dataset.pillar === state.pillar;
    btn.classList.toggle("active", active);
    btn.setAttribute("aria-selected", String(active));
  });
  toggleHidden("rewriteTones", state.pillar !== "rewrite");
  toggleHidden("instructionRow", state.pillar !== "rewrite");
  toggleHidden("formalitySeg", state.pillar !== "translate");

  const engine = effectiveEngineId();
  const cta = $("primaryActionBtn");
  const aiPrefix = t("btn.aiPrefix", "AI");
  if (state.pillar === "fix") {
    cta.textContent = engine === "offline" ? t("tab.fix", "Fix") : `${aiPrefix} ${t("tab.fix", "Fix")}`;
  } else if (state.pillar === "translate") {
    cta.textContent = t("btn.translate", "Translate");
  } else {
    const toneKey =
      state.tone === "professional"
        ? "style.formal"
        : state.tone === "improve_clarity"
          ? "style.clarity"
          : `style.${state.tone}`;
    const label = t(toneKey, state.tone.charAt(0).toUpperCase() + state.tone.slice(1));
    cta.textContent = `${aiPrefix} ${label}`;
  }
  updateEngineBadge();
  updateCapabilityNotice();
  scheduleWindowResize();
}

export function updateLanguagePairButtons() {
  const p = (state.settings?.primary_language || "en").toLowerCase();
  const s = (state.settings?.secondary_language || "de").toLowerCase();
  const pBtn = $("langPrimaryBtn");
  const sBtn = $("langSecondaryBtn");
  pBtn.dataset.lang = p;
  pBtn.textContent = p.toUpperCase();
  sBtn.dataset.lang = s;
  sBtn.textContent = s.toUpperCase();
}

export function updateCapabilityNotice() {
  const notice = $("capabilityNotice");
  const engine = effectiveEngineId();
  if (state.pillar !== "fix" && engine === "offline") {
    notice.textContent = t(
      "notice.offlineAiRequired",
      "Rewrite and Translate need an AI engine — pick one from the top switcher or Settings."
    );
    notice.classList.remove("hidden");
    return;
  }
  const usesDeepL = state.pillar === "translate" && (engine === "deepl" || engine === "gateway:deepl");
  if (usesDeepL) {
    const targetLangs = [
      state.settings?.primary_language,
      state.settings?.secondary_language,
    ];
    const unsupported = state.languages.find(
      (l) => targetLangs.includes(l.code_str) && !l.deepl_target
    );
    if (unsupported) {
      notice.textContent = t(
        "notice.deeplUnsupported",
        "DeepL API does not support {lang} yet — switch Translate to an AI engine in Settings."
      ).replace("{lang}", unsupported.name);
      notice.classList.remove("hidden");
      return;
    }
  }
  notice.classList.add("hidden");
  notice.textContent = "";
}

function applySingleLocalHint(hint) {
  const draftEl = $("draftInput");
  const text = draftEl?.value || "";
  if (!text || !hint?.is_auto_fixable) return;
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  const bytes = enc.encode(text);
  if (
    typeof hint.start === "number" &&
    typeof hint.end === "number" &&
    hint.start >= 0 &&
    hint.end <= bytes.length &&
    hint.start <= hint.end &&
    dec.decode(bytes.slice(hint.start, hint.end)) === hint.original
  ) {
    const before = dec.decode(bytes.slice(0, hint.start));
    const after = dec.decode(bytes.slice(hint.end));
    draftEl.value = `${before}${hint.suggestion}${after}`;
  } else {
    const idx = text.indexOf(hint.original);
    if (idx === -1) return;
    draftEl.value = text.slice(0, idx) + hint.suggestion + text.slice(idx + hint.original.length);
  }
  state.lastSummonClipboard = "";
  state.lastResult = null;
  renderResult();
  updateCounter();
  scheduleLocalScan();
  scheduleLiveAi();
}

export function renderLocalHints(hints) {
  state.lastLocalHints = hints;
  const box = $("localHintsBox");
  const fixBtn = $("localFixBtn");
  box.replaceChildren();
  const fixable = hints.filter((h) => h.is_auto_fixable);
  if (state.pillar !== "fix" || hints.length === 0 || state.lastResult || state.isLoading) {
    box.classList.add("hidden");
    fixBtn.classList.add("hidden");
    scheduleWindowResize();
    return;
  }
  fixBtn.textContent = t("btn.fixAll", "Fix All ({count})").replace("{count}", String(fixable.length));
  fixBtn.classList.toggle("hidden", fixable.length === 0);

  hints.slice(0, 6).forEach((hint) => {
    const labelText = hint.suggestion
      ? `${hint.original} → ${hint.suggestion} (${hint.reason})`
      : `${hint.original} ✕ (${hint.reason})`;
    if (hint.is_auto_fixable) {
      const row = document.createElement("button");
      row.type = "button";
      row.className = "hint-item";
      const desc = document.createElement("span");
      desc.textContent = labelText;
      const tag = document.createElement("span");
      tag.className = "hint-apply-tag";
      tag.textContent = t("btn.fixHint", "Fix");
      row.append(desc, tag);
      row.addEventListener("click", () => applySingleLocalHint(hint));
      box.appendChild(row);
    } else {
      const row = document.createElement("div");
      row.className = "hint-item";
      const desc = document.createElement("span");
      desc.textContent = labelText;
      row.appendChild(desc);
      box.appendChild(row);
    }
  });
  box.classList.remove("hidden");
  scheduleWindowResize();
}

export function scheduleLocalScan() {
  if (localScanTimer) clearTimeout(localScanTimer);
  const seq = ++localScanSeq;
  localScanTimer = setTimeout(async () => {
    const text = $("draftInput").value;
    if (!text.trim() || state.pillar !== "fix") {
      if (seq === localScanSeq) renderLocalHints([]);
      return;
    }
    try {
      const out = await invoke("lektor_check_local", {
        text,
        language: state.language,
        includeFixed: false,
      });
      if (seq !== localScanSeq || $("draftInput").value !== text || state.pillar !== "fix") {
        return;
      }
      renderLocalHints(out.hints || []);
    } catch {
      if (seq === localScanSeq) renderLocalHints([]);
    }
  }, 140);
}

export function scheduleLiveAi() {
  if (liveAiTimer) clearTimeout(liveAiTimer);
  if (!state.settings?.live_ai_enabled) return;
  if (effectiveEngineId() === "offline") return;
  const text = $("draftInput").value.trim();
  if (text.length < 3) return;
  liveAiTimer = setTimeout(() => {
    liveAiTimer = null;
    if (state.activeView === "hudView" && $("draftInput")?.value.trim().length >= 3) {
      runPrimaryAction();
    }
  }, 450);
}

let streamTextNode = null;
let streamCaretNode = null;
let lastStreamScrollHeight = 0;
let streamPreviewRaf = 0;
const MAX_UNDO_HISTORY = 20;

function pushUndoHistory(item) {
  if (!item) return;
  state.undoStack.push(item);
  if (state.undoStack.length > MAX_UNDO_HISTORY) {
    state.undoStack.splice(0, state.undoStack.length - MAX_UNDO_HISTORY);
  }
}

export function scheduleStreamingPreview() {
  if (streamPreviewRaf) return;
  streamPreviewRaf = window.requestAnimationFrame(() => {
    streamPreviewRaf = 0;
    if (state.isLoading) {
      renderStreamingPreview();
    }
  });
}

export function renderStreamingPreview() {
  const sec = $("resultSection");
  const meta = $("resultMeta");
  const body = $("resultBody");
  const wasHidden = sec.classList.contains("hidden");
  const visibleStream = (state.streamingText || "").split("---EXPLAIN---")[0].trimEnd();

  if (wasHidden || !streamTextNode || body.firstChild !== streamTextNode) {
    meta.textContent = t("status.streaming", "● Streaming…");
    meta.classList.add("streaming-pill");
    if (state.pillar === "translate") {
      const p = (state.settings?.primary_language || "en").toUpperCase();
      const s = (state.settings?.secondary_language || "de").toUpperCase();
      setText(
        "resultTitle",
        t("result.translation", "Translation ({pair})").replace("{pair}", `${p} ⇄ ${s}`)
      );
    } else {
      setText("resultTitle", t("result.suggestedChanges", "Suggested Changes"));
    }
    streamTextNode = document.createTextNode(visibleStream || "…");
    streamCaretNode = document.createElement("span");
    streamCaretNode.className = "streaming-caret";
    body.replaceChildren(streamTextNode, streamCaretNode);
    $("localHintsBox").classList.add("hidden");
    $("localFixBtn").classList.add("hidden");
    $("explainList").classList.add("hidden");
    sec.classList.remove("hidden");
    lastStreamScrollHeight = body.scrollHeight || 0;
    resizeWindowImmediate();
    return;
  }

  // Hot streaming path: mutate existing text node in-place and resize only when height grows.
  const nextText = visibleStream || "…";
  if (streamTextNode.nodeValue !== nextText) {
    streamTextNode.nodeValue = nextText;
  }
  const curScrollH = body.scrollHeight || 0;
  if (Math.abs(curScrollH - lastStreamScrollHeight) > 2) {
    lastStreamScrollHeight = curScrollH;
    scheduleWindowResize();
  }
}

export function renderResult() {
  if (streamPreviewRaf) {
    window.cancelAnimationFrame(streamPreviewRaf);
    streamPreviewRaf = 0;
  }
  streamTextNode = null;
  streamCaretNode = null;
  lastStreamScrollHeight = 0;
  const sec = $("resultSection");
  const res = state.lastResult;
  const meta = $("resultMeta");
  meta.classList.remove("streaming-pill");
  if (!res) {
    sec.classList.add("hidden");
    renderLocalHints(state.lastLocalHints || []);
    resizeWindowImmediate();
    scheduleWindowResize();
    return;
  }
  $("localHintsBox").classList.add("hidden");
  $("localFixBtn").classList.add("hidden");
  meta.textContent = `${res.provider_label} · ${res.latency_ms} ms`;
  if (state.pillar === "translate") {
    const p = (state.settings?.primary_language || "en").toUpperCase();
    const s = (state.settings?.secondary_language || "de").toUpperCase();
    setText(
      "resultTitle",
      t("result.translation", "Translation ({pair})").replace("{pair}", `${p} ⇄ ${s}`)
    );
  } else {
    setText("resultTitle", t("result.suggestedChanges", "Suggested Changes"));
  }
  const body = $("resultBody");
  body.replaceChildren();

  const isDiff = state.diffMode === "diff" && Array.isArray(res.diff) && res.diff.length > 0;
  $("diffViewBtn").classList.toggle("active", isDiff);
  $("cleanViewBtn").classList.toggle("active", !isDiff);
  if (isDiff) {
    res.diff.forEach((seg) => {
      const span = document.createElement("span");
      if (seg.op === "delete") span.className = "diff-del";
      else if (seg.op === "insert") span.className = "diff-ins";
      span.textContent = seg.text;
      body.appendChild(span);
    });
  } else {
    body.textContent = res.rewritten_text;
  }

  const explainList = $("explainList");
  explainList.replaceChildren();
  if (Array.isArray(res.explanations) && res.explanations.length > 0) {
    res.explanations.forEach((item) => {
      const li = document.createElement("li");
      li.textContent = item;
      explainList.appendChild(li);
    });
    explainList.classList.remove("hidden");
  } else {
    explainList.classList.add("hidden");
  }

  toggleHidden("undoBtn", state.undoStack.length === 0);
  setText(
    "shortcutFooterHint",
    state.platform.is_wayland
      ? t("hint.applyWayland", "Ctrl+Shift+↵ Copy · Ctrl+V Paste")
      : t("hint.applyDesktop", "Ctrl+Shift+↵ Apply · Ctrl+↵ AI")
  );
  sec.classList.remove("hidden");
  resizeWindowImmediate();
  scheduleWindowResize();
}

function cancelPendingControlTrigger() {
  if (controlTriggerTimer) {
    clearTimeout(controlTriggerTimer);
    controlTriggerTimer = null;
  }
}

export function handleControlChanged({ pillarChanged = false, allowFixAuto = false } = {}) {
  cancelPendingControlTrigger();
  showError("");
  const text = $("draftInput")?.value || "";
  const hasText = Boolean(text.trim());
  const engine = effectiveEngineId();

  if (state.pillar === "fix") {
    if (pillarChanged) {
      resetInFlightRequest();
      if (state.lastResult) {
        state.lastResult = null;
        renderResult();
      }
    }
    scheduleLocalScan();
    if (hasText && (state.settings?.live_ai_enabled || allowFixAuto)) {
      if (engine !== "offline" || allowFixAuto) {
        controlTriggerTimer = setTimeout(() => {
          controlTriggerTimer = null;
          if (state.activeView === "hudView" && $("draftInput")?.value.trim()) {
            runPrimaryAction();
          }
        }, 140);
      }
    }
    return;
  }

  // Rewrite & Translate tabs: clear stale cross-pillar output and auto-trigger AI
  resetInFlightRequest();
  renderLocalHints([]);
  if (pillarChanged && state.lastResult) {
    state.lastResult = null;
    renderResult();
  }
  if (!hasText) {
    if (state.lastResult) {
      state.lastResult = null;
      renderResult();
    }
    return;
  }
  if (engine === "offline") {
    return;
  }
  controlTriggerTimer = setTimeout(() => {
    controlTriggerTimer = null;
    if (state.activeView === "hudView" && $("draftInput")?.value.trim()) {
      runPrimaryAction();
    }
  }, 140);
}

export function resetInFlightRequest() {
  cancelPendingControlTrigger();
  if (liveAiTimer) {
    clearTimeout(liveAiTimer);
    liveAiTimer = null;
  }
  const prevReqId = state.activeRequestId;
  state.activeRequestId += 1;
  if (state.isLoading) {
    invoke("lektor_cancel_rewrite", { requestId: prevReqId }).catch(() => {});
  }
  if (streamPreviewRaf) {
    window.cancelAnimationFrame(streamPreviewRaf);
    streamPreviewRaf = 0;
  }
  streamTextNode = null;
  streamCaretNode = null;
  lastStreamScrollHeight = 0;
  state.isLoading = false;
  state.streamingText = "";
  const cta = $("primaryActionBtn");
  if (cta) cta.disabled = false;
  ["applyResultBtn", "copyResultBtn", "useAsInputBtn"].forEach((id) => {
    const b = $(id);
    if (b) b.disabled = false;
  });
  $("resultMeta")?.classList.remove("streaming-pill");
  if (!state.lastResult) {
    $("resultSection")?.classList.add("hidden");
  }
}

export async function runPrimaryAction() {
  cancelPendingControlTrigger();
  if (liveAiTimer) {
    clearTimeout(liveAiTimer);
    liveAiTimer = null;
  }
  showError("");
  const text = $("draftInput").value;
  if (!text.trim()) {
    showError(t("err.enterTextFirst", "Enter or paste text first."));
    return;
  }

  const engine = effectiveEngineId();
  if (state.pillar === "fix" && engine === "offline") {
    try {
      const out = await invoke("lektor_check_local", { text, language: state.language });
      if (state.lastResult) pushUndoHistory(state.lastResult);
      state.lastResult = {
        rewritten_text: out.fixed_text,
        diff: [],
        explanations: (out.hints || []).map((h) => h.reason),
        provider_label: "Offline (0 ms)",
        latency_ms: 0,
      };
      state.diffMode = "clean";
      renderResult();
    } catch (err) {
      showError(err);
    }
    return;
  }

  if (state.isLoading) {
    const prevReqId = state.activeRequestId;
    invoke("lektor_cancel_rewrite", { requestId: prevReqId }).catch(() => {});
  }
  const reqId = ++state.activeRequestId;
  const cta = $("primaryActionBtn");
  const prevLabel = cta.textContent;
  state.isLoading = true;
  cta.disabled = true;
  ["applyResultBtn", "copyResultBtn", "useAsInputBtn"].forEach((id) => {
    const b = $(id);
    if (b) b.disabled = true;
  });
  state.streamingText = "";
  renderStreamingPreview();
  try {
    const out = await invoke("lektor_rewrite", {
      input: {
        text,
        mode: activeMode(),
        language: state.language,
        formality: state.formality,
        explain: state.explain,
        instruction: state.pillar === "rewrite" ? $("instructionInput").value.trim() : "",
        engine_override: state.engineOverride[state.pillar],
      },
      requestId: reqId,
    });
    if (reqId !== state.activeRequestId || $("draftInput").value !== text) return;
    if (state.lastResult) pushUndoHistory(state.lastResult);
    state.lastResult = out;
    state.diffMode = state.pillar === "translate" ? "clean" : "diff";
    renderResult();
  } catch (err) {
    if (reqId !== state.activeRequestId) return;
    $("resultMeta").classList.remove("streaming-pill");
    if (!state.lastResult) $("resultSection").classList.add("hidden");
    else renderResult();
    showError(err);
  } finally {
    if (reqId === state.activeRequestId) {
      state.isLoading = false;
      cta.disabled = false;
      cta.textContent = prevLabel;
      ["applyResultBtn", "copyResultBtn", "useAsInputBtn"].forEach((id) => {
        const b = $(id);
        if (b) b.disabled = false;
      });
      if (!state.lastResult) renderLocalHints(state.lastLocalHints || []);
      updatePillarUI();
    }
  }
}
