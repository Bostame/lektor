    (() => {
      const STORAGE_KEY = "lektor_pwa_api_key";
      const PROVIDER_STORAGE_KEY = "lektor_pwa_provider";
      const GLOSSARY_STORAGE_KEY = "lektor_pwa_glossary";
      const REMEMBER_TONE_KEY = "lektor_pwa_remember_tone";
      const LAST_PREFS_KEY = "lektor_pwa_last_prefs";
      const LANG_PAIR_KEY = "lektor_pwa_lang_pair";
      const MAX_CHARS = 8000;
      const CONCRETE_LANGS = new Set(["en", "de", "fr", "es", "it", "nl", "pt", "pl", "sv", "tr", "bn"]);
      const VALID_LANGS = new Set(["auto", ...CONCRETE_LANGS]);
      const VALID_TONES = new Set(["auto", "formal", "informal"]);
      const VALID_STYLES = new Set(["rephrase", "improve_clarity", "concise", "professional", "casual", "academic"]);
      const STYLE_SHORT = {
        rephrase: "Rephrase",
        improve_clarity: "Clarity",
        concise: "Concise",
        professional: "Formal",
        casual: "Casual",
        academic: "Academic",
      };

      function parseGlossary(raw) {
        const seen = new Set();
        const out = [];
        for (const part of String(raw || "").split(",")) {
          const item = part.replace(/[\x00-\x1f\x7f<>]+/g, "").replace(/\s+/g, " ").trim().slice(0, 48);
          if (!item) continue;
          const k = item.toLowerCase();
          if (seen.has(k)) continue;
          seen.add(k);
          out.push(item);
          if (out.length >= 50) break;
        }
        return out;
      }
      const $ = (id) => document.getElementById(id);

      const SVG_NS = "http://www.w3.org/2000/svg";
      function makeSvg(cls, strokeWidth, shapes) {
        const svg = document.createElementNS(SVG_NS, "svg");
        svg.setAttribute("class", cls);
        svg.setAttribute("viewBox", "0 0 16 16");
        svg.setAttribute("fill", "none");
        svg.setAttribute("stroke", "currentColor");
        svg.setAttribute("stroke-width", strokeWidth);
        svg.setAttribute("stroke-linecap", "round");
        svg.setAttribute("stroke-linejoin", "round");
        svg.setAttribute("aria-hidden", "true");
        for (const [tag, attrs] of shapes) {
          const el = document.createElementNS(SVG_NS, tag);
          for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v);
          svg.appendChild(el);
        }
        return svg;
      }
      function makeSparklesIcon() {
        return makeSvg("ic-sm", "1.5", [["path", { d: "M8 2l1.4 3.6L13 7l-3.6 1.4L8 12l-1.4-3.6L3 7l3.6-1.4L8 2z" }]]);
      }
      function makeTranslateIcon() {
        return makeSvg("ic-sm", "1.6", [["path", { d: "M3 5.5h10M10.5 3L13 5.5 10.5 8M13 10.5H3M5.5 8L3 10.5 5.5 13" }]]);
      }
      function makeGearIcon() {
        return makeSvg("ic", "1.45", [
          ["circle", { cx: "8", cy: "8", r: "2.3" }],
          ["path", { d: "M13.2 8a5.2 5.2 0 0 0-.08-.9l1.38-1.08-1.3-2.25-1.66.66a5.1 5.1 0 0 0-1.56-.9L9.72 1.8h-2.6l-.26 1.73a5.1 5.1 0 0 0-1.56.9l-1.66-.66-1.3 2.25L3.72 7.1a5.2 5.2 0 0 0 0 1.8L2.34 9.98l1.3 2.25 1.66-.66c.47.38 1 .68 1.56.9l.26 1.73h2.6l.26-1.73c.56-.22 1.09-.52 1.56-.9l1.66.66 1.3-2.25-1.38-1.08c.05-.3.08-.6.08-.9z" }],
        ]);
      }
      function makeDoneIcon() {
        return makeSvg("ic", "1.6", [
          ["circle", { cx: "8", cy: "8", r: "6.2" }],
          ["path", { d: "M5.4 8.2l1.8 1.8 3.5-3.8" }],
        ]);
      }
      function replaceSelectOptions(selectEl, items) {
        if (!selectEl) return;
        const frag = document.createDocumentFragment();
        for (const item of items) {
          const opt = document.createElement("option");
          opt.value = item.value;
          opt.textContent = item.label;
          frag.appendChild(opt);
        }
        selectEl.replaceChildren(frag);
      }

      function loadLanguagePair() {
        try {
          const raw = JSON.parse(localStorage.getItem(LANG_PAIR_KEY) || "null");
          if (Array.isArray(raw) && raw.length === 2 && CONCRETE_LANGS.has(raw[0]) && CONCRETE_LANGS.has(raw[1]) && raw[0] !== raw[1]) {
            return [raw[0], raw[1]];
          }
        } catch {}
        return ["en", "de"];
      }

      const state = {
        pillar: "fix",
        rewriteStyle: "rephrase",
        language: "auto",
        languagePair: loadLanguagePair(),
        formality: "auto",
        rememberTone: localStorage.getItem(REMEMBER_TONE_KEY) !== "0",
        explain: false,
        viewMode: "diff",
        apiKey: localStorage.getItem(STORAGE_KEY) || "",
        connected: false,
        showSettings: true,
        userOpenedSettings: false,
        hints: [],
        providers: [],
        languagesMeta: {},
        serverTranslateProvider: "",
        lastResult: null,
        checkTimer: null,
        autoTimer: null,
      };

      function loadRememberedPrefs() {
        if (!state.rememberTone) return;
        try {
          const raw = localStorage.getItem(LAST_PREFS_KEY);
          if (!raw) return;
          const saved = JSON.parse(raw);
          if (saved && VALID_LANGS.has(saved.language)) state.language = saved.language;
          if (saved && VALID_TONES.has(saved.formality)) state.formality = saved.formality;
          if (saved && VALID_STYLES.has(saved.rewriteStyle)) state.rewriteStyle = saved.rewriteStyle;
        } catch {}
      }

      function saveRememberedPrefs() {
        if (!state.rememberTone) return;
        const isDefault = state.language === "auto" && state.formality === "auto" && state.rewriteStyle === "rephrase";
        if (isDefault) {
          localStorage.removeItem(LAST_PREFS_KEY);
        } else {
          localStorage.setItem(LAST_PREFS_KEY, JSON.stringify({
            language: state.language,
            formality: state.formality,
            rewriteStyle: state.rewriteStyle,
          }));
        }
        syncRememberToneSummary();
      }

      function syncRememberToneSummary() {
        const chk = $("rememberToneChk");
        const sub = $("rememberToneSub");
        const resetBtn = $("resetToneBtn");
        if (chk) chk.checked = state.rememberTone;
        const parts = [];
        if (state.language !== "auto") parts.push(state.language.toUpperCase());
        if (state.rewriteStyle !== "rephrase") parts.push(STYLE_SHORT[state.rewriteStyle] || state.rewriteStyle);
        if (state.formality === "formal") parts.push("Formal");
        else if (state.formality === "informal") parts.push("Casual");
        const hasSaved = state.rememberTone && parts.length > 0;
        if (sub) {
          sub.textContent = hasSaved
            ? `Saved: ${parts.join(" · ")}`
            : "Recalls your language & rewrite style on reload";
        }
        if (resetBtn) resetBtn.classList.toggle("hidden", !hasSaved);
      }

      function pwaCtaLabel(mode) {
        const keyMap = {
          fix_grammar: ["cta.fix", "AI Fix"],
          rephrase: ["cta.rephrase", "AI Rephrase"],
          improve_clarity: ["cta.clarity", "AI Clarity"],
          concise: ["cta.concise", "AI Concise"],
          professional: ["cta.formal", "AI Formal"],
          casual: ["cta.casual", "AI Casual"],
          academic: ["cta.academic", "AI Academic"],
          translate: ["tab.translate", "Translate"],
        };
        const pair = keyMap[mode];
        return pair ? pwaT(pair[0], pair[1]) : pwaT("cta.rephrase", "AI Rephrase");
      }

      function activeMode() {
        if (state.pillar === "fix") return "fix_grammar";
        if (state.pillar === "translate") return "translate";
        return state.rewriteStyle;
      }

      function effectiveFormality() {
        const mode = activeMode();
        if (mode === "professional") return "formal";
        if (mode === "casual") return "informal";
        if (mode === "translate") return state.formality;
        return "auto";
      }

      function headers() {
        const h = { "Content-Type": "application/json" };
        if (state.apiKey) h["Authorization"] = `Bearer ${state.apiKey}`;
        return h;
      }

      function displayToken(s) {
        if (!s) return "";
        if (!s.trim()) {
          if (s.includes("\n")) return "↵";
          if (s.includes("\t")) return "↹";
          return s.length >= 2 ? "␣␣" : "␣";
        }
        return s;
      }

      function syncUI() {
        document.querySelectorAll(".pillar").forEach((b) => {
          b.classList.toggle("active", b.dataset.pillar === state.pillar);
        });
        $("rewriteGroup").classList.toggle("hidden", state.pillar !== "rewrite");
        $("instructionClearBtn").classList.toggle("hidden", !$("instructionInput").value.trim());
        $("toneWrap").classList.toggle("hidden", state.pillar !== "translate");
        document.querySelectorAll(".subpill").forEach((b) =>
          b.classList.toggle("active", b.dataset.style === state.rewriteStyle)
        );
        const p1 = state.languagePair[0] || "en";
        const p2 = state.languagePair[1] || "de";
        if ($("langPrimaryBtn")) {
          $("langPrimaryBtn").dataset.lang = p1;
          $("langPrimaryBtn").textContent = p1.toUpperCase();
        }
        if ($("langSecondaryBtn")) {
          $("langSecondaryBtn").dataset.lang = p2;
          $("langSecondaryBtn").textContent = p2.toUpperCase();
        }
        if ($("primaryLangSelect")) $("primaryLangSelect").value = p1;
        if ($("secondaryLangSelect")) $("secondaryLangSelect").value = p2;
        if (state.language !== "auto" && state.language !== p1 && state.language !== p2) {
          state.language = "auto";
        }
        document.querySelectorAll("[data-lang]").forEach((b) =>
          b.classList.toggle("active", b.dataset.lang === state.language)
        );
        document.querySelectorAll("[data-tone]").forEach((b) =>
          b.classList.toggle("active", b.dataset.tone === state.formality)
        );
        $("whyBtn").classList.toggle("active", state.explain);
        $("whyLabel").classList.toggle("hidden", !state.explain);
        syncQuickProviderOptions();

        const mode = activeMode();
        const runBtn = $("runBtn");
        runBtn.className = state.lastResult ? "btn" : "btn primary";
        runBtn.replaceChildren(
          mode === "translate" ? makeTranslateIcon() : makeSparklesIcon(),
          document.createTextNode(` ${pwaCtaLabel(mode)}`)
        );

        const text = $("inputText").value;
        const words = text.trim() ? text.trim().split(/\s+/).length : 0;
        const chars = text.length;
        const cEl = $("counter");
        cEl.textContent = `${words}w · ${chars}c`;
        cEl.className = "counter" + (chars > MAX_CHARS ? " over" : chars > 6500 ? " warn" : "");
        const disabled = !text.trim() || chars > MAX_CHARS;
        runBtn.disabled = disabled;
        $("instructionRunBtn").disabled = disabled;
      }

      function showError(msg) {
        if (!msg) {
          $("errorBanner").classList.add("hidden");
          return;
        }
        $("errorText").textContent = msg;
        $("errorBanner").classList.remove("hidden");
      }

      function showSettingsError(msg) {
        if (!msg) {
          $("settingsError").classList.add("hidden");
          return;
        }
        $("settingsErrorText").textContent = msg;
        $("settingsError").classList.remove("hidden");
      }

      function pwaT(key, fallback) {
        const pref = $("uiLangSelect")?.value || localStorage.getItem("lektor_pwa_ui_lang") || "auto";
        const loc = typeof resolvePwaLocale === "function" ? resolvePwaLocale(pref) : "en";
        const dict = (typeof PWA_I18N !== "undefined" && (PWA_I18N[loc] || PWA_I18N.en)) || {};
        return dict[key] || fallback || key;
      }

      function cancelInFlightAI() {
        if (state.autoTimer) {
          clearTimeout(state.autoTimer);
          state.autoTimer = null;
        }
        if (state.abortController) {
          try { state.abortController.abort(); } catch {}
          state.abortController = null;
        }
        state.streaming = false;
        ["copyBtn", "shareBtn", "useAsInputBtn", "diffTab", "cleanTab", "instructionRunBtn"].forEach((id) => {
          const el = $(id);
          if (el) el.disabled = false;
        });
        const bar = $("loadingBar");
        if (bar) bar.classList.add("hidden");
        if (!state.lastResult) {
          $("resultCard")?.classList.add("hidden");
        }
        syncUI();
      }

      function syncSettingsView() {
        const locked = !state.connected;
        const showingSettings = locked || state.showSettings;
        $("settingsPanel").classList.toggle("hidden", !showingSettings);
        $("mainView").classList.toggle("hidden", showingSettings);
        $("resultCard").classList.toggle("hidden", showingSettings || !state.lastResult);

        const btn = $("settingsBtn");
        btn.classList.toggle("hidden", locked);
        btn.replaceChildren(showingSettings ? makeDoneIcon() : makeGearIcon());
        btn.title = showingSettings ? pwaT("btn.done", "Done") : pwaT("settings.title", "Settings");

        const pill = $("connStatusPill");
        pill.classList.toggle("connected", state.connected);
        $("connStatusText").textContent = state.connected
          ? pwaT("status.connected", "Connected")
          : pwaT("status.notConnected", "Not connected");
        $("disconnectBtn").classList.toggle("hidden", !state.connected && !state.apiKey);
        $("providerSection").classList.toggle("hidden", !state.connected);
        const topWrap = $("topbarProviderWrap");
        if (topWrap) {
          topWrap.classList.toggle("hidden", showingSettings || !state.connected || !$("quickProviderSelect")?.options?.length);
        }
        syncSaveKeyButton();
      }

      function syncSaveKeyButton() {
        const keyDirty = $("apiKeyInput").value.trim() !== state.apiKey;
        const showSave = !state.connected || keyDirty;
        $("saveKeyBtn").classList.toggle("hidden", !showSave);
        $("saveKeyBtn").textContent =
          state.connected && keyDirty
            ? pwaT("btn.updateConnect", "Update & Connect")
            : pwaT("btn.saveConnect", "Save & Connect");
      }

      function setSettingsOpen(open, errorMsg = "", userInitiated = false) {
        if (!open && !state.connected) {
          state.showSettings = true;
          syncSettingsView();
          return;
        }
        state.showSettings = open;
        state.userOpenedSettings = Boolean(open && userInitiated);
        if (open) {
          $("apiKeyInput").value = state.apiKey;
          showSettingsError(errorMsg);
        } else {
          showSettingsError("");
        }
        syncSettingsView();
      }

      function formatGatewayOptionLabel(p) {
        const key = String(p?.id || "").trim().toLowerCase();
        if (key === "deepl") return "DeepL API";
        const label =
          key === "homelab" || key === "self-hosted" || key === "self_hosted" || key.startsWith("self-hosted:")
            ? "Self-Hosted"
            : (p?.label || p?.id || "Server");
        const sm = String(p?.model || "").trim().split("/").pop().replace(/(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$/gi, "").trim();
        return sm ? `${label} (${sm})` : label;
      }

      function syncQuickProviderOptions() {
        const quickSel = $("quickProviderSelect");
        const sel = $("providerSelect");
        if (!quickSel || !state.providers.length) return;
        const visible = state.providers.filter((p) => {
          const isTranslateOnly = Boolean(p?.translate_only) || String(p?.id || "").toLowerCase() === "deepl";
          return !isTranslateOnly || state.pillar === "translate";
        });
        const firstDefault = visible.find((p) => p.is_default) || visible[0];
        const autoLabel = firstDefault ? formatGatewayOptionLabel(firstDefault) : "Server";
        const currentVal = sel ? sel.value : (localStorage.getItem(PROVIDER_STORAGE_KEY) || "");
        const quickOpts = [
          { value: "", label: visible.length > 1 ? `Auto · ${autoLabel}` : autoLabel },
          ...(visible.length > 1
            ? visible.map((p) => ({ value: String(p.id || ""), label: formatGatewayOptionLabel(p) }))
            : []),
        ];
        replaceSelectOptions(quickSel, quickOpts);
        if ([...quickSel.options].some((o) => o.value === currentVal)) {
          quickSel.value = currentVal;
        } else {
          quickSel.value = "";
        }
      }

      async function loadProviders({ openSettingsOnAuthError = true } = {}) {
        try {
          const resp = await fetch("/v1/providers", { headers: headers() });
          if (resp.status === 401) {
            state.connected = false;
            if (openSettingsOnAuthError) {
              setSettingsOpen(
                true,
                state.apiKey
                  ? "Gateway rejected this API key. Check LEKTOR_API_KEY and try again."
                  : "Enter your Gateway Bearer API key to connect."
              );
            } else {
              syncSettingsView();
            }
            return { ok: false, status: 401 };
          }
          if (!resp.ok) {
            state.connected = false;
            syncSettingsView();
            return { ok: false, status: resp.status };
          }
          const items = await resp.json();
          state.providers = Array.isArray(items) ? items : [];
          const sel = $("providerSelect");
          const savedProv = localStorage.getItem(PROVIDER_STORAGE_KEY) || sel.value || "";
          replaceSelectOptions(sel, [
            { value: "", label: "Auto (Server Default)" },
            ...state.providers.map((p) => ({ value: String(p.id || ""), label: formatGatewayOptionLabel(p) })),
          ]);
          if ([...sel.options].some((o) => o.value === savedProv)) sel.value = savedProv;
          syncQuickProviderOptions();
          state.connected = true;
          if (state.showSettings && !state.userOpenedSettings) {
            state.showSettings = false;
          }
          loadLanguages();
          loadServerRouting();
          syncSettingsView();
          return { ok: true, status: 200 };
        } catch {
          state.connected = false;
          syncSettingsView();
          return { ok: false, status: 0 };
        }
      }

      function renderHints(engine, hints) {
        state.hints = hints.filter((h) => h.is_auto_fixable && h.utf16_length > 0);
        if (!state.hints.length || state.pillar !== "fix" || state.lastResult) {
          $("hintsBox").classList.add("hidden");
          return;
        }
        const engName = engine === "languagetool" ? "LanguageTool" : "Harper";
        $("hintsTitle").textContent = `${pwaT("hints.prefix", "Instant Hints")} (Local + ${engName})`;
        $("fixAllBtn").textContent = `${pwaT("btn.fixAll", "Fix All")} (${state.hints.length})`;
        const frag = document.createDocumentFragment();
        state.hints.forEach((h, i) => {
          const cls = h.kind === "spelling" ? "spelling" : (h.kind === "formatting" || h.rule === "Spaces") ? "format" : "";
          const btn = document.createElement("button");
          btn.className = "hint-pill";
          btn.type = "button";
          btn.title = String(h.message || "");
          const del = document.createElement("span");
          del.className = cls ? `del ${cls}` : "del";
          del.textContent = displayToken(h.original);
          const arrow = document.createElement("span");
          arrow.textContent = "→";
          const add = document.createElement("span");
          add.className = "add";
          add.textContent = displayToken(h.suggestion) || "✕";
          btn.append(del, arrow, add);
          btn.addEventListener("click", () => applySingleHint(i));
          frag.appendChild(btn);
        });
        $("hintsRow").replaceChildren(frag);
        $("hintsBox").classList.remove("hidden");
      }

      function applySingleHint(idx) {
        const h = state.hints[idx];
        if (!h) return;
        const val = $("inputText").value;
        $("inputText").value = val.slice(0, h.utf16_offset) + h.suggestion + val.slice(h.utf16_offset + h.utf16_length);
        onInputChanged();
      }

      function applyAllHints() {
        let val = $("inputText").value;
        const sorted = [...state.hints].sort((a, b) => b.utf16_offset - a.utf16_offset);
        for (const h of sorted) {
          val = val.slice(0, h.utf16_offset) + h.suggestion + val.slice(h.utf16_offset + h.utf16_length);
        }
        $("inputText").value = val;
        onInputChanged();
      }

      function scheduleCheck() {
        clearTimeout(state.checkTimer);
        const text = $("inputText").value;
        if (state.pillar !== "fix" || text.trim().length < 6 || text.length > MAX_CHARS) {
          state.hints = [];
          $("hintsBox").classList.add("hidden");
          return;
        }
        state.checkTimer = setTimeout(async () => {
          try {
            const terms = parseGlossary(localStorage.getItem(GLOSSARY_STORAGE_KEY) || "");
            const checkBody = { text, language: state.language };
            if (terms.length) checkBody.protected_terms = terms;
            const resp = await fetch("/v1/check", {
              method: "POST",
              headers: headers(),
              body: JSON.stringify(checkBody),
            });
            if (!resp.ok) return;
            const data = await resp.json();
            if (state.pillar === "fix" && $("inputText").value === text && data.engine !== "none") {
              renderHints(data.engine, data.hints || []);
            } else {
              $("hintsBox").classList.add("hidden");
            }
          } catch {}
        }, 280);
      }

      function scheduleAutoRunOnControlChange() {
        clearTimeout(state.autoTimer);
        if (state.pillar === "fix") {
          cancelInFlightAI();
          if (state.lastResult && state.lastResult.mode !== "fix_grammar") {
            state.lastResult = null;
            renderResult();
          }
          scheduleCheck();
          return;
        }
        scheduleCheck(); // Clears & hides Fix hints immediately on Rewrite / Translate
        const text = $("inputText").value;
        if (!text.trim() || text.length > MAX_CHARS) return;
        state.autoTimer = setTimeout(runAI, 140);
      }

      function renderResult() {
        const res = state.lastResult;
        if (!res || state.showSettings) {
          $("resultCard").classList.add("hidden");
          if (!res && state.pillar === "fix" && state.hints.length) {
            $("hintsBox").classList.remove("hidden");
          }
          return;
        }
        $("hintsBox").classList.add("hidden");
        $("resultCard").classList.remove("hidden");
        $("resultTitle").textContent =
          res.mode === "translate"
            ? `${pwaT("result.translation", "Translation")} (${(state.languagePair[0] || "en").toUpperCase()} ⇄ ${(state.languagePair[1] || "de").toUpperCase()})`
            : (res.changed
                ? pwaT("result.suggestedChanges", "Suggested Changes")
                : pwaT("result.noChanges", "Looks great — no changes needed"));
        $("copyBtn").className = "btn primary";
        $("diffTab").classList.toggle("active", state.viewMode === "diff");
        $("cleanTab").classList.toggle("active", state.viewMode === "clean");
        const meta = $("metaPill");
        const isFb = Boolean(res.fallback_from);
        const shortModel = (m) => {
          const base = String(m || "").trim().split("/").pop() || "";
          return base
            .replace(/(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$/gi, "")
            .trim();
        };
        const provKey = String(res.provider || "").trim().toLowerCase();
        const sm = shortModel(res.model);
        const prettyNames = {
          deepl: "DeepL API",
          gemini: "Gemini",
          claude: "Claude",
          openai: "OpenAI",
          mistral: "Mistral",
          custom: "Custom",
        };
        const provLabel =
          provKey === "deepl"
            ? "DeepL API"
            : provKey === "self-hosted" || provKey === "self_hosted" || provKey === "homelab" || provKey.startsWith("self-hosted:")
              ? (sm ? `Self-Hosted (${sm})` : "Self-Hosted")
              : prettyNames[provKey]
                ? (sm ? `${prettyNames[provKey]} (${sm})` : prettyNames[provKey])
                : (sm ? `${res.provider} (${sm})` : res.provider);
        const latText = res.latency_ms >= 1000
          ? `${(res.latency_ms / 1000).toFixed(1)} s`
          : `${res.latency_ms} ms`;
        meta.textContent = `${provLabel}${isFb ? " (fb)" : ""} · ${latText}`;
        meta.title = `${provLabel}${isFb ? " (fallback)" : ""} · ${res.latency_ms} ms`;
        meta.className = "meta-pill" + (isFb ? " fallback" : "");

        if (state.viewMode === "clean" || !res.changed) {
          $("outputBox").textContent = res.rewritten_text;
        } else {
          const frag = document.createDocumentFragment();
          for (const d of res.diffs || []) {
            const txt = String(d.text ?? "");
            if (d.op === "delete" || d.op === "insert") {
              const span = document.createElement("span");
              span.className = d.op === "delete" ? "diff-del" : "diff-ins";
              span.textContent = txt;
              frag.appendChild(span);
            } else {
              frag.appendChild(document.createTextNode(txt));
            }
          }
          $("outputBox").replaceChildren(frag);
        }

        if (res.explanations && res.explanations.length) {
          const frag = document.createDocumentFragment();
          for (const e of res.explanations) {
            const li = document.createElement("li");
            li.textContent = String(e ?? "");
            frag.appendChild(li);
          }
          $("whyList").replaceChildren(frag);
          $("whyBox").classList.remove("hidden");
        } else {
          $("whyBox").classList.add("hidden");
        }
      }

      async function runAI() {
        const text = $("inputText").value;
        if (!text.trim() || text.length > MAX_CHARS) return;
        showError("");
        $("loadingBar").classList.remove("hidden");
        $("runBtn").disabled = true;

        let controller = null;
        try {
          const payload = {
            text,
            mode: activeMode(),
            language: state.language,
            language_pair: state.languagePair,
            formality: effectiveFormality(),
            explain: state.explain,
            preserve_formatting: true,
          };
          const quickSel = $("quickProviderSelect");
          const prov =
            state.sessionProvider !== undefined && state.sessionProvider !== null
              ? state.sessionProvider
              : ((quickSel && quickSel.value) || $("providerSelect").value);
          if (prov && !(prov === "deepl" && state.pillar !== "translate")) payload.provider = prov;
          if (state.pillar === "rewrite") {
            const inst = $("instructionInput").value.trim();
            if (inst) payload.instruction = inst.slice(0, 240);
          }
          const terms = parseGlossary(localStorage.getItem(GLOSSARY_STORAGE_KEY) || "");
          if (terms.length) payload.protected_terms = terms;

          if (state.abortController) {
            try { state.abortController.abort(); } catch {}
          }
          controller = typeof AbortController !== "undefined" ? new AbortController() : null;
          state.abortController = controller;

          const resp = await fetch("/v1/rewrite/stream", {
            method: "POST",
            headers: headers(),
            body: JSON.stringify(payload),
            signal: controller ? controller.signal : undefined,
          });
          if (resp.status === 401) {
            state.connected = false;
            setSettingsOpen(true, "Gateway rejected your API key. Enter LEKTOR_API_KEY and tap Save & Connect.");
            return;
          }
          if (resp.status === 413) {
            throw new Error("Text is over the 8,000-character AI limit. Shorten the selection and retry.");
          }
          if (resp.status === 429) {
            throw new Error("Rate limit reached. Wait a moment or switch provider.");
          }
          if (!resp.ok) {
            const err = await resp.json().catch(() => ({}));
            throw new Error(
              resp.status >= 500
                ? "AI engine is temporarily unavailable. Check your local model or API key, or switch provider."
                : (err.detail || `Gateway returned an error (HTTP ${resp.status}).`)
            );
          }

          let finalPayload = null;
          let streamed = "";
          if (resp.body && typeof resp.body.getReader === "function") {
            const reader = resp.body.getReader();
            const decoder = new TextDecoder("utf-8");
            let buf = "";
            let evType = "";
            state.streaming = true;
            state.lastResult = null;
            ["copyBtn", "shareBtn", "useAsInputBtn", "diffTab", "cleanTab", "instructionRunBtn"].forEach((id) => {
              const el = $(id);
              if (el) el.disabled = true;
            });
            const card = $("resultCard");
            const outEl = $("outputBox");
            const metaEl = $("metaPill");
            if (card && !state.showSettings) card.classList.remove("hidden");
            const whyEl = $("whyBox");
            if (whyEl) whyEl.classList.add("hidden");
            if (metaEl) metaEl.textContent = pwaT("status.streaming", "● Streaming…");
            if (outEl) outEl.textContent = "…";
            let streamRaf = 0;
            const flushStreamPreview = () => {
              streamRaf = 0;
              if (!outEl) return;
              const visible = streamed.split("---EXPLAIN---")[0].trimEnd();
              outEl.textContent = visible || "…";
            };

            try {
              while (true) {
                const { value, done } = await reader.read();
                if (done) break;
                buf += decoder.decode(value, { stream: true });
                let nl;
                while ((nl = buf.indexOf("\n")) !== -1) {
                  const line = buf.slice(0, nl).replace(/\r$/, "").trim();
                  buf = buf.slice(nl + 1);
                  if (!line) {
                    evType = "";
                    continue;
                  }
                  if (line.startsWith("event:")) {
                    evType = line.slice(6).trim();
                    continue;
                  }
                  if (!line.startsWith("data:")) continue;
                  const raw = line.slice(5).trim();
                  if (!raw) continue;
                  let parsed = null;
                  try { parsed = JSON.parse(raw); } catch { continue; }
                  if (evType === "done") {
                    finalPayload = parsed;
                  } else if (evType === "error") {
                    throw new Error(parsed.detail || "Gateway streaming error.");
                  } else if (parsed && typeof parsed.delta === "string") {
                    const isFirst = !streamed;
                    streamed += parsed.delta;
                    if (isFirst) {
                      flushStreamPreview();
                    } else if (!streamRaf) {
                      streamRaf = window.requestAnimationFrame(flushStreamPreview);
                    }
                  }
                }
              }
            } finally {
              if (streamRaf) window.cancelAnimationFrame(streamRaf);
              await reader.cancel().catch(() => {});
            }
          }

          if (controller && state.abortController !== controller) return;

          if (!finalPayload && !streamed) {
            const fallback = await fetch("/v1/rewrite", {
              method: "POST",
              headers: headers(),
              body: JSON.stringify(payload),
              signal: controller ? controller.signal : undefined,
            });
            if (fallback.status === 401) {
              state.connected = false;
              setSettingsOpen(true, "Gateway rejected your API key. Enter LEKTOR_API_KEY and tap Save & Connect.");
              return;
            }
            if (!fallback.ok) throw new Error(`Gateway returned HTTP ${fallback.status}.`);
            finalPayload = await fallback.json();
          } else if (!finalPayload && streamed) {
            throw new Error("Stream ended before completion. Please try again.");
          }
          if (controller && state.abortController !== controller) return;
          if ($("inputText").value !== text) return;
          state.lastResult = finalPayload;
          state.viewMode = activeMode() === "translate" ? "clean" : "diff";
          renderResult();
        } catch (err) {
          if (err && err.name === "AbortError") return;
          renderResult();
          showError(err.message || "Could not reach Lektor Gateway.");
        } finally {
          if (!controller || state.abortController === controller) {
            state.abortController = null;
            state.streaming = false;
            ["copyBtn", "shareBtn", "useAsInputBtn", "diffTab", "cleanTab", "instructionRunBtn"].forEach((id) => {
              const el = $(id);
              if (el) el.disabled = false;
            });
            $("loadingBar").classList.add("hidden");
            syncUI();
          }
        }
      }

      function onInputChanged() {
        if (state.streaming || state.abortController) {
          cancelInFlightAI();
        }
        if (!$("inputText").value.trim()) {
          state.lastResult = null;
          renderResult();
        }
        syncUI();
        scheduleCheck();
      }

      document.querySelectorAll(".pillar").forEach((b) =>
        b.addEventListener("click", () => {
          state.pillar = b.dataset.pillar;
          syncUI();
          scheduleAutoRunOnControlChange();
        })
      );
      document.querySelectorAll(".subpill").forEach((b) =>
        b.addEventListener("click", () => {
          state.rewriteStyle = b.dataset.style;
          saveRememberedPrefs();
          syncUI();
          scheduleAutoRunOnControlChange();
        })
      );
      $("whyBtn").addEventListener("click", () => {
        state.explain = !state.explain;
        syncUI();
        if (!state.explain && $("whyBox")) {
          $("whyBox").classList.add("hidden");
        }
        if (
          state.explain &&
          state.lastResult &&
          (!state.lastResult.explanations || !state.lastResult.explanations.length) &&
          $("inputText").value.trim()
        ) {
          runAI();
        }
      });
      function persistGlossaryInput() {
        const terms = parseGlossary($("glossaryInput").value);
        $("glossaryInput").value = terms.join(", ");
        if (terms.length) {
          localStorage.setItem(GLOSSARY_STORAGE_KEY, terms.join(", "));
        } else {
          localStorage.removeItem(GLOSSARY_STORAGE_KEY);
        }
      }

      $("settingsBtn").addEventListener("click", async () => {
        if (!state.connected) {
          setSettingsOpen(true, "Enter your Gateway Bearer API key to connect.");
          return;
        }
        if (!state.showSettings) {
          setSettingsOpen(true, "", true);
          return;
        }
        persistGlossaryInput();
        const nextKey = $("apiKeyInput").value.trim();
        const keyChanged = nextKey !== state.apiKey;
        if (keyChanged || (!state.connected && nextKey)) {
          await saveAndConnect();
          return;
        }
        scheduleCheck();
        setSettingsOpen(false);
      });
      $("openKeyFromErr").addEventListener("click", () => setSettingsOpen(true));

      async function saveAndConnect() {
        const btn = $("saveKeyBtn");
        const prevText = btn.textContent;
        btn.disabled = true;
        btn.textContent = "Connecting…";
        showSettingsError("");
        persistGlossaryInput();

        const nextKey = $("apiKeyInput").value.trim();
        state.apiKey = nextKey;
        const result = await loadProviders({ openSettingsOnAuthError: false });

        btn.disabled = false;
        btn.textContent = prevText;
        syncSaveKeyButton();

        if (result.ok) {
          if (nextKey) {
            localStorage.setItem(STORAGE_KEY, nextKey);
          } else {
            localStorage.removeItem(STORAGE_KEY);
          }
          showError("");
          btn.classList.add("btn-flash-ok");
          btn.textContent = "✓ Connected";
          setTimeout(() => {
            btn.classList.remove("btn-flash-ok");
            setSettingsOpen(false);
            scheduleCheck();
          }, 420);
        } else {
          btn.classList.add("btn-flash-err");
          btn.textContent = "✕ Failed";
          setTimeout(() => {
            btn.classList.remove("btn-flash-err");
            syncSaveKeyButton();
          }, 1250);
          if (result.status === 401) {
            showSettingsError("Gateway rejected this API key. Check LEKTOR_API_KEY and try again.");
          } else {
            showSettingsError("Could not reach Lektor Gateway. Check that it is running and try again.");
          }
        }
      }

      $("saveKeyBtn").addEventListener("click", saveAndConnect);
      $("apiKeyInput").addEventListener("input", syncSaveKeyButton);
      $("apiKeyInput").addEventListener("keydown", (e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          saveAndConnect();
        }
      });
      $("providerSelect").addEventListener("change", () => {
        const val = $("providerSelect").value;
        state.sessionProvider = null;
        const quick = $("quickProviderSelect");
        if (quick && quick.value !== val) quick.value = val;
        if (val) {
          localStorage.setItem(PROVIDER_STORAGE_KEY, val);
        } else {
          localStorage.removeItem(PROVIDER_STORAGE_KEY);
        }
        syncLangCapabilityHint();
      });
      $("quickProviderSelect").addEventListener("change", () => {
        // Session-only override: never mutate saved default provider in Settings/localStorage
        const val = $("quickProviderSelect").value;
        state.sessionProvider = val;
        if ($("inputText").value.trim() && (state.lastResult || state.pillar !== "fix")) {
          runAI();
        }
      });
      function updateLanguagePair(nextPrimary, nextSecondary) {
        const p1 = CONCRETE_LANGS.has(nextPrimary) ? nextPrimary : "en";
        const p2 = (CONCRETE_LANGS.has(nextSecondary) && nextSecondary !== p1)
          ? nextSecondary
          : (p1 === "de" ? "en" : "de");
        state.languagePair = [p1, p2];
        try { localStorage.setItem(LANG_PAIR_KEY, JSON.stringify(state.languagePair)); } catch {}
        syncUI();
        syncLangCapabilityHint();
      }
      if ($("primaryLangSelect")) {
        $("primaryLangSelect").addEventListener("change", () => {
          const next = $("primaryLangSelect").value;
          const other = next === state.languagePair[1] ? state.languagePair[0] : state.languagePair[1];
          updateLanguagePair(next, other);
        });
      }
      if ($("secondaryLangSelect")) {
        $("secondaryLangSelect").addEventListener("change", () => {
          const next = $("secondaryLangSelect").value;
          const other = next === state.languagePair[0] ? state.languagePair[1] : state.languagePair[0];
          updateLanguagePair(other, next);
        });
      }
      if ($("swapLangPairBtn")) {
        $("swapLangPairBtn").addEventListener("click", () => {
          updateLanguagePair(state.languagePair[1], state.languagePair[0]);
        });
      }
      $("glossaryInput").addEventListener("change", () => {
        persistGlossaryInput();
        scheduleCheck();
      });
      $("rememberToneChk").addEventListener("change", () => {
        state.rememberTone = $("rememberToneChk").checked;
        localStorage.setItem(REMEMBER_TONE_KEY, state.rememberTone ? "1" : "0");
        if (state.rememberTone) {
          saveRememberedPrefs();
        } else {
          localStorage.removeItem(LAST_PREFS_KEY);
          syncRememberToneSummary();
        }
      });
      $("resetToneBtn").addEventListener("click", () => {
        state.language = "auto";
        state.formality = "auto";
        state.rewriteStyle = "rephrase";
        localStorage.removeItem(LAST_PREFS_KEY);
        syncRememberToneSummary();
        syncUI();
        scheduleCheck();
      });
      $("instructionInput").addEventListener("input", syncUI);
      $("instructionInput").addEventListener("keydown", (e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          runAI();
        }
      });
      $("instructionClearBtn").addEventListener("click", () => {
        $("instructionInput").value = "";
        syncUI();
      });
      $("instructionRunBtn").addEventListener("click", runAI);
      $("disconnectBtn").addEventListener("click", () => {
        cancelInFlightAI();
        state.apiKey = "";
        state.connected = false;
        state.lastResult = null;
        localStorage.removeItem(STORAGE_KEY);
        localStorage.removeItem(PROVIDER_STORAGE_KEY);
        $("apiKeyInput").value = "";
        replaceSelectOptions($("providerSelect"), [{ value: "", label: "Auto (Gateway Default)" }]);
        replaceSelectOptions($("quickProviderSelect"), [{ value: "", label: "Auto" }]);
        showError("");
        showSettingsError("");
        syncSettingsView();
      });
      $("inputText").addEventListener("input", onInputChanged);
      document.querySelectorAll("[data-lang]").forEach((b) =>
        b.addEventListener("click", () => {
          state.language = b.dataset.lang;
          saveRememberedPrefs();
          syncUI();
          scheduleCheck();
          scheduleAutoRunOnControlChange();
        })
      );
      document.querySelectorAll("[data-tone]").forEach((b) =>
        b.addEventListener("click", () => {
          state.formality = b.dataset.tone;
          saveRememberedPrefs();
          syncUI();
          scheduleAutoRunOnControlChange();
        })
      );
      $("runBtn").addEventListener("click", runAI);
      $("fixAllBtn").addEventListener("click", applyAllHints);
      $("pasteBtn").addEventListener("click", async () => {
        try {
          const clip = await navigator.clipboard.readText();
          if (clip) { $("inputText").value = clip; onInputChanged(); }
        } catch { showError("Clipboard paste blocked by browser — tap inside the box and Paste."); }
      });
      $("clearBtn").addEventListener("click", () => {
        cancelInFlightAI();
        $("inputText").value = "";
        state.lastResult = null;
        renderResult();
        showError("");
        onInputChanged();
      });
      $("diffTab").addEventListener("click", () => { state.viewMode = "diff"; renderResult(); });
      $("cleanTab").addEventListener("click", () => { state.viewMode = "clean"; renderResult(); });
      $("dismissResultBtn").addEventListener("click", () => {
        cancelInFlightAI();
        state.lastResult = null;
        renderResult();
        onInputChanged();
      });
      $("copyBtn").addEventListener("click", async () => {
        if (!state.lastResult) return;
        try {
          await navigator.clipboard.writeText(state.lastResult.rewritten_text);
          if (state.copyTimer) clearTimeout(state.copyTimer);
          $("copyBtn").textContent = pwaT("btn.copied", "Copied");
          state.copyTimer = setTimeout(() => {
            $("copyBtn").textContent = pwaT("btn.copyResult", "Copy Result");
            state.copyTimer = null;
          }, 1200);
        } catch {
          showError("Clipboard copy blocked by browser — select the result text and copy manually.");
        }
      });
      if (typeof navigator.share === "function" && $("shareBtn")) {
        $("shareBtn").classList.remove("hidden");
        $("shareBtn").addEventListener("click", async () => {
          if (!state.lastResult) return;
          try {
            await navigator.share({ text: state.lastResult.rewritten_text });
          } catch {}
        });
      }
      function syncLangCapabilityHint() {
        const el = $("langCapabilityHint");
        if (!el) return;
        const activeProv = ($("providerSelect")?.value || state.serverTranslateProvider || "").toLowerCase();
        const unsupported = state.languagePair
          .map((c) => state.languagesMeta[c])
          .find((m) => m && m.supports_deepl === false);
        if (activeProv === "deepl" && unsupported) {
          el.textContent = `DeepL API doesn't support ${unsupported.name} yet — Translate will use your AI engine.`;
          el.classList.remove("hidden");
        } else {
          el.classList.add("hidden");
          el.textContent = "";
        }
      }
      async function loadLanguages() {
        try {
          const resp = await fetch("/v1/languages", { headers: headers() });
          if (!resp.ok) return;
          const langs = await resp.json();
          if (!Array.isArray(langs) || !langs.length) return;
          state.languagesMeta = Object.fromEntries(langs.map((l) => [l.code, l]));
          const langOpts = langs.map((l) => ({
            value: String(l.code || ""),
            label: l.native_name && l.native_name !== l.name ? `${l.name} (${l.native_name})` : String(l.name || ""),
          }));
          replaceSelectOptions($("primaryLangSelect"), langOpts);
          replaceSelectOptions($("secondaryLangSelect"), langOpts);
          syncUI();
          syncLangCapabilityHint();
        } catch {}
      }

      async function loadServerRouting() {
        try {
          const resp = await fetch("/v1/routing", { headers: headers() });
          if (!resp.ok) return;
          const r = await resp.json();
          state.serverTranslateProvider = String(r.translate_provider || "").toLowerCase();
          const parts = [];
          if (r.fix_provider) parts.push(`Fix: ${r.fix_provider}`);
          if (r.rewrite_provider) parts.push(`Rewrite: ${r.rewrite_provider}`);
          if (r.translate_provider) parts.push(`Translate: ${r.translate_provider}`);
          const row = $("serverRoutingRow");
          if (parts.length) {
            $("serverRoutingMeta").textContent = parts.join(" · ");
            row.classList.remove("hidden");
          } else {
            row.classList.add("hidden");
          }
          syncLangCapabilityHint();
        } catch {}
      }
      $("useAsInputBtn").addEventListener("click", () => {
        if (!state.lastResult) return;
        $("inputText").value = state.lastResult.rewritten_text;
        state.lastResult = null;
        renderResult();
        onInputChanged();
      });

      async function loadVersion() {
        try {
          const resp = await fetch("/healthz");
          if (!resp.ok) return;
          const data = await resp.json();
          if (data.version) {
            const el = $("appVersionMeta");
            el.textContent = `v${data.version}`;
            el.classList.remove("hidden");
          }
        } catch {}
      }

      const UI_LANG_KEY = "lektor_pwa_ui_lang";
      const PWA_I18N = {
        en: {
          "tab.fix": "Fix",
          "tab.rewrite": "Rewrite",
          "tab.translate": "Translate",
          "style.rephrase": "Rephrase",
          "style.clarity": "Clarity",
          "style.concise": "Concise",
          "style.formal": "Formal",
          "style.casual": "Casual",
          "style.academic": "Academic",
          "tone.formal": "Formal",
          "tone.casual": "Casual",
          "btn.why": "Why",
          "btn.run": "Run",
          "btn.paste": "Paste",
          "btn.clear": "Clear",
          "btn.copyResult": "Copy Result",
          "btn.share": "Share",
          "btn.useAsInput": "Use as Input",
          "btn.diff": "Diff",
          "btn.clean": "Clean",
          "settings.title": "Settings",
          "settings.gatewayConn": "Gateway Connection",
          "settings.aiPrefs": "AI Engine & Preferences",
          "settings.aiProvider": "AI Provider",
          "settings.serverRouting": "Server Per-Action Routing",
          "settings.languagePair": "Language Pair",
          "settings.uiLanguage": "Interface Language",
          "settings.theme": "Theme",
          "settings.protectedTerms": "Protected Terms (comma-separated)",
          "btn.saveConnect": "Save & Connect",
          "btn.updateConnect": "Update & Connect",
          "btn.disconnect": "Disconnect",
          "btn.done": "Done",
          "btn.copied": "Copied",
          "status.connected": "Connected",
          "status.notConnected": "Not connected",
          "status.streaming": "● Streaming…",
          "settings.localStorageNote": "Key is stored only in this browser's local storage.",
          "btn.key": "Key",
          "btn.fixAll": "Fix All",
          "hints.prefix": "Instant Hints",
          "hints.title": "Instant Hints (Local • 0 ms)",
          "result.suggestedChanges": "Suggested Changes",
          "result.noChanges": "Looks great — no changes needed",
          "result.translation": "Translation",
          "cta.fix": "AI Fix",
          "cta.rephrase": "AI Rephrase",
          "cta.clarity": "AI Clarity",
          "cta.concise": "AI Concise",
          "cta.formal": "AI Formal",
          "cta.casual": "AI Casual",
          "cta.academic": "AI Academic",
          "placeholder.ask": 'Optional instruction (e.g. "turn into 3 bullets")…',
          "placeholder.input": "Paste or type text to proofread, rewrite, or translate…",
        },
        de: {
          "tab.fix": "Prüfen",
          "tab.rewrite": "Umformulieren",
          "tab.translate": "Übersetzen",
          "style.rephrase": "Neu",
          "style.clarity": "Klarer",
          "style.concise": "Kürzer",
          "style.formal": "Formell",
          "style.casual": "Locker",
          "style.academic": "Akademisch",
          "tone.formal": "Formell",
          "tone.casual": "Locker",
          "btn.why": "Warum",
          "btn.run": "Start",
          "btn.paste": "Einfügen",
          "btn.clear": "Leeren",
          "btn.copyResult": "Kopieren",
          "btn.share": "Teilen",
          "btn.useAsInput": "Übernehmen",
          "btn.diff": "Diff",
          "btn.clean": "Text",
          "settings.title": "Einstellungen",
          "settings.gatewayConn": "Gateway-Verbindung",
          "settings.aiPrefs": "KI-Engine & Einstellungen",
          "settings.aiProvider": "KI-Anbieter",
          "settings.serverRouting": "Server-Routing pro Aktion",
          "settings.languagePair": "Sprachpaar",
          "settings.uiLanguage": "Oberflächensprache",
          "settings.theme": "Design",
          "settings.protectedTerms": "Geschützte Begriffe (kommagetrennt)",
          "btn.saveConnect": "Speichern & Verbinden",
          "btn.updateConnect": "Aktualisieren & Verbinden",
          "btn.disconnect": "Trennen",
          "btn.done": "Fertig",
          "btn.copied": "Kopiert",
          "status.connected": "Verbunden",
          "status.notConnected": "Nicht verbunden",
          "status.streaming": "● Übertragung…",
          "settings.localStorageNote": "Schlüssel wird nur im lokalen Speicher dieses Browsers abgelegt.",
          "btn.key": "Schlüssel",
          "btn.fixAll": "Alle",
          "hints.prefix": "Sofort-Hinweise",
          "hints.title": "Sofort-Hinweise (Lokal • 0 ms)",
          "result.suggestedChanges": "Vorschlag",
          "result.noChanges": "Sieht gut aus — keine Änderungen nötig",
          "result.translation": "Übersetzung",
          "cta.fix": "KI Prüfen",
          "cta.rephrase": "KI Neu",
          "cta.clarity": "KI Klarer",
          "cta.concise": "KI Kürzer",
          "cta.formal": "KI Formell",
          "cta.casual": "KI Locker",
          "cta.academic": "KI Akademisch",
          "placeholder.ask": "Optionale Anweisung (z. B. ‚3 Stichpunkte‘)…",
          "placeholder.input": "Text eingeben oder einfügen zum Prüfen, Umformulieren oder Übersetzen…",
        },
      };

      function resolvePwaLocale(pref) {
        if (pref === "de" || pref === "en") return pref;
        return (navigator.language || "en").toLowerCase().startsWith("de") ? "de" : "en";
      }

      function applyPwaI18n(pref) {
        const dict = PWA_I18N[resolvePwaLocale(pref)] || PWA_I18N.en;
        document.querySelectorAll("[data-i18n]").forEach((el) => {
          const key = el.getAttribute("data-i18n");
          if (key && dict[key]) el.textContent = dict[key];
        });
        document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
          const key = el.getAttribute("data-i18n-placeholder");
          if (key && dict[key]) el.setAttribute("placeholder", dict[key]);
        });
        syncUI();
        if (state.lastResult) renderResult();
      }

      const THEME_STORAGE_KEY = "lektor_pwa_theme";
      function applyPwaTheme(mode) {
        const normalized = mode === "dark" || mode === "light" ? mode : "auto";
        document.documentElement.setAttribute("data-theme", normalized);
      }
      function syncPwaPrefSegs(langVal, themeVal) {
        const resolved = langVal === "de" ? "de" : (langVal === "en" ? "en" : ((navigator.language || "en").toLowerCase().startsWith("de") ? "de" : "en"));
        document.querySelectorAll("#uiLangSeg button").forEach((btn) => {
          btn.classList.toggle("active", btn.dataset.val === langVal);
        });
        document.querySelectorAll("#themeModeSeg button").forEach((btn) => {
          btn.classList.toggle("active", btn.dataset.val === themeVal);
          if (btn.dataset.val === "auto") btn.textContent = "Auto";
          if (btn.dataset.val === "dark") btn.textContent = resolved === "de" ? "Dunkel" : "Dark";
          if (btn.dataset.val === "light") btn.textContent = resolved === "de" ? "Hell" : "Light";
        });
      }

      const savedTheme = localStorage.getItem(THEME_STORAGE_KEY) || "auto";
      if ($("themeModeSelect")) $("themeModeSelect").value = savedTheme;
      applyPwaTheme(savedTheme);

      const savedUiLang = localStorage.getItem(UI_LANG_KEY) || "auto";
      if ($("uiLangSelect")) $("uiLangSelect").value = savedUiLang;
      applyPwaI18n(savedUiLang);
      syncPwaPrefSegs(savedUiLang, savedTheme);

      document.querySelectorAll("#themeModeSeg button").forEach((btn) => {
        btn.addEventListener("click", () => {
          const next = btn.dataset.val || "auto";
          localStorage.setItem(THEME_STORAGE_KEY, next);
          if ($("themeModeSelect")) $("themeModeSelect").value = next;
          applyPwaTheme(next);
          syncPwaPrefSegs($("uiLangSelect")?.value || "auto", next);
        });
      });

      document.querySelectorAll("#uiLangSeg button").forEach((btn) => {
        btn.addEventListener("click", () => {
          const next = btn.dataset.val || "auto";
          localStorage.setItem(UI_LANG_KEY, next);
          if ($("uiLangSelect")) $("uiLangSelect").value = next;
          applyPwaI18n(next);
          syncPwaPrefSegs(next, $("themeModeSelect")?.value || "auto");
          syncUI();
          syncSettingsView();
          renderResult();
        });
      });

      loadRememberedPrefs();
      $("apiKeyInput").value = state.apiKey;
      $("glossaryInput").value = localStorage.getItem(GLOSSARY_STORAGE_KEY) || "";
      syncRememberToneSummary();
      syncUI();
      syncSettingsView();
      loadProviders();
      loadVersion();
    })();
  