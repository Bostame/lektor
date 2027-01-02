import Foundation

enum ThemeMode: String, CaseIterable, Identifiable {
    case auto = "auto"
    case dark = "dark"
    case light = "light"

    var id: String { rawValue }

    func label(locale: UILanguage) -> String {
        switch self {
        case .auto: return L10n.t("theme.auto", locale: locale)
        case .dark: return L10n.t("theme.dark", locale: locale)
        case .light: return L10n.t("theme.light", locale: locale)
        }
    }
}

enum UILanguage: String, CaseIterable, Identifiable {
    case auto = "auto"
    case en = "en"
    case de = "de"

    var id: String { rawValue }

    var resolvedCode: String {
        switch self {
        case .en: return "en"
        case .de: return "de"
        case .auto:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            let primary = preferred.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? "en"
            if L10n.availableLocaleCodes.contains(primary) {
                return primary
            }
            return "en"
        }
    }

    var label: String {
        switch self {
        case .auto: return L10n.t("settings.uiLanguageAuto", locale: self)
        case .en: return "English"
        case .de: return "Deutsch"
        }
    }
}

/// Zero-dependency UI Localization table synchronized with `locales/en.json` and `locales/de.json`.
enum L10n {
    private static let en: [String: String] = [
        "tab.fix": "Fix",
        "tab.rewrite": "Rewrite",
        "tab.translate": "Translate",
        "style.rephrase": "Rephrase",
        "style.clarity": "Clarity",
        "style.concise": "Concise",
        "style.formal": "Formal",
        "style.casual": "Casual",
        "style.academic": "Academic",
        "lang.auto": "Auto",
        "tone.auto": "Auto",
        "tone.formal": "Formal",
        "tone.casual": "Casual",
        "btn.translate": "Translate",
        "btn.aiPrefix": "AI",
        "btn.clear": "Clear",
        "btn.extractText": "Extract Text",
        "btn.extracting": "Extracting…",
        "tooltip.extractText": "Extract text from clipboard image",
        "err.ocrNoImage": "No image found in clipboard. Take a screenshot or copy an image first.",
        "err.ocrNoText": "No readable text found in the clipboard image.",
        "btn.clearKey": "Clear key",
        "settings.savedKeychain": "Encrypted in macOS Keychain",
        "btn.copyResult": "Copy Result",
        "btn.copy": "Copy",
        "btn.copied": "Copied!",
        "btn.useAsInput": "Use as Input",
        "btn.applyTo": "Apply to {app}",
        "btn.rewriteClipboard": "Rewrite Clipboard",
        "btn.save": "Save",
        "btn.saved": "Saved",
        "btn.cancel": "Cancel",
        "btn.test": "Test",
        "btn.testing": "Testing…",
        "btn.add": "Add",
        "btn.run": "Run",
        "btn.enable": "Enable",
        "btn.active": "Active",
        "btn.detectLocal": "Detect Local",
        "btn.scanning": "Scanning…",
        "btn.fixAll": "Fix All ({count})",
        "btn.prev": "← Prev",
        "btn.startWriting": "Start Writing",
        "btn.checkUpdates": "Check for Updates",
        "btn.checkUpdatesShort": "Check updates",
        "btn.checking": "Checking…",
        "btn.upToDate": "Up to date",
        "btn.installVersion": "Install v{version}",
        "btn.retryUpdate": "Retry update",
        "btn.why": "Why",
        "btn.diff": "Diff",
        "btn.clean": "Clean",
        "btn.openSettings": "Open Settings",
        "result.suggestedChanges": "Suggested Changes",
        "result.looksGreat": "Looks great — no changes needed",
        "result.translation": "Translation ({pair})",
        "result.streaming": "Streaming Suggestion…",
        "result.instantHints": "Instant Hints (Local • 0 ms)",
        "result.instantHintsEngine": "Instant Hints (Local + {engine})",
        "placeholder.askLektor": "Optional instruction (e.g. \"turn into 3 bullets\")…",
        "placeholder.glossary": "Add brand or term (e.g. Ollama, WireGuard)…",
        "settings.title": "Settings",
        "settings.tabEngines": "Engines",
        "settings.tabWriting": "Writing",
        "settings.tabGeneral": "General",
        "settings.defaultEngine": "DEFAULT ENGINE",
        "settings.languageAppearance": "LANGUAGE & APPEARANCE",
        "settings.writingShortcuts": "WRITING & SHORTCUTS",
        "settings.appearance": "APPEARANCE",
        "settings.system": "SYSTEM",
        "settings.writing": "WRITING",
        "settings.appsCountOne": "1 app",
        "settings.appsCount": "{count} apps",
        "settings.sitesCountOne": "1 site",
        "settings.sitesCount": "{count} sites",
        "settings.termsCountOne": "1 term",
        "settings.termsCount": "{count} terms",
        "settings.perActionRouting": "Per-Action Routing",
        "settings.custom": "Custom",
        "settings.optional": "Optional",
        "settings.languagePair": "Language Pair",
        "settings.languagePairSub": "Sets the 3-slot HUD switcher (Auto · {l1} · {l2}) and Auto Translate direction",
        "settings.uiLanguage": "Interface Language",
        "settings.uiLanguageSub": "Auto follows your system language (English & Deutsch built-in)",
        "settings.uiLanguageAuto": "Auto (System)",
        "settings.theme": "Theme",
        "theme.auto": "Auto (System)",
        "theme.dark": "Dark",
        "theme.light": "Light",
        "btn.auto": "Auto",
        "btn.retryDefaultEngine": "Retry with Default Engine",
        "settings.liveAI": "Live AI while typing",
        "settings.liveAISub": "Auto-run AI ~0.45s after pausing (best with free local models)",
        "settings.rememberToneApp": "Remember tone per app",
        "settings.rememberToneAppSub": "Auto-recalls Formal/Casual & language per app (stored locally)",
        "settings.rememberToneAppCount": "Auto-recalls Formal/Casual & language ({count} remembered)",
        "settings.selectionQuickBtn": "Selection quick button",
        "settings.selectionQuickBtnSub": "Show a 1-click pen icon beside highlighted text",
        "settings.clipboardOCR": "Clipboard Image OCR",
        "settings.clipboardOCRSub": "Show 'Extract Text' when clipboard holds a screenshot",
        "settings.launchAtLogin": "Launch at login",
        "settings.launchAtLoginSub": "Start Lektor quietly in the menu bar when you sign in",
        "settings.grammarPrefix": "Grammar",
        "settings.protectedTerms": "Protected Terms (Glossary)",
        "settings.protectedTermsSub": "Never flagged locally or altered/translated by AI ({count}/50)",
        "settings.autoUpdates": "Check for updates automatically",
        "settings.autoUpdatesSub": "Checks GitHub Releases once per day (zero telemetry)",
        "settings.shortcutPermission": "Shortcut Permission",
        "settings.shortcutPermissionSub": "Global hotkeys ⌥⌘L, ⌃⌥R, ⌃⌥T across all apps",
        "settings.keysEncrypted": "Keys encrypted in macOS Keychain",
        "tooltip.settings": "Settings",
        "tooltip.home": "Back to Lektor HUD",
        "tooltip.saveDone": "Save & Done",
        "tooltip.shortcuts": "Keyboard Shortcuts",
        "tooltip.quit": "Quit Lektor",
        "tooltip.savedStyles": "Saved Styles",
        "tooltip.swapPair": "Swap primary and secondary language",
        "tooltip.pin": "Auto-hides when clicking away — click to pin window on top",
        "tooltip.unpin": "Pinned on top — click to auto-hide when clicking another app",
        "footer.shortcuts": "⇧⌘↩ apply · ⌘↩ AI",
        "onboarding.skip": "Skip",
        "onboarding.back": "Back",
        "onboarding.continue": "Continue",
        "onboarding.dmgTip": "Move Lektor.app to /Applications to keep shortcuts and updates.",
        "onboarding.welcomeTitle": "Welcome to Lektor",
        "onboarding.welcomeSub": "Choose your AI engine. Offline grammar always runs locally.",
        "onboarding.engineOfflineTitle": "Local-Only (0 ms)",
        "onboarding.engineOfflineSub": "Offline spelling & grammar · Zero network",
        "onboarding.engineLocalTitle": "Local AI",
        "onboarding.engineLocalSub": "Ollama · LM Studio · MLX (127.0.0.1)",
        "onboarding.detectedBadge": "Detected",
        "onboarding.ollamaNotRunningTitle": "Install Ollama to run local AI",
        "onboarding.ollamaNotRunningSub": "Free & private on your device. Lektor detects it automatically once running.",
        "onboarding.downloadOllama": "Download Ollama",
        "onboarding.waitingOllama": "Waiting for Ollama on 127.0.0.1:11434…",
        "onboarding.ollamaNoModelsTitle": "Ollama is running — pick a writing model",
        "onboarding.ollamaLiteTitle": "Lite · qwen2.5:3b",
        "onboarding.ollamaLiteSub": "~1.9 GB · Fast on 8 GB RAM",
        "onboarding.ollamaBalancedTitle": "Balanced · qwen2.5:7b-instruct",
        "onboarding.ollamaBalancedSub": "~4.7 GB · Best EN/DE quality (16 GB+ RAM)",
        "onboarding.recommended": "Recommended",
        "onboarding.pullModel": "Download",
        "onboarding.pullingModel": "Downloading {model}…",
        "onboarding.pullReady": "● Model ready",
        "onboarding.otherLocalServers": "Using LM Studio, MLX, or a custom local port?",
        "onboarding.runtimeCustom": "Custom",
        "onboarding.lmStudioTitle": "Connect LM Studio",
        "onboarding.lmStudioSub": "Open LM Studio, load a model, and start the Local Server on port 1234.",
        "onboarding.downloadLmStudio": "Download LM Studio",
        "onboarding.waitingLmStudio": "Waiting for LM Studio on 127.0.0.1:1234…",
        "onboarding.mlxTitle": "Connect MLX / llama.cpp",
        "onboarding.mlxSub": "Start any OpenAI-compatible local server on port 8080.",
        "onboarding.waitingMlx": "Waiting for local server on 127.0.0.1:8080…",
        "onboarding.customLocalSub": "Connect any OpenAI-compatible local server on a custom host or port.",
        "onboarding.engineCloudTitle": "Cloud API Key",
        "onboarding.engineCloudSub": "Gemini · Claude · OpenAI · Mistral",
        "onboarding.engineGatewayTitle": "Self-Hosted Gateway",
        "onboarding.engineGatewaySub": "Connect your own Lektor Gateway API",
        "onboarding.permTitle": "Global Shortcuts",
        "onboarding.permSub": "Fix, rewrite, or translate selected text in any app.",
        "onboarding.permPrivacyNote": "Reads selected text only on shortcut press. Zero keylogging.",
        "onboarding.permGrant": "Grant Access",
        "onboarding.permActive": "Active",
        "onboarding.permOptional": "Optional",
        "onboarding.readyTitle": "Ready to write",
        "onboarding.readySub": "Open Lektor from the menu bar or via global shortcut.",
        "onboarding.summaryEngine": "Engine",
        "onboarding.trySample": "Try Sample",
        "onboarding.configureInSettings": "Open Settings",
        "onboarding.replayButton": "Welcome Guide",
        "onboarding.browserExtensions": "Browser Extensions",
        "engine.autoDefault": "Auto (Default)",
        "engine.configure": "Configure Engines…",
        "route.usesDefaultAbove": "· Uses Default Engine above",
        "perm.postUpdateTitle": "Lektor updated — refresh Accessibility permission to restore shortcuts.",
        "perm.refreshButton": "Refresh Permission",
        "perm.refreshing": "Refreshing…",
        "perm.manualFallback": "In Accessibility Settings, remove Lektor (−) then re-add it (+).",
        "perm.copyCommand": "Copy Command",
        "badge.more": "+{count} more",
    ]

