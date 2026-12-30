/**
 * Pure geometry and mode-pillar helpers for the Lektor Browser Extension HUD.
 * Loaded as an ordered MV3 classic content script (and CommonJS-importable in Node tests).
 */
(() => {
  function pillarForMode(mode) {
    if (!mode || mode === "fix_grammar") return "fix";
    if (mode === "translate") return "translate";
    return "rewrite";
  }

  /**
   * Smart non-overlapping HUD placement:
   * 1) Side-by-side Right (centered emails, forms, docs)
   * 2) Side-by-side Left (Gmail bottom-right compose, right-docked panes)
   * 3) Below target (short top-of-page inputs with comfortable headroom)
   * 4) Above target (bottom chat inputs: Slack, WhatsApp, ChatGPT)
   * 5) Top-right floating HUD fallback (full-width editors, mirrors macOS Lektor.app)
   */
  function computePopoverPosition(rect, cardWidth, vw, vh) {
    const margin = 14;
    const gap = 12;
    const minComfortH = Math.min(400, vh - margin * 2);
    const clampTop = (y) => Math.round(Math.max(margin, Math.min(vh - minComfortH - margin, y)));
    const clampLeft = (x) => Math.round(Math.max(margin, Math.min(vw - cardWidth - margin, x)));

    const spaceRight = vw - rect.right - gap - margin;
    const spaceLeft = rect.left - gap - margin;
    const spaceBelow = vh - rect.bottom - gap - margin;
    const spaceAbove = rect.top - gap - margin;

    if (spaceRight >= cardWidth) {
      return { top: clampTop(rect.top), left: Math.round(rect.right + gap) };
    }
    if (spaceLeft >= cardWidth) {
      return { top: clampTop(rect.top), left: Math.round(rect.left - cardWidth - gap) };
    }
    if (spaceBelow >= minComfortH) {
      return { top: Math.round(rect.bottom + gap), left: clampLeft(rect.left) };
    }
    if (spaceAbove >= minComfortH) {
      return {
        top: Math.max(margin, Math.round(rect.top - minComfortH - gap)),
        left: clampLeft(rect.left),
      };
    }
    return {
      top: 20,
      left: clampLeft(vw - cardWidth - 20),
    };
  }

  function computeBadgePosition(rect, pillWidth) {
    const top = Math.max(8, Math.min(window.innerHeight - 36, rect.bottom - 32));
    const left = Math.max(8, Math.min(window.innerWidth - (pillWidth + 10), rect.right - (pillWidth + 8)));
    return { top, left };
  }

  const exportsObj = {
    pillarForMode,
    computePopoverPosition,
    computeBadgePosition,
  };

  if (typeof globalThis !== "undefined") {
    globalThis.__lektorContent = Object.assign(globalThis.__lektorContent || {}, exportsObj);
  }
  if (typeof module !== "undefined" && module.exports) {
    module.exports = exportsObj;
  }
})();
