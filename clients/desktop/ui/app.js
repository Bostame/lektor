// Lektor Desktop UI — Zero-framework pure-DOM controller (SEC-06 compliant).

const invoke = (cmd, args = {}) => {
  const api = window.__TAURI__?.core?.invoke;
  if (typeof api !== "function") {
    return Promise.reject(new Error("Tauri IPC bridge unavailable."));
  }
  return api(cmd, args);
};

const state = {
  pillar: "fix",
  tone: "rephrase",
  language: "auto",
  formality: "auto",
  explain: false,
  diffMode: "diff",
  settings: null,
  hasKeys: {},
  languages: [],
  platform: { os: "linux", is_wayland: false, version: "0.7.6" },
  lastResult: null,
  lastLocalHints: [],
  undoStack: [],
  draftSettings: null,
  onboardChoice: "offline",
  locale: null,
};

const $ = (id) => document.getElementById(id);

function setText(id, text) {
  const el = $(id);
  if (el) el.textContent = text;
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
    return;
  }
  banner.textContent = String(message);
  banner.classList.remove("hidden");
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

function updateCounter() {
  const text = $("draftInput").value;
  const words = text.trim() ? text.trim().split(/\s+/).length : 0;
  setText("counterLabel", `${words}w · ${text.length}c`);
}

function updatePillarUI() {
  document.querySelectorAll(".pillar").forEach((btn) => {
    const active = btn.dataset.pillar === state.pillar;
    btn.classList.toggle("active", active);
    btn.setAttribute("aria-selected", String(active));
  });
  toggleHidden("rewriteTones", state.pillar !== "rewrite");
  toggleHidden("instructionRow", state.pillar !== "rewrite");

  const engine = state.settings?.default_engine || "offline";
  const cta = $("primaryActionBtn");
  if (state.pillar === "fix") {
    cta.textContent = engine === "offline" ? "Fix" : "AI Fix";
  } else if (state.pillar === "translate") {
    cta.textContent = "Translate";
  } else {
    const label = state.tone.charAt(0).toUpperCase() + state.tone.slice(1);
    cta.textContent = `AI ${label}`;
  }
  updateCapabilityNotice();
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
  const routeTranslate = state.settings?.routing?.translate || "default";
  const targetLangs = [
    state.settings?.primary_language,
    state.settings?.secondary_language,
  ];
  const usesDeepL =
    state.pillar === "translate" &&
    (routeTranslate === "deepl" || state.settings?.default_engine === "deepl");
  if (usesDeepL) {
    const unsupported = state.languages.find(
      (l) => targetLangs.includes(l.code_str) && !l.deepl_target
    );
    if (unsupported) {
      notice.textContent = `DeepL API does not support ${unsupported.name} yet — switch Translate to an AI engine in Settings.`;
      notice.classList.remove("hidden");
      return;
    }
  }
  notice.classList.add("hidden");
  notice.textContent = "";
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
    return;
  }
  fixBtn.textContent = `Fix All (${fixable.length})`;
  fixBtn.classList.toggle("hidden", fixable.length === 0);

  hints.slice(0, 6).forEach((hint) => {
    const row = document.createElement("div");
    row.className = "hint-item";

    const desc = document.createElement("span");
    desc.textContent = `${hint.original} → ${hint.suggestion} (${hint.reason})`;
    row.appendChild(desc);

    box.appendChild(row);
  });
  box.classList.remove("hidden");
}

let localScanTimer = null;
function scheduleLocalScan() {
  if (localScanTimer) clearTimeout(localScanTimer);
  localScanTimer = setTimeout(async () => {
    const text = $("draftInput").value;
    if (!text.trim() || state.pillar !== "fix") {
      renderLocalHints([]);
      return;
    }
    try {
      const out = await invoke("lektor_check_local", {
        text,
        language: state.language,
      });
      renderLocalHints(out.hints || []);
    } catch {
      renderLocalHints([]);
    }
  }, 140);
}

