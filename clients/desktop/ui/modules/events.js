// DOM event bindings for HUD, Settings, Shortcuts, Onboarding, and keyboard navigation.

import {
  bumpLocalScanSeq,
  handleControlChanged,
  renderEngineMenu,
  renderLocalHints,
  renderPresetsMenu,
  renderResult,
  resetInFlightRequest,
  runPrimaryAction,
  scheduleLiveAi,
  scheduleLocalScan,
  syncControlSelections,
  updateCounter,
  updateEngineBadge,
  updatePillarUI,
} from "./hud.js";
import { syncGnomeShortcutsUI } from "./locale.js";
import {
  cancelOnboardingOllamaPull,
  completeOnboarding,
  openOnboarding,
  refreshOnboardingLocalState,
  renderOnboardingOllamaGuide,
  renderOnboardingStep,
  startOnboardingOllamaPull,
  syncOnboardingInlineSetup,
} from "./onboarding.js";
import {
  clearVerifiedStatus,
  discardSettingsDraft,
  openSettings,
  populateCloudModelsSelect,
  populateGatewayProviderSelect,
  pruneAbandonedPendingKeys,
  recordVerifiedStatus,
  refreshDefaultEngineStatusBadge,
  renderProtectedTerms,
  renderRememberedToneChip,
  renderRoutedCredentials,
  saveSettingsForm,
  setSettingsTab,
  syncAutoUpdatesButton,
  syncRoutingGatewayOptions,
  updateEngineFieldVisibility,
  updateLangPairSubtitle,
  updateRoutingBadges,
} from "./settings.js";
import {
  $,
  ROUTE_PROVIDER_META,
  applyTheme,
  effectiveEngineId,
  formatConnectedModels,
  formatConnectedProviders,
  formatGatewayProviderLabel,
  formatLocalModels,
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
  showSettingsError,
  showView,
} from "./window.js";

export function refreshClipboardImageButton() {
  const btn = $("extractTextBtn");
  if (!btn || btn.disabled) return;
  if (state.platform?.ocr_available === false || state.settings?.clipboard_ocr_enabled === false) {
    state.currentImageFp = null;
    btn.classList.add("hidden");
    return;
  }
  invoke("lektor_has_clipboard_image")
    .then((fp) => {
      if (!btn.disabled) {
        const normalized = typeof fp === "string" && fp.length > 0 ? fp : null;
        state.currentImageFp = normalized;
        const shouldShow = Boolean(normalized) && normalized !== state.lastExtractedImageFp;
        btn.classList.toggle("hidden", !shouldShow);
      }
    })
    .catch(() => {
      if (!btn.disabled) {
        state.currentImageFp = null;
        btn.classList.add("hidden");
      }
    });
}

