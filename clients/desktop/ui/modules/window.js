// Window sizing, view navigation, error banners, and Save feedback flash.

import { $, invoke, state, t, toggleHidden } from "./state.js";

let saveFeedbackTimer = null;
let resizeTimer = null;
let resizeSettleTimer = null;
let lastWindowHeight = 0;

export function resetLastWindowHeight() {
  lastWindowHeight = 0;
}

export function showError(message) {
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

export function showSettingsError(message) {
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

export function showSaveFeedback(ok) {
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

export function showView(viewId) {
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

export function resizeWindowImmediate() {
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
    const actualH = window.innerHeight || 0;
    // Always re-issue resize if the OS window lagged or was clamped away from desired height
    if (Math.abs(desired - lastWindowHeight) <= 2 && Math.abs(desired - actualH) <= 4) return;
    lastWindowHeight = desired;
    invoke("lektor_resize_window", { height: desired }).catch(() => {});
  });
}

export function scheduleWindowResize() {
  if (resizeTimer) clearTimeout(resizeTimer);
  if (resizeSettleTimer) clearTimeout(resizeSettleTimer);
  resizeTimer = setTimeout(resizeWindowImmediate, 16);
  // Follow-up pass catches delayed WebKitGTK reflow when #resultSection appears
  resizeSettleTimer = setTimeout(resizeWindowImmediate, 95);
}