function renderResult() {
  const sec = $("resultSection");
  const res = state.lastResult;
  if (!res) {
    sec.classList.add("hidden");
    return;
  }
  setText("resultMeta", `${res.provider_label} · ${res.latency_ms} ms`);
  const body = $("resultBody");
  body.replaceChildren();

  if (state.diffMode === "diff" && Array.isArray(res.diff) && res.diff.length > 0) {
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
  toggleHidden("waylandHint", !state.platform.is_wayland);
  sec.classList.remove("hidden");
}

async function runPrimaryAction() {
  showError("");
  const text = $("draftInput").value;
  if (!text.trim()) {
    showError("Enter or paste text first.");
    return;
  }

  // Offline Fix fast path (0 ms)
  const engine = state.settings?.default_engine || "offline";
  const routeFix = state.settings?.routing?.fix || "default";
  if (state.pillar === "fix" && (engine === "offline" || routeFix === "offline")) {
    try {
      const out = await invoke("lektor_check_local", { text, language: state.language });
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

  const cta = $("primaryActionBtn");
  const prevLabel = cta.textContent;
  cta.disabled = true;
  cta.textContent = "Working…";
  try {
    const out = await invoke("lektor_rewrite", {
      input: {
        text,
        mode: activeMode(),
        language: state.language,
        formality: state.formality,
        explain: state.explain,
        instruction: state.pillar === "rewrite" ? $("instructionInput").value.trim() : "",
      },
    });
    if (state.lastResult) state.undoStack.push(state.lastResult);
    state.lastResult = out;
    state.diffMode = "diff";
    renderResult();
  } catch (err) {
    showError(err);
  } finally {
    cta.disabled = false;
    cta.textContent = prevLabel;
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

function updateEngineFieldVisibility(engine) {
  toggleHidden("localFields", engine !== "local");
  toggleHidden("gatewayFields", engine !== "gateway");
  toggleHidden("cloudFields", !["gemini", "claude", "openai", "mistral", "custom"].includes(engine));
  if (state.draftSettings) {
    const modelMap = {
      gemini: state.draftSettings.gemini_model,
      claude: state.draftSettings.claude_model,
      openai: state.draftSettings.openai_model,
      mistral: state.draftSettings.mistral_model,
      custom: state.draftSettings.custom_model,
    };
    if (engine in modelMap) {
      $("cloudModel").value = modelMap[engine] || "";
      setText(
        "cloudKeyStatus",
        state.hasKeys[engine] ? `● ${engine} key stored in OS Credential Vault` : "No key saved yet"
      );
    }
  }
}

function renderProtectedTerms(terms) {
  const wrap = $("termsChips");
  wrap.replaceChildren();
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
        (t) => t !== term
      );
      renderProtectedTerms(state.draftSettings.protected_terms);
    });
    chip.append(lbl, rm);
    wrap.appendChild(chip);
  });
}

function openSettings() {
  state.draftSettings = structuredClone(state.settings);
  $("engineSelect").value = state.draftSettings.default_engine;
  $("localBaseUrl").value = state.draftSettings.local_base_url;
  $("localModel").value = state.draftSettings.local_model;
  $("gatewayUrl").value = state.draftSettings.gateway_url;
  $("gatewayKey").value = "";
  $("cloudKey").value = "";
  $("deeplBaseUrl").value = state.draftSettings.deepl_base_url;
  $("deeplKey").value = "";
  $("routeFix").value = state.draftSettings.routing.fix;
  $("routeRewrite").value = state.draftSettings.routing.rewrite;
  $("routeTranslate").value = state.draftSettings.routing.translate;
  $("primaryLangSelect").value = state.draftSettings.primary_language;
  $("secondaryLangSelect").value = state.draftSettings.secondary_language;

  setText(
    "gatewayKeyStatus",
    state.hasKeys.gateway ? "● Key stored in OS Credential Vault" : "No key saved yet"
  );
  setText(
    "deeplKeyStatus",
    state.hasKeys.deepl ? "● DeepL key stored in OS Credential Vault" : "No DeepL key saved"
  );

  document.querySelectorAll("#uiLangSeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.uilang === state.draftSettings.ui_language);
  });
  document.querySelectorAll("#themeSeg .seg").forEach((b) => {
    b.classList.toggle("active", b.dataset.themeChoice === state.draftSettings.theme);
  });

  updateEngineFieldVisibility(state.draftSettings.default_engine);
  renderProtectedTerms(state.draftSettings.protected_terms);
  toggleHidden("hudView", true);
  toggleHidden("settingsView", false);
}

