// 2-step validated first-launch onboarding flow with Guided Local AI & 1-click Ollama model pull.

import { updatePillarUI } from "./hud.js";
import { $, formatLocalModels, invoke, setStatus, setText, state, t, toggleHidden } from "./state.js";
import { resizeWindowImmediate, showView } from "./window.js";

let ollamaPollTimer = null;
let ollamaPullSeq = 0;
let isRefreshingLocal = false;

export function stopOllamaPolling() {
  if (ollamaPollTimer) {
    clearInterval(ollamaPollTimer);
    ollamaPollTimer = null;
  }
}

function runtimeIdForServer(srv) {
  const url = String(srv?.base_url || "");
  if (url.includes(":11434")) return "ollama";
  if (url.includes(":1234")) return "lmstudio";
  if (url.includes(":8080")) return "mlx";
  return "custom";
}

export function renderOnboardingOllamaGuide() {
  const showLocal = state.onboardChoice === "local";
  const runtime = state.onboardLocalRuntime || "ollama";
  const servers = Array.isArray(state.onboardLocalServers) ? state.onboardLocalServers : [];
  const matched = servers.find((s) => runtimeIdForServer(s) === runtime) || null;

  document.querySelectorAll("#onboardRuntimeSeg [data-local-runtime]").forEach((btn) => {
    const rt = btn.dataset.localRuntime;
    const active = rt === runtime;
    btn.classList.toggle("active", active);
    btn.setAttribute("aria-selected", String(active));
    const dot = btn.querySelector(`[data-runtime-dot="${rt}"]`);
    if (dot) {
      const detected =
        servers.some((s) => runtimeIdForServer(s) === rt) || (rt === "ollama" && state.ollamaRunning);
      dot.classList.toggle("hidden", !detected);
    }
  });

  const showConnected = showLocal && runtime !== "custom" && Boolean(matched);
  const showOllamaInstall = showLocal && runtime === "ollama" && !matched && !state.ollamaRunning;
  const showOllamaModels = showLocal && runtime === "ollama" && !matched && state.ollamaRunning;
  const showLmStudio = showLocal && runtime === "lmstudio" && !matched;
  const showMlx = showLocal && runtime === "mlx" && !matched;
  const showCustom = showLocal && runtime === "custom";

  toggleHidden("onboardLocalConnectedBox", !showConnected);
  toggleHidden("onboardOllamaInstallBox", !showOllamaInstall);
  toggleHidden("onboardOllamaModelsBox", !showOllamaModels);
  toggleHidden("onboardLmStudioBox", !showLmStudio);
  toggleHidden("onboardMlxBox", !showMlx);
  toggleHidden("onboardManualLocalWrap", !showCustom);

  if (showConnected && matched) {
    setStatus("onboardLocalStatus", formatLocalModels(matched.name, matched.models.length), "ok");
    setText("onboardConnectedUrl", matched.base_url);
    const sel = $("onboardLocalModelSelect");
    if (sel) {
      sel.replaceChildren();
      matched.models.forEach((m) => {
        const opt = document.createElement("option");
        opt.value = m;
        opt.textContent = m;
        sel.appendChild(opt);
      });
      const curModel = $("onboardLocalModel")?.value.trim();
      if (curModel && matched.models.includes(curModel)) {
        sel.value = curModel;
      } else if (matched.recommended_model) {
        sel.value = matched.recommended_model;
        if ($("onboardLocalModel")) $("onboardLocalModel").value = matched.recommended_model;
      }
      toggleHidden("onboardLocalModelSelect", matched.models.length === 0);
    }
  }

  const isLinux = state.platform?.os === "linux";
  setText(
    "onboardOllamaCmd",
    isLinux ? "curl -fsSL https://ollama.com/install.sh | sh" : "winget install Ollama.Ollama"
  );

  const preferLite = state.ollamaSystemRamGb > 0 && state.ollamaSystemRamGb < 14;
  toggleHidden("onboardLiteRecBadge", !preferLite);
  toggleHidden("onboardBalancedRecBadge", preferLite);

  const pulling = Boolean(state.ollamaPullingModel);
  toggleHidden("onboardPullProgressWrap", !pulling);
  document.querySelectorAll(".onboard-pull-btn").forEach((btn) => {
    btn.disabled = pulling;
  });
  const detectBtn = $("onboardDetectLocalBtn");
  if (detectBtn) detectBtn.disabled = pulling;
  const nextBtn = $("nextOnboardBtn");
  if (nextBtn && state.onboardStep === 0) {
    nextBtn.disabled = pulling || (showLocal && runtime !== "custom" && !matched);
  }

  const needsPoll = showOllamaInstall || showLmStudio || showMlx;
  if (state.activeView === "onboardingView" && state.onboardStep === 0 && needsPoll && !pulling) {
    if (!ollamaPollTimer) {
      ollamaPollTimer = setInterval(() => {
        refreshOnboardingLocalState({ silent: true });
      }, 2500);
    }
  } else {
    stopOllamaPolling();
  }
  resizeWindowImmediate();
}

