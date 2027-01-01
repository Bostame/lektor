import AppKit
import Foundation
import LektorCore

extension AppState {
    func refreshProviders(userInitiated: Bool = false) async {
        let usesGateway = connectionMode == .gateway || activeRoutedProviders.contains(.gateway)
        guard usesGateway || userInitiated else {
            errorMessage = nil
            return
        }
        if userInitiated {
            gatewayTestStatus = .testing
        }
        if let urlErr = GatewayClient.validateEndpointURL(gatewayURL, requireHTTPSForPublicHost: false) {
            if userInitiated {
                clearVerified(for: "gateway")
                gatewayTestStatus = .failed(urlErr)
            }
            errorMessage = urlErr
            return
        }
        do {
            let fetched = try await client.fetchProviders(baseURL: gatewayURL, apiKey: apiKey)
            providers = fetched
            if !selectedProvider.isEmpty && !fetched.contains(where: { $0.id == selectedProvider }) {
                selectedProvider = ""
            }
            errorMessage = nil
            let countMsg = "Connected · \(fetched.count) \(fetched.count == 1 ? "provider" : "providers")"
            recordVerified(for: "gateway", message: countMsg)
        } catch {
            let desc = ErrorPresenter.describe(
                error,
                connectionMode: .gateway,
                directPreset: directPreset
            )
            errorMessage = desc
            if userInitiated {
                clearVerified(for: "gateway")
                gatewayTestStatus = .failed("Unreachable — check URL/key")
            }
        }
    }

    /// Multi-speed live pipeline:
    /// 1) Instant (<5ms) offline LektorCore + NSSpellChecker hints
    /// 2) Fast (~180ms debounced) offline deep grammar pass (local Harper CLI and/or Gateway LanguageTool)
    /// 3) Optional 450ms debounced AI rewrite with automatic cancellation of stale requests
    func handleInputChanged(forceAI: Bool = false) {
        // Speed 1: Instant local spelling/grammar hints (<5ms, zero API calls) — strictly on the Fix tab.
        // Skip on Rewrite/Translate (avoids false hints when translating between EN ⇄ DE) and huge pastes (>12k chars).
        localSpellCheckTask?.cancel()
        localSpellCheckTask = nil
        deepCheckTask?.cancel()
        if activePrimaryTab != .fix || inputText.count > LektorLimits.maxLocalCheckChars {
            localHints = []
            activeDeepEngine = ""
        } else if inputText.count <= 200 {
            let baseHints = LocalChecker.check(
                text: inputText,
                language: selectedLanguage,
                ignoredWords: ignoredWords
            )
            localHints = baseHints
            scheduleDeepOfflineGrammar(snapshot: inputText, baseHints: baseHints)
        } else {
            // Long draft (>200 chars): run 0 ms deterministic formatting/style rules immediately,
            // and debounce synchronous NSSpellChecker (80 ms) off the hot keystroke path.
            let snapshot = inputText
            let lang = selectedLanguage
            let ignored = ignoredWords
            let fastHints = Array(
                StyleAndFormatChecker.check(text: snapshot, languageCode: lang.rawValue).prefix(8)
            )
            localHints = fastHints
            localSpellCheckTask = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: 80_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self, self.inputText == snapshot, self.activePrimaryTab == .fix else { return }
                let fullBase = LocalChecker.check(
                    text: snapshot,
                    language: lang,
                    ignoredWords: ignored
                )
                self.localHints = fullBase
                self.scheduleDeepOfflineGrammar(snapshot: snapshot, baseHints: fullBase)
            }
        }

