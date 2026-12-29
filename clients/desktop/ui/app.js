// Lektor Desktop UI — Zero-framework pure-DOM controller (SEC-06 compliant).

const invoke = (cmd, args = {}) => {
  const api = window.__TAURI__?.core?.invoke;
  if (typeof api !== "function") {
    return Promise.reject(new Error("Tauri IPC bridge unavailable."));
  }
  return api(cmd, args);
};

const BUILTIN_PRESETS = [
  { id: "de-email", label: "German Email (Sie)", pillar: "rewrite", tone: "professional", lang: "de", formality: "formal" },
  { id: "de-chat", label: "German Chat (du)", pillar: "rewrite", tone: "casual", lang: "de", formality: "informal" },
  { id: "en-concise", label: "Concise Update (EN)", pillar: "rewrite", tone: "concise", lang: "en", formality: "auto" },
  { id: "academic", label: "Academic Paper", pillar: "rewrite", tone: "academic", lang: "auto", formality: "formal" },
];

const state = {
  pillar: "fix",
  tone: "rephrase",
  language: "auto",
  formality: "auto",
  explain: false,
  diffMode: "diff",
  isPinned: true,
  isLoading: false,
  activeRequestId: 0,
  updateAvailableUrl: "",
  lastSummonClipboard: "",
  settings: null,
  hasKeys: {},
  languages: [],
  availableEngines: [],
  gatewayProviders: [],
  savedGatewayProviders: null,
  engineOverride: { fix: null, rewrite: null, translate: null },
  platform: {
    os: "linux",
    is_wayland: false,
    version: "0.8.2",
    shortcut_prefix: "Alt+Shift",
    can_setup_gnome_shortcuts: false,
    gnome_shortcuts_installed: false,
    cli_command: "lektor-desktop",
  },
  lastResult: null,
  streamingText: "",
  lastLocalHints: [],
  undoStack: [],
  draftSettings: null,
  pendingRouteKeys: {},
  routeTestResults: {},
  onboardChoice: "offline",
  onboardStep: 0,
  activeView: "hudView",
  locale: {},
};

const $ = (id) => document.getElementById(id);

function t(key, fallback) {
  return (state.locale && state.locale[key]) || fallback;
}

function setText(id, text) {
  const el = $(id);
  if (el) el.textContent = text;
}

function formatConnectedProviders(count) {
  if (count === 1) return t("status.connectedProviderOne", "● Connected · 1 provider");
  return t("status.connectedProviders", "● Connected · {n} providers").replace("{n}", String(count));
}

function formatConnectedModels(count) {
  if (count === 1) return t("status.connectedModelOne", "● Connected (1 model)");
  return t("status.connectedModels", "● Connected ({n} models)").replace("{n}", String(count));
}

function formatLocalModels(name, count) {
  const tpl =
    count === 1
      ? t("status.localModelOne", "● {name} · 1 model")
      : t("status.localModels", "● {name} · {n} models");
  return tpl.replace("{name}", name).replace("{n}", String(count));
}

function setStatus(id, text, kind = "") {
  const el = $(id);
  if (!el) return;
  el.textContent = text || "";
  el.classList.toggle("status-ok", kind === "ok");
  el.classList.toggle("status-err", kind === "err");
}

function formatGatewayProviderLabel(p) {
  const base = (p.label || "").trim() || (p.id || "").trim();
  const model = (p.model || "").trim();
  if (!model || base.toLowerCase().includes(model.toLowerCase())) {
    return base;
  }
  return `${base} (${model})`;
}

function syncPinButton() {
  const btn = $("pinBtn");
  if (!btn) return;
  btn.classList.toggle("active-accent", state.isPinned);
  btn.setAttribute("aria-pressed", String(state.isPinned));
  btn.title = state.isPinned
    ? t("tooltip.unpin", "Pinned on top — click to auto-hide when clicking another app")
    : t("tooltip.pin", "Auto-hides when clicking away — click to pin window on top");
}

function toggleHidden(id, hide) {
  const el = $(id);
  if (el) el.classList.toggle("hidden", Boolean(hide));
}

function showError(message) {
  const banner = $("errorBanner");
  if (!banner) return;
  if (!message) {
    banner.textContent = "";
    banner.classList.add("hidden");
    scheduleWindowResize();
    return;
  }
  banner.textContent = String(message);
  banner.classList.remove("hidden");
  scheduleWindowResize();
}

function showSettingsError(message) {
  const banner = $("settingsErrorBanner");
  if (!banner) return;
  if (!message) {
    banner.textContent = "";
    banner.classList.add("hidden");
    scheduleWindowResize();
    return;
  }
  banner.textContent = String(message);
  banner.classList.remove("hidden");
  scheduleWindowResize();
}

function applyTheme(themeChoice) {
  const valid = themeChoice === "dark" || themeChoice === "light" ? themeChoice : "auto";
  document.documentElement.setAttribute("data-theme", valid);
}

function activeMode() {
  if (state.pillar === "fix") return "fix_grammar";
  if (state.pillar === "translate") return "translate";
  return state.tone;
}

function effectiveEngineId() {
  const ov = state.engineOverride[state.pillar];
  if (ov) return ov;
  const routed = state.settings?.routing?.[state.pillar];
  const base = routed && routed !== "default" ? routed : state.settings?.default_engine || "offline";
  if (base === "gateway" && state.gatewayProviders.length > 0) {
    const chosen = state.settings?.gateway_provider?.trim();
    if (chosen && state.gatewayProviders.some((p) => p.id === chosen)) {
      return `gateway:${chosen}`;
    }
    const def = state.gatewayProviders.find((p) => p.is_default) || state.gatewayProviders[0];
    if (def) return `gateway:${def.id}`;
  }
  return base;
}

function updateCounter() {
  const text = $("draftInput").value;
  const words = text.trim() ? text.trim().split(/\s+/).length : 0;
  setText("counterLabel", `${words}w · ${text.length}c`);
}

function updateEngineBadge() {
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

async function selectPillarEngineRoute(routeValue) {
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

function renderEngineMenu() {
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
    openSettings();
    const details = $("routingDetails");
    if (details) details.open = true;
    resizeWindowImmediate();
  });
  menu.appendChild(cfgBtn);
}

