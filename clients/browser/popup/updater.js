/**
 * Privacy-First GitHub Releases Update Checker (zero telemetry, CORS-friendly).
 */

export const LEKTOR_LATEST_RELEASE_API = "https://api.github.com/repos/Bostame/lektor/releases/latest";
export const LEKTOR_TRUSTED_RELEASE_PREFIX = "https://github.com/Bostame/lektor/releases/";
export const UPDATE_CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000;

export function semverParts(raw) {
  const cleaned = String(raw || "")
    .trim()
    .replace(/^[vV]/, "")
    .split(/[-+]/)[0];
  const parts = cleaned
    .split(".")
    .map((p) => Number.parseInt(p, 10))
    .filter((n) => Number.isFinite(n));
  return parts.length ? parts : [0, 0, 0];
}

export function isNewerSemver(latest, current) {
  const a = semverParts(latest);
  const b = semverParts(current);
  const len = Math.max(a.length, b.length);
  for (let i = 0; i < len; i++) {
    const av = i < a.length ? a[i] : 0;
    const bv = i < b.length ? b[i] : 0;
    if (av !== bv) return av > bv;
  }
  return false;
}

export function parseTrustedRelease(payload) {
  if (!payload || typeof payload !== "object") return null;
  if (payload.draft === true || payload.prerelease === true) return null;
  const tag = String(payload.tag_name || "").trim();
  const url = String(payload.html_url || "").trim();
  if (!tag || !url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX)) return null;
  const version = tag.replace(/^[vV]/, "");
  return { version, url };
}

export function getExtensionVersion() {
  try {
    const v = chrome.runtime?.getManifest?.()?.version;
    if (v) return String(v);
  } catch {
    // ignore
  }
  return "0.8.3";
}

export function createUpdateChecker({
  extVersionLabel,
  checkUpdateBtn,
  updateHeaderPill,
  autoCheckUpdatesToggle,
  setStatus,
  popupT,
}) {
  let availableReleaseInfo = null;
  let updateCheckInFlight = false;

  function renderUpdateUI(state, info = null) {
    if (extVersionLabel) {
      extVersionLabel.textContent = `v${getExtensionVersion()}`;
    }
    if (!checkUpdateBtn) return;
    checkUpdateBtn.classList.remove("has-update", "up-to-date");
    if (state === "available" && info) {
      availableReleaseInfo = info;
      checkUpdateBtn.textContent = popupT("btn.updateVersion", { version: info.version });
      checkUpdateBtn.classList.add("has-update");
      checkUpdateBtn.title = `Open Lektor v${info.version} on GitHub Releases`;
      if (updateHeaderPill) {
        updateHeaderPill.href = info.url;
        updateHeaderPill.textContent = `↓ v${info.version}`;
        updateHeaderPill.title = `Update available: Lektor v${info.version} — open GitHub Releases`;
        updateHeaderPill.classList.remove("hidden");
      }
      return;
    }
    availableReleaseInfo = null;
    updateHeaderPill?.classList.add("hidden");
    if (state === "checking") {
      checkUpdateBtn.textContent = popupT("btn.checking");
    } else if (state === "up-to-date") {
      checkUpdateBtn.textContent = popupT("btn.upToDate");
      checkUpdateBtn.classList.add("up-to-date");
      checkUpdateBtn.title = "You are on the latest Lektor release (click to re-check)";
    } else if (state === "error") {
      checkUpdateBtn.textContent = popupT("btn.retryUpdate");
      checkUpdateBtn.title = "Could not reach GitHub Releases (click to retry)";
    } else {
      checkUpdateBtn.textContent = popupT("btn.checkUpdatesShort");
      checkUpdateBtn.title = "Check GitHub Releases for a newer Lektor version (zero telemetry)";
    }
  }

  async function checkForExtensionUpdates({ silent = false } = {}) {
    if (updateCheckInFlight) return;
    updateCheckInFlight = true;
    if (!silent) renderUpdateUI("checking");
    const current = getExtensionVersion();
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const resp = await fetch(LEKTOR_LATEST_RELEASE_API, {
        method: "GET",
        cache: "no-store",
        credentials: "omit",
        headers: { Accept: "application/vnd.github+json" },
        signal: controller.signal,
      });
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const data = await resp.json();
      const parsed = parseTrustedRelease(data);
      if (!parsed) throw new Error("Invalid release payload");
      const now = Date.now();
      if (isNewerSemver(parsed.version, current)) {
        chrome.storage?.local?.set?.({
          lektorUpdateLastCheckAt: now,
          lektorUpdateAvailable: parsed,
        });
        renderUpdateUI("available", parsed);
      } else {
        chrome.storage?.local?.set?.({
          lektorUpdateLastCheckAt: now,
          lektorUpdateAvailable: null,
        });
        if (!silent) renderUpdateUI("up-to-date");
      }
    } catch {
      if (!silent) renderUpdateUI("error");
    } finally {
      clearTimeout(timer);
      updateCheckInFlight = false;
    }
  }

  function initExtensionUpdateChecker(autoCheckEnabled) {
    if (extVersionLabel) {
      extVersionLabel.textContent = `v${getExtensionVersion()}`;
    }
    chrome.storage?.local?.get?.(
      { lektorUpdateLastCheckAt: 0, lektorUpdateAvailable: null },
      (cache) => {
        if (chrome.runtime?.lastError || !cache) return;
        const current = getExtensionVersion();
        const cached = cache.lektorUpdateAvailable;
        if (
          cached &&
          typeof cached.version === "string" &&
          typeof cached.url === "string" &&
          cached.url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX) &&
          isNewerSemver(cached.version, current)
        ) {
          renderUpdateUI("available", cached);
        } else if (cached) {
          chrome.storage.local.set({ lektorUpdateAvailable: null });
        }
        if (!autoCheckEnabled) return;
        const last = Number(cache.lektorUpdateLastCheckAt || 0);
        if (!last || Date.now() - last >= UPDATE_CHECK_INTERVAL_MS) {
          checkForExtensionUpdates({ silent: true });
        }
      }
    );
  }

  autoCheckUpdatesToggle?.addEventListener("click", () => {
    const next = autoCheckUpdatesToggle.getAttribute("aria-pressed") !== "true";
    autoCheckUpdatesToggle.setAttribute("aria-pressed", next ? "true" : "false");
    chrome.storage.local.set({ autoCheckUpdates: next }, () => {
      if (chrome.runtime.lastError) return;
      setStatus(next ? "Daily update check enabled" : "Automatic update check disabled");
    });
  });

  checkUpdateBtn?.addEventListener("click", () => {
    if (availableReleaseInfo && availableReleaseInfo.url.startsWith(LEKTOR_TRUSTED_RELEASE_PREFIX)) {
      if (chrome.tabs?.create) {
        chrome.tabs.create({ url: availableReleaseInfo.url });
      } else {
        window.open(availableReleaseInfo.url, "_blank", "noopener,noreferrer");
      }
      return;
    }
    checkForExtensionUpdates({ silent: false });
  });

  return {
    renderUpdateUI,
    checkForExtensionUpdates,
    initExtensionUpdateChecker,
    hasAvailableRelease: () => Boolean(availableReleaseInfo),
    isCheckInFlight: () => updateCheckInFlight,
  };
}