export function wireEvents() {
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

  document.querySelectorAll("#hudView .pillar").forEach((btn) => {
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
      bumpLocalScanSeq();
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
    state.lastSummonClipboard = "";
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
      state.lastSummonClipboard = "";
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
    bumpLocalScanSeq();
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

  $("extractTextBtn")?.addEventListener("click", async () => {
    const btn = $("extractTextBtn");
    if (!btn || btn.disabled) return;
    const targetFp = state.currentImageFp;
    btn.disabled = true;
    btn.textContent = t("btn.extracting", "Extracting…");
    showError("");
    try {
      const extracted = await invoke("lektor_extract_clipboard_text");
      if (extracted) {
        state.lastExtractedImageFp = targetFp;
        btn.classList.add("hidden");
        resetInFlightRequest();
        bumpLocalScanSeq();
        $("draftInput").value = extracted;
        state.lastSummonClipboard = "";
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
    } catch (err) {
      const code = String(err || "").trim();
      if (code === "OCR_NO_IMAGE") {
        showError(
          t("err.ocrNoImage", "No image found in clipboard. Take a screenshot or copy an image first.")
        );
      } else if (code === "OCR_LINUX_INSTALL") {
        showError(
          t(
            "err.ocrLinuxInstall",
            "Install tesseract-ocr (e.g. sudo apt install tesseract-ocr) to extract text from images locally."
          )
        );
      } else if (code === "OCR_NO_TEXT") {
        showError(t("err.ocrNoText", "No readable text found in the clipboard image."));
      } else {
        showError(code || t("err.ocrNoText", "No readable text found in the clipboard image."));
      }
    } finally {
      btn.disabled = false;
      btn.textContent = t("btn.extractText", "Extract Text");
      refreshClipboardImageButton();
    }
  });

  window.addEventListener("lektor:ocr-settings-changed", () => {
    refreshClipboardImageButton();
  });

  window.addEventListener("focus", () => {
    refreshClipboardImageButton();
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
    state.lastSummonClipboard = "";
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
  document.querySelectorAll(".settings-local-preset").forEach((btn) => {
    btn.addEventListener("click", () => {
      const url = btn.dataset.settingsLocalUrl;
      if (!url) return;
      $("localBaseUrl").value = url;
      if (state.draftSettings) state.draftSettings.local_base_url = url;
      clearVerifiedStatus("local");
      refreshDefaultEngineStatusBadge();
    });
  });
  $("settingsGetOllamaBtn")?.addEventListener("click", () => {
    invoke("lektor_open_external_url", { url: "https://ollama.com/download" }).catch(() => {});
  });
  $("settingsGetLmStudioBtn")?.addEventListener("click", () => {
    invoke("lektor_open_external_url", { url: "https://lmstudio.ai" }).catch(() => {});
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

  document.querySelectorAll("#settingsTabs [data-settings-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      setSettingsTab(btn.dataset.settingsTab);
    });
  });

  $("termsDrawerToggleBtn")?.addEventListener("click", () => {
    if (!state.draftSettings) return;
    state.termsDrawerOpen = !state.termsDrawerOpen;
    renderProtectedTerms(state.draftSettings.protected_terms);
  });

  $("clearTermsBtn")?.addEventListener("click", () => {
    if (!state.draftSettings) return;
    state.draftSettings.protected_terms = [];
    state.termsDrawerOpen = false;
    renderProtectedTerms(state.draftSettings.protected_terms);
  });

  $("addTermBtn").addEventListener("click", () => {
    const val = $("termInput").value.trim();
    if (!val || state.draftSettings.protected_terms.includes(val)) return;
    if (state.draftSettings.protected_terms.length >= 50) return;
    state.draftSettings.protected_terms.push(val);
    $("termInput").value = "";
    state.termsDrawerOpen = true;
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
      await refreshOnboardingLocalState({ silent: false });
      if (!state.onboardLocalDetected && !state.ollamaRunning) {
        setStatus("onboardLocalStatus", t("settings.noLocalServer", "No local server found on 127.0.0.1"), "err");
      }
    } catch (err) {
      setStatus("onboardLocalStatus", String(err), "err");
    } finally {
      btn.disabled = Boolean(state.ollamaPullingModel);
    }
  });

  $("onboardDownloadOllamaBtn")?.addEventListener("click", () => {
    invoke("lektor_open_external_url", { url: "https://ollama.com/download" }).catch(() => {});
  });

  $("onboardCopyOllamaCmdBtn")?.addEventListener("click", async () => {
    const cmd = $("onboardOllamaCmd")?.textContent || "";
    if (!cmd) return;
    try {
      await invoke("lektor_write_clipboard", { text: cmd });
      const btn = $("onboardCopyOllamaCmdBtn");
      btn.textContent = `✓ ${t("btn.copied", "Copied")}`;
      setTimeout(() => {
        btn.textContent = t("btn.copy", "Copy");
      }, 1400);
    } catch {
      // Ignore clipboard failure
    }
  });

  document.querySelectorAll(".onboard-pull-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const model = btn.dataset.pullModel;
      if (model) startOnboardingOllamaPull(model);
    });
  });

  $("onboardCancelPullBtn")?.addEventListener("click", cancelOnboardingOllamaPull);

  $("onboardDownloadLmStudioBtn")?.addEventListener("click", () => {
    invoke("lektor_open_external_url", { url: "https://lmstudio.ai" }).catch(() => {});
  });

  $("onboardCopyMlxCmdBtn")?.addEventListener("click", async () => {
    const cmd = $("onboardMlxCmd")?.textContent || "";
    if (!cmd) return;
    try {
      await invoke("lektor_write_clipboard", { text: cmd });
      const btn = $("onboardCopyMlxCmdBtn");
      btn.textContent = `✓ ${t("btn.copied", "Copied")}`;
      setTimeout(() => {
        btn.textContent = t("btn.copy", "Copy");
      }, 1400);
    } catch {
      // Ignore clipboard failure
    }
  });

  document.querySelectorAll("#onboardRuntimeSeg [data-local-runtime]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const rt = btn.dataset.localRuntime || "ollama";
      if (rt !== "ollama") cancelOnboardingOllamaPull();
      state.onboardLocalRuntime = rt;
      const servers = Array.isArray(state.onboardLocalServers) ? state.onboardLocalServers : [];
      const matched = servers.find((s) =>
        (rt === "ollama" && String(s.base_url).includes(":11434")) ||
        (rt === "lmstudio" && String(s.base_url).includes(":1234")) ||
        (rt === "mlx" && String(s.base_url).includes(":8080"))
      );
      if (matched) {
        if ($("onboardLocalUrl")) $("onboardLocalUrl").value = matched.base_url;
        if ($("onboardLocalModel") && matched.recommended_model) {
          $("onboardLocalModel").value = matched.recommended_model;
        }
      } else if (rt === "lmstudio" && $("onboardLocalUrl")) {
        $("onboardLocalUrl").value = "http://127.0.0.1:1234/v1";
      } else if (rt === "mlx" && $("onboardLocalUrl")) {
        $("onboardLocalUrl").value = "http://127.0.0.1:8080/v1";
      } else if (rt === "ollama" && $("onboardLocalUrl")) {
        $("onboardLocalUrl").value = "http://127.0.0.1:11434/v1";
      }
      renderOnboardingOllamaGuide();
    });
  });

  $("onboardLocalModelSelect")?.addEventListener("change", (ev) => {
    if (ev.target.value && $("onboardLocalModel")) {
      $("onboardLocalModel").value = ev.target.value;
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
  $("openEdgeStoreBtn").addEventListener("click", () => {
    invoke("lektor_open_external_url", {
      url: "https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm",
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