function renderPresetsMenu() {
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

function syncControlSelections() {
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

function updatePillarUI() {
  document.querySelectorAll(".pillar").forEach((btn) => {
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

function updateLanguagePairButtons() {
  const p = (state.settings?.primary_language || "en").toLowerCase();
  const s = (state.settings?.secondary_language || "de").toLowerCase();
  const pBtn = $("langPrimaryBtn");
  const sBtn = $("langSecondaryBtn");
  pBtn.dataset.lang = p;
  pBtn.textContent = p.toUpperCase();
  sBtn.dataset.lang = s;
  sBtn.textContent = s.toUpperCase();
}

function updateCapabilityNotice() {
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
  state.lastResult = null;
  renderResult();
  updateCounter();
  scheduleLocalScan();
  scheduleLiveAi();
}

function renderLocalHints(hints) {
  state.lastLocalHints = hints;
  const box = $("localHintsBox");
  const fixBtn = $("localFixBtn");
  box.replaceChildren();
  const fixable = hints.filter((h) => h.is_auto_fixable);
  if (state.pillar !== "fix" || hints.length === 0) {
    box.classList.add("hidden");
    fixBtn.classList.add("hidden");
    scheduleWindowResize();
    return;
  }
  fixBtn.textContent = t("btn.fixAll", "Fix All ({count})").replace("{count}", String(fixable.length));
  fixBtn.classList.toggle("hidden", fixable.length === 0);

  hints.slice(0, 6).forEach((hint) => {
    if (hint.is_auto_fixable) {
      const row = document.createElement("button");
      row.type = "button";
      row.className = "hint-item";
      const desc = document.createElement("span");
      desc.textContent = `${hint.original} → ${hint.suggestion} (${hint.reason})`;
      const tag = document.createElement("span");
      tag.className = "hint-apply-tag";
      tag.textContent = t("tab.fix", "Fix");
      row.append(desc, tag);
      row.addEventListener("click", () => applySingleLocalHint(hint));
      box.appendChild(row);
    } else {
      const row = document.createElement("div");
      row.className = "hint-item";
      const desc = document.createElement("span");
      desc.textContent = `${hint.original} → ${hint.suggestion} (${hint.reason})`;
      row.appendChild(desc);
      box.appendChild(row);
    }
  });
  box.classList.remove("hidden");
  scheduleWindowResize();
}

let localScanTimer = null;
let localScanSeq = 0;
function scheduleLocalScan() {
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

let liveAiTimer = null;
function scheduleLiveAi() {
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

function renderStreamingPreview() {
  const sec = $("resultSection");
  const meta = $("resultMeta");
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
  const body = $("resultBody");
  body.replaceChildren();
  const visibleStream = (state.streamingText || "").split("---EXPLAIN---")[0].trimEnd();
  const textNode = document.createTextNode(visibleStream || "…");
  const caret = document.createElement("span");
  caret.className = "streaming-caret";
  body.append(textNode, caret);
  $("explainList").classList.add("hidden");
  sec.classList.remove("hidden");
  resizeWindowImmediate();
}

function renderResult() {
  const sec = $("resultSection");
  const res = state.lastResult;
  const meta = $("resultMeta");
  meta.classList.remove("streaming-pill");
  if (!res) {
    sec.classList.add("hidden");
    resizeWindowImmediate();
    scheduleWindowResize();
    return;
  }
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

let controlTriggerTimer = null;
function cancelPendingControlTrigger() {
  if (controlTriggerTimer) {
    clearTimeout(controlTriggerTimer);
    controlTriggerTimer = null;
  }
}

function handleControlChanged({ pillarChanged = false, allowFixAuto = false } = {}) {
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

function resetInFlightRequest() {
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
  state.isLoading = false;
  state.streamingText = "";
  const cta = $("primaryActionBtn");
  if (cta) cta.disabled = false;
  ["applyResultBtn", "copyResultBtn", "useAsInputBtn"].forEach((id) => {
    const b = $(id);
    if (b) b.disabled = false;
  });
  $("resultMeta")?.classList.remove("streaming-pill");
}

async function runPrimaryAction() {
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
      if (state.lastResult) state.undoStack.push(state.lastResult);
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
    if (state.lastResult) state.undoStack.push(state.lastResult);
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
      updatePillarUI();
    }
  }
}

function populateLanguageSelects() {
  const pSel = $("primaryLangSelect");
  const sSel = $("secondaryLangSelect");
  pSel.replaceChildren();
  sSel.replaceChildren();
  state.languages.forEach((lang) => {
    const opt1 = document.createElement("option");
    opt1.value = lang.code_str;
    opt1.textContent = `${lang.name} (${lang.native_name})`;
    pSel.appendChild(opt1);

    const opt2 = document.createElement("option");
    opt2.value = lang.code_str;
    opt2.textContent = `${lang.name} (${lang.native_name})`;
    sSel.appendChild(opt2);
  });
}

const SVG_NS = "http://www.w3.org/2000/svg";

const ROUTE_PROVIDER_META = {
  gateway: {
    label: "Self-Hosted Gateway",
    defaultUrl: "",
    defaultModel: "",
    urlField: "gateway_url",
    modelField: null,
    slot: "gateway",
    urlLabel: "Gateway URL",
    urlPlaceholder: "https://your-gateway.example.com",
    keyLabel: "Bearer API Key",
    keyPlaceholderKey: "placeholder.gatewayKey",
    keyPlaceholderFallback: "Paste LEKTOR_API_KEY…",
  },
  local: {
    label: "Local AI",
    defaultUrl: "",
    defaultModel: "",
    urlField: "local_base_url",
    modelField: "local_model",
    slot: null,
    urlLabel: "Base URL",
    urlPlaceholder: "http://127.0.0.1:11434/v1",
    modelPlaceholder: "qwen2.5:7b-instruct",
  },
  deepl: {
    label: "DeepL API",
    defaultUrl: "",
    defaultModel: "",
    urlField: "deepl_base_url",
    modelField: null,
    slot: "deepl",
    urlLabel: "Endpoint (optional)",
    urlPlaceholder: "Auto (Free :fx / Pro)",
    keyLabel: "API Key (Free :fx or Pro)",
    keyPlaceholderKey: "placeholder.deeplKey",
    keyPlaceholderFallback: "Paste DeepL API key…",
  },
  gemini: {
    label: "Gemini",
    defaultUrl: "https://generativelanguage.googleapis.com/v1beta/openai",
    defaultModel: "gemini-flash-lite-latest",
    urlField: "gemini_base_url",
    modelField: "gemini_model",
    slot: "gemini",
    urlLabel: "Base URL",
    urlPlaceholder: "https://generativelanguage.googleapis.com/v1beta/openai",
    modelPlaceholder: "gemini-flash-lite-latest",
    keyLabel: "Gemini API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Gemini API key…",
  },
  claude: {
    label: "Claude",
    defaultUrl: "https://api.anthropic.com",
    defaultModel: "claude-3-5-haiku-latest",
    urlField: "claude_base_url",
    modelField: "claude_model",
    slot: "claude",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.anthropic.com",
    modelPlaceholder: "claude-3-5-haiku-latest",
    keyLabel: "Claude API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Claude API key…",
  },
  openai: {
    label: "OpenAI",
    defaultUrl: "https://api.openai.com/v1",
    defaultModel: "gpt-4o-mini",
    urlField: "openai_base_url",
    modelField: "openai_model",
    slot: "openai",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.openai.com/v1",
    modelPlaceholder: "gpt-4o-mini",
    keyLabel: "OpenAI API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste OpenAI API key…",
  },
  mistral: {
    label: "Mistral",
    defaultUrl: "https://api.mistral.ai/v1",
    defaultModel: "mistral-small-latest",
    urlField: "mistral_base_url",
    modelField: "mistral_model",
    slot: "mistral",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.mistral.ai/v1",
    modelPlaceholder: "mistral-small-latest",
    keyLabel: "Mistral API Key",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Paste Mistral API key…",
  },
  custom: {
    label: "Custom API",
    defaultUrl: "",
    defaultModel: "",
    urlField: "custom_base_url",
    modelField: "custom_model",
    slot: "custom",
    urlLabel: "Base URL",
    urlPlaceholder: "https://api.example.com/v1",
    modelPlaceholder: "Model ID",
    keyLabel: "API Key (optional)",
    keyPlaceholderKey: "placeholder.apiKey",
    keyPlaceholderFallback: "Optional Bearer key…",
  },
};

function createResetIconSvg() {
  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("class", "ico ico-xs");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.5");
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS(SVG_NS, "path");
  path.setAttribute("d", "M3.5 8a4.5 4.5 0 1 0 1.2-3.1L3 6.5M3 3.5v3h3");
  path.setAttribute("stroke-linecap", "round");
  path.setAttribute("stroke-linejoin", "round");
  svg.appendChild(path);
  return svg;
}

function getPersistedStatus(route) {
  const live = state.routeTestResults[route];
  if (live?.text) return live;
  const saved = state.draftSettings?.verified_statuses?.[route];
  if (saved) return { text: saved.startsWith("●") ? saved : `● ${saved}`, kind: "ok" };
  if (route === "gateway" && state.gatewayProviders.length > 0) {
    return { text: formatConnectedProviders(state.gatewayProviders.length), kind: "ok" };
  }
  return null;
}

function recordVerifiedStatus(route, message, models = null) {
  const cleanMsg = String(message || "").trim();
  const formatted = cleanMsg.startsWith("●") ? cleanMsg : `● ${cleanMsg}`;
  state.routeTestResults[route] = { text: formatted, kind: "ok" };
  if (state.draftSettings) {
    if (!state.draftSettings.verified_statuses) state.draftSettings.verified_statuses = {};
    state.draftSettings.verified_statuses[route] = cleanMsg.replace(/^●\s*/, "");
    if (Array.isArray(models) && models.length > 0) {
      if (!state.draftSettings.fetched_models) state.draftSettings.fetched_models = {};
      state.draftSettings.fetched_models[route] = models;
    }
  }
}

function clearVerifiedStatus(route) {
  delete state.routeTestResults[route];
  if (state.draftSettings?.verified_statuses) {
    delete state.draftSettings.verified_statuses[route];
  }
}

function countConnectedProviders(s) {
  const cfg = s || state.draftSettings || state.settings;
  if (!cfg) return 0;
  let total = 0;
  const gwUrl = (cfg.gateway_url || "").trim();
  const gwActive =
    gwUrl &&
    (state.gatewayProviders.length > 0 ||
      Boolean(state.hasKeys.gateway) ||
      Boolean((state.pendingRouteKeys.gateway || "").trim()) ||
      Boolean(cfg.verified_statuses?.gateway));
  if (gwActive) {
    total += Math.max(state.gatewayProviders.length, 1);
  }
  if ((cfg.local_base_url || "").trim() && (cfg.local_model || "").trim()) {
    total += 1;
  }
  for (const keySlot of ["gemini", "claude", "openai", "mistral", "deepl"]) {
    if (
      Boolean(state.hasKeys[keySlot]) ||
      Boolean((state.pendingRouteKeys[keySlot] || "").trim()) ||
      Boolean(cfg.verified_statuses?.[keySlot])
    ) {
      total += 1;
    }
  }
  if ((cfg.custom_base_url || "").trim()) {
    total += 1;
  }
  return total;
}

function refreshDefaultEngineStatusBadge() {
  const engine = $("engineSelect")?.value || state.draftSettings?.default_engine || "offline";
  const totalConnected = countConnectedProviders(state.draftSettings);
  const pill = $("connectedEnginesPill");
  if (pill) {
    if (totalConnected > 1) {
      pill.textContent = t("status.activeEngines", "● {n} engines active").replace(
        "{n}",
        String(totalConnected)
      );
      pill.classList.remove("hidden");
    } else {
      pill.textContent = "";
      pill.classList.add("hidden");
    }
  }
  const live = state.routeTestResults[engine];
  if (live?.kind === "err") {
    setStatus("testStatusLabel", live.text, "err");
    return;
  }
  if (engine === "gateway" && state.gatewayProviders.length > 0) {
    setStatus("testStatusLabel", formatConnectedProviders(state.gatewayProviders.length), "ok");
    return;
  }
  const persisted = getPersistedStatus(engine);
  if (persisted?.text) {
    setStatus("testStatusLabel", persisted.text, persisted.kind);
    return;
  }
  setStatus("testStatusLabel", "");
}

function populateCloudModelsSelect(engine) {
  const row = $("cloudModelsRow");
  const sel = $("cloudModelSelect");
  if (!row || !sel) return;
  const models = state.draftSettings?.fetched_models?.[engine] || [];
  sel.replaceChildren();
  if (!models.length) {
    row.classList.add("hidden");
    return;
  }
  models.forEach((m) => {
    const opt = document.createElement("option");
    opt.value = m;
    opt.textContent = m;
    sel.appendChild(opt);
  });
  const current = $("cloudModel")?.value.trim();
  if (current && models.includes(current)) {
    sel.value = current;
  } else if (!current && models.length > 0) {
    sel.value = models[0];
    $("cloudModel").value = models[0];
    const mf = ROUTE_PROVIDER_META[engine]?.modelField;
    if (state.draftSettings && mf) state.draftSettings[mf] = models[0];
  }
  row.classList.remove("hidden");
}

function updateEngineFieldVisibility(engine) {
  const isOffline = engine === "offline";
  const isLocal = engine === "local";
  toggleHidden("localFields", !isLocal);
  toggleHidden("detectLocalBtn", !isLocal);
  toggleHidden("testEngineBtn", isOffline);
  toggleHidden("resetEngineBtn", isOffline);
  $("engineSelectRow")?.classList.toggle("single-col", !isLocal);
  toggleHidden("gatewayFields", engine !== "gateway");
  const isCloud = ["gemini", "claude", "openai", "mistral", "custom"].includes(engine);
  toggleHidden("cloudFields", !isCloud);

  if (state.draftSettings && isLocal) {
    const localModels = state.draftSettings.fetched_models?.local || [];
    const sel = $("localModelSelect");
    if (sel) {
      sel.replaceChildren();
      localModels.forEach((m) => {
        const opt = document.createElement("option");
        opt.value = m;
        opt.textContent = m;
        sel.appendChild(opt);
      });
      if ($("localModel").value && localModels.includes($("localModel").value)) {
        sel.value = $("localModel").value;
      }
      toggleHidden("localModelsRow", localModels.length === 0);
    }
  }

  if (state.draftSettings && isCloud) {
    const meta = ROUTE_PROVIDER_META[engine];
    $("cloudBaseUrl").value = state.draftSettings[meta.urlField] || meta.defaultUrl || "";
    $("cloudBaseUrl").placeholder = meta.urlPlaceholder || "https://api.example.com/v1";
    $("cloudModel").value = state.draftSettings[meta.modelField] || "";
    $("cloudModel").placeholder = meta.modelPlaceholder || "Model ID";
    setText("cloudKeyLabel", meta.keyLabel || "API Key");
    $("cloudKey").value = state.pendingRouteKeys[engine] || "";
    const hasCloud = Boolean(state.hasKeys[engine]);
    $("cloudKey").placeholder = hasCloud
      ? "••••••••••••••••••••••••••••"
      : t(meta.keyPlaceholderKey || "placeholder.apiKey", meta.keyPlaceholderFallback || "Paste API key…");
    setText(
      "cloudKeyStatus",
      hasCloud ? t("settings.keyStored", "● Encrypted in Credential Vault") : t("settings.noKeySaved", "No key saved")
    );
    toggleHidden("clearCloudKeyBtn", !hasCloud);
    populateCloudModelsSelect(engine);
  }
  refreshDefaultEngineStatusBadge();
  renderRoutedCredentials();
}

function renderProtectedTerms(terms) {
  const wrap = $("termsChips");
  wrap.replaceChildren();
  const tpl = t(
    "settings.protectedTermsSub",
    "Never flagged locally or altered/translated by AI ({count}/50)"
  );
  setText("termsSubLabel", tpl.replace("{count}", String(terms.length)));
  terms.forEach((term) => {
    const chip = document.createElement("span");
    chip.className = "chip";
    const lbl = document.createElement("span");
    lbl.textContent = term;
    const rm = document.createElement("button");
    rm.type = "button";
    rm.className = "chip-remove";
    rm.textContent = "✕";
    rm.addEventListener("click", () => {
      state.draftSettings.protected_terms = state.draftSettings.protected_terms.filter(
        (item) => item !== term
      );
      renderProtectedTerms(state.draftSettings.protected_terms);
      scheduleWindowResize();
    });
    chip.append(lbl, rm);
    wrap.appendChild(chip);
  });
  scheduleWindowResize();
}

function populateGatewayProviderSelect(selectedId) {
  const row = $("gatewayProviderRow");
  const sel = $("gatewayProviderSelect");
  sel.replaceChildren();
  const autoOpt = document.createElement("option");
  autoOpt.value = "";
  autoOpt.textContent = t("engine.serverDefault", "Auto (Server Default)");
  sel.appendChild(autoOpt);

  if (!state.gatewayProviders.length) {
    row.classList.add("hidden");
    scheduleWindowResize();
    return;
  }
  const seen = new Set();
  state.gatewayProviders.forEach((p) => {
    if (seen.has(p.id)) return;
    seen.add(p.id);
    const opt = document.createElement("option");
    opt.value = p.id;
    opt.textContent = formatGatewayProviderLabel(p);
    sel.appendChild(opt);
  });
  sel.value = selectedId || "";
  row.classList.remove("hidden");
  scheduleWindowResize();
}

let saveFeedbackTimer = null;
function showSaveFeedback(ok) {
  if (saveFeedbackTimer) clearTimeout(saveFeedbackTimer);
  const topBtn = $("settingsBtn");
  toggleHidden("settingsGearIcon", true);
  toggleHidden("settingsCheckIcon", false);
  topBtn.classList.toggle("flash-ok", ok);
  saveFeedbackTimer = setTimeout(() => {
    saveFeedbackTimer = null;
    topBtn.classList.remove("flash-ok");
    if (state.activeView !== "settingsView") {
      toggleHidden("settingsGearIcon", false);
      toggleHidden("settingsCheckIcon", true);
    }
  }, 1600);
}

function collectActiveRoutedProviders() {
  const seen = new Set();
  const out = [];
  ["routeFix", "routeRewrite", "routeTranslate"].forEach((id) => {
    const raw = $(id)?.value || "default";
    const normalized = raw.startsWith("gateway:") ? "gateway" : raw;
    if (
      normalized === "default" ||
      normalized === "offline" ||
      !(normalized in ROUTE_PROVIDER_META) ||
      seen.has(normalized)
    ) {
      return;
    }
    seen.add(normalized);
    out.push(normalized);
  });
  return out;
}

function makeLabeledSubField(labelText, inputEl) {
  const label = document.createElement("label");
  label.className = "small-field";
  const span = document.createElement("span");
  span.textContent = labelText;
  label.append(span, inputEl);
  return label;
}

function renderRoutedCredentials() {
  const wrap = $("routedCredentialsWrap");
  if (!wrap || !state.draftSettings) return;
  const routes = collectActiveRoutedProviders();
  wrap.replaceChildren();
  if (!routes.length) {
    wrap.classList.add("hidden");
    scheduleWindowResize();
    return;
  }

  const defaultEng = $("engineSelect")?.value || state.draftSettings.default_engine;

  routes.forEach((route) => {
    const meta = ROUTE_PROVIDER_META[route];
    const displayName =
      route === "local"
        ? t("onboarding.optLocalTitle", meta.label)
        : route === "gateway"
          ? t("route.gateway", meta.label)
          : route === "custom"
            ? t("route.custom", meta.label)
            : meta.label;

    if (route === defaultEng) {
      const row = document.createElement("div");
      row.className = "route-inherit-row";
      const left = document.createElement("div");
      left.className = "route-inherit-left";
      const title = document.createElement("span");
      title.className = "subcard-title";
      title.textContent = displayName;
      const hint = document.createElement("span");
      hint.className = "muted";
      hint.textContent = t("route.usesDefaultAbove", "· Uses Default Engine above");
      left.append(title, hint);
      row.appendChild(left);
      const inheritStatus = getPersistedStatus(route);
      if (inheritStatus?.text) {
        const st = document.createElement("span");
        st.className = `muted status-ellipsis${inheritStatus.kind === "ok" ? " status-ok" : inheritStatus.kind === "err" ? " status-err" : ""}`;
        st.textContent = inheritStatus.text;
        row.appendChild(st);
      }
      wrap.appendChild(row);
      return;
    }

    // Seed official default URL into draftSettings when a route is actively chosen (prevents P0 blank-URL save)
    if (!state.draftSettings[meta.urlField] && meta.defaultUrl) {
      state.draftSettings[meta.urlField] = meta.defaultUrl;
      if (route === "gateway") $("gatewayUrl").value = meta.defaultUrl;
      if (route === "local") $("localBaseUrl").value = meta.defaultUrl;
    }

    const card = document.createElement("div");
    card.className = "route-subcard";

    // Header: Provider Title + Status + [Test] + [↺]
    const head = document.createElement("div");
    head.className = "card-head";
    const title = document.createElement("span");
    title.className = "subcard-title";
    title.textContent = displayName;

    const actions = document.createElement("div");
    actions.className = "settings-header-actions";
    const statusSpan = document.createElement("span");
    statusSpan.className = "muted status-ellipsis";
    const prevStatus = getPersistedStatus(route);
    if (prevStatus?.text) {
      statusSpan.textContent = prevStatus.text;
      statusSpan.classList.toggle("status-ok", prevStatus.kind === "ok");
      statusSpan.classList.toggle("status-err", prevStatus.kind === "err");
    }

    const testBtn = document.createElement("button");
    testBtn.type = "button";
    testBtn.className = "glass-btn mini-btn";
    testBtn.textContent = t("btn.test", "Test");

    const resetBtn = document.createElement("button");
    resetBtn.type = "button";
    resetBtn.className = "icon-btn icon-btn-sm";
    resetBtn.title = t("route.resetFields", "Reset {name} fields to defaults").replace("{name}", displayName);
    resetBtn.appendChild(createResetIconSvg());

    actions.append(statusSpan, testBtn, resetBtn);
    head.append(title, actions);
    card.appendChild(head);

    let urlInput = null;
    let modelInput = null;
    let keyInput = null;

    const buildUrlInput = () => {
      const inp = document.createElement("input");
      inp.type = "url";
      inp.className = "text-input";
      inp.placeholder = meta.urlPlaceholder || meta.defaultUrl || "https://…";
      inp.value = state.draftSettings[meta.urlField] || meta.defaultUrl || "";
      inp.addEventListener("input", () => {
        state.draftSettings[meta.urlField] = inp.value.trim();
        clearVerifiedStatus(route);
        statusSpan.textContent = "";
        statusSpan.classList.remove("status-ok", "status-err");
        if (route === "gateway") $("gatewayUrl").value = inp.value;
        if (route === "local") $("localBaseUrl").value = inp.value;
        refreshDefaultEngineStatusBadge();
      });
      return inp;
    };

    const buildModelInput = () => {
      const inp = document.createElement("input");
      inp.type = "text";
      inp.className = "text-input";
      inp.placeholder = meta.modelPlaceholder || "Model ID";
      inp.value = state.draftSettings[meta.modelField] || "";
      inp.addEventListener("input", () => {
        state.draftSettings[meta.modelField] = inp.value.trim();
        if (route === "local") $("localModel").value = inp.value;
        refreshDefaultEngineStatusBadge();
      });
      return inp;
    };

    const buildLiveModelPicker = (targetInput) => {
      const models = state.draftSettings.fetched_models?.[route] || [];
      if (!models.length || !meta.modelField) return null;
      const sel = document.createElement("select");
      sel.className = "select-input";
      models.forEach((m) => {
        const opt = document.createElement("option");
        opt.value = m;
        opt.textContent = m;
        sel.appendChild(opt);
      });
      if (targetInput.value && models.includes(targetInput.value)) {
        sel.value = targetInput.value;
      }
      sel.addEventListener("change", () => {
        if (!sel.value) return;
        targetInput.value = sel.value;
        state.draftSettings[meta.modelField] = sel.value;
        if (route === "local") $("localModel").value = sel.value;
      });
      return makeLabeledSubField(t("settings.liveModels", "Live Models"), sel);
    };

    const buildKeyInput = () => {
      const inp = document.createElement("input");
      inp.type = "password";
      inp.autocomplete = "off";
      inp.className = "text-input";
      const hasSaved = Boolean(meta.slot && state.hasKeys[meta.slot]);
      inp.placeholder = hasSaved
        ? "••••••••••••••••••••••••••••"
        : t(meta.keyPlaceholderKey || "placeholder.apiKey", meta.keyPlaceholderFallback || "Paste API key…");
      inp.value = state.pendingRouteKeys[route] || "";
      inp.addEventListener("input", () => {
        state.pendingRouteKeys[route] = inp.value;
        clearVerifiedStatus(route);
        statusSpan.textContent = "";
        statusSpan.classList.remove("status-ok", "status-err");
        if (route === "gateway") $("gatewayKey").value = inp.value;
        refreshDefaultEngineStatusBadge();
      });
      return inp;
    };

    if (route === "gateway" || route === "deepl") {
      const grid = document.createElement("div");
      grid.className = "field-grid";
      urlInput = buildUrlInput();
      keyInput = buildKeyInput();
      grid.append(
        makeLabeledSubField(meta.urlLabel, urlInput),
        makeLabeledSubField(meta.keyLabel, keyInput)
      );
      card.appendChild(grid);
    } else if (route === "local") {
      const grid = document.createElement("div");
      grid.className = "field-grid";
      urlInput = buildUrlInput();
      modelInput = buildModelInput();
      grid.append(
        makeLabeledSubField(meta.urlLabel, urlInput),
        makeLabeledSubField("Model", modelInput)
      );
      card.appendChild(grid);
      const picker = buildLiveModelPicker(modelInput);
      if (picker) card.appendChild(picker);
    } else {
      const grid = document.createElement("div");
      grid.className = "field-grid";
      urlInput = buildUrlInput();
      modelInput = buildModelInput();
      grid.append(
        makeLabeledSubField(meta.urlLabel, urlInput),
        makeLabeledSubField("Model", modelInput)
      );
      card.appendChild(grid);
      const picker = buildLiveModelPicker(modelInput);
      if (picker) card.appendChild(picker);
      keyInput = buildKeyInput();
      card.appendChild(makeLabeledSubField(meta.keyLabel, keyInput));
    }

    if (meta.slot) {
      const keyRow = document.createElement("div");
      keyRow.className = "key-status-row";
      const keyStatus = document.createElement("span");
      keyStatus.className = "muted";
      const hasSaved = Boolean(state.hasKeys[meta.slot]);
      keyStatus.textContent = hasSaved
        ? t("settings.keyStored", "● Encrypted in Credential Vault")
        : t("settings.noKeySaved", "No key saved");
      const clearBtn = document.createElement("button");
      clearBtn.type = "button";
      clearBtn.className = `quiet-link${hasSaved ? "" : " hidden"}`;
      clearBtn.textContent = t("btn.clearKey", "Clear key");
      clearBtn.addEventListener("click", async () => {
        try {
          state.hasKeys[meta.slot] = await invoke("lektor_save_secret", {
            slot: meta.slot,
            value: "",
          });
          delete state.pendingRouteKeys[route];
          clearVerifiedStatus(route);
          if (route === "gateway") {
            $("gatewayKey").value = "";
            $("gatewayKey").placeholder = t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
            setText("gatewayKeyStatus", t("settings.noKeySaved", "No key saved"));
            toggleHidden("clearGatewayKeyBtn", true);
          }
          state.availableEngines = await invoke("lektor_list_available_engines");
          updateEngineBadge();
          refreshDefaultEngineStatusBadge();
          renderRoutedCredentials();
        } catch (err) {
          statusSpan.textContent = String(err);
          statusSpan.classList.add("status-err");
        }
      });
      keyRow.append(keyStatus, clearBtn);
      card.appendChild(keyRow);
    }

    testBtn.addEventListener("click", async () => {
      const draftUrl = urlInput ? urlInput.value.trim() || null : null;
      const draftKey = keyInput ? keyInput.value.trim() || null : null;
      testBtn.disabled = true;
      statusSpan.textContent = t("btn.testing", "Testing…");
      statusSpan.classList.remove("status-ok", "status-err");
      try {
        const res = await invoke("lektor_test_provider", { engine: route, draftUrl, draftKey });
        const rawMsg = typeof res === "string" ? res : res?.message || "Connected";
        const models = Array.isArray(res?.models) ? res.models : [];
        const msg = models.length > 0 ? formatConnectedModels(models.length) : rawMsg;
        if (models.length > 0 && meta.modelField) {
          const curModel = (state.draftSettings[meta.modelField] || "").trim();
          const shouldPromoteFlashLite =
            route === "gemini" &&
            curModel === "gemini-flash-latest" &&
            models[0] === "gemini-flash-lite-latest";
          if (!curModel || !models.includes(curModel) || shouldPromoteFlashLite) {
            state.draftSettings[meta.modelField] = models[0];
            if (modelInput) modelInput.value = models[0];
            if (route === "local") $("localModel").value = models[0];
          }
        }
        if (route === "gateway") {
          try {
            const list = await invoke("lektor_fetch_gateway_providers", { draftUrl, draftKey });
            state.gatewayProviders = list || [];
            populateGatewayProviderSelect(state.draftSettings.gateway_provider || "");
            syncRoutingGatewayOptions();
            recordVerifiedStatus("gateway", formatConnectedProviders(state.gatewayProviders.length));
          } catch {
            recordVerifiedStatus("gateway", msg);
          }
        } else {
          recordVerifiedStatus(route, msg, models);
        }
        const okText = getPersistedStatus(route)?.text || `● ${msg}`;
        statusSpan.textContent = okText;
        statusSpan.classList.add("status-ok");
        refreshDefaultEngineStatusBadge();
        if (models.length > 0) {
          renderRoutedCredentials();
        }
        testBtn.classList.add("flash-ok");
        setTimeout(() => testBtn.classList.remove("flash-ok"), 1400);
      } catch (err) {
        const errText = String(err);
        state.routeTestResults[route] = { text: errText, kind: "err" };
        statusSpan.textContent = errText;
        statusSpan.classList.add("status-err");
      } finally {
        testBtn.disabled = false;
      }
    });

    resetBtn.addEventListener("click", () => {
      state.draftSettings[meta.urlField] = route === "local" || route === "gateway" ? "" : (meta.defaultUrl || "");
      if (meta.modelField) state.draftSettings[meta.modelField] = route === "local" ? "" : (meta.defaultModel || "");
      if (state.draftSettings.fetched_models) delete state.draftSettings.fetched_models[route];
      delete state.pendingRouteKeys[route];
      clearVerifiedStatus(route);
      if (route === "gateway") {
        $("gatewayUrl").value = "";
        $("gatewayKey").value = "";
      } else if (route === "local") {
        $("localBaseUrl").value = "";
        $("localModel").value = "";
      }
      refreshDefaultEngineStatusBadge();
      renderRoutedCredentials();
    });

    wrap.appendChild(card);
  });

  wrap.classList.remove("hidden");
  scheduleWindowResize();
}

function updateRoutingBadges() {
  const rFix = $("routeFix").value;
  const rRew = $("routeRewrite").value;
  const rTr = $("routeTranslate").value;
  const hasCustom = rFix !== "default" || rRew !== "default" || rTr !== "default";
  toggleHidden("routingCustomBadge", !hasCustom);
  toggleHidden("routingOptionalLabel", hasCustom);
  toggleHidden("resetRoutingBtn", !hasCustom);
  renderRoutedCredentials();
}

function updateLangPairSubtitle() {
  const p = ($("primaryLangSelect").value || state.settings?.primary_language || "en").toUpperCase();
  const s = ($("secondaryLangSelect").value || state.settings?.secondary_language || "de").toUpperCase();
  const tpl = t(
    "settings.languagePairSub",
    "Sets the 3-slot HUD switcher (Auto · {l1} · {l2}) and Auto Translate direction"
  );
  setText("langPairSubLabel", tpl.replace("{l1}", p).replace("{l2}", s));
}

function renderRememberedToneChip() {
  const wrap = $("rememberedToneWrap");
  if (!wrap) return;
  wrap.replaceChildren();
  const enabled = $("rememberToneToggle")?.checked;
  const hasCustom =
    state.tone !== "rephrase" || state.formality !== "auto" || state.language !== "auto";
  if (!enabled || !hasCustom) {
    wrap.classList.add("hidden");
    return;
  }
  const parts = [];
  if (state.tone !== "rephrase") {
    parts.push(
      state.tone === "professional"
        ? t("style.formal", "Formal")
        : state.tone === "improve_clarity"
          ? t("style.clarity", "Clarity")
          : t(`style.${state.tone}`, state.tone)
    );
  }
  if (state.formality !== "auto") {
    parts.push(
      state.formality === "formal" ? t("tone.formal", "Formal") : t("tone.casual", "Casual")
    );
  }
  if (state.language !== "auto") {
    parts.push(state.language.toUpperCase());
  }

  const chip = document.createElement("span");
  chip.className = "chip";
  const lbl = document.createElement("span");
  lbl.textContent = parts.join(" · ");
  const rm = document.createElement("button");
  rm.type = "button";
  rm.className = "chip-remove";
  rm.title = t("tooltip.resetTone", "Reset remembered tone & language");
  rm.textContent = "✕";
  rm.addEventListener("click", () => {
    state.tone = "rephrase";
    state.formality = "auto";
    state.language = "auto";
    if (state.settings) {
      const next = structuredClone(state.settings);
      next.last_tone = "rephrase";
      next.last_formality = "auto";
      next.last_language = "auto";
      state.settings = next;
      invoke("lektor_save_settings", { nextSettings: next }).catch(() => {});
    }
    syncControlSelections();
    updatePillarUI();
    renderRememberedToneChip();
    resizeWindowImmediate();
  });
  chip.append(lbl, rm);
  wrap.appendChild(chip);
  wrap.classList.remove("hidden");
}

function showView(viewId) {
  state.activeView = viewId;
  invoke("lektor_set_modal_open", { open: viewId !== "hudView" }).catch(() => {});
  ["hudView", "settingsView", "shortcutsView", "onboardingView"].forEach((id) => {
    toggleHidden(id, id !== viewId);
  });
  const inSettings = viewId === "settingsView";
  const inShortcuts = viewId === "shortcutsView";
  const inOnboarding = viewId === "onboardingView";
  // Match macOS PopoverContentView headerBar: hide engine chip in Settings/Onboarding;
  // show Home icon in Settings & Shortcuts; hide Pin/?/Settings during Onboarding.
  toggleHidden("engineSwitcherWrap", inSettings || inOnboarding);
  toggleHidden("topbarSep", inSettings || inOnboarding);
  toggleHidden("homeBtn", !(inSettings || inShortcuts));
  $("homeBtn").title = t("tooltip.home", "Back to Lektor HUD");
  $("brandHomeBtn")?.classList.toggle("brand-clickable", inSettings || inShortcuts);
  toggleHidden("pinBtn", inOnboarding);
  toggleHidden("shortcutsBtn", inOnboarding);
  toggleHidden("settingsBtn", inOnboarding);

  if (inSettings) {
    if (saveFeedbackTimer) clearTimeout(saveFeedbackTimer);
    $("settingsBtn").classList.remove("flash-ok");
    toggleHidden("settingsGearIcon", true);
    toggleHidden("settingsCheckIcon", false);
  } else if (!saveFeedbackTimer) {
    toggleHidden("settingsGearIcon", false);
    toggleHidden("settingsCheckIcon", true);
  }
  $("settingsBtn").title = inSettings
    ? t("tooltip.saveDone", "Save & Done")
    : t("tooltip.settings", "Settings");
  if (viewId === "hudView") {
    const draftEl = $("draftInput");
    if (draftEl) draftEl.focus();
  }
  scheduleWindowResize();
}

function syncOnboardingInlineSetup() {
  toggleHidden("onboardLocalSetup", state.onboardChoice !== "local");
  toggleHidden("onboardGatewaySetup", state.onboardChoice !== "gateway");
  resizeWindowImmediate();
}

function openOnboarding() {
  state.savedGatewayProviders = structuredClone(state.gatewayProviders);
  state.onboardStep = 0;
  state.onboardChoice = state.settings?.default_engine || "offline";
  if (!["offline", "local", "gateway"].includes(state.onboardChoice)) {
    state.onboardChoice = "offline";
  }
  document.querySelectorAll(".onboard-opt").forEach((b) => {
    b.classList.toggle("selected", b.dataset.onboard === state.onboardChoice);
  });
  $("onboardLocalUrl").value = state.settings?.local_base_url || "";
  $("onboardLocalModel").value = state.settings?.local_model || "";
  $("onboardGatewayUrl").value = state.settings?.gateway_url || "";
  $("onboardGatewayKey").value = "";
  $("onboardGatewayKey").placeholder = state.hasKeys.gateway
    ? "••••••••••••••••••••••••••••"
    : t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
  $("onboardGatewayKeyStatus").textContent = state.hasKeys.gateway
    ? t("settings.keyStored", "● Encrypted in Credential Vault")
    : "";
  toggleHidden("onboardGatewayKeyRow", !state.hasKeys.gateway);
  setStatus("onboardLocalStatus", "");
  setStatus("onboardGatewayStatus", "");
  toggleHidden("onboardGatewayModelRow", true);
  syncOnboardingInlineSetup();
  renderOnboardingStep();
  showView("onboardingView");
  invoke("lektor_detect_local_ai")
    .then((found) => {
      const pill = $("onboardLocalPill");
      if (Array.isArray(found) && found.length > 0) {
        pill.textContent = t("status.detected", "{name} detected").replace("{name}", found[0].name);
        pill.classList.remove("hidden");
        if (!$("onboardLocalUrl").value) $("onboardLocalUrl").value = found[0].base_url;
        if (!$("onboardLocalModel").value && found[0].recommended_model) {
          $("onboardLocalModel").value = found[0].recommended_model;
        }
      } else {
        pill.classList.add("hidden");
      }
    })
    .catch(() => {});
}

function renderOnboardingStep() {
  const step = state.onboardStep;
  setText("onboardStepLabel", `${step + 1} / 2`);
  [0, 1].forEach((idx) => {
    toggleHidden(`onboardStep${idx}`, idx !== step);
  });
  document.querySelectorAll("[data-step-dot]").forEach((dot) => {
    dot.classList.toggle("active", Number(dot.dataset.stepDot) === step);
  });
  toggleHidden("backOnboardBtn", step === 0);
  toggleHidden("skipOnboardBtn", step === 1);
  $("nextOnboardBtn").textContent =
    step === 1 ? t("btn.startWriting", "Start Writing") : t("onboarding.continue", "Continue");
  resizeWindowImmediate();
}

function syncRoutingGatewayOptions() {
  const specs = [
    { id: "routeFix", allowTranslateOnly: false },
    { id: "routeRewrite", allowTranslateOnly: false },
    { id: "routeTranslate", allowTranslateOnly: true },
  ];
  specs.forEach(({ id, allowTranslateOnly }) => {
    const sel = $(id);
    if (!sel) return;
    const prev = sel.value;

    // Remove previous dynamic optgroup and provider options, restoring a clean flat gateway anchor
    const existingGroup = sel.querySelector('optgroup[data-gw-group="1"]');
    let anchorOpt = sel.querySelector('option[value="gateway"]');
    if (existingGroup) {
      if (anchorOpt && anchorOpt.parentElement === existingGroup) {
        existingGroup.before(anchorOpt);
      }
      existingGroup.remove();
    }
    sel.querySelectorAll('option[data-gw-route="1"]').forEach((opt) => opt.remove());
    anchorOpt = sel.querySelector('option[value="gateway"]');
    if (!anchorOpt) return;

    const providers = state.gatewayProviders.filter(
      (p) => allowTranslateOnly || !p.translate_only
    );
    if (providers.length > 0) {
      const group = document.createElement("optgroup");
      group.dataset.gwGroup = "1";
      group.label = t("route.gateway", "Self-Hosted Gateway");
      anchorOpt.textContent = t("route.gatewayAuto", "Gateway (Auto)");
      anchorOpt.before(group);
      group.appendChild(anchorOpt);
      providers.forEach((p) => {
        const opt = document.createElement("option");
        opt.value = `gateway:${p.id}`;
        opt.dataset.gwRoute = "1";
        opt.textContent = formatGatewayProviderLabel(p);
        group.appendChild(opt);
      });
    } else {
      anchorOpt.textContent = t("route.gateway", "Self-Hosted Gateway");
    }

    if (prev && Array.from(sel.options).some((o) => o.value === prev)) {
      sel.value = prev;
    }
  });
}

function discardSettingsDraft() {
  state.pendingRouteKeys = {};
  state.routeTestResults = {};
  if (state.savedGatewayProviders !== null) {
    state.gatewayProviders = state.savedGatewayProviders;
    state.savedGatewayProviders = null;
  }
  const gwKeyEl = $("gatewayKey");
  const cloudKeyEl = $("cloudKey");
  if (gwKeyEl) gwKeyEl.value = "";
  if (cloudKeyEl) cloudKeyEl.value = "";
  if (state.settings?.theme) applyTheme(state.settings.theme);
}

function syncAutoUpdatesButton() {
  const enabled = state.draftSettings
    ? state.draftSettings.check_updates_auto !== false
    : state.settings?.check_updates_auto !== false;
  const dot = $("autoUpdatesDot");
  const btn = $("autoUpdatesToggleBtn");
  if (dot) dot.classList.toggle("dot-offline", !enabled);
  if (btn) btn.setAttribute("aria-pressed", String(enabled));
}

function pruneAbandonedPendingKeys() {
  const active = new Set(collectActiveRoutedProviders());
  const defaultEng = $("engineSelect")?.value;
  if (defaultEng) active.add(defaultEng);
  Object.keys(state.pendingRouteKeys).forEach((k) => {
    if (!active.has(k)) delete state.pendingRouteKeys[k];
  });
  if (!active.has("gateway") && $("gatewayKey")) {
    $("gatewayKey").value = "";
  }
}

function openSettings() {
  showSettingsError("");
  state.savedGatewayProviders = structuredClone(state.gatewayProviders);
  state.draftSettings = structuredClone(state.settings);
  if (!state.draftSettings.verified_statuses) state.draftSettings.verified_statuses = {};
  if (!state.draftSettings.fetched_models) state.draftSettings.fetched_models = {};
  state.pendingRouteKeys = {};
  state.routeTestResults = {};
  const details = $("routingDetails");
  if (details) details.open = false;
  $("engineSelect").value = state.draftSettings.default_engine;
  $("localBaseUrl").value = state.draftSettings.local_base_url;
  $("localModel").value = state.draftSettings.local_model;
  $("gatewayUrl").value = state.draftSettings.gateway_url;
  $("gatewayKey").value = "";
  $("cloudKey").value = "";
  syncRoutingGatewayOptions();
  const routeSelectVal = (selId, v) => {
    const sel = $(selId);
    if (v && sel && Array.from(sel.options).some((o) => o.value === v)) return v;
    if (v && v.startsWith("gateway:")) return "gateway";
    return v || "default";
  };
  $("routeFix").value = routeSelectVal("routeFix", state.draftSettings.routing.fix);
  $("routeRewrite").value = routeSelectVal("routeRewrite", state.draftSettings.routing.rewrite);
  $("routeTranslate").value = routeSelectVal("routeTranslate", state.draftSettings.routing.translate);
  $("primaryLangSelect").value = state.draftSettings.primary_language;
  $("secondaryLangSelect").value = state.draftSettings.secondary_language;
  $("liveAiToggle").checked = Boolean(state.draftSettings.live_ai_enabled);
  $("rememberToneToggle").checked = state.draftSettings.remember_tone !== false;
  $("launchAtLoginToggle").checked = Boolean(state.draftSettings.launch_at_login);
  populateGatewayProviderSelect(state.draftSettings.gateway_provider);

  const hasGw = Boolean(state.hasKeys.gateway);
  $("gatewayKey").placeholder = hasGw
    ? "••••••••••••••••••••••••••••"
    : t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
  setText(
    "gatewayKeyStatus",
    hasGw ? t("settings.keyStored", "● Encrypted in Credential Vault") : t("settings.noKeySaved", "No key saved")
  );
  toggleHidden("clearGatewayKeyBtn", !hasGw);

  document.querySelectorAll("#uiLangSeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.uilang === state.draftSettings.ui_language);
  });
  document.querySelectorAll("#themeSeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.themeChoice === state.draftSettings.theme);
  });

  updateEngineFieldVisibility(state.draftSettings.default_engine);
  updateRoutingBadges();
  updateLangPairSubtitle();
  syncAutoUpdatesButton();
  renderRememberedToneChip();
  renderProtectedTerms(state.draftSettings.protected_terms);
  const scroller = $("settingsScroll");
  if (scroller) scroller.scrollTop = 0;
  showView("settingsView");

  // Auto-refresh Gateway providers in background whenever a Gateway URL is configured
  if (state.draftSettings.gateway_url && !state.gatewayProviders.length) {
    invoke("lektor_fetch_gateway_providers", { draftUrl: null, draftKey: null })
      .then((list) => {
        state.gatewayProviders = list || [];
        populateGatewayProviderSelect(state.draftSettings.gateway_provider);
        syncRoutingGatewayOptions();
        if (state.activeView === "settingsView") {
          refreshDefaultEngineStatusBadge();
          renderRoutedCredentials();
        }
      })
      .catch(() => {});
  }
}

async function saveSettingsForm({ closeAfter = true } = {}) {
  showError("");
  showSettingsError("");
  try {
    const s = state.draftSettings;
    s.default_engine = $("engineSelect").value;
    if (s.default_engine === "local") {
      s.local_base_url = $("localBaseUrl").value.trim();
      s.local_model = $("localModel").value.trim();
    }
    if (s.default_engine === "gateway") {
      s.gateway_url = $("gatewayUrl").value.trim();
      s.gateway_provider = $("gatewayProviderSelect").value;
    }
    const keepSpecificGatewayRoute = (prev, nextVal) =>
      state.gatewayProviders.length === 0 &&
      nextVal === "gateway" &&
      typeof prev === "string" &&
      prev.startsWith("gateway:")
        ? prev
        : nextVal;
    s.routing.fix = keepSpecificGatewayRoute(s.routing.fix, $("routeFix").value);
    s.routing.rewrite = keepSpecificGatewayRoute(s.routing.rewrite, $("routeRewrite").value);
    s.routing.translate = keepSpecificGatewayRoute(s.routing.translate, $("routeTranslate").value);
    s.primary_language = $("primaryLangSelect").value;
    s.secondary_language = $("secondaryLangSelect").value;
    s.live_ai_enabled = Boolean($("liveAiToggle").checked);
    s.remember_tone = Boolean($("rememberToneToggle").checked);
    s.launch_at_login = Boolean($("launchAtLoginToggle").checked);
    s.last_tone = state.tone;
    s.last_formality = state.formality;
    s.last_language = state.language;
    s.is_pinned = state.isPinned;

    if (["gemini", "claude", "openai", "mistral", "custom"].includes(s.default_engine)) {
      const meta = ROUTE_PROVIDER_META[s.default_engine];
      const cloudUrl = $("cloudBaseUrl").value.trim();
      const cloudModel = $("cloudModel").value.trim();
      if (meta?.urlField) s[meta.urlField] = cloudUrl;
      if (meta?.modelField) s[meta.modelField] = cloudModel || meta.defaultModel || "";
      const cloudKey = $("cloudKey").value.trim();
      if (cloudKey) state.pendingRouteKeys[s.default_engine] = cloudKey;
    }

    if (s.default_engine === "gateway") {
      const gwKey = $("gatewayKey").value.trim();
      if (gwKey) state.pendingRouteKeys.gateway = gwKey;
    }

    const isDE =
      s.ui_language === "de" ||
      (s.ui_language === "auto" && (navigator.language || "").toLowerCase().startsWith("de"));
    const validateUrlForSave = (raw, requireHttps) => {
      const trimmed = String(raw || "").trim();
      if (!trimmed) {
        return isDE ? "Gültige http://- oder https://-URL eingeben." : "Enter a valid http:// or https:// URL.";
      }
      try {
        const u = new URL(trimmed);
        if (!["http:", "https:"].includes(u.protocol) || !u.hostname) {
          return isDE ? "Gültige http://- oder https://-URL eingeben." : "Enter a valid http:// or https:// URL.";
        }
        if (u.username || u.password) {
          return isDE ? "Zugangsdaten in der URL sind nicht erlaubt." : "Credentials inside URLs are not allowed.";
        }
        if (u.search || u.hash) {
          return isDE ? "Endpunkt-URLs dürfen keine Query-Parameter enthalten." : "Endpoint URLs cannot include query parameters or fragments.";
        }
        if (requireHttps && u.protocol === "http:") {
          const h = u.hostname.toLowerCase().replace(/^\[|\]$/g, "");
          const isLocal =
            h === "localhost" ||
            h === "127.0.0.1" ||
            h === "::1" ||
            h.endsWith(".local") ||
            h.startsWith("192.168.") ||
            h.startsWith("10.") ||
            /^172\.(1[6-9]|2\d|3[0-1])\./.test(h) ||
            /^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(h);
          if (!isLocal) {
            return isDE
              ? "Für öffentliche Hosts mit API-Schlüssel bitte https:// verwenden."
              : "Use https:// when sending API keys to a public host.";
          }
        }
        return "";
      } catch {
        return isDE ? "Gültige http://- oder https://-URL eingeben." : "Enter a valid http:// or https:// URL.";
      }
    };
    const validateEngineComplete = (rawEngine, prefix, isRoute) => {
      if (!rawEngine || rawEngine === "default" || rawEngine === "offline") return "";
      const key = String(rawEngine).startsWith("gateway:") ? "gateway" : String(rawEngine);
      const meta = ROUTE_PROVIDER_META[key];
      const provLabel = meta?.label || key;
      const suffix = isRoute
        ? (isDE ? " oder Route auf Standard zurücksetzen." : ", or switch the route back to Default.")
        : (isDE ? " oder Standard-Engine wechseln." : ", or switch Default Engine.");
      const hasKey = Boolean(
        (state.pendingRouteKeys[key] || "").trim() || (meta?.slot && state.hasKeys[meta.slot])
      );
      if (key === "gateway") {
        const urlErr = validateUrlForSave(s.gateway_url, hasKey);
        return urlErr ? `${prefix} (${provLabel}): ${urlErr}${isRoute ? (isDE ? " Oder Route auf Standard zurücksetzen." : " Or switch the route back to Default.") : ""}` : "";
      }
      if (key === "deepl") {
        if (!hasKey) {
          return isDE
            ? `${prefix} (${provLabel}): API-Schlüssel eingeben${suffix}`
            : `${prefix} (${provLabel}): Enter an API key${suffix}`;
        }
        const customUrl = String(s.deepl_base_url || "").trim();
        if (customUrl) {
          const urlErr = validateUrlForSave(customUrl, true);
          if (urlErr) return `${prefix} (${provLabel}): ${urlErr}`;
        }
        return "";
      }
      if (key === "local" || key === "custom") {
        const urlVal = meta?.urlField ? String(s[meta.urlField] || "").trim() : "";
        const modelVal = meta?.modelField ? String(s[meta.modelField] || "").trim() : "";
        const urlErr = validateUrlForSave(urlVal, hasKey);
        if (urlErr) {
          return `${prefix} (${provLabel}): ${urlErr}${isRoute ? (isDE ? " Oder Route auf Standard zurücksetzen." : " Or switch the route back to Default.") : ""}`;
        }
        if (!modelVal) {
          return isDE
            ? `${prefix} (${provLabel}): Modellname eingeben${suffix}`
            : `${prefix} (${provLabel}): Enter a Model name${suffix}`;
        }
        return "";
      }
      if (["gemini", "claude", "openai", "mistral"].includes(key)) {
        const urlVal = String((meta?.urlField && s[meta.urlField]) || meta?.defaultUrl || "").trim();
        const modelVal = String((meta?.modelField && s[meta.modelField]) || meta?.defaultModel || "").trim();
        const urlErr = validateUrlForSave(urlVal, true);
        if (urlErr) return `${prefix} (${provLabel}): ${urlErr}`;
        if (!modelVal) {
          return isDE
            ? `${prefix} (${provLabel}): Modellname eingeben${suffix}`
            : `${prefix} (${provLabel}): Enter a Model name${suffix}`;
        }
        if (!hasKey) {
          return isDE
            ? `${prefix} (${provLabel}): API-Schlüssel eingeben${suffix}`
            : `${prefix} (${provLabel}): Enter an API key${suffix}`;
        }
      }
      return "";
    };

    const defaultErr = validateEngineComplete(
      s.default_engine,
      t("settings.defaultEngine", "Default Engine"),
      false
    );
    if (defaultErr) throw new Error(defaultErr);
    const routeChecks = [
      [s.routing.fix, t("tab.fix", "Fix")],
      [s.routing.rewrite, t("tab.rewrite", "Rewrite")],
      [s.routing.translate, t("tab.translate", "Translate")],
    ];
    for (const [rVal, rLabel] of routeChecks) {
      const rErr = validateEngineComplete(rVal, rLabel, true);
      if (rErr) throw new Error(rErr);
    }

    for (const [routeKey, rawVal] of Object.entries(state.pendingRouteKeys)) {
      const slot = ROUTE_PROVIDER_META[routeKey]?.slot;
      const trimmedVal = String(rawVal || "").trim();
      if (slot && trimmedVal) {
        state.hasKeys[slot] = await invoke("lektor_save_secret", {
          slot,
          value: trimmedVal,
        });
      }
    }
    state.pendingRouteKeys = {};
    $("gatewayKey").value = "";
    $("cloudKey").value = "";

    state.settings = await invoke("lektor_save_settings", { nextSettings: s });
    state.draftSettings = structuredClone(state.settings);
    state.savedGatewayProviders = null;
    $("primaryLangSelect").value = state.settings.primary_language;
    $("secondaryLangSelect").value = state.settings.secondary_language;
    if (
      state.language !== "auto" &&
      state.language !== state.settings.primary_language &&
      state.language !== state.settings.secondary_language
    ) {
      state.language = "auto";
    }
    if (state.settings.gateway_url) {
      try {
        state.gatewayProviders = await invoke("lektor_fetch_gateway_providers", {
          draftUrl: null,
          draftKey: null,
        });
      } catch {
        state.gatewayProviders = [];
      }
    } else {
      state.gatewayProviders = [];
    }
    state.availableEngines = await invoke("lektor_list_available_engines");
    state.engineOverride = { fix: null, rewrite: null, translate: null };
    applyTheme(state.settings.theme);
    await loadAndApplyLocale(state.settings.ui_language);
    syncGnomeShortcutsUI();
    syncAutoUpdatesButton();
    syncRoutingGatewayOptions();
    syncPinButton();
    updateLangPairSubtitle();
    renderRememberedToneChip();
    renderProtectedTerms(state.draftSettings.protected_terms);
    updateLanguagePairButtons();
    syncControlSelections();
    updatePillarUI();
    if (state.lastResult) renderResult();
    const prefix = state.platform.shortcut_prefix || (state.platform.os === "linux" ? "Alt+Shift" : "Ctrl+Alt");
    setText(
      "onboardPlatformNote",
      state.platform.is_wayland
        ? t("onboarding.waylandNote", "Wayland active: copy text first, then summon Lektor via Ubuntu Shortcuts (Alt+Shift+L / R / T).")
        : t("onboarding.shortcutsReady", "Select text in any app and press Ctrl+Alt+L / R / T").replace(
            /(Ctrl\+Alt|Strg\+Alt)/g,
            prefix
          )
    );
    if (closeAfter) {
      showView("hudView");
      showSaveFeedback(true);
    } else {
      populateGatewayProviderSelect(state.draftSettings.gateway_provider);
      $("gatewayKey").placeholder = state.hasKeys.gateway
        ? "••••••••••••••••••••••••••••"
        : t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
      setText(
        "gatewayKeyStatus",
        state.hasKeys.gateway
          ? t("settings.keyStored", "● Encrypted in Credential Vault")
          : t("settings.noKeySaved", "No key saved")
      );
      toggleHidden("clearGatewayKeyBtn", !state.hasKeys.gateway);
      updateEngineFieldVisibility(state.draftSettings.default_engine);
      refreshDefaultEngineStatusBadge();
      renderRoutedCredentials();
      const saveBtn = $("saveSettingsBtn");
      if (saveBtn) {
        saveBtn.textContent = `✓ ${t("btn.saved", "Saved")}`;
        saveBtn.classList.add("flash-ok");
        setTimeout(() => {
          saveBtn.textContent = t("btn.save", "Save");
          saveBtn.classList.remove("flash-ok");
        }, 1400);
      }
    }
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    showSettingsError(msg);
    const saveBtn = $("saveSettingsBtn");
    if (saveBtn) {
      saveBtn.textContent = `✕ ${t("btn.save", "Save")}`;
      saveBtn.classList.add("flash-err");
      setTimeout(() => {
        saveBtn.textContent = t("btn.save", "Save");
        saveBtn.classList.remove("flash-err");
      }, 1500);
    }
  }
}

async function loadAndApplyLocale(uiLang) {
  const resolved =
    uiLang === "de" || (uiLang === "auto" && (navigator.language || "").toLowerCase().startsWith("de"))
      ? "de"
      : "en";
  try {
    state.locale = (await invoke("lektor_get_locale", { code: resolved })) || {};
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (key && state.locale[key]) {
        el.textContent = state.locale[key];
      }
    });
    document.querySelectorAll("[data-i18n-title]").forEach((el) => {
      const key = el.getAttribute("data-i18n-title");
      if (key && state.locale[key]) {
        el.title = state.locale[key];
      }
    });
    if (state.locale["placeholder.input"]) {
      $("draftInput").placeholder = state.locale["placeholder.input"];
    }
    if (state.locale["placeholder.askLektor"]) {
      $("instructionInput").placeholder = state.locale["placeholder.askLektor"];
    }
    if (state.locale["placeholder.glossary"]) {
      $("termInput").placeholder = state.locale["placeholder.glossary"];
    }
  } catch {
    state.locale = {};
  }
}

function wireEvents() {
  // Suppress WebView2 / WebKitGTK browser context menu outside text inputs so Lektor feels native
  document.addEventListener("contextmenu", (ev) => {
    const tag = ev.target?.tagName;
    if (tag !== "INPUT" && tag !== "TEXTAREA") {
      ev.preventDefault();
    }
  });

  document.addEventListener("click", (ev) => {
    if (!ev.target.closest(".dropdown-anchor")) {
      $("engineMenu").classList.add("hidden");
      $("presetsMenu").classList.add("hidden");
      $("engineSwitcherBtn").setAttribute("aria-expanded", "false");
      $("presetsBtn").setAttribute("aria-expanded", "false");
    }
  });

  document.addEventListener("keydown", (ev) => {
    const mod = ev.ctrlKey || ev.metaKey;
    const keyLower = (ev.key || "").toLowerCase();

    // Block WebView browser reload/print/find shortcuts
    if (ev.key === "F5" || (mod && ["r", "p", "f"].includes(keyLower))) {
      ev.preventDefault();
      return;
    }

    if (ev.key === "Escape") {
      const engineMenuOpen = !$("engineMenu").classList.contains("hidden");
      const presetsMenuOpen = !$("presetsMenu").classList.contains("hidden");
      if (engineMenuOpen || presetsMenuOpen) {
        $("engineMenu").classList.add("hidden");
        $("presetsMenu").classList.add("hidden");
        $("engineSwitcherBtn").setAttribute("aria-expanded", "false");
        $("presetsBtn").setAttribute("aria-expanded", "false");
        return;
      }
      if (state.activeView === "shortcutsView" || state.activeView === "settingsView") {
        if (state.activeView === "settingsView") discardSettingsDraft();
        showView("hudView");
      } else if (state.activeView === "hudView") {
        window.__TAURI__?.window?.getCurrentWindow?.().hide();
      }
      return;
    }

    if (mod && keyLower === ",") {
      ev.preventDefault();
      if (state.activeView === "settingsView") {
        discardSettingsDraft();
        showView("hudView");
      } else if (state.activeView !== "onboardingView") {
        openSettings();
      }
      return;
    }

    if (state.activeView === "settingsView" && mod && keyLower === "s") {
      ev.preventDefault();
      saveSettingsForm();
      return;
    }

    if (state.activeView !== "hudView") return;

    if (mod && ev.key === "Enter") {
      ev.preventDefault();
      if (ev.shiftKey) {
        if (state.lastResult && !state.isLoading) {
          const appliedText = state.lastResult.rewritten_text;
          state.lastSummonClipboard = appliedText.trim();
          invoke("lektor_apply_result", { text: appliedText }).catch(showError);
        }
      } else {
        resetInFlightRequest();
        runPrimaryAction();
      }
    } else if (mod && ["1", "2", "3"].includes(ev.key)) {
      ev.preventDefault();
      const map = { "1": "fix", "2": "rewrite", "3": "translate" };
      const nextPillar = map[ev.key];
      const pillarChanged = state.pillar !== nextPillar;
      if (!pillarChanged && nextPillar === "rewrite") {
        // Pressing Ctrl+2 while already on Rewrite cycles through the 6 styles (macOS parity)
        const order = ["rephrase", "improve_clarity", "concise", "professional", "casual", "academic"];
        const idx = order.indexOf(state.tone);
        state.tone = order[(idx + 1) % order.length];
        syncControlSelections();
      }
      state.pillar = nextPillar;
      updatePillarUI();
      handleControlChanged({ pillarChanged, allowFixAuto: !pillarChanged && nextPillar === "fix" });
    } else if (mod && keyLower === "e") {
      ev.preventDefault();
      $("explainBtn").click();
    }
  });

  $("engineSwitcherBtn").addEventListener("click", () => {
    const menu = $("engineMenu");
    const open = menu.classList.contains("hidden");
    $("presetsMenu").classList.add("hidden");
    if (open) renderEngineMenu();
    menu.classList.toggle("hidden", !open);
    $("engineSwitcherBtn").setAttribute("aria-expanded", String(open));
  });

  $("presetsBtn").addEventListener("click", () => {
    const menu = $("presetsMenu");
    const open = menu.classList.contains("hidden");
    $("engineMenu").classList.add("hidden");
    if (open) renderPresetsMenu();
    menu.classList.toggle("hidden", !open);
    $("presetsBtn").setAttribute("aria-expanded", String(open));
  });

  $("pinBtn").addEventListener("click", async () => {
    try {
      state.isPinned = await invoke("lektor_set_pinned", { pinned: !state.isPinned });
      if (state.settings) state.settings.is_pinned = state.isPinned;
      syncPinButton();
    } catch (err) {
      showError(err);
    }
  });

  function returnHomeFromModal() {
    if (state.activeView === "settingsView") {
      discardSettingsDraft();
    }
    if (state.activeView === "settingsView" || state.activeView === "shortcutsView") {
      showView("hudView");
    }
  }
  $("homeBtn").addEventListener("click", returnHomeFromModal);
  $("brandHomeBtn").addEventListener("click", () => {
    if (state.activeView === "settingsView" || state.activeView === "shortcutsView") {
      returnHomeFromModal();
    }
  });
  $("rememberToneToggle").addEventListener("change", () => {
    renderRememberedToneChip();
    resizeWindowImmediate();
  });

  $("shortcutsBtn").addEventListener("click", () => showView("shortcutsView"));
  $("closeShortcutsBtn").addEventListener("click", () => showView("hudView"));
  $("replayOnboardingBtn").addEventListener("click", openOnboarding);
  $("quitBtn").addEventListener("click", () => invoke("lektor_quit"));

  document.querySelectorAll(".pillar").forEach((btn) => {
    btn.addEventListener("click", () => {
      const nextPillar = btn.dataset.pillar;
      const pillarChanged = state.pillar !== nextPillar;
      state.pillar = nextPillar;
      updatePillarUI();
      // Clicking Fix while already on Fix triggers it explicitly; switching to Rewrite/Translate auto-runs AI.
      handleControlChanged({ pillarChanged, allowFixAuto: !pillarChanged && nextPillar === "fix" });
      resizeWindowImmediate();
    });
  });

  function persistTonePrefs() {
    if (!state.settings || !state.settings.remember_tone) return;
    const next = structuredClone(state.settings);
    next.last_tone = state.tone;
    next.last_formality = state.formality;
    next.last_language = state.language;
    state.settings = next;
    invoke("lektor_save_settings", { nextSettings: next }).catch(() => {});
  }

  document.querySelectorAll(".subpill").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.tone = btn.dataset.tone;
      syncControlSelections();
      updatePillarUI();
      persistTonePrefs();
      handleControlChanged();
    });
  });

  document.querySelectorAll("#langSeg .seg").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.language = btn.dataset.lang;
      syncControlSelections();
      persistTonePrefs();
      handleControlChanged({ allowFixAuto: Boolean(state.lastResult) });
    });
  });

  document.querySelectorAll("#formalitySeg .seg").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.formality = btn.dataset.formality;
      syncControlSelections();
      persistTonePrefs();
      handleControlChanged({ allowFixAuto: Boolean(state.lastResult) });
    });
  });

  $("explainBtn").addEventListener("click", () => {
    state.explain = !state.explain;
    $("explainBtn").classList.toggle("active-accent", state.explain);
    $("explainBtn").setAttribute("aria-pressed", String(state.explain));
    toggleHidden("explainLabel", !state.explain);
    const hasText = Boolean($("draftInput")?.value.trim());
    const needsExplain =
      state.explain &&
      hasText &&
      effectiveEngineId() !== "offline" &&
      (state.pillar !== "fix" ||
        (Boolean(state.lastResult) && !(state.lastResult.explanations?.length > 0)));
    if (needsExplain) {
      handleControlChanged({ allowFixAuto: true });
    }
  });

  $("draftInput").addEventListener("input", () => {
    updateCounter();
    const val = $("draftInput").value;
    if (!val.trim()) {
      resetInFlightRequest();
      localScanSeq += 1;
      state.lastResult = null;
      state.undoStack = [];
      renderResult();
      renderLocalHints([]);
      showError("");
      updatePillarUI();
      invoke("lektor_read_clipboard")
        .then((clip) => {
          if (typeof clip === "string" && clip.trim()) {
            state.lastSummonClipboard = clip.trim();
          }
        })
        .catch(() => {});
      return;
    }
    if (state.isLoading) {
      resetInFlightRequest();
      if (!state.lastResult) $("resultSection").classList.add("hidden");
    }
    if (state.lastResult && val !== state.lastResult.rewritten_text) {
      state.lastResult = null;
      renderResult();
    }
    scheduleLocalScan();
    scheduleLiveAi();
  });

  $("primaryActionBtn").addEventListener("click", runPrimaryAction);
  $("runInstructionBtn").addEventListener("click", runPrimaryAction);
  $("instructionInput").addEventListener("keydown", (ev) => {
    if (ev.key === "Enter" && !ev.shiftKey) {
      ev.preventDefault();
      runPrimaryAction();
    }
  });

  $("localFixBtn").addEventListener("click", async () => {
    try {
      const out = await invoke("lektor_check_local", {
        text: $("draftInput").value,
        language: state.language,
      });
      $("draftInput").value = out.fixed_text;
      state.lastResult = null;
      renderResult();
      updateCounter();
      renderLocalHints([]);
      scheduleLiveAi();
    } catch (err) {
      showError(err);
    }
  });

  $("clearBtn").addEventListener("click", () => {
    resetInFlightRequest();
    localScanSeq += 1;
    $("draftInput").value = "";
    state.lastResult = null;
    state.undoStack = [];
    updateCounter();
    renderResult();
    renderLocalHints([]);
    showError("");
    updatePillarUI();
    // Remember current clipboard so re-summoning Lektor never resurrects cleared text
    invoke("lektor_read_clipboard")
      .then((clip) => {
        if (typeof clip === "string" && clip.trim()) {
          state.lastSummonClipboard = clip.trim();
        }
      })
      .catch(() => {});
  });

  $("pasteBtn").addEventListener("click", async () => {
    try {
      const clip = await invoke("lektor_read_clipboard");
      if (clip) {
        resetInFlightRequest();
        $("draftInput").value = clip;
        state.lastResult = null;
        state.undoStack = [];
        renderResult();
        updateCounter();
        if (state.pillar !== "fix" && effectiveEngineId() !== "offline") {
          handleControlChanged();
        } else {
          scheduleLocalScan();
          scheduleLiveAi();
        }
      }
    } catch {
      showError(t("err.clipboardEmpty", "Clipboard is empty — press Ctrl+V inside the box."));
    }
  });

  $("diffViewBtn").addEventListener("click", () => {
    state.diffMode = "diff";
    $("diffViewBtn").classList.add("active");
    $("cleanViewBtn").classList.remove("active");
    renderResult();
  });

  $("cleanViewBtn").addEventListener("click", () => {
    state.diffMode = "clean";
    $("cleanViewBtn").classList.add("active");
    $("diffViewBtn").classList.remove("active");
    renderResult();
  });

  $("dismissResultBtn").addEventListener("click", () => {
    resetInFlightRequest();
    state.lastResult = null;
    state.undoStack = [];
    renderResult();
    updatePillarUI();
  });

  $("applyResultBtn").addEventListener("click", async () => {
    if (!state.lastResult || state.isLoading) return;
    try {
      const appliedText = state.lastResult.rewritten_text;
      state.lastSummonClipboard = appliedText.trim();
      await invoke("lektor_apply_result", { text: appliedText });
    } catch (err) {
      showError(err);
    }
  });

  $("copyResultBtn").addEventListener("click", async () => {
    if (!state.lastResult) return;
    try {
      const copiedText = state.lastResult.rewritten_text;
      state.lastSummonClipboard = copiedText.trim();
      await invoke("lektor_write_clipboard", { text: copiedText });
    } catch {
      return;
    }
    const btn = $("copyResultBtn");
    btn.textContent = `✓ ${t("btn.copied", "Copied")}`;
    btn.classList.add("flash-ok");
    setTimeout(() => {
      btn.textContent = t("btn.copyResult", "Copy Result");
      btn.classList.remove("flash-ok");
    }, 1200);
  });

  $("useAsInputBtn").addEventListener("click", () => {
    if (!state.lastResult) return;
    $("draftInput").value = state.lastResult.rewritten_text;
    state.lastResult = null;
    renderResult();
    updateCounter();
    scheduleLocalScan();
    scheduleLiveAi();
  });

  $("undoBtn").addEventListener("click", () => {
    const prev = state.undoStack.pop();
    if (prev) {
      state.lastResult = prev;
      renderResult();
    }
  });

  $("settingsBtn").addEventListener("click", () => {
    if (state.activeView === "settingsView") {
      saveSettingsForm({ closeAfter: true });
    } else {
      openSettings();
    }
  });
  $("saveSettingsBtn").addEventListener("click", () => saveSettingsForm({ closeAfter: false }));
  $("cancelSettingsBtn").addEventListener("click", () => {
    showSettingsError("");
    discardSettingsDraft();
    showView("hudView");
  });
  $("cloudBaseUrl").addEventListener("input", () => {
    const eng = $("engineSelect").value;
    const field = ROUTE_PROVIDER_META[eng]?.urlField;
    if (state.draftSettings && field) state.draftSettings[field] = $("cloudBaseUrl").value.trim();
    clearVerifiedStatus(eng);
    refreshDefaultEngineStatusBadge();
  });
  $("cloudModel").addEventListener("input", () => {
    const eng = $("engineSelect").value;
    const field = ROUTE_PROVIDER_META[eng]?.modelField;
    if (state.draftSettings && field) state.draftSettings[field] = $("cloudModel").value.trim();
  });
  $("cloudModelSelect").addEventListener("change", (ev) => {
    const eng = $("engineSelect").value;
    const field = ROUTE_PROVIDER_META[eng]?.modelField;
    if (ev.target.value) {
      $("cloudModel").value = ev.target.value;
      if (state.draftSettings && field) state.draftSettings[field] = ev.target.value;
    }
  });
  $("cloudKey").addEventListener("input", () => {
    const eng = $("engineSelect").value;
    if (ROUTE_PROVIDER_META[eng]?.slot) state.pendingRouteKeys[eng] = $("cloudKey").value;
    clearVerifiedStatus(eng);
    refreshDefaultEngineStatusBadge();
  });
  $("gatewayUrl").addEventListener("input", () => {
    if (state.draftSettings) state.draftSettings.gateway_url = $("gatewayUrl").value.trim();
    clearVerifiedStatus("gateway");
    refreshDefaultEngineStatusBadge();
  });
  $("gatewayKey").addEventListener("input", () => {
    state.pendingRouteKeys.gateway = $("gatewayKey").value;
    clearVerifiedStatus("gateway");
    refreshDefaultEngineStatusBadge();
  });
  $("localBaseUrl").addEventListener("input", () => {
    if (state.draftSettings) state.draftSettings.local_base_url = $("localBaseUrl").value.trim();
    clearVerifiedStatus("local");
    refreshDefaultEngineStatusBadge();
  });
  $("localModel").addEventListener("input", () => {
    if (state.draftSettings) state.draftSettings.local_model = $("localModel").value.trim();
    refreshDefaultEngineStatusBadge();
  });
  $("engineSelect").addEventListener("change", (e) => {
    updateEngineFieldVisibility(e.target.value);
    pruneAbandonedPendingKeys();
    scheduleWindowResize();
  });
  $("resetEngineBtn").addEventListener("click", () => {
    const eng = $("engineSelect").value;
    const meta = ROUTE_PROVIDER_META[eng];
    if (!meta || !state.draftSettings) return;
    state.draftSettings[meta.urlField] = eng === "local" || eng === "gateway" ? "" : (meta.defaultUrl || "");
    if (meta.modelField) state.draftSettings[meta.modelField] = eng === "local" ? "" : (meta.defaultModel || "");
    if (state.draftSettings.fetched_models) delete state.draftSettings.fetched_models[eng];
    delete state.pendingRouteKeys[eng];
    clearVerifiedStatus(eng);
    if (eng === "gateway") {
      state.draftSettings.gateway_provider = "";
      $("gatewayUrl").value = "";
      $("gatewayKey").value = "";
      populateGatewayProviderSelect("");
    } else if (eng === "local") {
      $("localBaseUrl").value = "";
      $("localModel").value = "";
      toggleHidden("localModelsRow", true);
    }
    updateEngineFieldVisibility(eng);
    scheduleWindowResize();
  });
  ["routeFix", "routeRewrite", "routeTranslate"].forEach((id) => {
    $(id).addEventListener("change", () => {
      pruneAbandonedPendingKeys();
      updateRoutingBadges();
      refreshDefaultEngineStatusBadge();
      scheduleWindowResize();
    });
  });
  $("routingDetails").addEventListener("toggle", scheduleWindowResize);
  $("resetRoutingBtn").addEventListener("click", (ev) => {
    ev.preventDefault();
    ev.stopPropagation();
    $("routeFix").value = "default";
    $("routeRewrite").value = "default";
    $("routeTranslate").value = "default";
    pruneAbandonedPendingKeys();
    updateRoutingBadges();
    refreshDefaultEngineStatusBadge();
    scheduleWindowResize();
  });
  $("localModelSelect").addEventListener("change", (ev) => {
    if (ev.target.value) {
      $("localModel").value = ev.target.value;
      if (state.draftSettings) state.draftSettings.local_model = ev.target.value;
    }
  });
  $("clearGatewayKeyBtn").addEventListener("click", async () => {
    try {
      state.hasKeys.gateway = await invoke("lektor_save_secret", { slot: "gateway", value: "" });
      delete state.pendingRouteKeys.gateway;
      clearVerifiedStatus("gateway");
      $("gatewayKey").value = "";
      $("gatewayKey").placeholder = t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
      setText("gatewayKeyStatus", t("settings.noKeySaved", "No key saved"));
      toggleHidden("clearGatewayKeyBtn", true);
      state.availableEngines = await invoke("lektor_list_available_engines");
      updateEngineBadge();
      refreshDefaultEngineStatusBadge();
      renderRoutedCredentials();
    } catch (err) {
      setStatus("testStatusLabel", String(err), "err");
    }
  });
  $("clearCloudKeyBtn").addEventListener("click", async () => {
    const engine = $("engineSelect").value;
    if (!["gemini", "claude", "openai", "mistral", "custom"].includes(engine)) return;
    try {
      state.hasKeys[engine] = await invoke("lektor_save_secret", { slot: engine, value: "" });
      delete state.pendingRouteKeys[engine];
      clearVerifiedStatus(engine);
      $("cloudKey").value = "";
      $("cloudKey").placeholder = t("placeholder.apiKey", "Paste API key…");
      setText("cloudKeyStatus", t("settings.noKeySaved", "No key saved"));
      toggleHidden("clearCloudKeyBtn", true);
      state.availableEngines = await invoke("lektor_list_available_engines");
      updateEngineBadge();
      refreshDefaultEngineStatusBadge();
      renderRoutedCredentials();
    } catch (err) {
      setStatus("testStatusLabel", String(err), "err");
    }
  });
  $("primaryLangSelect").addEventListener("change", updateLangPairSubtitle);
  $("secondaryLangSelect").addEventListener("change", updateLangPairSubtitle);
  $("swapLangPairBtn").addEventListener("click", () => {
    const pSel = $("primaryLangSelect");
    const sSel = $("secondaryLangSelect");
    const tmp = pSel.value;
    pSel.value = sSel.value;
    sSel.value = tmp;
    updateLangPairSubtitle();
  });

  $("testEngineBtn").addEventListener("click", async () => {
    const btn = $("testEngineBtn");
    const engine = $("engineSelect").value;
    let draftUrl = null;
    let draftKey = null;
    if (engine === "gateway") {
      draftUrl = $("gatewayUrl").value.trim() || null;
      draftKey = $("gatewayKey").value.trim() || null;
    } else if (engine === "local") {
      draftUrl = $("localBaseUrl").value.trim() || null;
    } else if (["gemini", "claude", "openai", "mistral", "custom"].includes(engine)) {
      draftUrl = $("cloudBaseUrl").value.trim() || null;
      draftKey = $("cloudKey").value.trim() || null;
    }
    btn.disabled = true;
    setStatus("testStatusLabel", t("btn.testing", "Testing…"));
    try {
      const res = await invoke("lektor_test_provider", { engine, draftUrl, draftKey });
      const rawMsg = typeof res === "string" ? res : res?.message || "Connected";
      const models = Array.isArray(res?.models) ? res.models : [];
      const msg = models.length > 0 ? formatConnectedModels(models.length) : rawMsg;
      if (engine === "gateway") {
        try {
          const list = await invoke("lektor_fetch_gateway_providers", { draftUrl, draftKey });
          state.gatewayProviders = list || [];
          populateGatewayProviderSelect(state.draftSettings?.gateway_provider || "");
          syncRoutingGatewayOptions();
          recordVerifiedStatus("gateway", formatConnectedProviders(state.gatewayProviders.length));
        } catch {
          recordVerifiedStatus("gateway", msg);
        }
      } else {
        recordVerifiedStatus(engine, msg, models);
        const mf = ROUTE_PROVIDER_META[engine]?.modelField;
        if (models.length > 0 && mf && state.draftSettings) {
          const cur = (state.draftSettings[mf] || "").trim();
          const shouldPromoteFlashLite =
            engine === "gemini" &&
            cur === "gemini-flash-latest" &&
            models[0] === "gemini-flash-lite-latest";
          if (!cur || !models.includes(cur) || shouldPromoteFlashLite) {
            state.draftSettings[mf] = models[0];
            if (engine === "local") $("localModel").value = models[0];
            else $("cloudModel").value = models[0];
          }
        }
        if (engine === "local" && models.length > 0) {
          const sel = $("localModelSelect");
          if (sel) {
            sel.replaceChildren();
            models.forEach((m) => {
              const opt = document.createElement("option");
              opt.value = m;
              opt.textContent = m;
              sel.appendChild(opt);
            });
            if (models.includes($("localModel").value)) sel.value = $("localModel").value;
            toggleHidden("localModelsRow", false);
          }
        } else if (["gemini", "claude", "openai", "mistral", "custom"].includes(engine)) {
          populateCloudModelsSelect(engine);
        }
      }
      refreshDefaultEngineStatusBadge();
      renderRoutedCredentials();
      scheduleWindowResize();
      btn.classList.add("flash-ok");
      setTimeout(() => btn.classList.remove("flash-ok"), 1400);
    } catch (err) {
      const errText = String(err);
      state.routeTestResults[engine] = { text: errText, kind: "err" };
      setStatus("testStatusLabel", errText, "err");
    } finally {
      btn.disabled = false;
    }
  });

  $("detectLocalBtn").addEventListener("click", async () => {
    const btn = $("detectLocalBtn");
    btn.disabled = true;
    setStatus("testStatusLabel", t("btn.scanning", "Scanning…"));
    try {
      const found = await invoke("lektor_detect_local_ai");
      if (!found.length) {
        setStatus(
          "testStatusLabel",
          t("settings.noLocalServer", "No local server found on 127.0.0.1"),
          "err"
        );
        return;
      }
      const first = found[0];
      $("engineSelect").value = "local";
      if (state.draftSettings) {
        state.draftSettings.default_engine = "local";
        state.draftSettings.local_base_url = first.base_url;
        if (first.recommended_model) state.draftSettings.local_model = first.recommended_model;
      }
      recordVerifiedStatus("local", formatLocalModels(first.name, first.models.length), first.models);
      updateEngineFieldVisibility("local");
      $("localBaseUrl").value = first.base_url;
      if (first.recommended_model) $("localModel").value = first.recommended_model;

      const sel = $("localModelSelect");
      sel.replaceChildren();
      first.models.forEach((m) => {
        const opt = document.createElement("option");
        opt.value = m;
        opt.textContent = m;
        sel.appendChild(opt);
      });
      if (first.recommended_model) sel.value = first.recommended_model;
      toggleHidden("localModelsRow", first.models.length === 0);

      refreshDefaultEngineStatusBadge();
      scheduleWindowResize();
    } catch (err) {
      setStatus("testStatusLabel", String(err), "err");
    } finally {
      btn.disabled = false;
    }
  });

  document.querySelectorAll("#uiLangSeg .seg").forEach((b) => {
    b.addEventListener("click", () => {
      state.draftSettings.ui_language = b.dataset.uilang;
      document.querySelectorAll("#uiLangSeg .seg").forEach((x) => x.classList.toggle("active", x === b));
    });
  });

  document.querySelectorAll("#themeSeg .seg").forEach((b) => {
    b.addEventListener("click", () => {
      state.draftSettings.theme = b.dataset.themeChoice;
      applyTheme(state.draftSettings.theme);
      document.querySelectorAll("#themeSeg .seg").forEach((x) => x.classList.toggle("active", x === b));
    });
  });

  $("addTermBtn").addEventListener("click", () => {
    const val = $("termInput").value.trim();
    if (!val || state.draftSettings.protected_terms.includes(val)) return;
    if (state.draftSettings.protected_terms.length >= 50) return;
    state.draftSettings.protected_terms.push(val);
    $("termInput").value = "";
    renderProtectedTerms(state.draftSettings.protected_terms);
  });
  $("termInput").addEventListener("keydown", (ev) => {
    if (ev.key === "Enter" && !ev.isComposing) {
      ev.preventDefault();
      $("addTermBtn").click();
    }
  });

  $("autoUpdatesToggleBtn")?.addEventListener("click", () => {
    if (!state.draftSettings) return;
    state.draftSettings.check_updates_auto = !(state.draftSettings.check_updates_auto !== false);
    syncAutoUpdatesButton();
  });

  $("checkUpdatesBtn").addEventListener("click", async () => {
    const btn = $("checkUpdatesBtn");
    if (state.updateAvailableUrl) {
      invoke("lektor_open_external_url", { url: state.updateAvailableUrl }).catch(() => {});
      return;
    }
    btn.textContent = t("btn.checking", "Checking…");
    try {
      const info = await invoke("lektor_check_updates");
      if (info.update_available && info.release?.version) {
        state.updateAvailableUrl = "https://github.com/Bostame/lektor/releases/latest";
        btn.textContent = t("btn.updateVersion", "Update v{version}").replace(
          "{version}",
          info.release.version
        );
      } else {
        state.updateAvailableUrl = "";
        btn.textContent = t("btn.upToDate", "Up to date");
      }
    } catch {
      state.updateAvailableUrl = "";
      btn.textContent = t("btn.retryUpdate", "Retry update");
    }
  });

  document.querySelectorAll(".onboard-opt").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.onboardChoice = btn.dataset.onboard;
      document.querySelectorAll(".onboard-opt").forEach((b) => b.classList.toggle("selected", b === btn));
      syncOnboardingInlineSetup();
    });
  });

  $("onboardDetectLocalBtn").addEventListener("click", async () => {
    const btn = $("onboardDetectLocalBtn");
    btn.disabled = true;
    setStatus("onboardLocalStatus", t("btn.scanning", "Scanning…"));
    try {
      const found = await invoke("lektor_detect_local_ai");
      if (!found.length) {
        setStatus("onboardLocalStatus", t("settings.noLocalServer", "No local server found on 127.0.0.1"), "err");
        return;
      }
      const first = found[0];
      $("onboardLocalUrl").value = first.base_url;
      if (first.recommended_model) $("onboardLocalModel").value = first.recommended_model;
      setStatus("onboardLocalStatus", formatLocalModels(first.name, first.models.length), "ok");
    } catch (err) {
      setStatus("onboardLocalStatus", String(err), "err");
    } finally {
      btn.disabled = false;
    }
  });

  $("onboardClearGatewayKeyBtn").addEventListener("click", async () => {
    try {
      await invoke("lektor_save_secret", { slot: "gateway", value: "" });
      state.hasKeys.gateway = false;
      $("onboardGatewayKey").value = "";
      $("onboardGatewayKey").placeholder = t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
      $("onboardGatewayKeyStatus").textContent = "";
      toggleHidden("onboardGatewayKeyRow", true);
      toggleHidden("onboardGatewayModelRow", true);
      setStatus("onboardGatewayStatus", "");
      resizeWindowImmediate();
    } catch (err) {
      setStatus("onboardGatewayStatus", String(err), "err");
    }
  });

  $("onboardTestGatewayBtn").addEventListener("click", async () => {
    const btn = $("onboardTestGatewayBtn");
    const draftUrl = $("onboardGatewayUrl").value.trim() || null;
    const draftKey = $("onboardGatewayKey").value.trim() || null;
    btn.disabled = true;
    setStatus("onboardGatewayStatus", t("btn.testing", "Testing…"));
    try {
      await invoke("lektor_test_provider", { engine: "gateway", draftUrl, draftKey });
      const list = await invoke("lektor_fetch_gateway_providers", { draftUrl, draftKey });
      state.gatewayProviders = list || [];
      const sel = $("onboardGatewayModelSelect");
      sel.replaceChildren();
      const autoOpt = document.createElement("option");
      autoOpt.value = "";
      autoOpt.textContent = t("engine.serverDefault", "Auto (Server Default)");
      sel.appendChild(autoOpt);
      state.gatewayProviders.forEach((p) => {
        const opt = document.createElement("option");
        opt.value = p.id;
        opt.textContent = formatGatewayProviderLabel(p);
        sel.appendChild(opt);
      });
      toggleHidden("onboardGatewayModelRow", state.gatewayProviders.length === 0);
      setStatus(
        "onboardGatewayStatus",
        formatConnectedProviders(state.gatewayProviders.length),
        "ok"
      );
      resizeWindowImmediate();
    } catch (err) {
      setStatus("onboardGatewayStatus", String(err), "err");
    } finally {
      btn.disabled = false;
    }
  });

  async function completeOnboarding({ skipped = false } = {}) {
    try {
      const next = structuredClone(state.settings);
      next.onboarding_completed = true;
      if (!skipped) {
        next.default_engine = state.onboardChoice;
        if (state.onboardChoice === "local") {
          const u = $("onboardLocalUrl").value.trim();
          const m = $("onboardLocalModel").value.trim();
          if (u) next.local_base_url = u;
          if (m) next.local_model = m;
        } else if (state.onboardChoice === "gateway") {
          const u = $("onboardGatewayUrl").value.trim();
          const k = $("onboardGatewayKey").value.trim();
          const p = $("onboardGatewayModelSelect").value;
          const urlChanged = Boolean(u && u !== next.gateway_url);
          if (u) next.gateway_url = u;
          if (p) {
            next.gateway_provider = p;
          } else if (urlChanged || $("onboardGatewayModelSelect").options.length > 1) {
            next.gateway_provider = "";
          }
          if (k) {
            state.hasKeys.gateway = await invoke("lektor_save_secret", { slot: "gateway", value: k });
          }
          $("onboardGatewayKey").value = "";
        }
      } else if (state.savedGatewayProviders !== null) {
        state.gatewayProviders = state.savedGatewayProviders;
      }
      state.savedGatewayProviders = null;
      state.settings = await invoke("lektor_save_settings", { nextSettings: next });
      if (state.settings.gateway_url) {
        try {
          state.gatewayProviders = await invoke("lektor_fetch_gateway_providers", { draftUrl: null, draftKey: null });
        } catch {
          state.gatewayProviders = [];
        }
      }
      state.availableEngines = await invoke("lektor_list_available_engines");
      updatePillarUI();
      showView("hudView");
    } catch (err) {
      if (state.onboardStep === 0 && state.onboardChoice === "gateway") {
        setStatus("onboardGatewayStatus", String(err), "err");
      } else if (state.onboardStep === 0 && state.onboardChoice === "local") {
        setStatus("onboardLocalStatus", String(err), "err");
      } else {
        setStatus("onboardPlatformNote", String(err), "err");
      }
    }
  }

  async function toggleGnomeShortcuts() {
    const nextEnable = !state.platform.gnome_shortcuts_installed;
    const btns = [$("gnomeShortcutsBtn"), $("onboardGnomeShortcutsBtn")].filter(Boolean);
    btns.forEach((b) => {
      b.disabled = true;
    });
    try {
      const active = await invoke("lektor_configure_gnome_shortcuts", { enable: nextEnable });
      state.platform.gnome_shortcuts_installed = Boolean(active);
      syncGnomeShortcutsUI();
      btns.forEach((b) => {
        b.classList.add("flash-ok");
        setTimeout(() => b.classList.remove("flash-ok"), 1400);
      });
    } catch (err) {
      setStatus("gnomeShortcutsStatus", String(err), "err");
      setStatus("onboardGnomeStatus", String(err), "err");
    } finally {
      btns.forEach((b) => {
        b.disabled = false;
      });
    }
  }
  $("gnomeShortcutsBtn")?.addEventListener("click", toggleGnomeShortcuts);
  $("onboardGnomeShortcutsBtn")?.addEventListener("click", toggleGnomeShortcuts);

  $("openChromeStoreBtn").addEventListener("click", () => {
    invoke("lektor_open_external_url", {
      url: "https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo",
    }).catch(() => {});
  });
  $("openFirefoxStoreBtn").addEventListener("click", () => {
    invoke("lektor_open_external_url", {
      url: "https://addons.mozilla.org/en-US/firefox/addon/lektor/",
    }).catch(() => {});
  });

  $("skipOnboardBtn").addEventListener("click", () => completeOnboarding({ skipped: true }));
  $("backOnboardBtn").addEventListener("click", () => {
    if (state.onboardStep > 0) {
      state.onboardStep -= 1;
      renderOnboardingStep();
    }
  });
  $("nextOnboardBtn").addEventListener("click", () => {
    if (state.onboardStep === 0) {
      const validHttpUrl = (raw) => {
        try {
          const parsed = new URL(raw);
          return (parsed.protocol === "http:" || parsed.protocol === "https:") && Boolean(parsed.hostname);
        } catch {
          return false;
        }
      };
      if (state.onboardChoice === "local") {
        const u = $("onboardLocalUrl").value.trim();
        const m = $("onboardLocalModel").value.trim();
        if (!u || !m || !validHttpUrl(u)) {
          setStatus(
            "onboardLocalStatus",
            t("onboarding.needLocalSetup", "Enter a valid Base URL & Model, or click Detect Local."),
            "err"
          );
          return;
        }
      } else if (state.onboardChoice === "gateway") {
        const u = $("onboardGatewayUrl").value.trim();
        if (!u || !validHttpUrl(u)) {
          setStatus(
            "onboardGatewayStatus",
            t("onboarding.needGatewaySetup", "Enter a valid Gateway URL (http:// or https://) first."),
            "err"
          );
          return;
        }
      }
      state.onboardStep = 1;
      renderOnboardingStep();
    } else {
      completeOnboarding();
    }
  });
}