        // Cancel any previous pending AI debounce task
        debounceTask?.cancel()

        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            cancelInFlightAI()
            archiveAndClearLastResult()
            errorMessage = nil
            lastRewrittenInput = ""
            return
        }
        if isLoading {
            cancelInFlightAI()
        }

        // Clear stale Suggested Changes when the user enters different text
        if let prev = lastResult,
           prev.originalText.trimmingCharacters(in: .whitespacesAndNewlines) != trimmed,
           prev.rewrittenText.trimmingCharacters(in: .whitespacesAndNewlines) != trimmed {
            archiveAndClearLastResult()
        }

        guard liveAIEnabled, !isOverAILimit else { return }

        // Avoid firing AI on a single partial word
        let wordCount = trimmed.split(whereSeparator: { $0.isWhitespace }).count
        guard wordCount >= 3 || trimmed.count >= 15 else { return }

        if !forceAI && trimmed == lastRewrittenInput {
            return
        }

        // Speed 2: Fast 450ms pause debounce before calling Gateway AI
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 450_000_000)
            } catch {
                return // Cancelled because user kept typing
            }
            guard !Task.isCancelled, let self else { return }
            await self.runRewrite()
        }
    }

    /// Triggered when the user explicitly switches Mode (Rewrite/Translate/Style),
    /// Language (Auto/EN/DE), or Tone (Formal/Casual). Coalesces rapid clicks (140ms)
    /// and auto-runs AI seamlessly on Rewrite/Translate or when a result is already shown,
    /// while keeping typing in Fix mode 100% token-free unless Live AI is enabled.
    func handleControlChanged() {
        recordAppProfileIfNeeded()
        handleInputChanged(forceAI: true)

        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeRoute = effectiveRoute(for: activePrimaryTab)
        let isEffectivelyOffline = (activeRoute == .offline)
        guard !trimmed.isEmpty,
              !isOverAILimit,
              !needsAIConnectionNotice,
              !isEffectivelyOffline else {
            cancelInFlightAI()
            return
        }

        // Fix tab is strictly local-first (0 ms + Harper) and NEVER auto-runs AI unless Live AI is ON.
        // Rewrite & Translate are AI-driven, so switching style/language/tone refreshes automatically.
        if activePrimaryTab == .fix && !liveAIEnabled {
            cancelInFlightAI()
            if let prev = lastResult, prev.mode != RewriteMode.fixGrammar.rawValue {
                archiveAndClearLastResult()
            }
            return
        }

        let shouldAutoRun = liveAIEnabled || activePrimaryTab != .fix
        guard shouldAutoRun else { return }

        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 140_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.triggerImmediateAI()
        }
    }

    /// Cancels any pending debounce or in-flight AI stream cleanly and invalidates late deltas.
    func cancelInFlightAI() {
        debounceTask?.cancel()
        debounceTask = nil
        activeRewriteTask?.cancel()
        activeRewriteTask = nil
        streamFlushTask?.cancel()
        streamFlushTask = nil
        streamBuffer = ""
        activeRewriteGeneration &+= 1
        streamingText = ""
        isLoading = false
    }

    /// Coalesces high-frequency SSE token deltas (~40 ms) to avoid invalidating the full SwiftUI
    /// hierarchy on every token while keeping time-to-first-token instant.
    private func appendStreamingDelta(_ delta: String, generation: UInt64, snapshot: String) {
        guard activeRewriteGeneration == generation, inputText == snapshot else { return }
        let isFirst = streamBuffer.isEmpty
        streamBuffer += delta
        if isFirst {
            streamingText = streamBuffer
            return
        }
        guard streamFlushTask == nil else { return }
        streamFlushTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 40_000_000)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.activeRewriteGeneration == generation, self.inputText == snapshot else {
                return
            }
            self.streamFlushTask = nil
            if self.streamingText != self.streamBuffer {
                self.streamingText = self.streamBuffer
            }
        }
    }

    /// Cancels any stale in-flight AI request and starts a fresh one immediately (zero duplicate calls).
    func triggerImmediateAI() {
        cancelInFlightAI()
        activeRewriteTask = Task { [weak self] in
            guard let self else { return }
            await self.runRewrite()
        }
    }

    private func scheduleDeepOfflineGrammar(snapshot: String, baseHints: [LocalHint]) {
        // Run offline deep grammar strictly on the Fix tab (never during Rewrite or Translate).
        guard activePrimaryTab == .fix else {
            activeDeepEngine = ""
            return
        }
        let trimmed = snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6, snapshot.count <= LektorLimits.maxAIInputChars else {
            activeDeepEngine = ""
            return
        }
        let lang = selectedLanguage
        let ignored = ignoredWords
        let mode = connectionMode
        let gwURL = gatewayURL
        let gwKey = apiKey

        // Only launch background work if a deep engine is potentially available
        let canUseGatewayCheck = (mode == .gateway && !gwURL.trimmingCharacters(in: .whitespaces).isEmpty)
        let canUseLocalHarper = HarperBridge.isAvailable
        guard canUseGatewayCheck || canUseLocalHarper else {
            activeDeepEngine = ""
            return
        }

        deepCheckTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 180_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }

            // 1. In Gateway mode, check if LanguageTool (EN+DE) or host Harper is configured
            if canUseGatewayCheck,
               let remote = await self.client.checkGrammar(
                baseURL: gwURL,
                apiKey: gwKey,
                text: snapshot,
                language: lang,
                ignoredWords: ignored
               ) {
                guard !Task.isCancelled, self.inputText == snapshot else { return }
                let label = remote.engine == "languagetool" ? "LanguageTool" : "Harper"
                self.activeDeepEngine = label
                if !remote.hints.isEmpty {
                    self.localHints = HarperOutputParser.mergeHints(base: baseHints, deep: remote.hints)
                }
                return
            }

            // 2. Local offline Harper CLI (zero network, works in Offline & Direct modes too)
            if canUseLocalHarper {
                let harperHints = await HarperBridge.lintAsync(
                    text: snapshot,
                    language: lang,
                    ignoredWords: ignored
                )
                guard !Task.isCancelled, self.inputText == snapshot else { return }
                self.activeDeepEngine = (lang == .de || (lang == .auto && HarperOutputParser.looksLikelyGerman(snapshot))) ? "" : "Harper"
                if !harperHints.isEmpty {
                    self.localHints = HarperOutputParser.mergeHints(base: baseHints, deep: harperHints)
                }
            }
        }
    }

    func applyLocalHint(_ hint: LocalHint) {
        guard hint.isAutoFixable else { return }
        inputText = LocalChecker.apply(hint: hint, to: inputText)
        handleInputChanged()
    }

    func applyFirstAutoFixableHint() {
        guard let first = localHints.first(where: { $0.isAutoFixable }) else { return }
        applyLocalHint(first)
    }

    func fixAllLocal() {
        inputText = LocalChecker.applyAllAutoFixes(to: inputText, hints: localHints)
        handleInputChanged()
    }

    func applyAppProfileIfAvailable(for app: NSRunningApplication?) {
        guard rememberPerAppTone,
              let bundleId = app?.bundleIdentifier,
              let profile = appProfiles[bundleId] else {
            return
        }
        isApplyingAppProfile = true
        defer { isApplyingAppProfile = false }
        selectedLanguage = profile.language
        selectedFormality = profile.formality
        if RewriteMode.rewriteStyles.contains(profile.rewriteStyle) {
            lastRewriteStyle = profile.rewriteStyle
            if activePrimaryTab == .rewrite {
                selectedMode = profile.rewriteStyle
            }
        }
    }

    func recordAppProfileIfNeeded() {
        guard rememberPerAppTone,
              !isApplyingAppProfile,
              let bundleId = sourceApp?.bundleIdentifier,
              !bundleId.isEmpty else {
            return
        }
        let next = AppProfile(
            appName: sourceApp?.localizedName ?? bundleId.components(separatedBy: ".").last ?? bundleId,
            language: selectedLanguage,
            formality: selectedFormality,
            rewriteStyle: lastRewriteStyle
        )
        if appProfiles[bundleId] != next {
            appProfiles[bundleId] = next
        }
    }

    func removeAppProfile(bundleId: String) {
        appProfiles.removeValue(forKey: bundleId)
        if sourceApp?.bundleIdentifier == bundleId {
            selectedLanguage = .auto
            selectedFormality = .auto
            lastRewriteStyle = .rephrase
        }
    }

    func clearAppProfiles() {
        appProfiles.removeAll()
        selectedLanguage = .auto
        selectedFormality = .auto
        lastRewriteStyle = .rephrase
    }

    func isStoredSecret(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let keys = [apiKey, directAPIKey, deeplAPIKey] + Array(providerKeys.values)
        return keys.contains { raw in
            let k = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return !k.isEmpty && trimmed == k
        }
    }

    func ignoreWord(_ word: String) {
        addProtectedTerm(word)
    }

    func addProtectedTerm(_ raw: String) {
        let cleaned = GatewayClient.sanitizeProtectedTerms([raw])
        guard let term = cleaned.first else { return }
        let key = term.lowercased()
        if !protectedTerms.contains(where: { $0.lowercased() == key }) {
            protectedTerms = GatewayClient.sanitizeProtectedTerms(protectedTerms + [term])
        }
        ignoredWords.insert(key)
        NSSpellChecker.shared.learnWord(term)
        handleInputChanged()
    }

    func removeProtectedTerm(_ term: String) {
        let key = term.lowercased()
        protectedTerms.removeAll { $0.lowercased() == key }
        ignoredWords.remove(key)
        NSSpellChecker.shared.unlearnWord(term)
        handleInputChanged()
    }

    func clearIgnoredWords() {
        for word in protectedTerms {
            NSSpellChecker.shared.unlearnWord(word)
        }
        for word in ignoredWords {
            NSSpellChecker.shared.unlearnWord(word)
        }
        protectedTerms.removeAll()
        ignoredWords.removeAll()
        handleInputChanged()
    }

    func refreshClipboardImageState() {
        guard clipboardOCREnabled else {
            clipboardHasImage = false
            return
        }
        let currentCount = NSPasteboard.general.changeCount
        if lastExtractedClipboardChangeCount == currentCount {
            clipboardHasImage = false
            return
        }
        clipboardHasImage = ClipboardOCRService.hasClipboardImage()
    }

    func extractTextFromClipboardImage() async {
        guard clipboardOCREnabled, !isExtractingOCR else { return }
        let pbChangeCount = NSPasteboard.general.changeCount
        isExtractingOCR = true
        errorMessage = nil
        defer {
            isExtractingOCR = false
            refreshClipboardImageState()
        }
        do {
            let extracted = try await ClipboardOCRService.extractTextFromClipboard(
                preferredLanguages: languagePairArray.map(\.rawValue)
            )
            lastExtractedClipboardChangeCount = pbChangeCount
            clipboardHasImage = false
            archiveAndClearLastResult()
            inputText = extracted
            handleInputChanged()
        } catch ClipboardOCRError.noImage {
            errorMessage = t("err.ocrNoImage")
        } catch ClipboardOCRError.noTextFound {
            errorMessage = t("err.ocrNoText")
        } catch {
            errorMessage = t("err.ocrNoText")
        }
    }

    func loadFromClipboardAndRewrite() async {
        guard let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty else {
            errorMessage = "Clipboard is empty. Copy text first (⌘C) and try again."
            return
        }
        if isStoredSecret(clip) {
            errorMessage = "Your clipboard still holds a Lektor API key. Copy some text you want to rewrite first (⌘C)!"
            return
        }
        debounceTask?.cancel()
        inputText = clip
        localHints = activePrimaryTab == .fix
            ? LocalChecker.check(
                text: inputText,
                language: selectedLanguage,
                ignoredWords: ignoredWords
            )
            : []
        await runRewrite()
    }


    func runRewrite(forceDefaultEngine: Bool = false) async {
        let snapshot = inputText
        let trimmed = snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if snapshot.count > LektorLimits.maxAIInputChars {
            errorMessage = "Input is \(snapshot.count) characters (AI limit: \(LektorLimits.maxAIInputChars)). Select a shorter section for fast, accurate results."
            return
        }

        let activeRoute: ActionRoute = forceDefaultEngine ? .inherit : routeForTab(activePrimaryTab)
        let effective: ActionRoute = forceDefaultEngine
            ? (connectionMode == .offline ? .offline : .inherit)
            : effectiveRoute(for: activePrimaryTab)
        if effective == .offline && activePrimaryTab == .fix {
            if localHints.isEmpty {
                localHints = LocalChecker.check(
                    text: snapshot,
                    language: selectedLanguage,
                    ignoredWords: ignoredWords
                )
            }
            if localHints.contains(where: { $0.isAutoFixable }) {
                fixAllLocal()
            } else {
                errorMessage = nil
                lastResult = RewriteResponsePayload(
                    requestId: UUID().uuidString,
                    mode: RewriteMode.fixGrammar.rawValue,
                    language: selectedLanguage.rawValue,
                    provider: "offline",
                    fallbackFrom: nil,
                    model: activeDeepEngine.isEmpty ? "0 ms" : activeDeepEngine,
                    originalText: snapshot,
                    rewrittenText: snapshot,
                    changed: false,
                    diffs: [DiffOp(op: "equal", text: snapshot)],
                    explanations: nil,
                    latencyMs: 0
                )
            }
            return
        }
        if activeRoute == .offline {
            errorMessage = "This action requires an AI provider. Choose an engine in Settings."
            return
        }

        if activeRoute == .deepl {
            let key = deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                errorMessage = "Add your DeepL API key in Settings → Per-Action Routing to translate with DeepL."
                return
            }
            let gen = activeRewriteGeneration &+ 1
            activeRewriteGeneration = gen
            isLoading = true
            errorMessage = nil
            streamingText = ""
            defer {
                if activeRewriteGeneration == gen {
                    isLoading = false
                    streamingText = ""
                }
            }
            do {
                let res = try await client.translateDeepL(
                    apiKey: key,
                    baseURL: baseURL(for: .deepl),
                    text: snapshot,
                    language: selectedLanguage,
                    languagePair: languagePairArray,
                    formality: effectiveFormality,
                    protectedTerms: protectedTerms
                )
                if activeRewriteGeneration == gen && !Task.isCancelled && inputText == snapshot {
                    if let prev = lastResult {
                        history.insert(prev, at: 0)
                        if history.count > 5 { history = Array(history.prefix(5)) }
                    }
                    errorMessage = nil
                    showCleanResult = true
                    lastResult = res
                    lastRewrittenInput = trimmed
                }
                recordVerifiedIfNeeded(
                    for: "deepl",
                    fallbackMessage: key.hasSuffix(":fx") ? "Connected (Free :fx)" : "Connected (Pro)"
                )
            } catch is CancellationError {
                return
            } catch {
                if (error as NSError).code == NSURLErrorCancelled || Task.isCancelled {
                    return
                }
                clearVerified(for: "deepl")
                errorMessage = ErrorPresenter.describe(
                    error,
                    connectionMode: .direct,
                    directPreset: .custom,
                    providerOverride: "DeepL API"
                )
            }
            return
        }

        let effectivePreset = activeRoute.directPreset ?? directPreset
        let usingDirectOverride = (activeRoute.directPreset != nil)
        let usingGatewayOverride = (activeRoute == .gateway)
        let effectiveRouteKey: String = {
            if usingDirectOverride {
                return apiKey(for: activeRoute).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        if !usingDirectOverride && !usingGatewayOverride && connectionMode == .offline {
            errorMessage = ErrorPresenter.offlineModeMessage(for: selectedMode)
            return
        }

        if (usingDirectOverride || (!usingGatewayOverride && connectionMode == .direct)),
           effectivePreset.showsAPIKeyInput,
           effectivePreset != .custom {
            if effectiveRouteKey.isEmpty {
                errorMessage = ErrorPresenter.missingKeyMessage(for: effectivePreset)
                return
            }
        }

        let gen = activeRewriteGeneration &+ 1
        activeRewriteGeneration = gen
        isLoading = true
        errorMessage = nil
        streamFlushTask?.cancel()
        streamFlushTask = nil
        streamBuffer = ""
        streamingText = ""
        defer {
            if activeRewriteGeneration == gen {
                streamFlushTask?.cancel()
                streamFlushTask = nil
                streamBuffer = ""
                isLoading = false
                streamingText = ""
            }
        }

        let activeInstruction: String? = {
            guard activePrimaryTab == .rewrite else { return nil }
            let clean = GatewayClient.sanitizeInstruction(customInstruction)
            return clean.isEmpty ? nil : clean
        }()

        do {
            let res: RewriteResponsePayload
            if usingDirectOverride || (!usingGatewayOverride && connectionMode == .direct) {
                let routeBaseURL = usingDirectOverride
                    ? baseURL(for: activeRoute)
                    : (directBaseURL.isEmpty ? effectivePreset.defaultBaseURL : directBaseURL)
                let routeModel: String = {
                    if let ovModel = sessionEngineOverrides[activePrimaryTab]?.modelId, !ovModel.isEmpty {
                        return ovModel
                    }
                    if usingDirectOverride {
                        return model(for: activeRoute)
                    }
                    if !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return directModel
                    }
                    if effectivePreset == .ollama, let firstLocal = discoveredLocalServers.first, !firstLocal.recommendedModel.isEmpty {
                        return firstLocal.recommendedModel
                    }
                    return effectivePreset.defaultModel
                }()
                res = try await client.rewriteDirectStream(
                    preset: effectivePreset,
                    baseURL: routeBaseURL,
                    apiKey: effectiveRouteKey,
                    model: routeModel,
                    text: snapshot,
                    mode: selectedMode,
                    language: selectedLanguage,
                    languagePair: languagePairArray,
                    formality: effectiveFormality,
                    explain: explainChanges,
                    instruction: activeInstruction,
                    protectedTerms: protectedTerms
                ) { [weak self] delta in
                    self?.appendStreamingDelta(delta, generation: gen, snapshot: snapshot)
                }
            } else {
                let gwProv = effectiveGatewayProvider(for: activePrimaryTab)
                res = try await client.rewriteStream(
                    baseURL: gatewayURL,
                    apiKey: apiKey,
                    text: snapshot,
                    mode: selectedMode,
                    language: selectedLanguage,
                    languagePair: languagePairArray,
                    formality: effectiveFormality,
                    provider: gwProv.isEmpty ? nil : gwProv,
                    explain: explainChanges,
                    instruction: activeInstruction,
                    protectedTerms: protectedTerms
                ) { [weak self] delta in
                    self?.appendStreamingDelta(delta, generation: gen, snapshot: snapshot)
                }
            }
            if activeRewriteGeneration == gen && !Task.isCancelled && inputText == snapshot {
                if let prev = lastResult {
                    history.insert(prev, at: 0)
                    if history.count > 5 { history = Array(history.prefix(5)) }
                }
                errorMessage = nil
                showCleanResult = (res.mode == RewriteMode.translate.rawValue)
                lastResult = res
                lastRewrittenInput = trimmed
            }
            if usingDirectOverride {
                recordVerifiedIfNeeded(for: activeRoute.rawValue, fallbackMessage: "Connected")
            } else if usingGatewayOverride || connectionMode == .gateway {
                let count = providers.count
                let msg = count > 0 ? "Connected · \(count) \(count == 1 ? "provider" : "providers")" : "Connected"
                recordVerifiedIfNeeded(for: "gateway", fallbackMessage: msg)
            } else if connectionMode == .direct {
                recordVerifiedIfNeeded(for: "direct", fallbackMessage: "Connected")
            }
        } catch is CancellationError {
            return
        } catch {
            if (error as NSError).code == NSURLErrorCancelled || Task.isCancelled {
                return
            }
            if usingDirectOverride {
                clearVerified(for: activeRoute.rawValue)
            } else if usingGatewayOverride || connectionMode == .gateway {
                clearVerified(for: "gateway")
            } else if connectionMode == .direct {
                clearVerified(for: "direct")
            }
            let effectiveMode: ConnectionMode = usingGatewayOverride
                ? .gateway
                : (usingDirectOverride ? .direct : connectionMode)
            errorMessage = ErrorPresenter.describe(
                error,
                connectionMode: effectiveMode,
                directPreset: effectivePreset
            )
        }
    }

    var canRetryWithDefaultEngine: Bool {
        routeForTab(activePrimaryTab) != .inherit && connectionMode != .offline
    }

    func retryWithDefaultEngine() async {
        await runRewrite(forceDefaultEngine: true)
    }

    var alternateGatewayProvider: ProviderInfo? {
        guard connectionMode == .gateway else { return nil }
        let activeId = selectedProvider.isEmpty
            ? (providers.first(where: { $0.isDefault })?.id ?? "")
            : selectedProvider
        return providers.first { $0.id != activeId }
    }

    func retryWithProvider(_ providerId: String) async {
        selectedProvider = providerId
        await runRewrite(forceDefaultEngine: true)
    }

    func applyPreset(_ preset: StylePreset) {
        selectedMode = preset.mode
        selectedLanguage = preset.language
        selectedFormality = preset.formality
    }

    func saveCurrentAsPreset() {
        let name = "\(selectedMode.shortLabel) · \(selectedLanguage.rawValue.uppercased())"
            + (selectedFormality == .auto ? "" : " · \(selectedFormality.label)")
        guard !customPresets.contains(where: { $0.name == name }) else { return }
        let preset = StylePreset(
            id: UUID().uuidString,
            name: name,
            mode: selectedMode,
            language: selectedLanguage,
            formality: selectedFormality,
            isBuiltIn: false
        )
        customPresets.append(preset)
    }

    func deleteCustomPreset(id: String) {
        customPresets.removeAll { $0.id == id }
    }

    func archiveAndClearLastResult() {
        if let prev = lastResult {
            if history.first?.requestId != prev.requestId {
                history.insert(prev, at: 0)
                if history.count > 5 { history = Array(history.prefix(5)) }
            }
            lastResult = nil
        }
        errorMessage = nil
    }

    func restorePreviousFromHistory() {
        guard let prev = history.first else { return }
        history.removeFirst()
        lastResult = prev
    }

    func copyRewrittenToClipboard() {
        guard let text = lastResult?.rewrittenText else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        GlobalHotkeyManager.markOwnPasteboardWrite()
    }

    func applyToSourceApp(text: String) -> Bool {
        let ok = GlobalHotkeyManager.pasteInto(app: sourceApp, text: text)
        if !ok {
            errorMessage = "Copied to clipboard! To auto-paste, allow Lektor in System Settings → Privacy & Security → Accessibility."
        }
        return ok
    }
}
