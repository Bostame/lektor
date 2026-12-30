/**
 * Shadow-DOM Editorial Ink & Teal CSS builder for the floating Lektor HUD popover.
 * Loaded as an ordered MV3 classic content script before `content/index.js`.
 */
(() => {
  function buildPopoverCss({ isLight, top, left, cardWidth, wasOpen }) {
    return `
        :host {
          color-scheme: dark;
          --lk-panel: rgba(20, 22, 26, 0.965);
          --lk-surface-quiet: rgba(255, 255, 255, 0.045);
          --lk-surface-elevated: rgba(255, 255, 255, 0.125);
          --lk-border-subtle: rgba(255, 255, 255, 0.08);
          --lk-border-control: rgba(255, 255, 255, 0.12);
          --lk-text: #f4f5f7;
          --lk-muted: #9ca3af;
          --lk-accent: #0d9488;
          --lk-accent-hover: #0f9f93;
          --lk-accent-ink: #2dd4bf;
          --lk-suggestion: #34d399;
          --lk-spelling: #f87171;
          --lk-grammar: #fbbf24;
          --lk-format: #38bdf8;
          --lk-nib-cut: #14161a;
          --lk-menu-bg: #1b1f27;
          --lk-explain-fg: #d1d5db;
          --lk-card-shadow: 0 22px 54px rgba(0, 0, 0, 0.52), inset 0 1px 0 rgba(255, 255, 255, 0.06);
          --lk-menu-shadow: 0 12px 28px rgba(0, 0, 0, 0.56);
          --lk-hover: rgba(255, 255, 255, 0.095);
          --lk-hover-border: rgba(255, 255, 255, 0.18);
          --lk-active-pill: rgba(255, 255, 255, 0.14);
          --lk-del-fg: #fca5a5;
          --lk-ins-fg: #6ee7b7;
          --lk-err-fg: #fca5a5;
        }
        ${
          isLight
            ? `:host {
          color-scheme: light;
          --lk-panel: rgba(247, 247, 245, 0.975);
          --lk-surface-quiet: rgba(15, 23, 42, 0.045);
          --lk-surface-elevated: #ffffff;
          --lk-border-subtle: rgba(15, 23, 42, 0.09);
          --lk-border-control: rgba(15, 23, 42, 0.14);
          --lk-text: #14161a;
          --lk-muted: #5c6370;
          --lk-accent: #0d9488;
          --lk-accent-hover: #0f766e;
          --lk-accent-ink: #0f766e;
          --lk-suggestion: #047857;
          --lk-spelling: #b91c1c;
          --lk-grammar: #b45309;
          --lk-format: #0369a1;
          --lk-nib-cut: #f7f7f5;
          --lk-menu-bg: #ffffff;
          --lk-explain-fg: #1f2937;
          --lk-card-shadow: 0 18px 44px rgba(15, 23, 42, 0.16), 0 1px 2px rgba(15, 23, 42, 0.06);
          --lk-menu-shadow: 0 12px 30px rgba(15, 23, 42, 0.14);
          --lk-hover: rgba(15, 23, 42, 0.065);
          --lk-hover-border: rgba(15, 23, 42, 0.20);
          --lk-active-pill: #ffffff;
          --lk-del-fg: #b91c1c;
          --lk-ins-fg: #047857;
          --lk-err-fg: #b91c1c;
        }`
            : ""
        }
        @keyframes lektorPopIn {
          from { opacity: 0; transform: translateY(-5px) scale(0.985); }
          to   { opacity: 1; transform: translateY(0) scale(1); }
        }
        @keyframes lektorShimmer {
          0%   { background-position: -220px 0; }
          100% { background-position: 220px 0; }
        }
        * { box-sizing: border-box; }
        .card {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          width: ${cardWidth}px;
          max-width: calc(100vw - 24px);
          max-height: calc(100vh - ${Math.round(top) + 12}px);
          display: flex;
          flex-direction: column;
          overflow: hidden;
          background: var(--lk-panel);
          backdrop-filter: blur(22px);
          -webkit-backdrop-filter: blur(22px);
          color: var(--lk-text);
          border: 1px solid var(--lk-border-control);
          border-radius: 14px;
          box-shadow: var(--lk-card-shadow);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
          font-size: 13.5px;
          line-height: 1.5;
          padding: 14px 15px 15px;
          z-index: 2147483647;
          ${wasOpen ? "" : "animation: lektorPopIn 0.16s cubic-bezier(0.16, 1, 0.3, 1) forwards;"}
        }
        .header, .pillars, .rewrite-group, .utility-row, .explain-card, .actions, .err, .shimmer {
          flex-shrink: 0;
        }
        .header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          margin-bottom: 11px;
          cursor: grab;
          user-select: none;
          -webkit-user-select: none;
        }
        .header.dragging {
          cursor: grabbing;
        }
        .brand {
          font-weight: 640;
          font-size: 15px;
          letter-spacing: -0.015em;
          color: var(--lk-text);
          display: inline-flex;
          align-items: center;
          gap: 7px;
        }
        .brand-icon {
          width: 19px;
          height: 19px;
          border-radius: 5px;
          display: block;
        }
        .header-right {
          display: inline-flex;
          align-items: center;
          gap: 6px;
        }
        .meta {
          font-size: 11px;
          color: var(--lk-muted);
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          height: 24px;
          padding: 0 8px;
          border-radius: 7px;
          font-weight: 500;
          display: inline-flex;
          align-items: center;
          gap: 5px;
          white-space: nowrap;
        }
        .meta-btn {
          cursor: pointer;
          font-family: inherit;
          color: var(--lk-text);
          transition: background 0.14s ease, border-color 0.14s ease;
        }
        .meta-btn:hover {
          background: var(--lk-hover);
          border-color: var(--lk-hover-border);
        }
        .meta-dot {
          width: 5.5px;
          height: 5.5px;
          border-radius: 50%;
          background: var(--lk-suggestion);
          flex-shrink: 0;
        }
        .meta-dot.offline { background: rgba(156, 163, 175, 0.55); }
        .engine-wrap { position: relative; display: inline-flex; align-items: center; }
        .engine-menu {
          position: absolute;
          top: 29px;
          right: 0;
          min-width: 195px;
          max-width: 250px;
          background: var(--lk-menu-bg);
          backdrop-filter: blur(18px);
          -webkit-backdrop-filter: blur(18px);
          border: 1px solid var(--lk-border-control);
          border-radius: 9px;
          padding: 4px;
          box-shadow: var(--lk-menu-shadow);
          z-index: 30;
          display: flex;
          flex-direction: column;
          gap: 2px;
        }
        .engine-menu.hidden { display: none !important; }
        .engine-opt {
          border: none;
          background: transparent;
          color: var(--lk-text);
          font-family: inherit;
          font-size: 11.5px;
          font-weight: 500;
          text-align: left;
          padding: 6px 8px;
          border-radius: 6px;
          cursor: pointer;
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          white-space: nowrap;
        }
        .engine-opt:hover { background: var(--lk-hover); }
        .engine-opt.active { color: var(--lk-accent-ink); font-weight: 600; }
        .meta.fallback {
          color: var(--lk-grammar);
          background: rgba(251, 191, 36, 0.14);
          border-color: rgba(251, 191, 36, 0.28);
        }
        .close {
          border: 1px solid transparent;
          background: transparent;
          color: var(--lk-muted);
          width: 26px;
          height: 26px;
          border-radius: 6.5px;
          font-size: 13px;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          transition: background 0.14s ease, color 0.14s ease, border-color 0.14s ease;
        }
        .close:hover { background: rgba(248, 113, 113, 0.13); border-color: rgba(248, 113, 113, 0.28); color: var(--lk-spelling); }
        .utility-row {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 6px;
          margin-bottom: 10px;
          flex-wrap: wrap;
        }
        .utility-left {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          flex-wrap: wrap;
        }
        .why-btn {
          border: 1px solid var(--lk-border-subtle);
          background: var(--lk-surface-quiet);
          color: var(--lk-muted);
          min-width: 26px;
          height: 24px;
          padding: 0 7px;
          border-radius: 7px;
          font-size: 11px;
          font-weight: 600;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 4px;
          white-space: nowrap;
          transition: background 0.14s ease, color 0.14s ease, border-color 0.14s ease, padding 0.14s ease;
        }
        .why-btn svg { width: 11.5px; height: 11.5px; flex-shrink: 0; }
        .why-btn:hover { background: var(--lk-hover); color: var(--lk-text); }
        .why-btn.active {
          padding: 0 8.5px;
          background: rgba(13, 148, 136, 0.16);
          border-color: rgba(13, 148, 136, 0.34);
          color: var(--lk-accent-ink);
        }
        .why-btn.active:hover { background: rgba(13, 148, 136, 0.22); color: var(--lk-accent-ink); }
        .explain-card {
          background: rgba(13, 148, 136, 0.08);
          border: 1px solid rgba(13, 148, 136, 0.22);
          border-radius: 9px;
          padding: 9px 11px;
          margin-bottom: 10px;
          font-size: 12px;
          line-height: 1.5;
          color: var(--lk-explain-fg);
          white-space: pre-wrap;
        }
        .explain-head {
          display: flex;
          align-items: center;
          gap: 5px;
          font-size: 11px;
          font-weight: 600;
          color: var(--lk-accent-ink);
          margin-bottom: 4px;
        }
        .explain-head svg { width: 12px; height: 12px; flex-shrink: 0; }
        .pillars {
          display: grid;
          grid-template-columns: repeat(3, 1fr);
          gap: 3px;
          padding: 3px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 10px;
          margin-bottom: 10px;
        }
        .pillar {
          border: 1px solid transparent;
          border-radius: 7.5px;
          padding: 6.5px 8px;
          font-size: 12.5px;
          font-weight: 550;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: all 0.15s ease;
        }
        .pillar:hover { color: var(--lk-text); background: var(--lk-hover); }
        .pillar.active {
          color: var(--lk-text);
          background: var(--lk-surface-elevated);
          border-color: var(--lk-border-control);
          font-weight: 600;
          box-shadow: 0 1px 2px rgba(0, 0, 0, 0.20);
        }
        .pillar.active svg { color: var(--lk-accent-ink); }
        .rewrite-group {
          display: flex;
          flex-direction: column;
          gap: 6px;
          margin-bottom: 10px;
        }
        .substrip {
          display: grid;
          grid-template-columns: repeat(6, 1fr);
          gap: 3px;
          padding: 2.5px;
          background: var(--lk-surface-quiet);
          border-radius: 8px;
        }
        .sub-btn {
          border: 1px solid transparent;
          border-radius: 6px;
          padding: 4.5px 3px;
          font-size: 11px;
          font-weight: 500;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: all 0.14s ease;
        }
        .sub-btn:hover { color: var(--lk-text); }
        .sub-btn.active {
          color: var(--lk-text);
          font-weight: 600;
          background: var(--lk-active-pill);
          border-color: var(--lk-border-control);
        }
        .inst-wrap {
          display: flex;
          align-items: center;
          gap: 7px;
          height: 30px;
          padding: 0 5px 0 10px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 7px;
        }
        .inst-wrap:focus-within { border-color: rgba(13, 148, 136, 0.45); }
        .inst-wrap svg { width: 12px; height: 12px; color: var(--lk-muted); flex-shrink: 0; }
        .inst-input {
          flex: 1;
          min-width: 0;
          border: none;
          background: transparent;
          color: var(--lk-text);
          font-size: 12px;
          font-family: inherit;
          outline: none;
        }
        .inst-input::placeholder { color: var(--lk-muted); opacity: 0.72; }
        .inst-clear {
          border: none;
          background: transparent;
          color: var(--lk-muted);
          width: 18px;
          height: 18px;
          padding: 0;
          border-radius: 50%;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          flex-shrink: 0;
        }
        .inst-clear:hover { color: var(--lk-text); }
        .inst-clear.hidden { display: none; }
        .inst-go {
          border: 1px solid var(--lk-border-control);
          background: var(--lk-surface-elevated);
          color: var(--lk-text);
          border-radius: 5px;
          height: 20px;
          padding: 0 8px;
          font-size: 11px;
          font-weight: 600;
          cursor: pointer;
          flex-shrink: 0;
          transition: background 0.14s ease, border-color 0.14s ease;
        }
        .inst-go:hover { background: var(--lk-hover); border-color: var(--lk-hover-border); }
        .pill-group {
          display: inline-flex;
          align-items: center;
          gap: 2px;
          padding: 2px;
          height: 24px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 7px;
        }
        .mini-pill {
          border: none;
          border-radius: 5px;
          height: 20px;
          padding: 0 7.5px;
          font-size: 11px;
          font-weight: 500;
          color: var(--lk-muted);
          background: transparent;
          cursor: pointer;
          transition: background 0.14s ease, color 0.14s ease;
        }
        .mini-pill:hover { color: var(--lk-text); }
        .mini-pill.active {
          color: var(--lk-text);
          font-weight: 600;
          background: var(--lk-active-pill);
        }
        .shimmer {
          height: 3.5px;
          border-radius: 999px;
          background: linear-gradient(90deg, rgba(13,148,136,0.16) 0%, rgba(45,212,191,0.90) 50%, rgba(13,148,136,0.16) 100%);
          background-size: 220px 100%;
          animation: lektorShimmer 1.1s linear infinite;
          margin: 6px 0 4px;
        }
        .diff {
          flex: 1 1 auto;
          min-height: 54px;
          max-height: 220px;
          overflow-y: auto;
          scrollbar-width: thin;
          scrollbar-color: var(--lk-border-control) transparent;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 9px;
          padding: 11px 12px;
          white-space: pre-wrap;
          margin-bottom: 10px;
          font-size: 13.5px;
          line-height: 1.56;
        }
        .diff::-webkit-scrollbar { width: 5px; }
        .diff::-webkit-scrollbar-track { background: transparent; }
        .diff::-webkit-scrollbar-thumb {
          background: var(--lk-border-control);
          border-radius: 999px;
        }
        .diff::-webkit-scrollbar-thumb:hover {
          background: var(--lk-muted);
        }
        .del {
          color: var(--lk-del-fg);
          background: rgba(248, 113, 113, 0.13);
          text-decoration: line-through;
          padding: 0 3px;
          border-radius: 3px;
          margin-right: 3px;
        }
        .ins {
          color: var(--lk-ins-fg);
          background: rgba(52, 211, 153, 0.13);
          font-weight: 560;
          padding: 0 3px;
          border-radius: 3px;
        }
        .err {
          background: rgba(248, 113, 113, 0.10);
          border: 1px solid rgba(248, 113, 113, 0.24);
          color: var(--lk-err-fg);
          border-radius: 8px;
          padding: 9px 11px;
          font-size: 12.5px;
          margin-bottom: 8px;
          line-height: 1.45;
        }
        .actions {
          display: flex;
          gap: 8px;
          align-items: center;
          justify-content: space-between;
        }
        .action-left { display: inline-flex; gap: 7px; align-items: center; }
        .btn {
          border: 1px solid transparent;
          border-radius: 8px;
          height: 28px;
          padding: 0 12px;
          font-size: 12.5px;
          font-weight: 580;
          line-height: 1;
          cursor: pointer;
          outline: none;
          transition: opacity 0.14s ease, background 0.14s ease, border-color 0.14s ease;
        }
        .btn:focus-visible { outline: 2px solid var(--lk-accent-ink); outline-offset: 1px; }
        .btn-primary {
          background: var(--lk-surface-elevated);
          border-color: var(--lk-border-control);
          color: var(--lk-text);
          font-weight: 600;
        }
        .btn-primary:hover { background: var(--lk-hover); border-color: var(--lk-hover-border); }
        .btn-secondary {
          background: var(--lk-surface-quiet);
          border-color: var(--lk-border-control);
          color: var(--lk-text);
        }
        .btn-secondary:hover {
          background: var(--lk-hover);
          border-color: var(--lk-hover-border);
        }
        .seg {
          display: inline-flex;
          gap: 2px;
          padding: 2px;
          height: 24px;
          align-items: center;
          border-radius: 7px;
          background: var(--lk-surface-quiet);
          border: 1px solid var(--lk-border-subtle);
        }
        .seg-btn {
          border: none;
          background: transparent;
          color: var(--lk-muted);
          font-size: 11px;
          font-weight: 550;
          height: 20px;
          padding: 0 9px;
          border-radius: 5px;
          cursor: pointer;
          transition: background 0.14s ease, color 0.14s ease;
        }
        .seg-btn:hover { color: var(--lk-text); }
        .seg-btn.active { background: var(--lk-active-pill); color: var(--lk-text); font-weight: 600; }
        .pillar svg, .btn svg {
          width: 12.5px;
          height: 12.5px;
          flex-shrink: 0;
        }
        .mini-pill svg {
          width: 11px;
          height: 11px;
          flex-shrink: 0;
        }
        .pillar, .btn, .mini-pill, .sub-btn, .seg-btn {
          white-space: nowrap;
          flex-shrink: 0;
        }
        .pillar, .btn, .mini-pill {
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 5px;
        }
        .mini-pill { gap: 4px; }
        .local-panel {
          background: rgba(255, 255, 255, 0.035);
          border: 1px solid var(--lk-border-subtle);
          border-radius: 9px;
          padding: 9px 11px;
          margin-bottom: 10px;
        }
        .local-panel:last-child { margin-bottom: 0; }
        .local-head {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          margin-bottom: 7px;
          font-size: 11.5px;
          font-weight: 600;
          color: var(--lk-muted);
        }
        .local-head-left {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          min-width: 0;
          flex: 1;
          line-height: 1.35;
        }
        .local-head .btn, .local-clean .btn {
          height: 26px;
          padding: 0 10px;
          font-size: 11.5px;
        }
        .hints-wrap {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
        }
        .hint-chip {
          display: inline-flex;
          align-items: center;
          gap: 4px;
          border: 1px solid var(--lk-border-subtle);
          background: var(--lk-surface-quiet);
          color: var(--lk-text);
          border-radius: 7px;
          padding: 3.5px 8.5px;
          font-size: 11.5px;
          cursor: pointer;
          transition: background 0.12s ease, border-color 0.12s ease;
        }
        .hint-chip:hover {
          background: rgba(255, 255, 255, 0.10);
          border-color: var(--lk-border-control);
        }
        .hint-orig { color: var(--lk-grammar); text-decoration: line-through; }
        .hint-orig.format { color: var(--lk-format); }
        .hint-orig.spelling { color: var(--lk-spelling); }
        .hint-sugg { color: var(--lk-suggestion); font-weight: 600; }
        .local-clean {
          font-size: 12px;
          color: var(--lk-muted);
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
        }
    `;
  }

  if (typeof globalThis !== "undefined") {
    globalThis.__lektorContent = Object.assign(globalThis.__lektorContent || {}, {
      buildPopoverCss,
    });
  }
})();