function syncGnomeShortcutsUI() {
  const canSetup = Boolean(state.platform.can_setup_gnome_shortcuts);
  const installed = Boolean(state.platform.gnome_shortcuts_installed);
  toggleHidden("gnomeShortcutsActions", !canSetup);
  toggleHidden("onboardGnomeShortcutsRow", !canSetup);
  const btnLabel = installed
    ? t("btn.removeUbuntuShortcuts", "Remove Shortcuts")
    : t("btn.enableUbuntuShortcuts", "Enable Ubuntu Shortcuts");
  if ($("gnomeShortcutsBtn")) $("gnomeShortcutsBtn").textContent = btnLabel;
  if ($("onboardGnomeShortcutsBtn")) $("onboardGnomeShortcutsBtn").textContent = btnLabel;
  if (installed) {
    setStatus("gnomeShortcutsStatus", t("status.ubuntuShortcutsActive", "● Active in Ubuntu"), "ok");
    setStatus("onboardGnomeStatus", t("status.ubuntuShortcutsActive", "● Active in Ubuntu"), "ok");
  } else {
    setStatus("gnomeShortcutsStatus", "");
    setStatus(
      "onboardGnomeStatus",
      t("onboarding.gnomeShortcutsHint", "Register Alt+Shift+L / R / T directly in Ubuntu GNOME Shortcuts")
    );
  }
  const cli = state.platform.cli_command || "lektor-desktop";
  setText("waylandCmdFix", `${cli} --toggle`);
  setText("waylandCmdRewrite", `${cli} --summon rewrite`);
  setText("waylandCmdTranslate", `${cli} --summon translate`);
  if (!state.platform.can_configure_gnome_shortcuts) {
    setText(
      "waylandShortcutsSub",
      t(
        "shortcut.waylandSubManual",
        "Wayland blocks app-grabbed hotkeys. Bind these commands in System Settings → Keyboard → Custom Shortcuts:"
      )
    );
  }
}

