import AppKit
import Foundation
import LektorCore

@MainActor
final class AppState: ObservableObject {
    @Published var connectionMode: ConnectionMode {
        didSet { if !isEditingSettings { UserDefaults.standard.set(connectionMode.rawValue, forKey: "lektor.connectionMode") } }
    }
    @Published var directPreset: DirectProviderPreset {
        didSet {
            if !isRestoringSettings {
                directAPIKey = providerKeys[directPreset.rawValue] ?? ""
            }
            if !isEditingSettings {
                UserDefaults.standard.set(directPreset.rawValue, forKey: "lektor.directPreset")
            }
        }
    }
    @Published var directAPIKey: String {
        didSet {
            if !isRestoringSettings {
                providerKeys[directPreset.rawValue] = directAPIKey
            }
            if !isEditingSettings { scheduleSecretSave() }
        }
    }
    @Published var directBaseURL: String {
        didSet { if !isEditingSettings { UserDefaults.standard.set(directBaseURL, forKey: "lektor.directBaseURL") } }
    }
    @Published var directModel: String {
        didSet { if !isEditingSettings { UserDefaults.standard.set(directModel, forKey: "lektor.directModel") } }
    }
    /// Optional per-pillar routing overrides (all default to `.inherit` so basic Settings stays simple).
    @Published var fixRoute: ActionRoute {
        didSet { if !isEditingSettings { UserDefaults.standard.set(fixRoute.rawValue, forKey: "lektor.route.fix") } }
    }
    @Published var rewriteRoute: ActionRoute {
        didSet { if !isEditingSettings { UserDefaults.standard.set(rewriteRoute.rawValue, forKey: "lektor.route.rewrite") } }
    }
    @Published var translateRoute: ActionRoute {
        didSet { if !isEditingSettings { UserDefaults.standard.set(translateRoute.rawValue, forKey: "lektor.route.translate") } }
    }
    @Published var deeplAPIKey: String {
        didSet {
            if !isRestoringSettings {
                providerKeys["deepl"] = deeplAPIKey
            }
            if !isEditingSettings { scheduleSecretSave() }
        }
    }
    /// Per-provider API keys (`gemini`, `claude`, `openai`, `mistral`, `custom`, `deepl`), encrypted in one Keychain bundle.
    @Published var providerKeys: [String: String] = [:] {
        didSet { if !isEditingSettings { scheduleSecretSave() } }
    }
    /// Optional custom base URLs for routed providers (`ollama`, `custom`).
    @Published var routeBaseURLs: [String: String] = [:] {
        didSet {
            if !isEditingSettings, let data = try? JSONEncoder().encode(routeBaseURLs) {
                UserDefaults.standard.set(data, forKey: "lektor.routeBaseURLs")
            }
        }
    }
    enum RouteTestStatus: Equatable {
        case idle
        case testing
        case ok(String)
        case failed(String)
    }
    @Published var routeTestStatus: [String: RouteTestStatus] = [:]
    @Published var discoveredLocalServers: [DiscoveredLocalServer] = []
    @Published var isDetectingLocalAI: Bool = false
    @Published var localAIStatusText: String = ""
    @Published var showPerActionRouting: Bool = false
    @Published var showOnboarding: Bool {
        didSet { UserDefaults.standard.set(!showOnboarding, forKey: "lektor.onboarded") }
    }
    @Published var gatewayURL: String {
        didSet { if !isEditingSettings { UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL") } }
    }
    @Published var apiKey: String {
        didSet { if !isEditingSettings { scheduleSecretSave() } }
    }
    @Published var customPresets: [StylePreset] {
        didSet {
            if let data = try? JSONEncoder().encode(customPresets) {
                UserDefaults.standard.set(data, forKey: "lektor.customPresets")
            }
        }
    }

    var allPresets: [StylePreset] {
        StylePreset.builtInDefaults + customPresets
    }
    @Published var liveAIEnabled: Bool {
        didSet { if !isEditingSettings { UserDefaults.standard.set(liveAIEnabled, forKey: "lektor.liveAIEnabled") } }
    }
    /// When false (default), clicking outside Lektor smoothly auto-hides the HUD (Spotlight/Raycast style).
    /// Click the header pin icon to keep Lektor floating on top while switching apps.
    @Published var isPinned: Bool {
        didSet { UserDefaults.standard.set(isPinned, forKey: "lektor.isPinned") }
    }

    @Published var selectedMode: RewriteMode = .fixGrammar {
        didSet {
            if RewriteMode.rewriteStyles.contains(selectedMode) {
                lastRewriteStyle = selectedMode
            }
        }
    }
    @Published var lastRewriteStyle: RewriteMode = .rephrase
    @Published var selectedLanguage: LanguageCode = .auto
    @Published var selectedFormality: FormalityLevel = .auto

    /// Screen-adaptive HUD geometry (recomputed automatically per active monitor:
    /// compact laptop vs standard desktop vs large 27"–32" external display).
    @Published var panelWidth: CGFloat = 588
    @Published var editorHeight: CGFloat = 100
    @Published var resultMaxHeight: CGFloat = 175

    func adaptLayout(for screen: NSScreen?) {
        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetWidth: CGFloat
        let targetEditor: CGFloat
        let targetResultMax: CGFloat

        if visible.width <= 1520 {
            targetWidth = 552
            targetEditor = 92
            targetResultMax = 150
        } else if visible.width <= 2040 {
            targetWidth = 588
            targetEditor = 100
            targetResultMax = 175
        } else {
            targetWidth = 640
            targetEditor = 112
            targetResultMax = 215
        }

        let clampedWidth = max(420, min(targetWidth, visible.width - 32))
        if abs(panelWidth - clampedWidth) > 1 { panelWidth = clampedWidth }
        if abs(editorHeight - targetEditor) > 1 { editorHeight = targetEditor }
        if abs(resultMaxHeight - targetResultMax) > 1 { resultMaxHeight = targetResultMax }
    }
    @Published var selectedProvider: String = ""

    enum SaveFeedback: Equatable {
        case none, saved, failed
    }
    @Published var settingsSaveFeedback: SaveFeedback = .none

    enum UpdateUIStatus: Equatable {
        case idle
        case checking
        case upToDate
        case available(ReleaseInfo)
        case installing(version: String)
        case installReady(version: String, url: URL)
        case failed(String)
    }
    @Published var updateStatus: UpdateUIStatus = .idle

    func checkForUpdates() {
        switch updateStatus {
        case .checking, .installing:
            return
        default:
            break
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.6.8"
        updateStatus = .checking
        Task {
            let result = await UpdateChecker.checkLatest(currentVersion: current)
            switch result {
            case .upToDate:
                updateStatus = .upToDate
            case let .updateAvailable(info):
                updateStatus = .available(info)
            case let .failed(reason):
                updateStatus = .failed(reason)
            }
        }
    }

    func installUpdate(_ release: ReleaseInfo) {
        if release.zipURL == nil || release.checksumsURL == nil {
            NSWorkspace.shared.open(release.url)
            return
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.6.8"
        updateStatus = .installing(version: release.version)
        Task {
            do {
                let stagedApp = try await UpdateChecker.downloadAndVerifyAppBundle(
                    release: release,
                    currentVersion: current
                )
                let targetApp = Bundle.main.bundleURL
                let parentDir = targetApp.deletingLastPathComponent()
                let isAppBundle = targetApp.pathExtension == "app"
                if isAppBundle && FileManager.default.isWritableFile(atPath: parentDir.path) {
                    _ = try FileManager.default.replaceItemAt(
                        targetApp,
                        withItemAt: stagedApp,
                        backupItemName: nil,
                        options: []
                    )
                    // Clean up temporary staging folder (parent of extracted/)
                    let stagingRoot = stagedApp.deletingLastPathComponent().deletingLastPathComponent()
                    try? FileManager.default.removeItem(at: stagingRoot)

                    let relaunch = Process()
                    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                    relaunch.arguments = ["-c", "sleep 0.4; open -n \"$1\"", "_", targetApp.path]
                    relaunch.standardOutput = FileHandle.nullDevice
                    relaunch.standardError = FileHandle.nullDevice
                    try? relaunch.run()
                    NSApp.terminate(nil)
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([stagedApp])
                    updateStatus = .installReady(version: release.version, url: stagedApp)
                }
            } catch {
                updateStatus = .failed(error.localizedDescription)
            }
        }
    }

    var activePrimaryTab: PrimaryTab {
        selectedMode.primaryTab
    }

    /// Maps Formal -> German Sie and Casual -> German du automatically during Rewrite,
    /// eliminating contradictory controls while keeping explicit register control in Translate.
    var effectiveFormality: FormalityLevel {
        switch selectedMode {
        case .professional: return .formal
        case .casual: return .informal
        case .translate: return selectedFormality
        default: return .auto
        }
    }

    func selectPrimaryTab(_ tab: PrimaryTab) {
        switch tab {
        case .fix:
            selectedMode = .fixGrammar
        case .rewrite:
            selectedMode = lastRewriteStyle
        case .translate:
            selectedMode = .translate
        }
    }

    @Published var providers: [ProviderInfo] = []
    @Published var inputText: String = ""
    @Published var customInstruction: String = ""
    @Published var localHints: [LocalHint] = []
    @Published var activeDeepEngine: String = ""
    @Published var streamingText: String = ""
    @Published var lastResult: RewriteResponsePayload?
    @Published var explainChanges: Bool = false
    /// In-memory only (zero disk retention, cleared on quit). Stores last 5 rewrites.
    @Published var history: [RewriteResponsePayload] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var showSettings: Bool = false
    @Published var showShortcutGuide: Bool = false
    @Published var copiedFeedback: Bool = false
    @Published var showCleanResult: Bool = false
    @Published var measuredContentHeight: CGFloat = 340
    @Published var sourceApp: NSRunningApplication?
    @Published var ignoredWords: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(ignoredWords).sorted(), forKey: "lektor.ignoredWords")
        }
    }
    /// Case-preserved protected glossary terms (never flagged locally & never altered/translated by AI).
    @Published var protectedTerms: [String] {
        didSet {
            UserDefaults.standard.set(protectedTerms, forKey: "lektor.protectedTerms")
        }
    }
    /// Per-app register memory (keyed strictly by bundleIdentifier, stored locally only).
    @Published var rememberPerAppTone: Bool {
        didSet { if !isEditingSettings { UserDefaults.standard.set(rememberPerAppTone, forKey: "lektor.rememberPerAppTone") } }
    }
    @Published var appProfiles: [String: AppProfile] {
        didSet {
            if let data = try? JSONEncoder().encode(appProfiles) {
                UserDefaults.standard.set(data, forKey: "lektor.appProfiles")
            }
        }
    }
    private var isApplyingAppProfile = false
    /// Suppresses SwiftUI `.onChange` duplicate triggers during atomic global hotkey capture (`⌥⌘L`, `⌃⌥R`, `⌃⌥T`).
    var isApplyingHotkeyCapture = false
    /// Explicit Settings draft mode: edits made in Settings only persist when Save (`✓`) is clicked; Cancel reverts.
    private(set) var isEditingSettings = false
    private var isRestoringSettings = false

    private struct SettingsSnapshot {
        let connectionMode: ConnectionMode
        let gatewayURL: String
        let apiKey: String
        let directPreset: DirectProviderPreset
        let directAPIKey: String
        let directBaseURL: String
        let directModel: String
        let fixRoute: ActionRoute
        let rewriteRoute: ActionRoute
        let translateRoute: ActionRoute
        let deeplAPIKey: String
        let providerKeys: [String: String]
        let routeBaseURLs: [String: String]
        let liveAIEnabled: Bool
        let rememberPerAppTone: Bool
    }
    private var settingsSnapshot: SettingsSnapshot?

    func beginEditingSettings() {
        if !isEditingSettings {
            settingsSnapshot = SettingsSnapshot(
                connectionMode: connectionMode,
                gatewayURL: gatewayURL,
                apiKey: apiKey,
                directPreset: directPreset,
                directAPIKey: directAPIKey,
                directBaseURL: directBaseURL,
                directModel: directModel,
                fixRoute: fixRoute,
                rewriteRoute: rewriteRoute,
                translateRoute: translateRoute,
                deeplAPIKey: deeplAPIKey,
                providerKeys: providerKeys,
                routeBaseURLs: routeBaseURLs,
                liveAIEnabled: liveAIEnabled,
                rememberPerAppTone: rememberPerAppTone
            )
            isEditingSettings = true
        }
        routeTestStatus = [:]
        settingsSaveFeedback = .none
        showShortcutGuide = false
        if hasCustomActionRoutes {
            showPerActionRouting = true
        }
        showSettings = true
    }

    func cancelSettings() {
        if let snap = settingsSnapshot {
            isRestoringSettings = true
            connectionMode = snap.connectionMode
            gatewayURL = snap.gatewayURL
            apiKey = snap.apiKey
            directPreset = snap.directPreset
            directAPIKey = snap.directAPIKey
            directBaseURL = snap.directBaseURL
            directModel = snap.directModel
            fixRoute = snap.fixRoute
            rewriteRoute = snap.rewriteRoute
            translateRoute = snap.translateRoute
            deeplAPIKey = snap.deeplAPIKey
            providerKeys = snap.providerKeys
            routeBaseURLs = snap.routeBaseURLs
            liveAIEnabled = snap.liveAIEnabled
            rememberPerAppTone = snap.rememberPerAppTone
            isRestoringSettings = false
        }
        settingsSnapshot = nil
        isEditingSettings = false
        routeTestStatus = [:]
        showSettings = false
        showOnboarding = false
    }

    func commitSettings() -> String? {
        if connectionMode == .gateway {
            let raw = gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let u = URL(string: raw), let s = u.scheme?.lowercased(), (s == "http" || s == "https"), u.host != nil else {
                return "Invalid Gateway URL — enter a valid http:// or https:// address in Settings."
            }
        } else if connectionMode == .direct && !directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let raw = directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let u = URL(string: raw), let s = u.scheme?.lowercased(), (s == "http" || s == "https"), u.host != nil else {
                return "Invalid Base URL — enter a valid http:// or https:// address in Settings."
            }
        }
        for route in activeRoutedProviders where route.needsBaseURL {
            let raw = baseURL(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                guard let u = URL(string: raw), let s = u.scheme?.lowercased(), (s == "http" || s == "https"), u.host != nil else {
                    return "Invalid \(route.label) URL — enter a valid http:// or https:// address."
                }
            }
        }

        // Persist all Settings values atomically to UserDefaults + single Keychain bundle
        UserDefaults.standard.set(connectionMode.rawValue, forKey: "lektor.connectionMode")
        UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL")
        UserDefaults.standard.set(directPreset.rawValue, forKey: "lektor.directPreset")
        UserDefaults.standard.set(directBaseURL, forKey: "lektor.directBaseURL")
        UserDefaults.standard.set(directModel, forKey: "lektor.directModel")
        UserDefaults.standard.set(fixRoute.rawValue, forKey: "lektor.route.fix")
        UserDefaults.standard.set(rewriteRoute.rawValue, forKey: "lektor.route.rewrite")
        UserDefaults.standard.set(translateRoute.rawValue, forKey: "lektor.route.translate")
        UserDefaults.standard.set(liveAIEnabled, forKey: "lektor.liveAIEnabled")
        UserDefaults.standard.set(rememberPerAppTone, forKey: "lektor.rememberPerAppTone")
        if let data = try? JSONEncoder().encode(routeBaseURLs) {
            UserDefaults.standard.set(data, forKey: "lektor.routeBaseURLs")
        }

        settingsSnapshot = nil
        isEditingSettings = false
        flushSecretsNow()
        showSettings = false
        showOnboarding = false
        return nil
    }