async function saveSettingsForm() {
  const s = state.draftSettings;
  s.default_engine = $("engineSelect").value;
  s.local_base_url = $("localBaseUrl").value.trim();
  s.local_model = $("localModel").value.trim();
  s.gateway_url = $("gatewayUrl").value.trim();
  s.deepl_base_url = $("deeplBaseUrl").value.trim();
  s.routing.fix = $("routeFix").value;
  s.routing.rewrite = $("routeRewrite").value;
  s.routing.translate = $("routeTranslate").value;
  s.primary_language = $("primaryLangSelect").value;
  s.secondary_language = $("secondaryLangSelect").value;

  const gwKey = $("gatewayKey").value.trim();
  if (gwKey) {
    state.hasKeys.gateway = await invoke("lektor_save_secret", {
      slot: "gateway",
      value: gwKey,
    });
  }
  const deeplKey = $("deeplKey").value.trim();
  if (deeplKey) {
    state.hasKeys.deepl = await invoke("lektor_save_secret", {
      slot: "deepl",
      value: deeplKey,
    });
  }
  const cloudModel = $("cloudModel").value.trim();
  if (cloudModel) {
    if (s.default_engine === "gemini") s.gemini_model = cloudModel;
    else if (s.default_engine === "claude") s.claude_model = cloudModel;
    else if (s.default_engine === "openai") s.openai_model = cloudModel;
    else if (s.default_engine === "mistral") s.mistral_model = cloudModel;
    else if (s.default_engine === "custom") s.custom_model = cloudModel;
  }
  const cloudKey = $("cloudKey").value.trim();
  if (cloudKey && ["gemini", "claude", "openai", "mistral", "custom"].includes(s.default_engine)) {
    state.hasKeys[s.default_engine] = await invoke("lektor_save_secret", {
      slot: s.default_engine,
      value: cloudKey,
    });
  }

  state.settings = await invoke("lektor_save_settings", { nextSettings: s });
  applyTheme(state.settings.theme);
  await loadAndApplyLocale(state.settings.ui_language);
  updateLanguagePairButtons();
  updateEngineBadge();
  updatePillarUI();

  const btn = $("saveSettingsBtn");
  btn.textContent = "✓ Saved";
  btn.classList.add("flash-ok");
  setTimeout(() => {
    btn.textContent = "Save";
    btn.classList.remove("flash-ok");
    toggleHidden("settingsView", true);
    toggleHidden("hudView", false);
  }, 900);
}

function updateEngineBadge() {
  const eng = state.settings?.default_engine || "offline";
  const map = {
    offline: "Offline (0 ms)",
    local: `Local (${state.settings?.local_model || "Ollama"})`,
    gateway: "Self-Hosted Gateway",
    gemini: `Gemini (${state.settings?.gemini_model || "flash"})`,
    claude: `Claude (${state.settings?.claude_model || "haiku"})`,
    openai: `OpenAI (${state.settings?.openai_model || "gpt-4o-mini"})`,
    mistral: `Mistral (${state.settings?.mistral_model || "small"})`,
    custom: "Custom API",
  };
  setText("engineBadge", map[eng] || eng);
}