function applySummonPayload(payload) {
  const target =
    typeof payload === "string"
      ? payload
      : payload && typeof payload === "object" && typeof payload.pillar === "string"
        ? payload.pillar
        : null;
  const autoRun = Boolean(payload && typeof payload === "object" && payload.auto_run);
  const clip =
    payload && typeof payload === "object" && typeof payload.clipboard_text === "string"
      ? payload.clipboard_text.trim()
      : "";

  const prevPillar = state.pillar;
  lastWindowHeight = 0;
  if (state.activeView === "settingsView") discardSettingsDraft();
  showView("hudView");
  showError("");
  if (target && ["fix", "rewrite", "translate"].includes(target)) {
    state.pillar = target;
    updatePillarUI();
  }
  const pillarChanged = state.pillar !== prevPillar;
  const draftEl = $("draftInput");
  if (clip && clip !== state.lastSummonClipboard) {
    resetInFlightRequest();
    localScanSeq += 1;
    draftEl.value = clip;
    state.lastSummonClipboard = clip;
    state.lastResult = null;
    state.undoStack = [];
    renderResult();
    renderLocalHints([]);
    updateCounter();
    updatePillarUI();
  } else if (pillarChanged) {
    resetInFlightRequest();
    state.lastResult = null;
    renderResult();
  }
  draftEl.focus();
  if (autoRun && draftEl.value.trim()) {
    runPrimaryAction();
  } else {
    scheduleLocalScan();
    scheduleLiveAi();
  }
}

