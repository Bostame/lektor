/**
 * Lektor Content Script — Local-First 0ms Corner Pill + Shadow-DOM Diff Popover
 *
 * - Runs 0ms local grammar/formatting checks on focused text fields (zero AI calls).
 * - Shows a minimalistic corner badge ("Lektor · N") when local fixes exist.
 * - Supports reliable in-place text replacement for native inputs, React/Vue
 *   controlled textareas, and contenteditable editors (Gmail, GitHub, Slack, Notion).
 */

(() => {
  let popoverHost = null;
  let badgeHost = null;
  let activeTarget = null;
  let focusedEditable = null;

  function clearPopoverDOM() {
    if (popoverHost) {
      popoverHost.remove();
      popoverHost = null;
    }
  }

  function removePopover() {
    clearPopoverDOM();
    activeTarget = null;
  }

  function removeBadge() {
    if (badgeHost) {
      badgeHost.remove();
      badgeHost = null;
    }
  }

  function isEditableElement(el) {
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return false;
    if (el.tagName === "TEXTAREA" && !el.readOnly && !el.disabled) return true;
    if (
      el.tagName === "INPUT" &&
      ["text", "search", "email", "url"].includes(el.type) &&
      !el.readOnly &&
      !el.disabled
    ) {
      return true;
    }
    if (el.isContentEditable) return true;
    return false;
  }

  function getElementText(el) {
    if (!el) return "";
    if (el.tagName === "TEXTAREA" || el.tagName === "INPUT") return el.value || "";
    return el.innerText || el.textContent || "";
  }

  function setNativeInputValue(el, value) {
    const proto =
      el.tagName === "TEXTAREA"
        ? HTMLTextAreaElement.prototype
        : HTMLInputElement.prototype;
    const descriptor = Object.getOwnPropertyDescriptor(proto, "value");
    if (descriptor && descriptor.set) {
      descriptor.set.call(el, value);
    } else {
      el.value = value;
    }
    el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
  }

  function applyReplacement(target, newText) {
    if (!target) return false;

    if (target.kind === "input") {
      const el = target.element;
      el.focus();
      const current = el.value || "";
      const start = target.replaceAll ? 0 : target.start;
      const end = target.replaceAll ? current.length : target.end;
      const updated = current.slice(0, start) + newText + current.slice(end);
      setNativeInputValue(el, updated);
      const caret = start + newText.length;
      try {
        el.setSelectionRange(caret, caret);
      } catch {
        // Some input types (e.g. email) don't support setSelectionRange
      }
      return true;
    }

    if (target.kind === "contenteditable") {
      const editable = target.editable;
      if (editable) editable.focus();
      const sel = window.getSelection();
      if (sel) {
        sel.removeAllRanges();
        if (target.replaceAll && editable) {
          const r = document.createRange();
          r.selectNodeContents(editable);
          sel.addRange(r);
        } else if (target.range) {
          sel.addRange(target.range);
        }
      }
      if (document.execCommand("insertText", false, newText)) {
        return true;
      }
      // Fallback for editors that block execCommand
      if (target.replaceAll && editable) {
        editable.textContent = newText;
        editable.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        return true;
      }
      if (target.range) {
        target.range.deleteContents();
        target.range.insertNode(document.createTextNode(newText));
        editable?.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        return true;
      }
    }
    return false;
  }

  function captureSelection() {
    const el = document.activeElement;
    if (el && (el.tagName === "TEXTAREA" || el.tagName === "INPUT") && isEditableElement(el)) {
      const start = el.selectionStart ?? 0;
      const end = el.selectionEnd ?? 0;
      if (end > start) {
        return {
          kind: "input",
          element: el,
          start,
          end,
          replaceAll: false,
          text: el.value.slice(start, end),
          rect: el.getBoundingClientRect(),
        };
      }
      if (el.value.trim()) {
        return {
          kind: "input",
          element: el,
          start: 0,
          end: el.value.length,
          replaceAll: true,
          text: el.value,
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
          replaceAll: false,
          text,
          rect: range.getBoundingClientRect(),
        };
      }
    }

    if (focusedEditable && isEditableElement(focusedEditable)) {
      const text = getElementText(focusedEditable);
      if (text.trim()) {
        return {
          kind:
            focusedEditable.tagName === "TEXTAREA" || focusedEditable.tagName === "INPUT"
              ? "input"
              : "contenteditable",
          element: focusedEditable,
          editable: focusedEditable,
          start: 0,
          end: text.length,
          replaceAll: true,
          text,
          rect: focusedEditable.getBoundingClientRect(),
        };
      }
    }
    return null;
  }

  function escapeHtml(str) {
    return str.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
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

  function renderPopover(rect, state) {
    clearPopoverDOM();
    popoverHost = document.createElement("div");
    popoverHost.id = "lektor-popover-host";
    const shadow = popoverHost.attachShadow({ mode: "open" });

    const top = Math.min(window.innerHeight - 250, Math.max(12, rect.bottom + 8));
    const left = Math.min(window.innerWidth - 440, Math.max(12, rect.left));

    shadow.innerHTML = `
      <style>
        @keyframes lektorPopIn {
          from { opacity: 0; transform: translateY(-6px) scale(0.98); }
          to   { opacity: 1; transform: translateY(0) scale(1); }
        }
        .card {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          width: 430px;
          max-width: calc(100vw - 24px);
          background: rgba(24, 24, 28, 0.92);
          backdrop-filter: blur(18px);
          -webkit-backdrop-filter: blur(18px);
          color: #f5f5f7;
          border: 1px solid rgba(255,255,255,0.16);
          border-radius: 14px;
          box-shadow: 0 18px 48px rgba(0,0,0,0.48);
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
          font-size: 13.5px;
          line-height: 1.5;
          padding: 13px 15px;
          z-index: 2147483647;
          animation: lektorPopIn 0.18s cubic-bezier(0.16, 1, 0.3, 1) forwards;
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
        .tones {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
          margin-bottom: 8px;
        }
        .tone-btn {
          background: rgba(255,255,255,0.1);
          color: #f5f5f7;
          border: 1px solid rgba(255,255,255,0.14);
          border-radius: 6px;
          padding: 5px 10px;
          font-size: 12px;
          font-weight: 500;
          cursor: pointer;
        }
        .tone-btn:hover { background: #0a84ff; border-color: #0a84ff; color: #fff; }
        .tone-translate { background: rgba(94, 92, 230, 0.25); border-color: rgba(125, 122, 255, 0.45); }
        .tone-translate:hover { background: #5e5ce6; border-color: #5e5ce6; color: #fff; }
        .close { background: transparent; color: #a1a1a6; padding: 2px 6px; font-size: 15px; }
      </style>
      <div class="card">
        <div class="header">
          <span>Lektor</span>
          <span class="meta">${state.meta || ""}</span>
          <button class="close" id="lektor-close" title="Close (Esc)">✕</button>
        </div>
        ${
          state.chooseTone
            ? `<div class="tones">
                 <button class="tone-btn" data-mode="fix_grammar">Fix</button>
                 <button class="tone-btn" data-mode="rephrase">Rephrase</button>
                 <button class="tone-btn" data-mode="improve_clarity">Clarity</button>
                 <button class="tone-btn" data-mode="concise">Concise</button>
                 <button class="tone-btn" data-mode="professional">Formal</button>
                 <button class="tone-btn" data-mode="casual">Casual</button>
                 <button class="tone-btn" data-mode="academic">Academic</button>
                 <button class="tone-btn tone-translate" data-mode="translate">⇄ Translate</button>
               </div>`
            : ""
        }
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

    // Prevent buttons from stealing focus/selection from the webpage editor!
    shadow.querySelectorAll("button").forEach((btn) => {
      btn.addEventListener("mousedown", (e) => e.preventDefault());
    });

    shadow.getElementById("lektor-close")?.addEventListener("click", removePopover);
    shadow.querySelectorAll(".tone-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const chosenMode = btn.getAttribute("data-mode");
        runAIRewriteForActiveTarget(chosenMode);
      });
    });
    shadow.getElementById("lektor-accept")?.addEventListener("click", () => {
      applyReplacement(activeTarget, state.rewrittenText);
      removePopover();
      if (focusedEditable) updateCornerBadge(focusedEditable);
    });
    shadow.getElementById("lektor-copy")?.addEventListener("click", async () => {
      await navigator.clipboard.writeText(state.rewrittenText);
      const btn = shadow.getElementById("lektor-copy");
      if (btn) btn.textContent = "Copied!";
      setTimeout(removePopover, 700);
    });

    document.documentElement.appendChild(popoverHost);
  }

  // Minimalistic Grammarly-style corner pill: shows "Fix (N) · ✨" when local hints exist,
  // or a quiet "✨" button whenever you're writing in a web text box (zero shortcut needed!).
  function updateCornerBadge(el) {
    if (!el || !isEditableElement(el) || !window.__lektorLocal) {
      removeBadge();
      return;
    }
    const text = getElementText(el);
    if (text.trim().length < 3) {
      removeBadge();
      return;
    }
    const hints = window.__lektorLocal.checkLocalText(text, "auto");

    const rect = el.getBoundingClientRect();
    if (rect.width < 100 || rect.height < 36) {
      removeBadge();
      return;
    }

    if (!badgeHost) {
      badgeHost = document.createElement("div");
      badgeHost.id = "lektor-badge-host";
      badgeHost.attachShadow({ mode: "open" });
      document.documentElement.appendChild(badgeHost);
    }

    const top = Math.min(window.innerHeight - 34, rect.bottom - 30);
    const pillWidth = hints.length > 0 ? 128 : 42;
    const left = Math.min(window.innerWidth - (pillWidth + 10), rect.right - (pillWidth + 8));

    badgeHost.shadowRoot.innerHTML = `
      <style>
        .pill {
          position: fixed;
          top: ${top}px;
          left: ${left}px;
          display: inline-flex;
          align-items: center;
          gap: 6px;
          background: rgba(24, 24, 28, 0.9);
          backdrop-filter: blur(12px);
          -webkit-backdrop-filter: blur(12px);
          color: #f5f5f7;
          border: 1px solid rgba(255,255,255,0.18);
          border-radius: 999px;
          padding: 3px 9px;
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
          font-size: 11.5px;
          font-weight: 600;
          box-shadow: 0 4px 14px rgba(0,0,0,0.35);
          z-index: 2147483646;
        }
        .fix {
          background: transparent;
          border: none;
          color: #30d158;
          font-weight: 600;
          font-size: 11.5px;
          cursor: pointer;
          padding: 0;
        }
        .ai {
          background: transparent;
          border: none;
          color: #409cff;
          font-size: 12px;
          cursor: pointer;
          padding: 0 2px;
        }
      </style>
      <div class="pill" title="Lektor: ${hints.length > 0 ? `${hints.length} instant local fix(es) · ` : ""}Click ✨ to pick tone & rewrite">
        ${hints.length > 0 ? `<button class="fix" id="lektor-fix-local">Fix (${hints.length})</button>` : ""}
        <button class="ai" id="lektor-ai-btn" title="Pick tone & AI Rewrite (Option+Shift+L)">✨</button>
      </div>
    `;

    badgeHost.shadowRoot.querySelectorAll("button").forEach((b) => {
      b.addEventListener("mousedown", (e) => e.preventDefault());
    });

    badgeHost.shadowRoot.getElementById("lektor-fix-local")?.addEventListener("click", () => {
      const currentText = getElementText(el);
      const latestHints = window.__lektorLocal.checkLocalText(currentText, "auto");
      const fixed = window.__lektorLocal.applyAllLocalFixes(currentText, latestHints);
      const target = {
        kind: el.tagName === "TEXTAREA" || el.tagName === "INPUT" ? "input" : "contenteditable",
        element: el,
        editable: el,
        start: 0,
        end: currentText.length,
        replaceAll: true,
      };
      applyReplacement(target, fixed);
      updateCornerBadge(el);
    });

    badgeHost.shadowRoot.getElementById("lektor-ai-btn")?.addEventListener("click", () => {
      triggerAIRewrite(null);
    });
  }

  function runAIRewriteForActiveTarget(mode) {
    const target = activeTarget;
    if (!target) return;
    if (target.text.length > 8000) {
      renderPopover(target.rect, {
        error: `Selection is ${target.text.length} chars (limit: 8,000). Select a shorter paragraph for fast, accurate AI polish.`,
      });
      return;
    }
    renderPopover(target.rect, {
      loading: true,
      meta: mode === "translate" ? "Translating…" : "Connecting…",
    });

    chrome.runtime.sendMessage(
      { type: "LEKTOR_REWRITE", text: target.text, mode },
      (resp) => {
        if (!resp || !resp.ok) {
          renderPopover(target.rect, {
            error: resp?.error || "Could not reach Lektor Gateway. Check extension Settings.",
          });
          return;
        }
        const data = resp.data;
        const providerTag = data.fallback_from
          ? `${data.provider} (fallback)`
          : data.provider;
        const isTranslation = mode === "translate" || data.mode === "translate";
        renderPopover(target.rect, {
          meta: `${providerTag} • ${data.latency_ms} ms`,
          diffHtml:
            isTranslation || !data.changed
              ? escapeHtml(data.rewritten_text)
              : formatDiffHtml(data.diffs),
          rewrittenText: data.rewritten_text,
          canReplace: target.kind === "input" || target.kind === "contenteditable",
        });
      }
    );
  }

  function triggerAIRewrite(mode) {
    const target = captureSelection();
    if (!target) return;

    activeTarget = target;
    // If no explicit mode was chosen (e.g. Alt+Shift+L or ✨ button), show the Pre-AI Tone Strip
    // so the user selects their tone BEFORE spending any AI tokens!
    if (!mode) {
      renderPopover(target.rect, {
        chooseTone: true,
        meta: "Pick tone (0 tokens spent yet)",
      });
      return;
    }
    runAIRewriteForActiveTarget(mode);
  }

  document.addEventListener(
    "focusin",
    (e) => {
      if (isEditableElement(e.target)) {
        focusedEditable = e.target;
        updateCornerBadge(focusedEditable);
      }
    },
    true
  );

  document.addEventListener(
    "input",
    (e) => {
      if (isEditableElement(e.target)) {
        focusedEditable = e.target;
        updateCornerBadge(focusedEditable);
      }
    },
    true
  );

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && popoverHost) {
      removePopover();
      return;
    }
    // Reliable in-page fallback for Alt+Shift+L (even if Chrome didn't bind chrome.commands)
    if (e.altKey && e.shiftKey && (e.code === "KeyL" || e.key.toLowerCase() === "l")) {
      const sel = captureSelection();
      if (sel) {
        e.preventDefault();
        e.stopPropagation();
        triggerAIRewrite(null);
      }
    }
  }, true);

  chrome.runtime.onMessage.addListener((msg) => {
    if (msg.type === "LEKTOR_TRIGGER_SELECTION") {
      triggerAIRewrite(msg.mode);
    }
  });
})();