async function loadAndApplyLocale(uiLang) {
  const resolved =
    uiLang === "de" || (uiLang === "auto" && (navigator.language || "").toLowerCase().startsWith("de"))
      ? "de"
      : "en";
  try {
    state.locale = await invoke("lektor_get_locale", { code: resolved });
    const s = state.locale?.strings || {};
    if (s.pillar_fix) document.querySelector('[data-pillar="fix"]').textContent = s.pillar_fix;
    if (s.pillar_rewrite) document.querySelector('[data-pillar="rewrite"]').textContent = s.pillar_rewrite;
    if (s.pillar_translate) document.querySelector('[data-pillar="translate"]').textContent = s.pillar_translate;
    if (s.settings_title) document.querySelector(".settings-title").textContent = s.settings_title;
    if (s.btn_save) $("saveSettingsBtn").textContent = s.btn_save;
    if (s.btn_cancel) $("cancelSettingsBtn").textContent = s.btn_cancel;
    if (s.btn_copy_result) $("copyResultBtn").textContent = s.btn_copy_result;
    if (s.btn_use_as_input) $("useAsInputBtn").textContent = s.btn_use_as_input;
  } catch {
    // Fallback cleanly to built-in English labels
  }
}

function wireEvents() {
  document.querySelectorAll(".pillar").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.pillar = btn.dataset.pillar;
      updatePillarUI();
      scheduleLocalScan();
    });
  });

  document.querySelectorAll(".subpill").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.tone = btn.dataset.tone;
      document.querySelectorAll(".subpill").forEach((b) => b.classList.toggle("active", b === btn));
      updatePillarUI();
    });
  });

  document.querySelectorAll("#langSeg .seg").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.language = btn.dataset.lang;
      document.querySelectorAll("#langSeg .seg").forEach((b) => b.classList.toggle("active", b === btn));
      scheduleLocalScan();
    });
  });

  document.querySelectorAll("#formalitySeg .seg").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.formality = btn.dataset.formality;
      document
        .querySelectorAll("#formalitySeg .seg")
        .forEach((b) => b.classList.toggle("active", b === btn));
    });
  });

  $("explainBtn").addEventListener("click", () => {
    state.explain = !state.explain;
    $("explainBtn").classList.toggle("active-accent", state.explain);
    $("explainBtn").setAttribute("aria-pressed", String(state.explain));
  });

  $("draftInput").addEventListener("input", () => {
    updateCounter();
    scheduleLocalScan();
  });

  $("primaryActionBtn").addEventListener("click", runPrimaryAction);
  $("runInstructionBtn").addEventListener("click", runPrimaryAction);

  $("localFixBtn").addEventListener("click", async () => {
    const out = await invoke("lektor_check_local", {
      text: $("draftInput").value,
      language: state.language,
    });
    $("draftInput").value = out.fixed_text;
    updateCounter();
    renderLocalHints([]);
  });

  $("clearBtn").addEventListener("click", () => {
    $("draftInput").value = "";
    updateCounter();
    renderLocalHints([]);
    showError("");
  });

  $("pasteBtn").addEventListener("click", async () => {
    try {
      const clip = await navigator.clipboard.readText();
      if (clip) {
        $("draftInput").value = clip;
        updateCounter();
        scheduleLocalScan();
      }
    } catch {
      showError("Clipboard read unavailable — press Ctrl+V inside the box.");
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
    state.lastResult = null;
    renderResult();
  });

  $("copyResultBtn").addEventListener("click", async () => {
    if (!state.lastResult) return;
    await navigator.clipboard.writeText(state.lastResult.rewritten_text);
    const btn = $("copyResultBtn");
    btn.textContent = "✓ Copied";
    btn.classList.add("flash-ok");
    setTimeout(() => {
      btn.textContent = "Copy Result";
      btn.classList.remove("flash-ok");
    }, 1200);
  });

  $("useAsInputBtn").addEventListener("click", () => {
    if (!state.lastResult) return;
    $("draftInput").value = state.lastResult.rewritten_text;
    updateCounter();
    scheduleLocalScan();
  });

  $("undoBtn").addEventListener("click", () => {
    const prev = state.undoStack.pop();
    if (prev) {
      state.lastResult = prev;
      renderResult();
    }
  });

  $("settingsBtn").addEventListener("click", openSettings);
  $("cancelSettingsBtn").addEventListener("click", () => {
    applyTheme(state.settings.theme);
    toggleHidden("settingsView", true);
    toggleHidden("hudView", false);
  });
  $("saveSettingsBtn").addEventListener("click", saveSettingsForm);
  $("engineSelect").addEventListener("change", (e) => updateEngineFieldVisibility(e.target.value));

  $("testEngineBtn").addEventListener("click", async () => {
    const btn = $("testEngineBtn");
    const engine = $("engineSelect").value;
    btn.disabled = true;
    setText("testStatusLabel", "Testing…");
    try {
      const msg = await invoke("lektor_test_provider", { engine });
      setText("testStatusLabel", `✓ ${msg}`);
      btn.classList.add("flash-ok");
      setTimeout(() => btn.classList.remove("flash-ok"), 1400);
    } catch (err) {
      setText("testStatusLabel", String(err));
    } finally {
      btn.disabled = false;
    }
  });

  $("detectLocalBtn").addEventListener("click", async () => {
    setText("localDetectStatus", "Scanning 127.0.0.1…");
    const found = await invoke("lektor_detect_local_ai");
    if (!found.length) {
      setText("localDetectStatus", "No local Ollama / LM Studio / MLX server detected on 127.0.0.1.");
      return;
    }
    const first = found[0];
    $("engineSelect").value = "local";
    updateEngineFieldVisibility("local");
    $("localBaseUrl").value = first.base_url;
    if (first.recommended_model) $("localModel").value = first.recommended_model;
    setText(
      "localDetectStatus",
      `Detected ${first.name} (${first.models.length} model${first.models.length === 1 ? "" : "s"})`
    );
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

  $("checkUpdatesBtn").addEventListener("click", async () => {
    const btn = $("checkUpdatesBtn");
    btn.textContent = "Checking…";
    try {
      const info = await invoke("lektor_check_updates");
      btn.textContent = info.update_available
        ? `Update v${info.release.version} available`
        : "Up to date";
    } catch {
      btn.textContent = "Check failed";
    }
  });

  $("hideBtn").addEventListener("click", () => {
    window.__TAURI__?.window?.getCurrentWindow?.().hide();
  });

  document.querySelectorAll(".onboard-opt").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.onboardChoice = btn.dataset.onboard;
      document.querySelectorAll(".onboard-opt").forEach((b) => b.classList.toggle("selected", b === btn));
    });
  });

  $("finishOnboardBtn").addEventListener("click", async () => {
    const next = structuredClone(state.settings);
    next.default_engine = state.onboardChoice;
    next.onboarding_completed = true;
    state.settings = await invoke("lektor_save_settings", { nextSettings: next });
    updateEngineBadge();
    updatePillarUI();
    toggleHidden("onboardingView", true);
    toggleHidden("hudView", false);
  });
}

