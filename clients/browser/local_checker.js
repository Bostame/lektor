/**
 * Lektor Local Checker (0 ms, offline, zero dependencies)
 * Parity port of LektorCore's StyleAndFormatChecker (ADR-001) for browsers.
 */
(() => {
  const SILENT_H = ["hour", "honest", "honor", "honour", "heir"];
  const HARD_U = ["uni", "use", "usu", "eur", "one", "once", "ubiq", "util", "uk"];
  const VOWEL_RE = /^[aeiou]/;

  // Hoisted module-level regexes & spelling maps (zero per-keystroke allocations).
  const REPEAT_RE = /\b([A-Za-zÄÖÜäöüß]+)\s+\1\b/gi;
  const MULTI_SPACE_RE = /(?<=\S)[ \u00A0]{2,}(?=[^\s,.;:!?])/g;
  const SPACE_BEFORE_PUNCT_RE = /[ \u00A0]+(?=[,.;:!?])/g;
  const MISSING_SPACE_RE = /([,;!?])([A-Za-zÄÖÜäöüß])|([.])([A-ZÄÖÜ][a-zäöüß])/g;
  const CAP_RE = /(?:^\s*|[A-Za-zÄÖÜäöüß]{2,}[.!?]\s+)([a-zäöü])/g;
  const ARTICLE_RE = /\b(a|an|A|An)\s+([A-Za-z]+)\b/g;
  const WORD_RE = /\b([A-Za-z]+)\b/g;
  const DE_WORD_RE = /\b([A-Za-zÄÖÜäöüß]+)\b/g;
  const SENTENCE_START_RE = /(?:^\s*|[A-Za-zÄÖÜäöüß]{2,}[.!?]\s+)$/;

  const DE_RULES = [
    { re: /\bz\.B\./gi, rep: "z. B.", kind: "format", reason: "Duden spacing: 'z. B.'" },
    { re: /\bd\.h\./gi, rep: "d. h.", kind: "format", reason: "Duden spacing: 'd. h.'" },
    { re: /\bu\.a\./gi, rep: "u. a.", kind: "format", reason: "Duden spacing: 'u. a.'" },
    { re: /\bein bischen\b/gi, rep: "ein bisschen", kind: "grammar", reason: "Rechtschreibung: 'ein bisschen'" },
    { re: /\bim vorraus\b/gi, rep: "im Voraus", kind: "grammar", reason: "Rechtschreibung: 'im Voraus'" },
  ];

  const EN_RULES = [
    { re: /\bcould of\b/gi, rep: "could have", reason: "Use 'could have'" },
    { re: /\bwould of\b/gi, rep: "would have", reason: "Use 'would have'" },
    { re: /\bshould of\b/gi, rep: "should have", reason: "Use 'should have'" },
    { re: /\balot\b/gi, rep: "a lot", reason: "Write 'a lot' as two words" },
    { re: /\bupto\b/gi, rep: "up to", reason: "Write 'up to' as two words" },
    { re: /\bdiscuss about\b/gi, rep: "discuss", reason: "Remove redundant 'about'" },
    { re: /\breturn back\b/gi, rep: "return", reason: "Remove redundant 'back'" },
    { re: /\bin order to\b/gi, rep: "to", reason: "Tighter phrasing: 'to'" },
  ];

  const EN_SPELLING = {
    dont: "don't", cant: "can't", wont: "won't", doesnt: "doesn't", didnt: "didn't",
    isnt: "isn't", arent: "aren't", wasnt: "wasn't", werent: "weren't",
    hasnt: "hasn't", havent: "haven't", shouldnt: "shouldn't", wouldnt: "wouldn't",
    couldnt: "couldn't", ive: "I've", theres: "there's", thats: "that's",
    whats: "what's", youre: "you're", theyre: "they're", weve: "we've",
    teh: "the", recieve: "receive", seperate: "separate", occured: "occurred",
    definately: "definitely", untill: "until", grammer: "grammar", becuase: "because",
    tommorow: "tomorrow", writting: "writing", thier: "their", freind: "friend",
    wierd: "weird", beleive: "believe", acheive: "achieve", adress: "address",
    occurence: "occurrence", begining: "beginning", enviroment: "environment",
    goverment: "government", independant: "independent", necesary: "necessary",
    recomend: "recommend", sucess: "success", wich: "which",
  };

  const DE_SPELLING = {
    vieleicht: "vielleicht",
    standart: "Standard",
    nähmlich: "nämlich",
    algemein: "allgemein",
    warscheinlich: "wahrscheinlich",
    maschiene: "Maschine",
  };

  function startsWithVowelSound(word) {
    const lower = word.toLowerCase();
    if (SILENT_H.some((p) => lower.startsWith(p))) return true;
    if (HARD_U.some((p) => lower.startsWith(p))) return false;
    return VOWEL_RE.test(lower);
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

  const MAX_LOCAL_CHECK_CHARS = 12000;

  function checkLocalText(text, language = "auto") {
    if (!text || text.trim().length < 2 || text.length > MAX_LOCAL_CHECK_CHARS) return [];
    const hints = [];

    // 1. Repeated words (EN + DE)
    REPEAT_RE.lastIndex = 0;
    let m;
    while ((m = REPEAT_RE.exec(text)) !== null) {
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
    MULTI_SPACE_RE.lastIndex = 0;
    while ((m = MULTI_SPACE_RE.exec(text)) !== null) {
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: m[0],
        suggestion: " ",
        kind: "format",
        reason: "Extra spaces",
      });
    }

    // 3. Space before punctuation (ASCII or non-breaking space)
    SPACE_BEFORE_PUNCT_RE.lastIndex = 0;
    while ((m = SPACE_BEFORE_PUNCT_RE.exec(text)) !== null) {
      hints.push({
        start: m.index,
        end: m.index + m[0].length,
        original: m[0],
        suggestion: "",
        kind: "format",
        reason: "Extra space before punctuation",
      });
    }

    // 4. Missing space after punctuation
    MISSING_SPACE_RE.lastIndex = 0;
    while ((m = MISSING_SPACE_RE.exec(text)) !== null) {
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

    // 5. Lowercase sentence starts (skip single-letter abbreviations like z.B., d.h., e.g.)
    CAP_RE.lastIndex = 0;
    while ((m = CAP_RE.exec(text)) !== null) {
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

    // 6. German Duden spacing & frequent traps (0 ms — only for German or Auto)
    if (language === "de" || language === "auto") {
      for (const rule of DE_RULES) {
        rule.re.lastIndex = 0;
        while ((m = rule.re.exec(text)) !== null) {
          hints.push({
            start: m.index,
            end: m.index + m[0].length,
            original: m[0],
            suggestion: rule.rep,
            kind: rule.kind,
            reason: rule.reason,
          });
        }
      }
    }

    // 7. English a/an article agreement + common grammar rules (only for English or Auto)
    if (language === "en" || language === "auto") {
      ARTICLE_RE.lastIndex = 0;
      while ((m = ARTICLE_RE.exec(text)) !== null) {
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

      for (const rule of EN_RULES) {
        rule.re.lastIndex = 0;
        while ((m = rule.re.exec(text)) !== null) {
          const orig = m[0];
          const rep =
            orig[0] === orig[0].toUpperCase()
              ? rule.rep[0].toUpperCase() + rule.rep.slice(1)
              : rule.rep;
          hints.push({
            start: m.index,
            end: m.index + orig.length,
            original: orig,
            suggestion: rep,
            kind: "grammar",
            reason: rule.reason,
          });
        }
      }

      // 8b. High-frequency English contractions & spelling typos (0 ms offline)
      WORD_RE.lastIndex = 0;
      while ((m = WORD_RE.exec(text)) !== null) {
        const orig = m[1];
        const fix = EN_SPELLING[orig.toLowerCase()];
        if (fix) {
          const isSentenceStart =
            m.index === 0 || SENTENCE_START_RE.test(text.slice(0, m.index));
          const rep =
            (orig[0] === orig[0].toUpperCase() || isSentenceStart) && fix[0] !== "I"
              ? fix[0].toUpperCase() + fix.slice(1)
              : fix;
          hints.push({
            start: m.index,
            end: m.index + orig.length,
            original: orig,
            suggestion: rep,
            kind: "spelling",
            reason: "Spelling",
          });
        }
      }
    }

    // 9. High-frequency German spelling typos (0 ms offline)
    if (language === "de" || language === "auto") {
      DE_WORD_RE.lastIndex = 0;
      while ((m = DE_WORD_RE.exec(text)) !== null) {
        const orig = m[1];
        const fix = DE_SPELLING[orig.toLowerCase()];
        if (fix) {
          const isSentenceStart =
            m.index === 0 || SENTENCE_START_RE.test(text.slice(0, m.index));
          const rep =
            orig[0] === orig[0].toUpperCase() || isSentenceStart
              ? fix[0].toUpperCase() + fix.slice(1)
              : fix;
          hints.push({
            start: m.index,
            end: m.index + orig.length,
            original: orig,
            suggestion: rep,
            kind: "spelling",
            reason: "Rechtschreibung",
          });
        }
      }
    }

    return deduplicateNonOverlapping(hints);
  }

  function mergeDeepHints(baseHints, deepHints) {
    if (!deepHints || deepHints.length === 0) return baseHints;
    const merged = [...baseHints];
    for (const candidate of deepHints) {
      if (typeof candidate.start !== "number" || typeof candidate.end !== "number") continue;
      if (candidate.end <= candidate.start) continue;
      const overlaps = baseHints.some(
        (b) => b.start < candidate.end && candidate.start < b.end
      );
      if (!overlaps) {
        merged.push(candidate);
      }
    }
    return deduplicateNonOverlapping(merged);
  }

  function applyAllLocalFixes(text, hints) {
    const sorted = deduplicateNonOverlapping(hints).sort((a, b) => b.start - a.start);
    let out = text;
    for (const h of sorted) {
      out = out.slice(0, h.start) + h.suggestion + out.slice(h.end);
    }
    return out;
  }

  const api = { checkLocalText, applyAllLocalFixes, mergeDeepHints };
  if (typeof window !== "undefined") {
    window.__lektorLocal = api;
  }
  if (typeof globalThis !== "undefined") {
    globalThis.__lektorLocal = api;
  }
  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
  }
})();
