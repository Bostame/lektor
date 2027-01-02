// Lektor Desktop UI — Zero-framework pure-DOM entrypoint (SEC-06 compliant).

import { refreshClipboardImageButton, wireEvents } from "./modules/events.js";
import {
  bumpLocalScanSeq,
  configureHudCallbacks,
  renderLocalHints,
  renderResult,
  resetInFlightRequest,
  runPrimaryAction,
  scheduleLiveAi,
  scheduleLocalScan,
  scheduleStreamingPreview,
  syncControlSelections,
  updateCounter,
  updateEngineBadge,
  updateLanguagePairButtons,
  updatePillarUI,
} from "./modules/hud.js";
import { loadAndApplyLocale, syncGnomeShortcutsUI } from "./modules/locale.js";
import {
  cancelOnboardingOllamaPull,
  handleOllamaPullProgress,
  openOnboarding,
  stopOllamaPolling,
} from "./modules/onboarding.js";
import {
  discardSettingsDraft,
  openSettings,
  populateGatewayProviderSelect,
  populateLanguageSelects,
  refreshDefaultEngineStatusBadge,
  renderRoutedCredentials,
  syncRoutingGatewayOptions,
  updateEngineFieldVisibility,
} from "./modules/settings.js";
import { $, applyTheme, invoke, setText, state, syncPinButton, t, toggleHidden } from "./modules/state.js";
import {
  resetLastWindowHeight,
  scheduleWindowResize,
  showError,
  showView,
} from "./modules/window.js";

configureHudCallbacks({ openSettings });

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
  resetLastWindowHeight();
  if (state.activeView === "settingsView") discardSettingsDraft();
  if (state.activeView === "onboardingView") {
    stopOllamaPolling();
    cancelOnboardingOllamaPull();
  }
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
    bumpLocalScanSeq();
    draftEl.value = clip;
    state.lastSummonClipboard = clip;
    state.lastResult = null;
    state.undoStack = [];
    renderResult();
    renderLocalHints([]);
    updateCounter();
    updatePillarUI();
  } else if (pillarChanged || (target === "fix" && state.lastResult)) {
    resetInFlightRequest();
    state.lastResult = null;
    renderResult();
  }
  draftEl.focus();
  refreshClipboardImageButton();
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
      listen("lektor://ollama-pull-progress", (ev) => handleOllamaPullProgress(ev?.payload));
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
            scheduleStreamingPreview();
          }
        } else if (typeof payload === "string" && payload) {
          state.streamingText += payload;
          scheduleStreamingPreview();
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
      refreshClipboardImageButton();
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

bootstrap();