export async function refreshOnboardingLocalState({ silent = false } = {}) {
  if (isRefreshingLocal) return;
  isRefreshingLocal = true;
  try {
    const [found, ollama] = await Promise.all([
      invoke("lektor_detect_local_ai"),
      invoke("lektor_ollama_status"),
    ]);
    state.ollamaSystemRamGb = Number(ollama?.system_ram_gb || 0);
    state.ollamaRunning = Boolean(ollama?.running);
    state.onboardLocalServers = Array.isArray(found) ? found : [];
    const pill = $("onboardLocalPill");
    if (state.onboardLocalServers.length > 0) {
      const first = state.onboardLocalServers[0];
      state.onboardLocalDetected = true;
      const firstRt = runtimeIdForServer(first);
      const curMatched = state.onboardLocalServers.find(
        (s) => runtimeIdForServer(s) === state.onboardLocalRuntime
      );
      // During silent background polling, never yank the user away from the tab they explicitly selected.
      if (!silent && !curMatched && state.onboardLocalRuntime !== "custom") {
        state.onboardLocalRuntime = firstRt;
      }
      if (pill) {
        pill.textContent = t("status.detected", "{name} detected").replace("{name}", first.name);
        pill.classList.remove("hidden");
      }
      const activeSrv = silent ? curMatched : curMatched || first;
      if (activeSrv) {
        if ($("onboardLocalUrl")) $("onboardLocalUrl").value = activeSrv.base_url;
        if ($("onboardLocalModel") && activeSrv.recommended_model) {
          $("onboardLocalModel").value = activeSrv.recommended_model;
        }
        setStatus("onboardLocalStatus", formatLocalModels(activeSrv.name, activeSrv.models.length), "ok");
      }
    } else {
      state.onboardLocalDetected = false;
      if (pill) {
        if (state.ollamaRunning) {
          pill.textContent = t("status.detected", "{name} detected").replace("{name}", "Ollama");
          pill.classList.remove("hidden");
        } else {
          pill.classList.add("hidden");
        }
      }
      if (!silent) {
        setStatus(
          "onboardLocalStatus",
          state.ollamaRunning
            ? t("onboarding.ollamaNoModelsTitle", "Ollama is running — pick a writing model")
            : "",
          state.ollamaRunning ? "ok" : ""
        );
      }
    }
  } catch {
    state.onboardLocalDetected = false;
    state.onboardLocalServers = [];
    state.ollamaRunning = false;
  } finally {
    isRefreshingLocal = false;
  }
  renderOnboardingOllamaGuide();
}

export function handleOllamaPullProgress(payload) {
  if (!payload || !state.ollamaPullingModel || payload.model !== state.ollamaPullingModel) return;
  const bar = $("onboardPullBarFill");
  const pct = typeof payload.percent === "number" ? Math.max(0, Math.min(100, payload.percent)) : null;
  if (bar && pct !== null) {
    bar.style.width = `${pct}%`;
  }
  const base = t("onboarding.pullingModel", "Downloading {model}…").replace(
    "{model}",
    state.ollamaPullingModel
  );
  setText("onboardPullStatus", pct !== null ? `${base} ${pct}%` : payload.status || base);
}

export async function startOnboardingOllamaPull(model) {
  if (state.ollamaPullingModel) return;
  const seq = ++ollamaPullSeq;
  state.ollamaPullingModel = model;
  const bar = $("onboardPullBarFill");
  if (bar) bar.style.width = "0%";
  setText(
    "onboardPullStatus",
    t("onboarding.pullingModel", "Downloading {model}…").replace("{model}", model)
  );
  setStatus("onboardLocalStatus", "");
  renderOnboardingOllamaGuide();
  try {
    await invoke("lektor_pull_ollama_model", { model });
    if (seq !== ollamaPullSeq) return;
    state.ollamaPullingModel = null;
    $("onboardLocalUrl").value = "http://127.0.0.1:11434/v1";
    $("onboardLocalModel").value = model;
    setStatus("onboardLocalStatus", t("onboarding.pullReady", "● Model ready"), "ok");
    await refreshOnboardingLocalState({ silent: true });
  } catch (err) {
    if (seq !== ollamaPullSeq) return;
    state.ollamaPullingModel = null;
    const msg = String(err || "");
    if (!msg.toLowerCase().includes("cancelled")) {
      setStatus("onboardLocalStatus", msg, "err");
    }
    renderOnboardingOllamaGuide();
  }
}

export function cancelOnboardingOllamaPull() {
  if (!state.ollamaPullingModel) return;
  ollamaPullSeq += 1;
  state.ollamaPullingModel = null;
  invoke("lektor_cancel_ollama_pull").catch(() => {});
  renderOnboardingOllamaGuide();
}

export function syncOnboardingInlineSetup() {
  if (state.onboardChoice !== "local") {
    cancelOnboardingOllamaPull();
  }
  toggleHidden("onboardLocalSetup", state.onboardChoice !== "local");
  toggleHidden("onboardGatewaySetup", state.onboardChoice !== "gateway");
  renderOnboardingOllamaGuide();
}

export function openOnboarding() {
  stopOllamaPolling();
  cancelOnboardingOllamaPull();
  state.savedGatewayProviders = structuredClone(state.gatewayProviders);
  state.onboardStep = 0;
  state.onboardLocalDetected = false;
  state.onboardLocalServers = [];
  state.onboardLocalRuntime = "ollama";
  state.ollamaRunning = false;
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
  showView("onboardingView");
  syncOnboardingInlineSetup();
  renderOnboardingStep();
  refreshOnboardingLocalState({ silent: true });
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
  renderOnboardingOllamaGuide();
}

export async function completeOnboarding({ skipped = false } = {}) {
  stopOllamaPolling();
  cancelOnboardingOllamaPull();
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