    private static let de: [String: String] = [
        "tab.fix": "Prüfen",
        "tab.rewrite": "Umformulieren",
        "tab.translate": "Übersetzen",
        "style.rephrase": "Neu",
        "style.clarity": "Klarer",
        "style.concise": "Kürzer",
        "style.formal": "Formell",
        "style.casual": "Locker",
        "style.academic": "Akademisch",
        "lang.auto": "Auto",
        "tone.auto": "Auto",
        "tone.formal": "Formell",
        "tone.casual": "Locker",
        "btn.translate": "Übersetzen",
        "btn.aiPrefix": "KI",
        "btn.clear": "Leeren",
        "btn.extractText": "Text erkennen",
        "btn.extracting": "Erkenne…",
        "tooltip.extractText": "Text aus Bild in der Zwischenablage erkennen",
        "err.ocrNoImage": "Kein Bild in der Zwischenablage gefunden. Erstelle zuerst einen Screenshot oder kopiere ein Bild.",
        "err.ocrNoText": "Kein lesbarer Text im Bild der Zwischenablage erkannt.",
        "btn.clearKey": "Schlüssel löschen",
        "settings.savedKeychain": "Im macOS-Schlüsselbund verschlüsselt",
        "btn.copyResult": "Kopieren",
        "btn.copy": "Kopieren",
        "btn.copied": "Kopiert!",
        "btn.useAsInput": "Übernehmen",
        "btn.applyTo": "In {app} einfügen",
        "btn.rewriteClipboard": "Zwischenablage",
        "btn.save": "Speichern",
        "btn.saved": "Gespeichert",
        "btn.cancel": "Abbrechen",
        "btn.test": "Testen",
        "btn.testing": "Prüft…",
        "btn.add": "Hinzufügen",
        "btn.run": "Start",
        "btn.enable": "Aktivieren",
        "btn.active": "Aktiv",
        "btn.detectLocal": "Lokal suchen",
        "btn.scanning": "Sucht…",
        "btn.fixAll": "Alle ({count})",
        "btn.prev": "← Zurück",
        "btn.startWriting": "Loslegen",
        "btn.checkUpdates": "Nach Updates suchen",
        "btn.checkUpdatesShort": "Updates prüfen",
        "btn.checking": "Prüft…",
        "btn.upToDate": "Aktuell",
        "btn.installVersion": "v{version} installieren",
        "btn.retryUpdate": "Erneut prüfen",
        "btn.why": "Warum",
        "btn.diff": "Diff",
        "btn.clean": "Text",
        "btn.openSettings": "Einstellungen",
        "result.suggestedChanges": "Vorschlag",
        "result.looksGreat": "Sieht gut aus — keine Änderungen nötig",
        "result.translation": "Übersetzung ({pair})",
        "result.streaming": "Vorschlag wird erstellt…",
        "result.instantHints": "Sofort-Hinweise (Lokal • 0 ms)",
        "result.instantHintsEngine": "Sofort-Hinweise (Lokal + {engine})",
        "placeholder.askLektor": "Optionale Anweisung (z. B. ‚3 Stichpunkte‘)…",
        "placeholder.glossary": "Marke oder Begriff (z. B. Ollama, WireGuard)…",
        "settings.title": "Einstellungen",
        "settings.tabEngines": "Engines",
        "settings.tabWriting": "Schreiben",
        "settings.tabGeneral": "Allgemein",
        "settings.defaultEngine": "STANDARD-ENGINE",
        "settings.languageAppearance": "SPRACHE & DESIGN",
        "settings.writingShortcuts": "SCHREIBEN & KURZBEFEHLE",
        "settings.appearance": "DARSTELLUNG",
        "settings.system": "SYSTEM",
        "settings.writing": "SCHREIBEN",
        "settings.appsCountOne": "1 App",
        "settings.appsCount": "{count} Apps",
        "settings.sitesCountOne": "1 Website",
        "settings.sitesCount": "{count} Websites",
        "settings.termsCountOne": "1 Begriff",
        "settings.termsCount": "{count} Begriffe",
        "settings.perActionRouting": "Routing pro Aktion",
        "settings.custom": "Angepasst",
        "settings.optional": "Optional",
        "settings.languagePair": "Sprachpaar",
        "settings.languagePairSub": "Steuert den HUD-Umschalter (Auto · {l1} · {l2}) und Auto-Übersetzen",
        "settings.uiLanguage": "Oberflächensprache",
        "settings.uiLanguageSub": "Auto folgt der Systemsprache (English & Deutsch integriert)",
        "settings.uiLanguageAuto": "Auto (System)",
        "settings.theme": "Design",
        "theme.auto": "Auto (System)",
        "theme.dark": "Dunkel",
        "theme.light": "Hell",
        "btn.auto": "Auto",
        "btn.retryDefaultEngine": "Mit Standard-Engine wiederholen",
        "settings.liveAI": "Live-KI beim Tippen",
        "settings.liveAISub": "KI ~0,45 s nach Pause automatisch ausführen (ideal für lokale Modelle)",
        "settings.rememberToneApp": "Ton pro App merken",
        "settings.rememberToneAppSub": "Merkt Formell/Locker & Sprache pro App (nur lokal)",
        "settings.rememberToneAppCount": "Merkt Formell/Locker & Sprache ({count} gemerkt)",
        "settings.selectionQuickBtn": "Auswahl-Schnellbutton",
        "settings.selectionQuickBtnSub": "1-Klick-Füllfeder-Symbol neben markiertem Text anzeigen",
        "settings.clipboardOCR": "Bild-Texterkennung (OCR)",
        "settings.clipboardOCRSub": "Zeigt ‚Text erkennen‘ bei Screenshots in der Zwischenablage",
        "settings.launchAtLogin": "Bei Anmeldung starten",
        "settings.launchAtLoginSub": "Lektor beim Systemstart unauffällig in der Menüleiste starten",
        "settings.grammarPrefix": "Grammatik",
        "settings.protectedTerms": "Geschützte Begriffe (Glossar)",
        "settings.protectedTermsSub": "Werden lokal nicht markiert und von der KI nicht verändert ({count}/50)",
        "settings.autoUpdates": "Automatisch nach Updates suchen",
        "settings.autoUpdatesSub": "Prüft GitHub Releases einmal täglich (ohne Telemetrie)",
        "settings.shortcutPermission": "Kurzbefehl-Berechtigung",
        "settings.shortcutPermissionSub": "Globale Tastenkürzel ⌥⌘L, ⌃⌥R, ⌃⌥T in allen Apps",
        "settings.keysEncrypted": "Schlüssel im macOS-Schlüsselbund verschlüsselt",
        "tooltip.settings": "Einstellungen",
        "tooltip.home": "Zurück zur Hauptansicht",
        "tooltip.saveDone": "Speichern & Fertig",
        "tooltip.shortcuts": "Tastenkürzel",
        "tooltip.quit": "Lektor beenden",
        "tooltip.savedStyles": "Gespeicherte Stile",
        "tooltip.swapPair": "Primär- und Sekundärsprache tauschen",
        "tooltip.pin": "Blendet beim Wegklicken aus — klicken zum Anpinnen",
        "tooltip.unpin": "Immer im Vordergrund — klicken zum automatischen Ausblenden",
        "footer.shortcuts": "⇧⌘↩ anwenden · ⌘↩ KI",
        "onboarding.skip": "Überspringen",
        "onboarding.back": "Zurück",
        "onboarding.continue": "Weiter",
        "onboarding.dmgTip": "Lektor.app in /Applications verschieben für Kurzbefehle & Updates.",
        "onboarding.welcomeTitle": "Willkommen bei Lektor",
        "onboarding.welcomeSub": "KI-Engine wählen. Offline-Prüfung läuft immer lokal.",
        "onboarding.engineOfflineTitle": "Nur Lokal (0 ms)",
        "onboarding.engineOfflineSub": "Offline Rechtschreibung & Grammatik · Kein Netzwerk",
        "onboarding.engineLocalTitle": "Lokale KI",
        "onboarding.engineLocalSub": "Ollama · LM Studio · MLX (127.0.0.1)",
        "onboarding.detectedBadge": "Erkannt",
        "onboarding.ollamaNotRunningTitle": "Ollama für lokale KI installieren",
        "onboarding.ollamaNotRunningSub": "Kostenlos & privat auf deinem Gerät. Lektor erkennt es automatisch beim Start.",
        "onboarding.downloadOllama": "Ollama laden",
        "onboarding.waitingOllama": "Warte auf Ollama auf 127.0.0.1:11434…",
        "onboarding.ollamaNoModelsTitle": "Ollama läuft — Schreibmodell wählen",
        "onboarding.ollamaLiteTitle": "Kompakt · qwen2.5:3b",
        "onboarding.ollamaLiteSub": "~1,9 GB · Schnell ab 8 GB RAM",
        "onboarding.ollamaBalancedTitle": "Ausgewogen · qwen2.5:7b-instruct",
        "onboarding.ollamaBalancedSub": "~4,7 GB · Beste EN/DE-Qualität (ab 16 GB RAM)",
        "onboarding.recommended": "Empfohlen",
        "onboarding.pullModel": "Laden",
        "onboarding.pullingModel": "Lade {model}…",
        "onboarding.pullReady": "● Modell bereit",
        "onboarding.otherLocalServers": "LM Studio, MLX oder eigener lokaler Port?",
        "onboarding.runtimeCustom": "Eigener",
        "onboarding.lmStudioTitle": "LM Studio verbinden",
        "onboarding.lmStudioSub": "Öffne LM Studio, lade ein Modell und starte den Local Server auf Port 1234.",
        "onboarding.downloadLmStudio": "LM Studio laden",
        "onboarding.waitingLmStudio": "Warte auf LM Studio auf 127.0.0.1:1234…",
        "onboarding.mlxTitle": "MLX / llama.cpp verbinden",
        "onboarding.mlxSub": "Starte einen OpenAI-kompatiblen lokalen Server auf Port 8080.",
        "onboarding.waitingMlx": "Warte auf lokalen Server auf 127.0.0.1:8080…",
        "onboarding.customLocalSub": "Verbinde jeden OpenAI-kompatiblen lokalen Server auf eigenem Host oder Port.",
        "onboarding.engineCloudTitle": "Cloud-API-Schlüssel",
        "onboarding.engineCloudSub": "Gemini · Claude · OpenAI · Mistral",
        "onboarding.engineGatewayTitle": "Self-Hosted Gateway",
        "onboarding.engineGatewaySub": "Mit deiner eigenen Lektor-Gateway-API verbinden",
        "onboarding.permTitle": "Globale Tastenkürzel",
        "onboarding.permSub": "Markierten Text in jeder App prüfen, umformulieren oder übersetzen.",
        "onboarding.permPrivacyNote": "Liest Markierung nur auf Tastendruck. Kein Keylogging.",
        "onboarding.permGrant": "Zugriff erlauben",
        "onboarding.permActive": "Aktiv",
        "onboarding.permOptional": "Optional",
        "onboarding.readyTitle": "Bereit zum Schreiben",
        "onboarding.readySub": "Jederzeit über Menüleiste oder Kurzbefehl öffnen.",
        "onboarding.summaryEngine": "Engine",
        "onboarding.trySample": "Beispiel testen",
        "onboarding.configureInSettings": "Einstellungen öffnen",
        "onboarding.replayButton": "Einrichtungs-Guide",
        "onboarding.browserExtensions": "Browser-Erweiterungen",
        "engine.autoDefault": "Auto (Standard)",
        "engine.configure": "Engines konfigurieren…",
        "route.usesDefaultAbove": "· Verwendet Standard-Engine oben",
        "perm.postUpdateTitle": "Lektor wurde aktualisiert — Bedienungshilfen kurz erneuern für Kurzbefehle.",
        "perm.refreshButton": "Berechtigung erneuern",
        "perm.refreshing": "Erneuert…",
        "perm.manualFallback": "In den Bedienungshilfen Lektor entfernen (−) und neu hinzufügen (+).",
        "perm.copyCommand": "Befehl kopieren",
        "badge.more": "+{count} weitere",
    ]

