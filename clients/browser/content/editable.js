/**
 * Editable element detection, selection capture, underline rect measurement,
 * and surgical in-place text replacement for native inputs, React/Vue textareas,
 * and contenteditable editors (Gmail, GitHub, Slack, Notion).
 * Loaded as an ordered MV3 classic content script before `content/index.js`.
 */
(() => {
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

  function getVisibleEditableRect(el) {
    if (!el || !el.isConnected || !isEditableElement(el)) return null;
    const rect = el.getBoundingClientRect();
    if (rect.width < 100 || rect.height < 36) return null;
    if (
      rect.bottom <= 24 ||
      rect.top >= window.innerHeight - 12 ||
      rect.right <= 24 ||
      rect.left >= window.innerWidth - 12
    ) {
      return null;
    }
    return rect;
  }

  function resolveEditableRoot(node) {
    if (!node) return null;
    const el = node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
    if (!el) return null;
    if (el.tagName === "TEXTAREA" || el.tagName === "INPUT") {
      return isEditableElement(el) ? el : null;
    }
    if (el.isContentEditable) {
      // Walk up to the outermost contenteditable root (critical for Gmail / Slack / Notion nested divs)
      let cur = el;
      while (cur.parentElement && cur.parentElement.isContentEditable) {
        cur = cur.parentElement;
      }
      return cur;
    }
    return null;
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

  function findContentEditableRange(el, start, end, expectedOriginal) {
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const segments = [];
    let offset = 0;
    let node;
    while ((node = walker.nextNode())) {
      const len = node.nodeValue ? node.nodeValue.length : 0;
      if (len > 0) {
        segments.push({ node, start: offset, end: offset + len });
        offset += len;
      }
    }
    if (!segments.length) return null;
    const startSeg = segments.find((seg) => start >= seg.start && start < seg.end);
    const endSeg = segments.find((seg) => end > seg.start && end <= seg.end);
    if (!startSeg || !endSeg) return null;
    const range = document.createRange();
    range.setStart(startSeg.node, start - startSeg.start);
    range.setEnd(endSeg.node, end - endSeg.start);
    const rangeStr = range.toString();
    if (expectedOriginal && rangeStr !== expectedOriginal && !expectedOriginal.startsWith(rangeStr)) {
      return null;
    }
    return range;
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
      const prevScrollTop = editable?.scrollTop || 0;
      const prevScrollLeft = editable?.scrollLeft || 0;
      const prevWinY = window.scrollY;
      if (editable) editable.focus({ preventScroll: true });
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
      const cleanNewText = target.replaceAll ? String(newText || "").replace(/\n+$/, "") : newText;
      let ok = false;
      if (document.execCommand("insertText", false, cleanNewText)) {
        ok = true;
      } else if (target.replaceAll && editable) {
        editable.textContent = cleanNewText;
        editable.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        ok = true;
      } else if (target.range) {
        target.range.deleteContents();
        target.range.insertNode(document.createTextNode(cleanNewText));
        editable?.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        ok = true;
      }
      if (editable) {
        editable.scrollTop = prevScrollTop;
        editable.scrollLeft = prevScrollLeft;
      }
      if (Math.abs(window.scrollY - prevWinY) > 2) {
        window.scrollTo(window.scrollX, prevWinY);
      }
      return ok;
    }
    return false;
  }

  // Surgical in-place hint replacement: preserves Gmail/Notion/Slack rich DOM, signatures,
  // undo stack, and scroll position (never adds trailing blank lines or jumps the viewport).
  function applyHintsInPlace(el, hintsToApply) {
    if (!el || !hintsToApply || !hintsToApply.length || !window.__lektorLocal) return false;
    const prevScrollTop = el.scrollTop || 0;
    const prevScrollLeft = el.scrollLeft || 0;
    const prevWinY = window.scrollY;
    const isInput = el.tagName === "TEXTAREA" || el.tagName === "INPUT";

    if (isInput) {
      const currentText = getElementText(el);
      const fixed = window.__lektorLocal.applyAllLocalFixes(currentText, hintsToApply);
      applyReplacement(
        { kind: "input", element: el, start: 0, end: currentText.length, replaceAll: true },
        fixed
      );
      el.scrollTop = prevScrollTop;
      el.scrollLeft = prevScrollLeft;
      return true;
    }

    el.focus({ preventScroll: true });
    const sorted = [...hintsToApply].sort((a, b) => b.start - a.start);
    let appliedCount = 0;
    const sel = window.getSelection();

    for (const h of sorted) {
      if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start) continue;
      const range = findContentEditableRange(el, h.start, h.end, h.original);
      if (!range) continue;
      const replacement = typeof h.suggestion === "string" ? h.suggestion : "";
      if (sel) {
        sel.removeAllRanges();
        sel.addRange(range);
      }
      if (document.execCommand("insertText", false, replacement)) {
        appliedCount++;
      } else {
        range.deleteContents();
        if (replacement) range.insertNode(document.createTextNode(replacement));
        el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText" }));
        appliedCount++;
      }
    }

    // Rare fallback only if no hint could be mapped to a text-node range
    if (appliedCount === 0) {
      const currentText = getElementText(el);
      const fixed = window.__lektorLocal.applyAllLocalFixes(currentText, hintsToApply);
      applyReplacement(
        { kind: "contenteditable", editable: el, start: 0, end: currentText.length, replaceAll: true },
        fixed
      );
    }

    el.scrollTop = prevScrollTop;
    el.scrollLeft = prevScrollLeft;
    if (Math.abs(window.scrollY - prevWinY) > 2) {
      window.scrollTo(window.scrollX, prevWinY);
    }
    return true;
  }

  function captureSelection(focusedEditable = null) {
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
        const editable = resolveEditableRoot(container);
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

  function findSegmentBinary(segments, offset, inclusiveEnd) {
    let lo = 0;
    let hi = segments.length - 1;
    while (lo <= hi) {
      const mid = (lo + hi) >>> 1;
      const seg = segments[mid];
      if (inclusiveEnd) {
        if (offset <= seg.start) hi = mid - 1;
        else if (offset > seg.end) lo = mid + 1;
        else return seg;
      } else {
        if (offset < seg.start) hi = mid - 1;
        else if (offset >= seg.end) lo = mid + 1;
        else return seg;
      }
    }
    return null;
  }

  function collectContentEditableRects(el, hints) {
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const segments = [];
    let offset = 0;
    let node;
    while ((node = walker.nextNode())) {
      const len = node.nodeValue ? node.nodeValue.length : 0;
      if (len > 0) {
        segments.push({ node, start: offset, end: offset + len });
        offset += len;
      }
    }
    if (!segments.length) return [];
    const results = [];
    const range = document.createRange();
    const slice = hints.slice(0, 40);
    for (let idx = 0; idx < slice.length; idx++) {
      const h = slice[idx];
      if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start) continue;
      const sOff = h.start;
      const eOff = h.end;
      const startSeg = findSegmentBinary(segments, sOff, false);
      const endSeg = findSegmentBinary(segments, eOff, true);
      if (!startSeg || !endSeg) continue;
      try {
        range.setStart(startSeg.node, sOff - startSeg.start);
        range.setEnd(endSeg.node, eOff - endSeg.start);
        const rangeStr = range.toString();
        if (h.original && rangeStr !== h.original && !h.original.startsWith(rangeStr)) continue;
        for (const r of range.getClientRects()) {
          if (r.width >= 3 && r.height >= 6) {
            results.push({ rect: r, kind: h.kind || "grammar", hint: h, hintIdx: idx });
          }
        }
      } catch {
        // Ignore stale DOM range
      }
    }
    return results;
  }

  let cachedMirrorEl = null;
  let cachedMirrorTextNode = null;
  let cachedMirrorTargetRef = null;

  function ensureTextareaMirror(el, elRect) {
    if (!cachedMirrorEl) {
      cachedMirrorEl = document.createElement("div");
      cachedMirrorEl.style.position = "fixed";
      cachedMirrorEl.style.overflow = "hidden";
      cachedMirrorEl.style.visibility = "hidden";
      cachedMirrorEl.style.pointerEvents = "none";
      cachedMirrorEl.style.wordWrap = "break-word";
      cachedMirrorEl.style.overflowWrap = "break-word";
      cachedMirrorTextNode = document.createTextNode("");
      cachedMirrorEl.appendChild(cachedMirrorTextNode);
    }
    const prevTarget =
      cachedMirrorTargetRef && typeof cachedMirrorTargetRef.deref === "function"
        ? cachedMirrorTargetRef.deref()
        : null;
    if (prevTarget !== el) {
      const cs = window.getComputedStyle(el);
      cachedMirrorEl.style.boxSizing = cs.boxSizing;
      cachedMirrorEl.style.padding = cs.padding;
      cachedMirrorEl.style.border = cs.border;
      cachedMirrorEl.style.font = cs.font;
      cachedMirrorEl.style.fontFamily = cs.fontFamily;
      cachedMirrorEl.style.fontSize = cs.fontSize;
      cachedMirrorEl.style.fontWeight = cs.fontWeight;
      cachedMirrorEl.style.letterSpacing = cs.letterSpacing;
      cachedMirrorEl.style.lineHeight = cs.lineHeight;
      cachedMirrorEl.style.textAlign = cs.textAlign;
      cachedMirrorEl.style.tabSize = cs.tabSize;
      cachedMirrorEl.style.whiteSpace = el.tagName === "INPUT" ? "pre" : "pre-wrap";
      cachedMirrorTargetRef = typeof WeakRef !== "undefined" ? new WeakRef(el) : null;
    }
    cachedMirrorEl.style.top = `${elRect.top}px`;
    cachedMirrorEl.style.left = `${elRect.left}px`;
    cachedMirrorEl.style.width = `${elRect.width}px`;
    cachedMirrorEl.style.height = `${elRect.height}px`;
    return { mirror: cachedMirrorEl, textNode: cachedMirrorTextNode };
  }

  function collectTextareaRects(el, hints) {
    const value = el.value || "";
    if (!value || !hints.length) return [];
    const elRect = el.getBoundingClientRect();
    const { mirror, textNode } = ensureTextareaMirror(el, elRect);
    textNode.nodeValue = value;
    document.documentElement.appendChild(mirror);

    const results = [];
    try {
      const range = document.createRange();
      const sLeft = el.scrollLeft || 0;
      const sTop = el.scrollTop || 0;
      const slice = hints.slice(0, 40);
      for (let idx = 0; idx < slice.length; idx++) {
        const h = slice[idx];
        if (typeof h.start !== "number" || typeof h.end !== "number" || h.end <= h.start || h.end > value.length) {
          continue;
        }
        range.setStart(textNode, h.start);
        range.setEnd(textNode, h.end);
        for (const r of range.getClientRects()) {
          if (r.width >= 3 && r.height >= 6) {
            results.push({
              rect: {
                left: r.left - sLeft,
                top: r.top - sTop,
                right: r.right - sLeft,
                bottom: r.bottom - sTop,
                width: r.width,
                height: r.height,
              },
              kind: h.kind || "grammar",
              hint: h,
              hintIdx: idx,
            });
          }
        }
      }
    } catch {
      // Ignore range errors
    } finally {
      textNode.nodeValue = "";
      mirror.remove();
    }
    return results;
  }

  if (typeof globalThis !== "undefined") {
    globalThis.__lektorContent = Object.assign(globalThis.__lektorContent || {}, {
      isEditableElement,
      getVisibleEditableRect,
      resolveEditableRoot,
      getElementText,
      setNativeInputValue,
      findContentEditableRange,
      applyReplacement,
      applyHintsInPlace,
      captureSelection,
      collectContentEditableRects,
      collectTextareaRects,
    });
  }
})();
