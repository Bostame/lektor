/**
 * Lektor Content Script — Shadow-DOM Isolated Inline Diff Popover
 *
 * Works across <textarea>, <input>, and contenteditable editors (Gmail, GitHub,
 * Slack Web, Notion, LinkedIn, etc.) without leaking styles into or from the page.
 */

(() => {
  let hostEl = null;
  let activeTarget = null;

  function removePopover() {
    if (hostEl) {
      hostEl.remove();
      hostEl = null;
    }
    activeTarget = null;
  }

  function captureSelection() {
    const el = document.activeElement;
    if (
      el &&
      (el.tagName === "TEXTAREA" ||
        (el.tagName === "INPUT" && ["text", "search", "email", "url"].includes(el.type)))
    ) {
      const start = el.selectionStart ?? 0;
      const end = el.selectionEnd ?? 0;
      if (end > start) {
        return {
          kind: "input",
          element: el,
          start,
          end,
          text: el.value.slice(start, end),
          rect: el.getBoundingClientRect(),
        };
      }
    }

    const sel = window.getSelection();
    if (sel && sel.rangeCount > 0 && !sel.isCollapsed) {
      const range = sel.getRangeAt(0).cloneRange();
      const text = sel.toString();
      if (text.trim()) {
        const container = range.commonAncestorContainer;
        const editable =
          container.nodeType === Node.ELEMENT_NODE
            ? container.closest("[contenteditable='true']")
            : container.parentElement?.closest("[contenteditable='true']");
        return {
          kind: editable ? "contenteditable" : "readonly",
          range,
          editable,
          text,
          rect: range.getBoundingClientRect(),
        };
      }
    }
    return null;
  }

  function applyReplacement(target, newText) {
    if (!target) return false;
    if (target.kind === "input") {
      const el = target.element;
      el.focus();
      el.setSelectionRange(target.start, target.end);
      // Use execCommand when available to preserve native Undo stack, else fallback
      if (!document.execCommand("insertText", false, newText)) {
        el.setRangeText(newText, target.start, target.end, "end");
        el.dispatchEvent(new Event("input", { bubbles: true }));
      }
      return true;
    }
    if (target.kind === "contenteditable" && target.range) {
      const sel = window.getSelection();
      sel.removeAllRanges();
      sel.addRange(target.range);
      if (!document.execCommand("insertText", false, newText)) {
        target.range.deleteContents();
        target.range.insertNode(document.createTextNode(newText));
      }
      return true;
    }
    return false;
  }

  function renderPopover(rect, state) {
    removePopover();
    hostEl = document.createElement("div");
    hostEl.id = "lektor-popover-host";
    const shadow = hostEl.attachShadow({ mode: "open" });

    const top = Math.min(window.innerHeight - 240, Math.max(12, rect.bottom + 8));
    const left = Math.min(window.innerWidth - 440, Math.max(12, rect.left));

    shadow.innerHTML = `
      <style>
        .card {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          width: 420px;
          max-width: calc(100vw - 24px);
          background: #1c1c1e;
          color: #f5f5f7;
          border: 1px solid rgba(255,255,255,0.16);
          border-radius: 12px;
          box-shadow: 0 14px 40px rgba(0,0,0,0.45);
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
          font-size: 13.5px;
          line-height: 1.5;
          padding: 12px 14px;
          z-index: 2147483647;
        }
        .header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          margin-bottom: 8px;
          font-weight: 600;
        }
        .meta { font-size: 11px; color: #a1a1a6; font-weight: 400; }
        .diff {
          background: rgba(255,255,255,0.06);
          border: 1px solid rgba(255,255,255,0.1);
          border-radius: 8px;
          padding: 10px;
          max-height: 180px;
          overflow-y: auto;
          white-space: pre-wrap;
          margin-bottom: 10px;
        }
        .del { color: #ff6961; text-decoration: line-through; margin-right: 3px; }
        .ins { color: #30d158; font-weight: 600; }
        .err { color: #ff6961; font-size: 12.5px; margin-bottom: 8px; }
        .actions { display: flex; gap: 8px; align-items: center; }
        button {
          border: none;
          border-radius: 6px;
          padding: 6px 12px;
          font-size: 12.5px;
          font-weight: 500;
          cursor: pointer;
        }
        .primary { background: #0a84ff; color: #fff; }
        .primary:hover { background: #409cff; }
        .secondary { background: rgba(255,255,255,0.12); color: #f5f5f7; }
        .secondary:hover { background: rgba(255,255,255,0.2); }
        .close { background: transparent; color: #a1a1a6; padding: 2px 6px; font-size: 15px; }
      </style>
      <div class="card">
        <div class="header">
          <span>Lektor</span>
          <span class="meta">${state.meta || ""}</span>
          <button class="close" id="lektor-close" title="Close (Esc)">✕</button>
        </div>
        ${state.loading ? `<div class="diff">Rewriting…</div>` : ""}
        ${state.error ? `<div class="err">${escapeHtml(state.error)}</div>` : ""}
        ${state.diffHtml ? `<div class="diff">${state.diffHtml}</div>` : ""}
        ${
          state.rewrittenText !== undefined
            ? `<div class="actions">
                ${
                  state.canReplace
                    ? `<button class="primary" id="lektor-accept">Accept (Replace)</button>`
                    : ""
                }
                <button class="secondary" id="lektor-copy">Copy</button>
               </div>`
            : ""
        }
      </div>
    `;

    shadow.getElementById("lektor-close")?.addEventListener("click", removePopover);
    shadow.getElementById("lektor-accept")?.addEventListener("click", () => {
      applyReplacement(activeTarget, state.rewrittenText);
      removePopover();
    });
    shadow.getElementById("lektor-copy")?.addEventListener("click", async () => {
      await navigator.clipboard.writeText(state.rewrittenText);
      const btn = shadow.getElementById("lektor-copy");
      if (btn) btn.textContent = "Copied!";
      setTimeout(removePopover, 700);
    });

    document.documentElement.appendChild(hostEl);
  }

  function escapeHtml(str) {
    return str
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;");
  }

  function formatDiffHtml(diffs) {
    return diffs
      .map((op) => {
        const safe = escapeHtml(op.text);
        if (op.op === "delete") return `<span class="del">${safe}</span>`;
        if (op.op === "insert") return `<span class="ins">${safe}</span>`;
        return safe;
      })
      .join("");
  }

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && hostEl) {
      removePopover();
    }
  });

  chrome.runtime.onMessage.addListener((msg) => {
    if (msg.type !== "LEKTOR_TRIGGER_SELECTION") return;
    const target = captureSelection();
    if (!target) return;

    activeTarget = target;
    renderPopover(target.rect, { loading: true, meta: "Connecting…" });

    chrome.runtime.sendMessage(
      { type: "LEKTOR_REWRITE", text: target.text, mode: msg.mode },
      (resp) => {
        if (!resp || !resp.ok) {
          renderPopover(target.rect, {
            error: resp?.error || "Could not reach Lektor Gateway. Check extension Settings.",
          });
          return;
        }
        const data = resp.data;
        renderPopover(target.rect, {
          meta: `${data.provider} • ${data.latency_ms} ms`,
          diffHtml: data.changed
            ? formatDiffHtml(data.diffs)
            : escapeHtml(data.rewritten_text),
          rewrittenText: data.rewritten_text,
          canReplace: target.kind === "input" || target.kind === "contenteditable",
        });
      }
    );
  });
})();