    /// Unique non-default, non-offline routes selected in Per-Action Routing (Fix -> Rewrite -> Translate).
    var activeRoutedProviders: [ActionRoute] {
        var result: [ActionRoute] = []
        for route in [fixRoute, rewriteRoute, translateRoute] {
            guard route != .inherit, route != .offline else { continue }
            if !result.contains(route) {
                result.append(route)
            }
        }
        return result
    }

    func apiKey(for route: ActionRoute) -> String {
        if route == .deepl {
            return deeplAPIKey
        }
        if let preset = route.directPreset {
            if let mapped = providerKeys[preset.rawValue], !mapped.isEmpty {
                return mapped
            }
            if preset == directPreset {
                return directAPIKey
            }
        }
        return providerKeys[route.rawValue] ?? ""
    }

    func setAPIKey(_ value: String, for route: ActionRoute) {
        if route == .deepl {
            deeplAPIKey = value
            return
        }
        let keyId = route.directPreset?.rawValue ?? route.rawValue
        providerKeys[keyId] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directAPIKey = value
            isRestoringSettings = false
        }
    }

    func baseURL(for route: ActionRoute) -> String {
        if let custom = routeBaseURLs[route.rawValue], !custom.isEmpty {
            return custom
        }
        if route.directPreset == directPreset && !directBaseURL.isEmpty {
            return directBaseURL
        }
        return route.directPreset?.defaultBaseURL ?? ""
    }

    func setBaseURL(_ value: String, for route: ActionRoute) {
        routeBaseURLs[route.rawValue] = value
        if route.directPreset == directPreset {
            directBaseURL = value
        }
    }

    func testProviderRoute(_ route: ActionRoute) {
        let keyId = route.rawValue
        routeTestStatus[keyId] = .testing
        let keyVal = apiKey(for: route)
        let urlVal = baseURL(for: route)
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            routeTestStatus[keyId] = res.ok ? .ok(res.message) : .failed(res.message)
        }
    }

    func testDirectProvider() {
        routeTestStatus["direct"] = .testing
        let route = ActionRoute(rawValue: directPreset.rawValue) ?? .custom
        let keyVal = directAPIKey
        let urlVal = directBaseURL
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            routeTestStatus["direct"] = res.ok ? .ok(res.message) : .failed(res.message)
        }
    }

    var wordCount: Int {
        inputText.split(whereSeparator: { $0.isWhitespace }).count
    }

    var charCount: Int {
        inputText.count
    }

    var isNearAILimit: Bool {
        charCount > LektorLimits.warnAIInputChars && charCount <= LektorLimits.maxAIInputChars
    }

    var isOverAILimit: Bool {
        charCount > LektorLimits.maxAIInputChars
    }

    /// True when the active tab relies on AI (Rewrite / Translate) and no AI engine is configured yet.
    var needsAIConnectionNotice: Bool {
        guard activePrimaryTab != .fix else { return false }
        let activeRoute = routeForTab(activePrimaryTab)
        if activeRoute == .deepl {
            return deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if let preset = activeRoute.directPreset {
            if preset.showsAPIKeyInput && preset != .custom {
                return apiKey(for: activeRoute).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return false
        }
        if connectionMode == .offline { return true }
        if connectionMode == .direct,
           directPreset.showsAPIKeyInput,
           directPreset != .custom,
           directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    var aiConnectionNoticeText: String {
        let activeRoute = routeForTab(activePrimaryTab)
        if activeRoute == .deepl {
            return "Add your DeepL API key in Settings → Per-Action Routing to translate with DeepL."
        }
        if let preset = activeRoute.directPreset {
            return ErrorPresenter.missingKeyMessage(for: preset)
        }
        if connectionMode == .offline {
            return ErrorPresenter.offlineModeMessage(for: selectedMode)
        }
        return ErrorPresenter.missingKeyMessage(for: directPreset)
    }

    private let client = GatewayClient()
    private var debounceTask: Task<Void, Never>?
    private var deepCheckTask: Task<Void, Never>?
    private var activeRewriteTask: Task<Void, Never>?
    private var secretSaveTask: Task<Void, Never>?
    private var lastPersistedSecrets = LektorSecretBundle()
    private var lastRewrittenInput: String = ""

    private func scheduleSecretSave() {
        secretSaveTask?.cancel()
        secretSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.flushSecretsNow()
        }
    }

    func flushSecretsNow() {
        secretSaveTask?.cancel()
        secretSaveTask = nil
        var cleanMap: [String: String] = [:]
        for (k, v) in providerKeys {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { cleanMap[k] = t }
        }
        let cleanDirect = directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDirect.isEmpty { cleanMap[directPreset.rawValue] = cleanDirect }
        let cleanDeepL = deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDeepL.isEmpty { cleanMap["deepl"] = cleanDeepL }

        let current = LektorSecretBundle(
            gateway: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            direct: cleanDirect,
            deepl: cleanDeepL,
            providerKeys: cleanMap
        )
        guard current != lastPersistedSecrets else { return }
        if KeychainStore.saveBundle(current) {
            lastPersistedSecrets = current
        }
    }

    init() {
        let savedGatewayURL = UserDefaults.standard.string(forKey: "lektor.gatewayURL") ?? "http://127.0.0.1:8090"
        let secrets = KeychainStore.loadBundle()
        let savedPreset: DirectProviderPreset = {
            if let rawPreset = UserDefaults.standard.string(forKey: "lektor.directPreset"),
               let preset = DirectProviderPreset(rawValue: rawPreset) {
                return preset
            }
            return .gemini
        }()
        var seededMap: [String: String] = [:]
        for (k, v) in secrets.providerKeys {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { seededMap[k] = t }
        }
        if seededMap[savedPreset.rawValue] == nil && !secrets.direct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            seededMap[savedPreset.rawValue] = secrets.direct.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if seededMap["deepl"] == nil && !secrets.deepl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            seededMap["deepl"] = secrets.deepl.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        self.lastPersistedSecrets = LektorSecretBundle(
            gateway: secrets.gateway.trimmingCharacters(in: .whitespacesAndNewlines),
            direct: secrets.direct.trimmingCharacters(in: .whitespacesAndNewlines),
            deepl: secrets.deepl.trimmingCharacters(in: .whitespacesAndNewlines),
            providerKeys: seededMap
        )
        let savedAPIKey = secrets.gateway
        self.gatewayURL = savedGatewayURL
        self.apiKey = savedAPIKey

        if let rawMode = UserDefaults.standard.string(forKey: "lektor.connectionMode"),
           let mode = ConnectionMode(rawValue: rawMode) {
            self.connectionMode = mode
        } else {
            self.connectionMode = .gateway
        }

        self.directPreset = savedPreset
        let savedDirectKey = seededMap[savedPreset.rawValue] ?? secrets.direct
        self.directAPIKey = savedDirectKey
        self.directBaseURL = UserDefaults.standard.string(forKey: "lektor.directBaseURL") ?? ""
        self.directModel = UserDefaults.standard.string(forKey: "lektor.directModel") ?? ""
        self.fixRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.fix") ?? "") ?? .inherit
        self.rewriteRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.rewrite") ?? "") ?? .inherit
        self.translateRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.translate") ?? "") ?? .inherit
        self.deeplAPIKey = seededMap["deepl"] ?? secrets.deepl
        self.providerKeys = seededMap
        if let urlData = UserDefaults.standard.data(forKey: "lektor.routeBaseURLs"),
           let decodedURLs = try? JSONDecoder().decode([String: String].self, from: urlData) {
            self.routeBaseURLs = decodedURLs
        } else {
            self.routeBaseURLs = [:]
        }

        if let data = UserDefaults.standard.data(forKey: "lektor.customPresets"),
           let decoded = try? JSONDecoder().decode([StylePreset].self, from: data) {
            self.customPresets = decoded
        } else {
            self.customPresets = []
        }

        let alreadyOnboarded = UserDefaults.standard.bool(forKey: "lektor.onboarded")
        self.showOnboarding = !alreadyOnboarded && savedAPIKey.isEmpty && savedDirectKey.isEmpty

        if UserDefaults.standard.object(forKey: "lektor.liveAIEnabled") == nil {
            self.liveAIEnabled = false
        } else {
            self.liveAIEnabled = UserDefaults.standard.bool(forKey: "lektor.liveAIEnabled")
        }
        self.isPinned = UserDefaults.standard.bool(forKey: "lektor.isPinned")
        let savedIgnored = UserDefaults.standard.stringArray(forKey: "lektor.ignoredWords") ?? []
        let savedTerms = UserDefaults.standard.stringArray(forKey: "lektor.protectedTerms")
        let mergedTerms = GatewayClient.sanitizeProtectedTerms(savedTerms ?? savedIgnored)
        self.protectedTerms = mergedTerms
        self.ignoredWords = Set(savedIgnored.map { $0.lowercased() }).union(mergedTerms.map { $0.lowercased() })

        if UserDefaults.standard.object(forKey: "lektor.rememberPerAppTone") == nil {
            self.rememberPerAppTone = true
        } else {
            self.rememberPerAppTone = UserDefaults.standard.bool(forKey: "lektor.rememberPerAppTone")
        }
        if let data = UserDefaults.standard.data(forKey: "lektor.appProfiles"),
           let decoded = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            self.appProfiles = decoded
        } else {
            self.appProfiles = [:]
        }
    }

    func refreshProviders() async {
        guard connectionMode == .gateway else {
            errorMessage = nil
            return
        }
        do {
            let fetched = try await client.fetchProviders(baseURL: gatewayURL, apiKey: apiKey)
            providers = fetched
            if selectedProvider.isEmpty, let def = fetched.first(where: { $0.isDefault }) {
                selectedProvider = def.id
            }
            errorMessage = nil
        } catch {
            errorMessage = ErrorPresenter.describe(
                error,
                connectionMode: connectionMode,
                directPreset: directPreset
            )
        }
    }

    /// Multi-speed live pipeline:
    /// 1) Instant (<5ms) offline LektorCore + NSSpellChecker hints
    /// 2) Fast (~180ms debounced) offline deep grammar pass (local Harper CLI and/or Gateway LanguageTool)
    /// 3) Optional 450ms debounced AI rewrite with automatic cancellation of stale requests
    func handleInputChanged(forceAI: Bool = false) {
        // Speed 1: Instant local spelling/grammar hints (<5ms, zero API calls) — strictly on the Fix tab.
        // Skip on Rewrite/Translate (avoids false hints when translating between EN ⇄ DE) and huge pastes (>12k chars).
        deepCheckTask?.cancel()
        if activePrimaryTab != .fix || inputText.count > LektorLimits.maxLocalCheckChars {
            localHints = []
            activeDeepEngine = ""
        } else {
            let baseHints = LocalChecker.check(
                text: inputText,
                language: selectedLanguage,
                ignoredWords: ignoredWords
            )
            localHints = baseHints
            scheduleDeepOfflineGrammar(snapshot: inputText, baseHints: baseHints)
        }

        // Cancel any previous pending AI debounce task
        debounceTask?.cancel()

        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            archiveAndClearLastResult()
            errorMessage = nil
            lastRewrittenInput = ""
            return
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
        guard !trimmed.isEmpty,
              !isOverAILimit,
              !needsAIConnectionNotice,
              connectionMode != .offline else {
            return
        }

        // Fix tab is strictly local-first (0 ms + Harper) and NEVER auto-runs AI unless Live AI is ON.
        // Rewrite & Translate are AI-driven, so switching style/language/tone refreshes automatically.
        if activePrimaryTab == .fix && !liveAIEnabled {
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

    /// Cancels any stale in-flight AI request and starts a fresh one immediately (zero duplicate calls).
    func triggerImmediateAI() {
        debounceTask?.cancel()
        activeRewriteTask?.cancel()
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
    }

    func clearAppProfiles() {
        appProfiles.removeAll()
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

    func loadFromClipboardAndRewrite() async {
        guard let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty else {
            errorMessage = "Clipboard is empty. Copy text first (⌘C) and try again."
            return
        }
        if !apiKey.isEmpty && clip.trimmingCharacters(in: .whitespacesAndNewlines) == apiKey {
            errorMessage = "Your clipboard still holds your Lektor API key. Copy some text you want to rewrite first (⌘C)!"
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

    func routeForTab(_ tab: PrimaryTab) -> ActionRoute {
        switch tab {
        case .fix: return fixRoute
        case .rewrite: return rewriteRoute
        case .translate: return translateRoute
        }
    }

    var hasCustomActionRoutes: Bool {
        fixRoute != .inherit || rewriteRoute != .inherit || translateRoute != .inherit
    }

    var detectedLocalModels: [String] {
        discoveredLocalServers.flatMap(\.models)
    }

    func detectLocalAI(autoApply: Bool = true) {
        guard !isDetectingLocalAI else { return }
        isDetectingLocalAI = true
        localAIStatusText = "Scanning 127.0.0.1…"
        Task {
            let found = await LocalAIDiscovery.discoverLocalServers()
            discoveredLocalServers = found
            isDetectingLocalAI = false
            guard let first = found.first else {
                localAIStatusText = "No local Ollama / LM Studio / MLX detected"
                return
            }
            if autoApply {
                connectionMode = .direct
                directPreset = first.id == "ollama" ? .ollama : .custom
                directBaseURL = first.baseURL
                if !first.recommendedModel.isEmpty {
                    directModel = first.recommendedModel
                }
            }
            let count = first.models.count
            localAIStatusText = "Found \(first.label) (\(count) model\(count == 1 ? "" : "s"))"
        }
    }

    func runRewrite() async {
        let snapshot = inputText
        let trimmed = snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if snapshot.count > LektorLimits.maxAIInputChars {
            errorMessage = "Input is \(snapshot.count) characters (AI limit: \(LektorLimits.maxAIInputChars)). Select a shorter section for fast, accurate results."
            return
        }

        let activeRoute = routeForTab(activePrimaryTab)
        if activeRoute == .offline {
            if !localHints.isEmpty {
                fixAllLocal()
            } else {
                errorMessage = "Fix is set to Offline Only (0 ms + Harper) in Settings → Per-Action Routing."
            }
            return
        }

        if activeRoute == .deepl {
            let key = deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                errorMessage = "Add your DeepL API key in Settings → Per-Action Routing to translate with DeepL."
                return
            }
            isLoading = true
            errorMessage = nil
            streamingText = ""
            defer {
                isLoading = false
                streamingText = ""
            }
            do {
                let res = try await client.translateDeepL(
                    apiKey: key,
                    text: snapshot,
                    language: selectedLanguage,
                    formality: effectiveFormality,
                    protectedTerms: protectedTerms
                )
                if inputText == snapshot {
                    if let prev = lastResult {
                        history.insert(prev, at: 0)
                        if history.count > 5 { history = Array(history.prefix(5)) }
                    }
                    errorMessage = nil
                    showCleanResult = true
                    lastResult = res
                    lastRewrittenInput = trimmed
                }
            } catch is CancellationError {
                return
            } catch {
                if (error as NSError).code == NSURLErrorCancelled || Task.isCancelled {
                    return
                }
                errorMessage = "DeepL translation failed (\(error.localizedDescription)). Check your DeepL API key."
            }
            return
        }

        let effectivePreset = activeRoute.directPreset ?? directPreset
        let usingDirectOverride = (activeRoute.directPreset != nil)
        let effectiveRouteKey: String = {
            if usingDirectOverride {
                return apiKey(for: activeRoute).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        if !usingDirectOverride && connectionMode == .offline {
            errorMessage = ErrorPresenter.offlineModeMessage(for: selectedMode)
            return
        }

        if (usingDirectOverride || connectionMode == .direct),
           effectivePreset.showsAPIKeyInput,
           effectivePreset != .custom {
            if effectiveRouteKey.isEmpty {
                errorMessage = ErrorPresenter.missingKeyMessage(for: effectivePreset)
                return
            }
        }

        isLoading = true
        errorMessage = nil
        streamingText = ""
        defer {
            isLoading = false
            streamingText = ""
        }

        let activeInstruction: String? = {
            guard activePrimaryTab == .rewrite else { return nil }
            let clean = GatewayClient.sanitizeInstruction(customInstruction)
            return clean.isEmpty ? nil : clean
        }()

        do {
            let res: RewriteResponsePayload
            if usingDirectOverride || connectionMode == .direct {
                let isSameAsPrimary = (effectivePreset == directPreset)
                let routeBaseURL = usingDirectOverride
                    ? baseURL(for: activeRoute)
                    : (directBaseURL.isEmpty ? effectivePreset.defaultBaseURL : directBaseURL)
                let routeModel: String = {
                    if isSameAsPrimary && !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return directModel
                    }
                    if effectivePreset == .ollama, let firstOllama = discoveredLocalServers.first(where: { $0.id == "ollama" }), !firstOllama.recommendedModel.isEmpty {
                        return firstOllama.recommendedModel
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
                    formality: effectiveFormality,
                    explain: explainChanges,
                    instruction: activeInstruction,
                    protectedTerms: protectedTerms
                ) { [weak self] delta in
                    guard let self, self.inputText == snapshot else { return }
                    self.streamingText += delta
                }
            } else {
                res = try await client.rewriteStream(
                    baseURL: gatewayURL,
                    apiKey: apiKey,
                    text: snapshot,
                    mode: selectedMode,
                    language: selectedLanguage,
                    formality: effectiveFormality,
                    provider: selectedProvider.isEmpty ? nil : selectedProvider,
                    explain: explainChanges,
                    instruction: activeInstruction,
                    protectedTerms: protectedTerms
                ) { [weak self] delta in
                    guard let self, self.inputText == snapshot else { return }
                    self.streamingText += delta
                }
            }
            if inputText == snapshot {
                if let prev = lastResult {
                    history.insert(prev, at: 0)
                    if history.count > 5 { history = Array(history.prefix(5)) }
                }
                errorMessage = nil
                showCleanResult = (res.mode == RewriteMode.translate.rawValue)
                lastResult = res
                lastRewrittenInput = trimmed
            }
        } catch is CancellationError {
            return
        } catch {
            if (error as NSError).code == NSURLErrorCancelled || Task.isCancelled {
                return
            }
            errorMessage = ErrorPresenter.describe(
                error,
                connectionMode: connectionMode,
                directPreset: directPreset
            )
        }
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
        await runRewrite()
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
    }

    func applyToSourceApp(text: String) -> Bool {
        let ok = GlobalHotkeyManager.pasteInto(app: sourceApp, text: text)
        if !ok {
            errorMessage = "Copied to clipboard! To auto-paste, allow Lektor in System Settings → Privacy & Security → Accessibility."
        }
        return ok
    }
}