async function bootstrap() {
  wireEvents();
  try {
    const [platform, languages, snap] = await Promise.all([
      invoke("lektor_platform_info"),
      invoke("lektor_list_languages"),
      invoke("lektor_get_settings"),
    ]);
    state.platform = platform;
    state.languages = languages;
    state.settings = snap.settings;
    state.hasKeys = snap.has_keys || {};

    setText("versionLabel", `v${platform.version}`);
    setText(
      "onboardPlatformNote",
      platform.is_wayland
        ? "Wayland detected: Copy Result workflow active"
        : "Global shortcut: Ctrl+Alt+L"
    );

    populateLanguageSelects();
    applyTheme(state.settings.theme);
    await loadAndApplyLocale(state.settings.ui_language);
    updateLanguagePairButtons();
    updateEngineBadge();
    updatePillarUI();

    const listen = window.__TAURI__?.event?.listen;
    if (typeof listen === "function") {
      listen("lektor:summon", (ev) => {
        const target = String(ev?.payload || "");
        if (["fix", "rewrite", "translate"].includes(target)) {
          state.pillar = target;
          updatePillarUI();
          scheduleLocalScan();
        }
      });
    }

    if (!state.settings.onboarding_completed) {
      toggleHidden("hudView", true);
      toggleHidden("onboardingView", false);
    }
  } catch (err) {
    showError(err);
  }
}

bootstrap();
