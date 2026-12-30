// 2-step validated first-launch onboarding flow.

import { updatePillarUI } from "./hud.js";
import { $, invoke, setStatus, setText, state, t, toggleHidden } from "./state.js";
import { resizeWindowImmediate, showView } from "./window.js";

export function syncOnboardingInlineSetup() {
  toggleHidden("onboardLocalSetup", state.onboardChoice !== "local");
  toggleHidden("onboardGatewaySetup", state.onboardChoice !== "gateway");
  resizeWindowImmediate();
}

export function openOnboarding() {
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

export function renderOnboardingStep() {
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

export async function completeOnboarding({ skipped = false } = {}) {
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
