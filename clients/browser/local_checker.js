/**
 * Lektor Local Checker (0 ms, offline, zero dependencies)
 * Parity port of LektorCore's StyleAndFormatChecker (ADR-001) for browsers.
 */
(() => {
  const SILENT_H = ["hour", "honest", "honor", "honour", "heir"];
  const HARD_U = ["uni", "use", "usu", "eur", "one", "once", "ubiq", "util", "uk"];

  function startsWithVowelSound(word) {
    const lower = word.toLowerCase();
    if (SILENT_H.some((p) => lower.startsWith(p))) return true;
    if (HARD_U.some((p) => lower.startsWith(p))) return false;
    return /^[aeiou]/.test(lower);
  }

  function deduplicateNonOverlapping(hints) {
    const sorted = [...hints].sort((a, b) =>
      a.start !== b.start ? a.start - b.start : b.end - a.end
    );
    const kept = [];
    let lastEnd = -1;
    for (const h of sorted) {
      if (h.start >= lastEnd) {
        kept.push(h);
        lastEnd = h.end;
      }
    }
    return kept;
  }

  function checkLocalText(text, language = "auto") {
    if (!text || text.trim().length < 2) return [];
    const hints = [];

    // 1. Repeated words (EN + DE)
    const repeatRe = /\b([A-Za-zÄÖÜäöüß]+)\s+\1\b/gi;
    let m;
    while ((m = repeatRe.exec(text)) !== null) {
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: m[0],
        suggestion: m[1],
        kind: "grammar",
        reason: "Repeated word",
      });
    }

    // 2. Multiple inline spaces (includes HTML contenteditable non-breaking spaces \u00A0)
    const multiSpaceRe = /(?<=\S)[ \u00A0]{2,}(?=[^\s,.;:!?])/g;
    while ((m = multiSpaceRe.exec(text)) !== null) {
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: "␣␣",
        suggestion: " ",
        kind: "format",
        reason: "Extra spaces",
      });
    }

    // 3. Space before punctuation (ASCII or non-breaking space)
    const spaceBeforePunctRe = /[ \u00A0]+(?=[,.;:!?])/g;
    while ((m = spaceBeforePunctRe.exec(text)) !== null) {
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: "␣ before punct",
        suggestion: "",
        kind: "format",
        reason: "Extra space before punctuation",
      });
    }

    // 4. Missing space after punctuation
    const missingSpaceRe = /([,;!?])([A-Za-zÄÖÜäöüß])|([.])([A-ZÄÖÜ][a-zäöüß])/g;
    while ((m = missingSpaceRe.exec(text)) !== null) {
      const p = m[1] || m[3];
      const next = m[2] || m[4];
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: m[0],
        suggestion: `${p} ${next}`,
        kind: "format",
        reason: `Missing space after '${p}'`,
      });
    }

    // 5. Lowercase sentence starts
    const capRe = /(?:^\s*|[.!?]\s+)([a-zäöü])/g;
    while ((m = capRe.exec(text)) !== null) {
      const ch = m[1];
      const upper = ch.toUpperCase();
      if (ch !== upper) {
        const idx = m.index + m[0].length - ch.length;
        hints.push({
          start: idx,
          end: idx + ch.length,
          original: ch,
          suggestion: upper,
          kind: "grammar",
          reason: "Capitalize sentence start",
        });
      }
    }

    // 6. English a/an article agreement (skipped when explicitly German)
    if (language !== "de") {
      const articleRe = /\b(a|an|A|An)\s+([A-Za-z]+)\b/g;
      while ((m = articleRe.exec(text)) !== null) {
        const article = m[1];
        const nextWord = m[2];
        if (nextWord.length < 2) continue;
        const needsAn = startsWithVowelSound(nextWord);
        const isAn = article.toLowerCase() === "an";
        if (needsAn === isAn) continue;
        const isCap = article[0] === article[0].toUpperCase();
        const rep = needsAn ? (isCap ? "An" : "an") : isCap ? "A" : "a";
        hints.push({
          start: m.index,
          end: m.index + article.length,
          original: `${article} ${nextWord}`,
          suggestion: rep,
          kind: "grammar",
          reason: `Use '${rep}' before '${nextWord}'`,
        });
      }
    }

    return deduplicateNonOverlapping(hints);
  }

  function applyAllLocalFixes(text, hints) {
    const sorted = deduplicateNonOverlapping(hints).sort((a, b) => b.start - a.start);
    let out = text;
    for (const h of sorted) {
      out = out.slice(0, h.start) + h.suggestion + out.slice(h.end);
    }
    return out;
  }

  window.__lektorLocal = { checkLocalText, applyAllLocalFixes };
})();