async function bootstrap() {
  wireEvents();
  try {
    // Register event listeners BEFORE initial IPC awaits so startup `lektor:secrets_ready` is never missed
    const listen = window.__TAURI__?.event?.listen;
    if (typeof listen === "function") {
      listen("lektor:summon", (ev) => applySummonPayload(ev?.payload));
      listen("lektor:secrets_ready", async () => {
        try {
          const [snap, engines] = await Promise.all([
            invoke("lektor_get_settings"),
            invoke("lektor_list_available_engines"),
          ]);
          state.hasKeys = snap.has_keys || {};
          state.availableEngines = engines || [];
          updateEngineBadge();
          if (state.activeView === "onboardingView") {
            $("onboardGatewayKey").placeholder = state.hasKeys.gateway
              ? "••••••••••••••••••••••••••••"
              : t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
            $("onboardGatewayKeyStatus").textContent = state.hasKeys.gateway
              ? t("settings.keyStored", "● Encrypted in Credential Vault")
              : "";
            toggleHidden("onboardGatewayKeyRow", !state.hasKeys.gateway);
          } else if (state.activeView === "settingsView") {
            const hasGw = Boolean(state.hasKeys.gateway);
            $("gatewayKey").placeholder = hasGw
              ? "••••••••••••••••••••••••••••"
              : t("placeholder.gatewayKey", "Paste LEKTOR_API_KEY…");
            setText(
              "gatewayKeyStatus",
              hasGw ? t("settings.keyStored", "● Encrypted in Credential Vault") : t("settings.noKeySaved", "No key saved")
            );
            toggleHidden("clearGatewayKeyBtn", !hasGw);
            updateEngineFieldVisibility($("engineSelect").value);
            refreshDefaultEngineStatusBadge();
            renderRoutedCredentials();
          }
        } catch {}
      });
      listen("lektor:stream_delta", (ev) => {
        if (!state.isLoading) return;
        const payload = ev?.payload;
        if (payload && typeof payload === "object") {
          if (payload.request_id !== state.activeRequestId) return;
          const chunk = String(payload.chunk || "");
          if (chunk) {
            state.streamingText += chunk;
            renderStreamingPreview();
          }
        } else if (typeof payload === "string" && payload) {
          state.streamingText += payload;
          renderStreamingPreview();
        }
      });
    }

    const [platform, languages, snap, engines] = await Promise.all([
      invoke("lektor_platform_info"),
      invoke("lektor_list_languages"),
      invoke("lektor_get_settings"),
      invoke("lektor_list_available_engines"),
    ]);
    state.platform = platform;
    state.languages = languages;
    state.settings = snap.settings;
    state.hasKeys = snap.has_keys || {};
    state.isPinned = Boolean(state.settings.is_pinned);
    if (state.settings.remember_tone !== false) {
      if (state.settings.last_tone) state.tone = state.settings.last_tone;
      if (state.settings.last_formality) state.formality = state.settings.last_formality;
      if (state.settings.last_language) state.language = state.settings.last_language;
    }
    state.availableEngines = engines || [];

    setText("versionLabel", `v${platform.version}`);
    const prefix = platform.shortcut_prefix || (platform.os === "linux" ? "Alt+Shift" : "Ctrl+Alt");
    document.querySelectorAll("[data-global-key]").forEach((el) => {
      el.textContent = `${prefix}+${el.dataset.globalKey}`;
    });
    populateLanguageSelects();
    applyTheme(state.settings.theme);
    await loadAndApplyLocale(state.settings.ui_language);
    syncPinButton();
    toggleHidden("waylandShortcutsCard", !platform.is_wayland);
    syncGnomeShortcutsUI();
    setText(
      "onboardPlatformNote",
      platform.is_wayland
        ? t("onboarding.waylandNote", "Wayland active: copy text first, then summon Lektor via Ubuntu Shortcuts (Alt+Shift+L / R / T).")
        : t("onboarding.shortcutsReady", "Select text in any app and press Ctrl+Alt+L / R / T").replace(
            /(Ctrl\+Alt|Strg\+Alt)/g,
            prefix
          )
    );
    updateLanguagePairButtons();
    syncControlSelections();
    updatePillarUI();

    // Non-blocking background Gateway provider refresh so startup renders HUD in <10 ms
    if (state.settings.gateway_url) {
      invoke("lektor_fetch_gateway_providers", { draftUrl: null, draftKey: null })
        .then(async (list) => {
          state.gatewayProviders = list || [];
          state.availableEngines = await invoke("lektor_list_available_engines");
          updateEngineBadge();
          if (state.activeView === "settingsView") {
            populateGatewayProviderSelect(state.draftSettings?.gateway_provider || "");
            syncRoutingGatewayOptions();
            refreshDefaultEngineStatusBadge();
            renderRoutedCredentials();
          }
        })
        .catch(() => {});
    }

    if (!state.settings.onboarding_completed) {
      openOnboarding();
    } else {
      showView("hudView");
      invoke("lektor_take_initial_summon")
        .then((initial) => {
          if (initial) applySummonPayload(initial);
        })
        .catch(() => {});
    }

    if (typeof ResizeObserver === "function") {
      const ro = new ResizeObserver(scheduleWindowResize);
      ["draftInput", "resultSection", "localHintsBox", "errorBanner", "settingsScroll", "routingDetails"].forEach(
        (id) => {
          const el = $(id);
          if (el) ro.observe(el);
        }
      );
      const onboardCard = document.querySelector(".onboarding-card");
      if (onboardCard) ro.observe(onboardCard);
    }
    scheduleWindowResize();
  } catch (err) {
    showError(err);
  }
}

