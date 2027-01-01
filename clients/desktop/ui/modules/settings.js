// Settings view state, Per-Action Routing credential cards, draft rollback, and validated Save.

import {
  renderResult,
  syncControlSelections,
  updateEngineBadge,
  updateLanguagePairButtons,
  updatePillarUI,
} from "./hud.js";
import { loadAndApplyLocale, syncGnomeShortcutsUI } from "./locale.js";
import {
  $,
  ROUTE_PROVIDER_META,
  applyTheme,
  createResetIconSvg,
  formatConnectedModels,
  formatConnectedProviders,
  formatGatewayProviderLabel,
  invoke,
  setStatus,
  setText,
  state,
  syncPinButton,
  t,
  toggleHidden,
} from "./state.js";
import {
  resizeWindowImmediate,
  scheduleWindowResize,
  showError,
  showSaveFeedback,
  showSettingsError,
  showView,
} from "./window.js";

export function populateLanguageSelects() {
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

export function getPersistedStatus(route) {
  const live = state.routeTestResults[route];
  if (live?.text) return live;
  const saved = state.draftSettings?.verified_statuses?.[route];
  if (saved) return { text: saved.startsWith("●") ? saved : `● ${saved}`, kind: "ok" };
  if (route === "gateway" && state.gatewayProviders.length > 0) {
    return { text: formatConnectedProviders(state.gatewayProviders.length), kind: "ok" };
  }
  return null;
}

export function recordVerifiedStatus(route, message, models = null) {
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

export function clearVerifiedStatus(route) {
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

export function refreshDefaultEngineStatusBadge() {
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

export function populateCloudModelsSelect(engine) {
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

export function updateEngineFieldVisibility(engine) {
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

export function setSettingsTab(tab) {
  const normalized = tab === "writing" || tab === "general" ? tab : "engines";
  state.settingsTab = normalized;
  document.querySelectorAll("#settingsTabs [data-settings-tab]").forEach((btn) => {
    const active = btn.dataset.settingsTab === normalized;
    btn.classList.toggle("active", active);
    btn.setAttribute("aria-selected", String(active));
  });
  toggleHidden("settingsTabEngines", normalized !== "engines");
  toggleHidden("settingsTabWriting", normalized !== "writing");
  toggleHidden("settingsTabGeneral", normalized !== "general");
  const scroller = $("settingsScroll");
  if (scroller) scroller.scrollTop = 0;
  scheduleWindowResize();
}

export function renderProtectedTerms(terms) {
  const list = Array.isArray(terms) ? terms : [];
  const wrap = $("termsChips");
  wrap.replaceChildren();
  const tpl = t(
    "settings.protectedTermsSub",
    "Never flagged locally or altered/translated by AI ({count}/50)"
  );
  setText("termsSubLabel", tpl.replace("{count}", String(list.length)));

  if (list.length === 0) {
    state.termsDrawerOpen = false;
  }
  const pillBtn = $("termsDrawerToggleBtn");
  const pillCount = $("termsDrawerCount");
  if (pillBtn && pillCount) {
    pillBtn.classList.toggle("hidden", list.length === 0);
    pillBtn.setAttribute("aria-expanded", String(Boolean(state.termsDrawerOpen && list.length > 0)));
    const countLabel =
      list.length === 1
        ? t("settings.termsCountOne", "1 term")
        : t("settings.termsCount", "{count} terms").replace("{count}", String(list.length));
    pillCount.textContent = countLabel;
  }
  toggleHidden("clearTermsBtn", list.length === 0);

  list.forEach((term) => {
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
  wrap.classList.toggle("hidden", list.length === 0 || !state.termsDrawerOpen);
  scheduleWindowResize();
}

export function populateGatewayProviderSelect(selectedId) {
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

export function renderRoutedCredentials() {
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

export function updateRoutingBadges() {
  const rFix = $("routeFix").value;
  const rRew = $("routeRewrite").value;
  const rTr = $("routeTranslate").value;
  const hasCustom = rFix !== "default" || rRew !== "default" || rTr !== "default";
  toggleHidden("routingCustomBadge", !hasCustom);
  toggleHidden("routingOptionalLabel", hasCustom);
  toggleHidden("resetRoutingBtn", !hasCustom);
  renderRoutedCredentials();
}

export function updateLangPairSubtitle() {
  const p = ($("primaryLangSelect").value || state.settings?.primary_language || "en").toUpperCase();
  const s = ($("secondaryLangSelect").value || state.settings?.secondary_language || "de").toUpperCase();
  const tpl = t(
    "settings.languagePairSub",
    "Sets the 3-slot HUD switcher (Auto · {l1} · {l2}) and Auto Translate direction"
  );
  setText("langPairSubLabel", tpl.replace("{l1}", p).replace("{l2}", s));
}

export function renderRememberedToneChip() {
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

export function syncRoutingGatewayOptions() {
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

export function discardSettingsDraft() {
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

export function syncAutoUpdatesButton() {
  const enabled = state.draftSettings
    ? state.draftSettings.check_updates_auto !== false
    : state.settings?.check_updates_auto !== false;
  const dot = $("autoUpdatesDot");
  const btn = $("autoUpdatesToggleBtn");
  if (dot) dot.classList.toggle("dot-offline", !enabled);
  if (btn) btn.setAttribute("aria-pressed", String(enabled));
}

export function pruneAbandonedPendingKeys() {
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

export function openSettings() {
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
  const ocrAvailable = state.platform?.ocr_available !== false;
  const ocrToggle = $("clipboardOcrToggle");
  if (ocrToggle) {
    ocrToggle.checked = ocrAvailable && state.draftSettings.clipboard_ocr_enabled !== false;
    ocrToggle.disabled = !ocrAvailable;
  }
  const ocrSub = $("clipboardOcrSub");
  if (ocrSub) {
    if (!ocrAvailable) {
      const isWin = state.platform?.os === "windows";
      ocrSub.dataset.i18n = isWin
        ? "settings.clipboardOCRUnavailableWindows"
        : "settings.clipboardOCRUnavailableLinux";
      ocrSub.textContent = isWin
        ? t("settings.clipboardOCRUnavailableWindows", "Requires a Windows OCR language pack")
        : t("settings.clipboardOCRUnavailableLinux", "Requires tesseract-ocr (not installed)");
    } else {
      ocrSub.dataset.i18n = "settings.clipboardOCRSub";
      ocrSub.textContent = t(
        "settings.clipboardOCRSub",
        "Show 'Extract Text' when clipboard holds a screenshot"
      );
    }
  }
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
  state.termsDrawerOpen = false;
  setSettingsTab("engines");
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

export async function saveSettingsForm({ closeAfter = true } = {}) {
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
    if (state.platform?.ocr_available !== false && $("clipboardOcrToggle")) {
      s.clipboard_ocr_enabled = Boolean($("clipboardOcrToggle").checked);
    }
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
    if (defaultErr) {
      setSettingsTab("engines");
      throw new Error(defaultErr);
    }
    const routeChecks = [
      [s.routing.fix, t("tab.fix", "Fix")],
      [s.routing.rewrite, t("tab.rewrite", "Rewrite")],
      [s.routing.translate, t("tab.translate", "Translate")],
    ];
    for (const [rVal, rLabel] of routeChecks) {
      const rErr = validateEngineComplete(rVal, rLabel, true);
      if (rErr) {
        setSettingsTab("engines");
        const details = $("routingDetails");
        if (details) details.open = true;
        throw new Error(rErr);
      }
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
    window.dispatchEvent(new CustomEvent("lektor:ocr-settings-changed"));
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
