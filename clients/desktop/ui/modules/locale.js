// UI localization loader and Ubuntu GNOME Wayland shortcut status sync.

import { $, invoke, setStatus, setText, state, t, toggleHidden } from "./state.js";

export async function loadAndApplyLocale(uiLang) {
  const raw =
    !uiLang || uiLang === "auto"
      ? (navigator.language || "en").toLowerCase()
      : String(uiLang).toLowerCase();
  const resolved = raw.split(/[-_]/)[0] || "en";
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

export function syncGnomeShortcutsUI() {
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