function measureStackHeight(container) {
  if (!container) return 0;
  const style = getComputedStyle(container);
  const gap = parseFloat(style.rowGap || style.gap) || 0;
  const padTop = parseFloat(style.paddingTop) || 0;
  const padBot = parseFloat(style.paddingBottom) || 0;
  let total = padTop + padBot;
  let count = 0;
  for (const child of container.children) {
    if (child.classList.contains("hidden") || getComputedStyle(child).display === "none") continue;
    total += child.id === "settingsScroll"
      ? measureStackHeight(child)
      : child.getBoundingClientRect().height;
    count += 1;
  }
  if (count > 1) total += gap * (count - 1);
  return total;
}

let resizeTimer = null;
let resizeSettleTimer = null;
let lastWindowHeight = 0;
function resizeWindowImmediate() {
  requestAnimationFrame(() => {
    const shell = $("shell");
    const activePanel = $(state.activeView);
    if (!shell || !activePanel) return;
    const topbar = shell.querySelector(".topbar");
    const shellStyle = getComputedStyle(shell);
    const shellGap = parseFloat(shellStyle.rowGap || shellStyle.gap) || 10;
    const shellPadBot = parseFloat(shellStyle.paddingBottom) || 14;
    const topbarH = topbar ? topbar.getBoundingClientRect().height : 46;
    const desired = Math.ceil(topbarH + shellGap + measureStackHeight(activePanel) + shellPadBot) + 4;
    if (Math.abs(desired - lastWindowHeight) <= 2) return;
    lastWindowHeight = desired;
    invoke("lektor_resize_window", { height: desired }).catch(() => {});
  });
}

function scheduleWindowResize() {
  if (resizeTimer) clearTimeout(resizeTimer);
  if (resizeSettleTimer) clearTimeout(resizeSettleTimer);
  resizeTimer = setTimeout(resizeWindowImmediate, 16);
  // Follow-up pass catches delayed WebKitGTK reflow when #resultSection appears
  resizeSettleTimer = setTimeout(resizeWindowImmediate, 95);
}

bootstrap();