    private static let cacheLock = NSLock()
    private static var externalCatalogCache: [String: [String: String]] = [:]

    /// Discovers built-in (`en`, `de`) plus any community `locales/*.json` packs
    /// bundled inside `Lektor.app/Contents/Resources/locales/` (cached once per process).
    static let availableLocaleCodes: [String] = {
        var codes: Set<String> = ["en", "de"]
        if let dir = Bundle.main.resourceURL?.appendingPathComponent("locales", isDirectory: true),
           let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for url in urls where url.pathExtension.lowercased() == "json" {
                let code = url.deletingPathExtension().lastPathComponent.lowercased()
                if !code.isEmpty {
                    codes.insert(code)
                }
            }
        }
        return codes.sorted()
    }()

    private static func externalCatalog(for code: String) -> [String: String]? {
        let normalized = code.lowercased()
        cacheLock.lock()
        if let cached = externalCatalogCache[normalized] {
            cacheLock.unlock()
            return cached.isEmpty ? nil : cached
        }
        cacheLock.unlock()

        var parsed: [String: String] = [:]
        if let url = Bundle.main.url(forResource: normalized, withExtension: "json", subdirectory: "locales"),
           let data = try? Data(contentsOf: url),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (k, v) in obj where k != "_meta" {
                if let str = v as? String, !str.isEmpty {
                    parsed[k] = str
                }
            }
        }

        cacheLock.lock()
        externalCatalogCache[normalized] = parsed
        cacheLock.unlock()
        return parsed.isEmpty ? nil : parsed
    }

    static func t(_ key: String, code: String, _ params: [String: String] = [:]) -> String {
        let normalized = code.lowercased()
        let builtIn: [String: String]? = normalized == "de" ? de : (normalized == "en" ? en : nil)
        var value = builtIn?[key]
            ?? externalCatalog(for: normalized)?[key]
            ?? en[key]
            ?? key
        for (k, v) in params {
            value = value.replacingOccurrences(of: "{\(k)}", with: v)
        }
        return value
    }

    static func t(_ key: String, locale: UILanguage, _ params: [String: String] = [:]) -> String {
        t(key, code: locale.resolvedCode, params)
    }

    static func tabLabel(_ tab: PrimaryTab, locale: UILanguage) -> String {
        switch tab {
        case .fix: return t("tab.fix", locale: locale)
        case .rewrite: return t("tab.rewrite", locale: locale)
        case .translate: return t("tab.translate", locale: locale)
        }
    }

    static func styleLabel(_ mode: RewriteMode, locale: UILanguage) -> String {
        switch mode {
        case .fixGrammar: return t("tab.fix", locale: locale)
        case .rephrase: return t("style.rephrase", locale: locale)
        case .improveClarity: return t("style.clarity", locale: locale)
        case .concise: return t("style.concise", locale: locale)
        case .professional: return t("style.formal", locale: locale)
        case .casual: return t("style.casual", locale: locale)
        case .academic: return t("style.academic", locale: locale)
        case .translate: return t("tab.translate", locale: locale)
        }
    }
}
