import AppKit
import CryptoKit
import Foundation
import LektorCore
import ServiceManagement

@MainActor
final class AppState: ObservableObject {
    @Published var connectionMode: ConnectionMode {
        didSet { if !isEditingSettings { UserDefaults.standard.set(connectionMode.rawValue, forKey: "lektor.connectionMode") } }
    }
    @Published var directPreset: DirectProviderPreset {
        didSet {
            if !isRestoringSettings {
                isRestoringSettings = true
                directAPIKey = providerKeys[directPreset.rawValue] ?? ""
                directBaseURL = routeBaseURLs[directPreset.rawValue] ?? (directPreset == .ollama ? "" : directPreset.defaultBaseURL)
                directModel = routeModels[directPreset.rawValue] ?? ""
                isRestoringSettings = false
                hydrateVerifiedStatus(for: "direct")
            }
            if !isEditingSettings {
                UserDefaults.standard.set(directPreset.rawValue, forKey: "lektor.directPreset")
            }
        }
    }
    @Published var directAPIKey: String {
        didSet {
            if !isRestoringSettings && directAPIKey != oldValue {
                providerKeys[directPreset.rawValue] = directAPIKey
                clearVerified(for: "direct")
            }
            if !isEditingSettings && directAPIKey != oldValue { scheduleSecretSave() }
        }
    }
    @Published var directBaseURL: String {
        didSet {
            if !isRestoringSettings && directBaseURL != oldValue {
                routeBaseURLs[directPreset.rawValue] = directBaseURL
                clearVerified(for: "direct")
            }
            if !isEditingSettings && directBaseURL != oldValue { UserDefaults.standard.set(directBaseURL, forKey: "lektor.directBaseURL") }
        }
    }
    @Published var directModel: String {
        didSet {
            if !isRestoringSettings {
                routeModels[directPreset.rawValue] = directModel
            }
            if !isEditingSettings { UserDefaults.standard.set(directModel, forKey: "lektor.directModel") }
        }
    }
    /// Optional per-pillar routing overrides (all default to `.inherit` so basic Settings stays simple).
    @Published var fixRoute: ActionRoute {
        didSet {
            pruneInactiveRouteTestStatuses()
            if !isEditingSettings { UserDefaults.standard.set(fixRoute.rawValue, forKey: "lektor.route.fix") }
        }
    }
    @Published var rewriteRoute: ActionRoute {
        didSet {
            pruneInactiveRouteTestStatuses()
            if !isEditingSettings { UserDefaults.standard.set(rewriteRoute.rawValue, forKey: "lektor.route.rewrite") }
        }
    }
    @Published var translateRoute: ActionRoute {
        didSet {
            pruneInactiveRouteTestStatuses()
            if !isEditingSettings { UserDefaults.standard.set(translateRoute.rawValue, forKey: "lektor.route.translate") }
        }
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
    struct VerifiedConnectionRecord: Codable, Equatable {
        let message: String
        let fingerprint: String
    }

    /// Persistent verified connection badges keyed by provider ID (`gateway`, `ollama`, `gemini`, `claude`, `openai`, `mistral`, `custom`, `deepl`).
    /// Stores only a non-secret SHA-256 fingerprint of `(url + key)` so stale status clears immediately on any credential edit.
    private var verifiedStatuses: [String: VerifiedConnectionRecord] = [:]

    var defaultEngineChoice: DefaultEngineChoice {
        get {
            switch connectionMode {
            case .offline: return .offline
            case .gateway: return .gateway
            case .direct:
                return DefaultEngineChoice(rawValue: directPreset.rawValue) ?? .ollama
            }
        }
        set {
            switch newValue {
            case .offline:
                connectionMode = .offline
            case .gateway:
                connectionMode = .gateway
                hydrateVerifiedStatus(for: "gateway")
            default:
                connectionMode = .direct
                if let preset = DirectProviderPreset(rawValue: newValue.rawValue) {
                    directPreset = preset
                    hydrateVerifiedStatus(for: "direct")
                }
            }
        }
    }

    private func credentialFingerprint(url: String, key: String) -> String {
        let normURL = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = SHA256.hash(data: Data("\(normURL)|\(normKey)".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func currentFingerprint(for keyId: String) -> String {
        if keyId == "gateway" {
            return credentialFingerprint(url: gatewayURL, key: apiKey)
        }
        if keyId == "direct" {
            let url = directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? directPreset.defaultBaseURL
                : directBaseURL
            return credentialFingerprint(url: url, key: directAPIKey)
        }
        if let route = ActionRoute(rawValue: keyId) {
            return credentialFingerprint(url: baseURL(for: route), key: apiKey(for: route))
        }
        return ""
    }

    private func saveVerifiedStatuses() {
        if !isEditingSettings, let data = try? JSONEncoder().encode(verifiedStatuses) {
            UserDefaults.standard.set(data, forKey: "lektor.verifiedStatuses")
        }
    }

    private func recordVerified(for keyId: String, message: String) {
        let storeKey = (keyId == "direct") ? directPreset.rawValue : keyId
        let fp = currentFingerprint(for: keyId)
        verifiedStatuses[storeKey] = VerifiedConnectionRecord(message: message, fingerprint: fp)
        saveVerifiedStatuses()
        if keyId == "gateway" {
            gatewayTestStatus = .ok(message)
            routeTestStatus["gateway"] = .ok(message)
        } else {
            routeTestStatus[keyId] = .ok(message)
            if storeKey == directPreset.rawValue {
                routeTestStatus["direct"] = .ok(message)
            }
            if activeRoutedProviders.contains(where: { $0.rawValue == storeKey }) {
                routeTestStatus[storeKey] = .ok(message)
            }
        }
    }

    private func clearVerified(for keyId: String) {
        let storeKey = (keyId == "direct") ? directPreset.rawValue : keyId
        verifiedStatuses.removeValue(forKey: storeKey)
        saveVerifiedStatuses()
        if keyId == "gateway" {
            gatewayTestStatus = .idle
            routeTestStatus.removeValue(forKey: "gateway")
        } else {
            routeTestStatus.removeValue(forKey: keyId)
            routeTestStatus.removeValue(forKey: storeKey)
            if storeKey == directPreset.rawValue {
                routeTestStatus.removeValue(forKey: "direct")
            }
        }
    }

    private func hydrateVerifiedStatus(for keyId: String) {
        let storeKey = (keyId == "direct") ? directPreset.rawValue : keyId
        guard let rec = verifiedStatuses[storeKey],
              rec.fingerprint == currentFingerprint(for: keyId) else {
            if keyId == "gateway" {
                gatewayTestStatus = .idle
                routeTestStatus.removeValue(forKey: "gateway")
            } else {
                routeTestStatus.removeValue(forKey: keyId)
            }
            return
        }
        if keyId == "gateway" {
            gatewayTestStatus = .ok(rec.message)
            routeTestStatus["gateway"] = .ok(rec.message)
        } else {
            routeTestStatus[keyId] = .ok(rec.message)
        }
    }

    func hydrateAllVerifiedStatuses() {
        hydrateVerifiedStatus(for: "gateway")
        hydrateVerifiedStatus(for: "direct")
        for route in activeRoutedProviders {
            hydrateVerifiedStatus(for: route.rawValue)
        }
    }

    /// Optional custom base URLs for any provider (`ollama`, `custom`, `gemini`, `claude`, `openai`, `mistral`, `deepl`).
    @Published var routeBaseURLs: [String: String] = [:] {
        didSet {
            if !isEditingSettings, let data = try? JSONEncoder().encode(routeBaseURLs) {
                UserDefaults.standard.set(data, forKey: "lektor.routeBaseURLs")
            }
        }
    }
    /// Optional custom model IDs per provider (`ollama`, `custom`, `gemini`, `claude`, `openai`, `mistral`).
    @Published var routeModels: [String: String] = [:] {
        didSet {
            if !isEditingSettings, let data = try? JSONEncoder().encode(routeModels) {
                UserDefaults.standard.set(data, forKey: "lektor.routeModels")
            }
        }
    }
    private func recordVerifiedIfNeeded(for keyId: String, fallbackMessage: String) {
        let storeKey = (keyId == "direct") ? directPreset.rawValue : keyId
        let fp = currentFingerprint(for: keyId)
        if let existing = verifiedStatuses[storeKey], existing.fingerprint == fp {
            hydrateVerifiedStatus(for: keyId)
            return
        }
        recordVerified(for: keyId, message: fallbackMessage)
    }

    private func saveFetchedModels() {
        if !isEditingSettings, let data = try? JSONEncoder().encode(fetchedModelsByProvider) {
            UserDefaults.standard.set(data, forKey: "lektor.fetchedModels")
        }
    }

    /// True when a Per-Action Route points to the exact same engine already shown in the Default Engine block above.
    func isSameAsDefaultEngine(_ route: ActionRoute) -> Bool {
        if route == .offline {
            return connectionMode == .offline
        }
        if route == .gateway {
            return connectionMode == .gateway
        }
        if let preset = route.directPreset {
            return connectionMode == .direct && directPreset == preset
        }
        return false
    }

    /// Live models fetched from `GET /models` when user clicks Test, keyed by provider ID.
    @Published var fetchedModelsByProvider: [String: [String]] = [:] {
        didSet { saveFetchedModels() }
    }
    enum RouteTestStatus: Equatable {
        case idle
        case testing
        case ok(String)
        case failed(String)
    }
    @Published var routeTestStatus: [String: RouteTestStatus] = [:]
    @Published var gatewayTestStatus: RouteTestStatus = .idle
    /// Session-only per-tab HUD engine override (never persisted to UserDefaults).
    @Published var sessionEngineOverrides: [PrimaryTab: SwitchableEngineOption] = [:]
    @Published var discoveredLocalServers: [DiscoveredLocalServer] = []
    @Published var isDetectingLocalAI: Bool = false
    @Published var localAIStatusText: String = ""
    @Published var showPerActionRouting: Bool = false
    @Published var showOnboarding: Bool {
        didSet { UserDefaults.standard.set(!showOnboarding, forKey: "lektor.onboarded") }
    }
    @Published var onboardingStep: Int = 0
    @Published var onboardingDirectionForward: Bool = true
    @Published var onboardingAccessibilityGranted: Bool = false

    var isRunningFromDiskImage: Bool {
        Bundle.main.bundlePath.hasPrefix("/Volumes/")
    }

    func goToOnboardingStep(_ next: Int) {
        let clamped = max(0, min(2, next))
        guard clamped != onboardingStep else { return }
        onboardingDirectionForward = clamped > onboardingStep
        if clamped == 1 {
            refreshAccessibilityStatus()
        }
        onboardingStep = clamped
    }

    func hasConfiguredCredentials(for choice: DefaultEngineChoice) -> Bool {
        switch choice {
        case .offline, .ollama:
            return true
        case .gateway:
            if case .ok = gatewayTestStatus { return !gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return !gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .gemini, .claude, .openai, .mistral, .custom:
            let route = ActionRoute(rawValue: choice.rawValue) ?? .custom
            let routeKey = apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
            if !routeKey.isEmpty { return true }
            if directPreset.rawValue == choice.rawValue {
                return !directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return false
        }
    }

    func refreshAccessibilityStatus() {
        onboardingAccessibilityGranted = GlobalHotkeyManager.hasAccessibilityPermission(prompt: false)
    }

    func completeOnboarding(openSettings: Bool = false, loadSample: Bool = false) {
        showOnboarding = false
        onboardingStep = 0
        if openSettings {
            beginEditingSettings()
            return
        }
        if loadSample {
            selectedMode = .fixGrammar
            inputText = "We should discuss about  the the release plan today."
            handleInputChanged()
        }
        Task { await refreshProviders() }
    }
    @Published var gatewayURL: String {
        didSet {
            if !isRestoringSettings && gatewayURL != oldValue { clearVerified(for: "gateway") }
            if !isEditingSettings && gatewayURL != oldValue { UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL") }
        }
    }
    @Published var apiKey: String {
        didSet {
            if !isRestoringSettings && apiKey != oldValue { clearVerified(for: "gateway") }
            if !isEditingSettings && apiKey != oldValue { scheduleSecretSave() }
        }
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
    @Published var autoCheckUpdates: Bool {
        didSet { if !isEditingSettings { UserDefaults.standard.set(autoCheckUpdates, forKey: "lektor.autoCheckUpdates") } }
    }
    @Published var uiLanguage: UILanguage {
        didSet { if !isEditingSettings { UserDefaults.standard.set(uiLanguage.rawValue, forKey: "lektor.uiLanguage") } }
    }
    @Published var themeMode: ThemeMode {
        didSet {
            applyThemeAppearance()
            if !isEditingSettings { UserDefaults.standard.set(themeMode.rawValue, forKey: "lektor.themeMode") }
        }
    }

    func applyThemeAppearance() {
        switch themeMode {
        case .auto:
            NSApp?.appearance = nil
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        }
    }

    func t(_ key: String, _ params: [String: String] = [:]) -> String {
        L10n.t(key, locale: uiLanguage, params)
    }

    func aiActionLabel(for mode: RewriteMode) -> String {
        let prefix = t("btn.aiPrefix")
        let style = L10n.styleLabel(mode, locale: uiLanguage)
        return "\(prefix) \(style)"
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
    @Published var settingsScrollMaxHeight: CGFloat = 520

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
        // Reserve space for panel header, pinned Settings header & footer, and Dock/menu-bar breathing room.
        let targetSettingsMax = max(280, min(floor(visible.height - 230), 760))
        if abs(panelWidth - clampedWidth) > 1 { panelWidth = clampedWidth }
        if abs(editorHeight - targetEditor) > 1 { editorHeight = targetEditor }
        if abs(resultMaxHeight - targetResultMax) > 1 { resultMaxHeight = targetResultMax }
        if abs(settingsScrollMaxHeight - targetSettingsMax) > 1 { settingsScrollMaxHeight = targetSettingsMax }
    }
    @Published var selectedProvider: String = "" {
        didSet {
            if !isEditingSettings {
                UserDefaults.standard.set(selectedProvider, forKey: "lektor.selectedProvider")
            }
        }
    }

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
    private static let updateCheckIntervalSeconds: TimeInterval = 24 * 60 * 60
    private static let lastUpdateCheckKey = "lektor.lastUpdateCheckAt"

    var availableUpdate: ReleaseInfo? {
        if case let .available(info) = updateStatus { return info }
        return nil
    }

    func checkForUpdatesIfDue() {
        guard autoCheckUpdates, !showOnboarding else { return }
        if case .idle = updateStatus {
            let lastCheck = UserDefaults.standard.double(forKey: Self.lastUpdateCheckKey)
            let now = Date().timeIntervalSince1970
            guard lastCheck <= 0 || (now - lastCheck) >= Self.updateCheckIntervalSeconds else { return }
            checkForUpdates(silent: true)
        }
    }

    func checkForUpdates(silent: Bool = false) {
        switch updateStatus {
        case .checking, .installing:
            return
        default:
            break
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.1"
        if !silent {
            updateStatus = .checking
        }
        Task {
            let result = await UpdateChecker.checkLatest(currentVersion: current)
            switch result {
            case .upToDate:
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)
                if !silent {
                    updateStatus = .upToDate
                }
            case let .updateAvailable(info):
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)
                updateStatus = .available(info)
            case let .failed(reason):
                if !silent {
                    updateStatus = .failed(reason)
                }
            }
        }
    }

    func installUpdate(_ release: ReleaseInfo) {
        if release.zipURL == nil || release.checksumsURL == nil {
            NSWorkspace.shared.open(release.url)
            return
        }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.1"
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
    /// Show a non-activating 1-click Lektor pen button beside highlighted text in other apps.
    @Published var selectionQuickButtonEnabled: Bool {
        didSet { if !isEditingSettings { UserDefaults.standard.set(selectionQuickButtonEnabled, forKey: "lektor.selectionQuickButtonEnabled") } }
    }
    /// Opt-in Launch at login via native macOS SMAppService (zero third-party helpers).
    @Published var launchAtLogin: Bool {
        didSet {
            if !isEditingSettings && !isRestoringSettings && launchAtLogin != oldValue {
                applyLaunchAtLogin(launchAtLogin)
            }
        }
    }
    @Published var primaryLanguage: LanguageCode {
        didSet {
            guard primaryLanguage != oldValue else { return }
            if primaryLanguage == .auto { primaryLanguage = .en; return }
            if primaryLanguage == secondaryLanguage { secondaryLanguage = oldValue != .auto ? oldValue : (primaryLanguage == .de ? .en : .de) }
            if !isEditingSettings { UserDefaults.standard.set(primaryLanguage.rawValue, forKey: "lektor.primaryLanguage") }
            if !hudLanguageOptions.contains(selectedLanguage) { selectedLanguage = .auto }
        }
    }
    @Published var secondaryLanguage: LanguageCode {
        didSet {
            guard secondaryLanguage != oldValue else { return }
            if secondaryLanguage == .auto { secondaryLanguage = .de; return }
            if secondaryLanguage == primaryLanguage { primaryLanguage = oldValue != .auto ? oldValue : (secondaryLanguage == .en ? .de : .en) }
            if !isEditingSettings { UserDefaults.standard.set(secondaryLanguage.rawValue, forKey: "lektor.secondaryLanguage") }
            if !hudLanguageOptions.contains(selectedLanguage) { selectedLanguage = .auto }
        }
    }

    var hudLanguageOptions: [LanguageCode] {
        [.auto, primaryLanguage, secondaryLanguage]
    }

    var languagePairArray: [LanguageCode] {
        [primaryLanguage, secondaryLanguage]
    }

    func swapLanguagePair() {
        let p = primaryLanguage
        let s = secondaryLanguage
        primaryLanguage = s
        secondaryLanguage = p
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
        let selectedProvider: String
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
        let routeModels: [String: String]
        let liveAIEnabled: Bool
        let autoCheckUpdates: Bool
        let uiLanguage: UILanguage
        let themeMode: ThemeMode
        let rememberPerAppTone: Bool
        let selectionQuickButtonEnabled: Bool
        let launchAtLogin: Bool
        let primaryLanguage: LanguageCode
        let secondaryLanguage: LanguageCode
        let verifiedStatuses: [String: VerifiedConnectionRecord]
        let fetchedModelsByProvider: [String: [String]]
    }
    private var settingsSnapshot: SettingsSnapshot?

    func beginEditingSettings() {
        // Re-sync actual macOS Login Items status in case it changed in System Settings
        let osLoginEnabled = SMAppService.mainApp.status == .enabled
        if launchAtLogin != osLoginEnabled {
            isRestoringSettings = true
            launchAtLogin = osLoginEnabled
            isRestoringSettings = false
        }
        if !isEditingSettings {
            settingsSnapshot = SettingsSnapshot(
                connectionMode: connectionMode,
                gatewayURL: gatewayURL,
                apiKey: apiKey,
                selectedProvider: selectedProvider,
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
                routeModels: routeModels,
                liveAIEnabled: liveAIEnabled,
                autoCheckUpdates: autoCheckUpdates,
                uiLanguage: uiLanguage,
                themeMode: themeMode,
                rememberPerAppTone: rememberPerAppTone,
                selectionQuickButtonEnabled: selectionQuickButtonEnabled,
                launchAtLogin: launchAtLogin,
                primaryLanguage: primaryLanguage,
                secondaryLanguage: secondaryLanguage,
                verifiedStatuses: verifiedStatuses,
                fetchedModelsByProvider: fetchedModelsByProvider
            )
            isEditingSettings = true
        }
        routeTestStatus = [:]
        gatewayTestStatus = .idle
        settingsSaveFeedback = .none
        showOnboarding = false
        showShortcutGuide = false
        showPerActionRouting = false
        hydrateAllVerifiedStatuses()
        showSettings = true
    }

    func cancelSettings() {
        if let snap = settingsSnapshot {
            isRestoringSettings = true
            connectionMode = snap.connectionMode
            gatewayURL = snap.gatewayURL
            apiKey = snap.apiKey
            selectedProvider = snap.selectedProvider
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
            routeModels = snap.routeModels
            liveAIEnabled = snap.liveAIEnabled
            autoCheckUpdates = snap.autoCheckUpdates
            uiLanguage = snap.uiLanguage
            themeMode = snap.themeMode
            rememberPerAppTone = snap.rememberPerAppTone
            selectionQuickButtonEnabled = snap.selectionQuickButtonEnabled
            launchAtLogin = snap.launchAtLogin
            primaryLanguage = snap.primaryLanguage
            secondaryLanguage = snap.secondaryLanguage
            verifiedStatuses = snap.verifiedStatuses
            fetchedModelsByProvider = snap.fetchedModelsByProvider
            isRestoringSettings = false
        }
        settingsSnapshot = nil
        isEditingSettings = false
        routeTestStatus = [:]
        gatewayTestStatus = .idle
        errorMessage = nil
        showSettings = false
        showOnboarding = false
    }

    func commitSettings(closeAfter: Bool = true) -> String? {
        let isDE = uiLanguage == .de
            || (uiLanguage == .auto && (Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false))
        let trimmedGatewayKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if connectionMode == .gateway {
            let trimmedGW = gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if let err = GatewayClient.validateEndpointURL(trimmedGW, requireHTTPSForPublicHost: !trimmedGatewayKey.isEmpty) {
                return isDE
                    ? "Self-Hosted AI (Gateway URL): \(err)"
                    : "Self-Hosted AI (Gateway URL): \(err)"
            }
        } else if connectionMode == .direct {
            let rawBase = directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveBase = rawBase.isEmpty ? directPreset.defaultBaseURL : rawBase
            let rawModel = directModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveModel = rawModel.isEmpty ? directPreset.defaultModel : rawModel
            let trimmedKey = directAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let needsHTTPS = (directPreset != .ollama && directPreset != .custom) || !trimmedKey.isEmpty
            if let err = GatewayClient.validateEndpointURL(effectiveBase, requireHTTPSForPublicHost: needsHTTPS) {
                return "\(directPreset.label) Base URL: \(err)"
            }
            if effectiveModel.isEmpty {
                return isDE
                    ? "\(directPreset.label): Modellname eingeben oder Standard-Engine wechseln."
                    : "\(directPreset.label): Enter a Model name before saving, or switch Default Engine."
            }
            let requiresCloudKey = directPreset != .ollama && directPreset != .custom
            if requiresCloudKey && trimmedKey.isEmpty {
                return isDE
                    ? "\(directPreset.label): API-Schlüssel eingeben oder Standard-Engine wechseln."
                    : "\(directPreset.label): Enter an API key before saving, or switch Default Engine."
            }
        }

        let actionRoutes: [(String, ActionRoute)] = [
            (t("tab.fix"), fixRoute),
            (t("tab.rewrite"), rewriteRoute),
            (t("tab.translate"), translateRoute),
        ]
        for (actionName, route) in actionRoutes {
            guard route != .inherit, route != .offline else { continue }
            if route == .gateway {
                let trimmedGW = gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if let err = GatewayClient.validateEndpointURL(trimmedGW, requireHTTPSForPublicHost: !trimmedGatewayKey.isEmpty) {
                    return isDE
                        ? "\(actionName) (\(route.label)): \(err) Oder Route auf Standard zurücksetzen."
                        : "\(actionName) (\(route.label)): \(err) Or switch the route back to Default."
                }
                continue
            }
            if route == .deepl {
                let key = apiKey(for: .deepl).trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty {
                    return isDE
                        ? "\(actionName) (\(route.label)): API-Schlüssel eingeben oder Route auf Standard zurücksetzen."
                        : "\(actionName) (\(route.label)): Enter an API key, or switch the route back to Default."
                }
                let customDeepL = baseURL(for: .deepl).trimmingCharacters(in: .whitespacesAndNewlines)
                if !customDeepL.isEmpty,
                   let err = GatewayClient.validateEndpointURL(customDeepL, requireHTTPSForPublicHost: true) {
                    return "\(actionName) (\(route.label)): \(err)"
                }
                continue
            }
            if let preset = route.directPreset {
                let effectiveBase = baseURL(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveModel = model(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let key = apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
                let needsHTTPS = (preset != .ollama && preset != .custom) || !key.isEmpty
                if let err = GatewayClient.validateEndpointURL(effectiveBase, requireHTTPSForPublicHost: needsHTTPS) {
                    return isDE
                        ? "\(actionName) (\(route.label)): \(err) Oder Route auf Standard zurücksetzen."
                        : "\(actionName) (\(route.label)): \(err) Or switch the route back to Default."
                }
                if effectiveModel.isEmpty {
                    return isDE
                        ? "\(actionName) (\(route.label)): Modellname eingeben oder Route auf Standard zurücksetzen."
                        : "\(actionName) (\(route.label)): Enter a Model name, or switch the route back to Default."
                }
                let requiresCloudKey = preset != .ollama && preset != .custom
                if requiresCloudKey && key.isEmpty {
                    return isDE
                        ? "\(actionName) (\(route.label)): API-Schlüssel eingeben oder Route auf Standard zurücksetzen."
                        : "\(actionName) (\(route.label)): Enter an API key, or switch the route back to Default."
                }
            }
        }

        // Persist all Settings values atomically to UserDefaults + single Keychain bundle
        sessionEngineOverrides.removeAll()
        UserDefaults.standard.set(connectionMode.rawValue, forKey: "lektor.connectionMode")
        UserDefaults.standard.set(gatewayURL, forKey: "lektor.gatewayURL")
        UserDefaults.standard.set(selectedProvider, forKey: "lektor.selectedProvider")
        UserDefaults.standard.set(directPreset.rawValue, forKey: "lektor.directPreset")
        UserDefaults.standard.set(directBaseURL, forKey: "lektor.directBaseURL")
        UserDefaults.standard.set(directModel, forKey: "lektor.directModel")
        UserDefaults.standard.set(fixRoute.rawValue, forKey: "lektor.route.fix")
        UserDefaults.standard.set(rewriteRoute.rawValue, forKey: "lektor.route.rewrite")
        UserDefaults.standard.set(translateRoute.rawValue, forKey: "lektor.route.translate")
        UserDefaults.standard.set(liveAIEnabled, forKey: "lektor.liveAIEnabled")
        UserDefaults.standard.set(autoCheckUpdates, forKey: "lektor.autoCheckUpdates")
        UserDefaults.standard.set(uiLanguage.rawValue, forKey: "lektor.uiLanguage")
        UserDefaults.standard.set(themeMode.rawValue, forKey: "lektor.themeMode")
        UserDefaults.standard.set(rememberPerAppTone, forKey: "lektor.rememberPerAppTone")
        UserDefaults.standard.set(selectionQuickButtonEnabled, forKey: "lektor.selectionQuickButtonEnabled")
        if let snap = settingsSnapshot, snap.launchAtLogin != launchAtLogin {
            applyLaunchAtLogin(launchAtLogin)
        }
        UserDefaults.standard.set(primaryLanguage.rawValue, forKey: "lektor.primaryLanguage")
        UserDefaults.standard.set(secondaryLanguage.rawValue, forKey: "lektor.secondaryLanguage")
        if let data = try? JSONEncoder().encode(routeBaseURLs) {
            UserDefaults.standard.set(data, forKey: "lektor.routeBaseURLs")
        }
        if let data = try? JSONEncoder().encode(routeModels) {
            UserDefaults.standard.set(data, forKey: "lektor.routeModels")
        }
        if let data = try? JSONEncoder().encode(verifiedStatuses) {
            UserDefaults.standard.set(data, forKey: "lektor.verifiedStatuses")
        }
        if let data = try? JSONEncoder().encode(fetchedModelsByProvider) {
            UserDefaults.standard.set(data, forKey: "lektor.fetchedModels")
        }

        flushSecretsNow()
        if closeAfter {
            settingsSnapshot = nil
            isEditingSettings = false
            showSettings = false
            showOnboarding = false
        } else {
            // Refresh draft snapshot so subsequent Cancel reverts only edits after this Save
            settingsSnapshot = SettingsSnapshot(
                connectionMode: connectionMode,
                gatewayURL: gatewayURL,
                apiKey: apiKey,
                selectedProvider: selectedProvider,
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
                routeModels: routeModels,
                liveAIEnabled: liveAIEnabled,
                autoCheckUpdates: autoCheckUpdates,
                uiLanguage: uiLanguage,
                themeMode: themeMode,
                rememberPerAppTone: rememberPerAppTone,
                selectionQuickButtonEnabled: selectionQuickButtonEnabled,
                launchAtLogin: launchAtLogin,
                primaryLanguage: primaryLanguage,
                secondaryLanguage: secondaryLanguage,
                verifiedStatuses: verifiedStatuses,
                fetchedModelsByProvider: fetchedModelsByProvider
            )
        }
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

    func pruneInactiveRouteTestStatuses() {
        let activeKeys = Set(activeRoutedProviders.map(\.rawValue))
        let defaultStoreKey: String = {
            switch connectionMode {
            case .gateway: return "gateway"
            case .direct: return directPreset.rawValue
            case .offline: return ""
            }
        }()
        for key in Array(routeTestStatus.keys) where key != "direct" {
            if !activeKeys.contains(key) {
                routeTestStatus.removeValue(forKey: key)
                if key != defaultStoreKey {
                    verifiedStatuses.removeValue(forKey: key)
                }
            }
        }
        for route in activeRoutedProviders {
            if routeTestStatus[route.rawValue] == nil {
                hydrateVerifiedStatus(for: route.rawValue)
            }
        }
        saveVerifiedStatuses()
    }

    func setAPIKey(_ value: String, for route: ActionRoute) {
        guard value != apiKey(for: route) else { return }
        clearVerified(for: route.rawValue)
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
        if route == .gateway {
            return gatewayURL
        }
        if let custom = routeBaseURLs[route.rawValue] {
            return custom
        }
        if route == .deepl {
            return ""
        }
        if route.directPreset == directPreset && !directBaseURL.isEmpty {
            return directBaseURL
        }
        return route.directPreset?.defaultBaseURL ?? ""
    }

    func setBaseURL(_ value: String, for route: ActionRoute) {
        guard value != baseURL(for: route) else { return }
        clearVerified(for: route.rawValue)
        if route == .gateway {
            gatewayURL = value
            return
        }
        routeBaseURLs[route.rawValue] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directBaseURL = value
            isRestoringSettings = false
        }
    }

    /// Display value for Model input fields: never pre-fills a hardcoded model when empty.
    func displayModel(for route: ActionRoute) -> String {
        if let custom = routeModels[route.rawValue], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom
        }
        if route.directPreset == directPreset && !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return directModel
        }
        return ""
    }

    func model(for route: ActionRoute) -> String {
        if let custom = routeModels[route.rawValue], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom
        }
        if route.directPreset == directPreset && !directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return directModel
        }
        if route == .ollama, let firstLocal = discoveredLocalServers.first, !firstLocal.recommendedModel.isEmpty {
            return firstLocal.recommendedModel
        }
        return route.directPreset?.defaultModel ?? ""
    }

    func setModel(_ value: String, for route: ActionRoute) {
        routeModels[route.rawValue] = value
        if route.directPreset == directPreset {
            isRestoringSettings = true
            directModel = value
            isRestoringSettings = false
        }
    }

    func availableModels(for providerId: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for m in fetchedModelsByProvider[providerId] ?? [] {
            if seen.insert(m).inserted { out.append(m) }
        }
        if providerId == "ollama" || providerId == "custom" {
            for m in detectedLocalModels {
                if seen.insert(m).inserted { out.append(m) }
            }
        }
        return out
    }

    func resetGatewaySettings() {
        gatewayURL = "http://127.0.0.1:8090"
        apiKey = ""
        selectedProvider = ""
        providers = []
        clearVerified(for: "gateway")
        errorMessage = nil
    }

    func resetDirectProviderSettings() {
        let pid = directPreset.rawValue
        isRestoringSettings = true
        directBaseURL = directPreset == .ollama ? "" : directPreset.defaultBaseURL
        directModel = ""
        directAPIKey = ""
        routeBaseURLs.removeValue(forKey: pid)
        routeModels.removeValue(forKey: pid)
        providerKeys.removeValue(forKey: pid)
        isRestoringSettings = false
        clearVerified(for: "direct")
        fetchedModelsByProvider.removeValue(forKey: pid)
    }

    func resetRouteSettings(_ route: ActionRoute) {
        if route == .gateway {
            resetGatewaySettings()
            return
        }
        let rid = route.rawValue
        routeBaseURLs.removeValue(forKey: rid)
        routeModels.removeValue(forKey: rid)
        providerKeys.removeValue(forKey: rid)
        if route == .deepl {
            isRestoringSettings = true
            deeplAPIKey = ""
            isRestoringSettings = false
        } else if route.directPreset == directPreset {
            isRestoringSettings = true
            directAPIKey = ""
            directBaseURL = directPreset == .ollama ? "" : directPreset.defaultBaseURL
            directModel = ""
            isRestoringSettings = false
        }
        clearVerified(for: rid)
        fetchedModelsByProvider.removeValue(forKey: rid)
    }

    func resetAllActionRoutes() {
        fixRoute = .inherit
        rewriteRoute = .inherit
        translateRoute = .inherit
        pruneInactiveRouteTestStatuses()
    }

    func testProviderRoute(_ route: ActionRoute) {
        if route == .gateway {
            Task { await refreshProviders(userInitiated: true) }
            return
        }
        let keyId = route.rawValue
        routeTestStatus[keyId] = .testing
        let keyVal = apiKey(for: route)
        let urlVal = baseURL(for: route)
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            if !res.models.isEmpty {
                fetchedModelsByProvider[keyId] = res.models
                let curModel = (routeModels[keyId] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if curModel.isEmpty || LocalAIDiscovery.isNonChatModel(curModel) {
                    let preferred = LocalAIDiscovery.pickPreferredChatModel(
                        from: res.models,
                        preferredDefault: route.directPreset?.defaultModel ?? ""
                    )
                    if !preferred.isEmpty {
                        setModel(preferred, for: route)
                    }
                }
            }
            if res.ok {
                recordVerified(for: keyId, message: res.message)
            } else {
                clearVerified(for: keyId)
                routeTestStatus[keyId] = .failed(res.message)
            }
        }
    }

    func testDirectProvider() {
        routeTestStatus["direct"] = .testing
        let pid = directPreset.rawValue
        let route = ActionRoute(rawValue: pid) ?? .custom
        let keyVal = directAPIKey
        let urlVal = directBaseURL
        Task {
            let res = await client.testRoute(route: route, apiKey: keyVal, baseURL: urlVal)
            if !res.models.isEmpty {
                fetchedModelsByProvider[pid] = res.models
                let curDirect = directModel.trimmingCharacters(in: .whitespacesAndNewlines)
                if curDirect.isEmpty || LocalAIDiscovery.isNonChatModel(curDirect) {
                    let preferred = LocalAIDiscovery.pickPreferredChatModel(
                        from: res.models,
                        preferredDefault: directPreset.defaultModel
                    )
                    if !preferred.isEmpty {
                        directModel = preferred
                    }
                }
            }
            if res.ok {
                recordVerified(for: "direct", message: res.message)
            } else {
                clearVerified(for: "direct")
                routeTestStatus["direct"] = .failed(res.message)
            }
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
        if activeRoute == .gateway {
            return gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        if activeRoute == .gateway {
            return "Add your Self-Hosted Gateway URL in Settings → Per-Action Routing."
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
    private var activeRewriteGeneration: UInt64 = 0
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

        let savedDirectKey = seededMap[savedPreset.rawValue] ?? secrets.direct
        self.lastPersistedSecrets = LektorSecretBundle(
            gateway: secrets.gateway.trimmingCharacters(in: .whitespacesAndNewlines),
            direct: savedDirectKey.trimmingCharacters(in: .whitespacesAndNewlines),
            deepl: secrets.deepl.trimmingCharacters(in: .whitespacesAndNewlines),
            providerKeys: seededMap
        )
        let savedAPIKey = secrets.gateway
        self.gatewayURL = savedGatewayURL
        self.apiKey = savedAPIKey

        let savedMode: ConnectionMode = {
            if let rawMode = UserDefaults.standard.string(forKey: "lektor.connectionMode"),
               let mode = ConnectionMode(rawValue: rawMode) {
                return mode
            }
            return .offline
        }()
        self.connectionMode = savedMode

        self.directPreset = savedPreset
        self.directAPIKey = savedDirectKey
        let loadedURLs: [String: String] = {
            if let urlData = UserDefaults.standard.data(forKey: "lektor.routeBaseURLs"),
               let decodedURLs = try? JSONDecoder().decode([String: String].self, from: urlData) {
                return decodedURLs
            }
            return [:]
        }()
        let retiredGemini: Set<String> = [
            "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-2.0-flash", "gemini-1.5-flash"
        ]
        var loadedModels: [String: String] = {
            if let modelData = UserDefaults.standard.data(forKey: "lektor.routeModels"),
               let decodedModels = try? JSONDecoder().decode([String: String].self, from: modelData) {
                return decodedModels
            }
            return [:]
        }()
        if let gm = loadedModels["gemini"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           retiredGemini.contains(gm) {
            loadedModels["gemini"] = "gemini-flash-lite-latest"
        }
        let rawDirectBase = UserDefaults.standard.string(forKey: "lektor.directBaseURL") ?? ""
        let rawDirectModel = UserDefaults.standard.string(forKey: "lektor.directModel") ?? ""
        self.directBaseURL = rawDirectBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (loadedURLs[savedPreset.rawValue] ?? (savedPreset == .ollama ? "" : savedPreset.defaultBaseURL))
            : rawDirectBase
        // Never pre-populate a hardcoded Ollama model name (`qwen2.5:7b-instruct`) unless explicitly configured or detected.
        let cleanedDirectModel = rawDirectModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanedDirectModel.isEmpty {
            self.directModel = loadedModels[savedPreset.rawValue] ?? ""
        } else if savedPreset == .gemini && retiredGemini.contains(cleanedDirectModel) {
            self.directModel = "gemini-flash-lite-latest"
        } else if savedPreset == .ollama && savedMode != .direct && cleanedDirectModel == DirectProviderPreset.ollama.defaultModel {
            self.directModel = ""
        } else {
            self.directModel = rawDirectModel
        }
        self.selectedProvider = UserDefaults.standard.string(forKey: "lektor.selectedProvider") ?? ""
        self.fixRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.fix") ?? "") ?? .inherit
        self.rewriteRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.rewrite") ?? "") ?? .inherit
        self.translateRoute = ActionRoute(rawValue: UserDefaults.standard.string(forKey: "lektor.route.translate") ?? "") ?? .inherit
        self.deeplAPIKey = seededMap["deepl"] ?? secrets.deepl
        self.providerKeys = seededMap
        self.routeBaseURLs = loadedURLs
        self.routeModels = loadedModels

        if let data = UserDefaults.standard.data(forKey: "lektor.customPresets"),
           let decoded = try? JSONDecoder().decode([StylePreset].self, from: data) {
            self.customPresets = decoded
        } else {
            self.customPresets = []
        }

        let alreadyOnboarded = UserDefaults.standard.bool(forKey: "lektor.onboarded")
        let forceOnboarding = ProcessInfo.processInfo.arguments.contains("--onboarding")
        self.showOnboarding = forceOnboarding || (!alreadyOnboarded && savedAPIKey.isEmpty && savedDirectKey.isEmpty)
        self.onboardingAccessibilityGranted = GlobalHotkeyManager.hasAccessibilityPermission(prompt: false)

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

        if UserDefaults.standard.object(forKey: "lektor.autoCheckUpdates") == nil {
            self.autoCheckUpdates = true
        } else {
            self.autoCheckUpdates = UserDefaults.standard.bool(forKey: "lektor.autoCheckUpdates")
        }
        self.uiLanguage = UILanguage(rawValue: UserDefaults.standard.string(forKey: "lektor.uiLanguage") ?? "") ?? .auto
        self.themeMode = ThemeMode(rawValue: UserDefaults.standard.string(forKey: "lektor.themeMode") ?? "") ?? .auto
        if UserDefaults.standard.object(forKey: "lektor.rememberPerAppTone") == nil {
            self.rememberPerAppTone = true
        } else {
            self.rememberPerAppTone = UserDefaults.standard.bool(forKey: "lektor.rememberPerAppTone")
        }
        if UserDefaults.standard.object(forKey: "lektor.selectionQuickButtonEnabled") == nil {
            self.selectionQuickButtonEnabled = true
        } else {
            self.selectionQuickButtonEnabled = UserDefaults.standard.bool(forKey: "lektor.selectionQuickButtonEnabled")
        }
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
        let savedPrimary = LanguageCode(rawValue: UserDefaults.standard.string(forKey: "lektor.primaryLanguage") ?? "") ?? .en
        let savedSecondary = LanguageCode(rawValue: UserDefaults.standard.string(forKey: "lektor.secondaryLanguage") ?? "") ?? .de
        let resolvedPrimary: LanguageCode = savedPrimary == .auto ? .en : savedPrimary
        let resolvedSecondary: LanguageCode = (savedSecondary == .auto || savedSecondary == resolvedPrimary)
            ? (resolvedPrimary == .de ? .en : .de)
            : savedSecondary
        self.primaryLanguage = resolvedPrimary
        self.secondaryLanguage = resolvedSecondary
        if let data = UserDefaults.standard.data(forKey: "lektor.appProfiles"),
           let decoded = try? JSONDecoder().decode([String: AppProfile].self, from: data) {
            self.appProfiles = decoded
        } else {
            self.appProfiles = [:]
        }
        if let mData = UserDefaults.standard.data(forKey: "lektor.fetchedModels"),
           let decodedM = try? JSONDecoder().decode([String: [String]].self, from: mData) {
            self.fetchedModelsByProvider = decodedM
        }
        if let vData = UserDefaults.standard.data(forKey: "lektor.verifiedStatuses"),
           let decodedV = try? JSONDecoder().decode([String: VerifiedConnectionRecord].self, from: vData) {
            self.verifiedStatuses = decodedV
        }
        hydrateAllVerifiedStatuses()
    }

    func toggleExplainChanges() {
        explainChanges.toggle()
        guard explainChanges,
              !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !isOverAILimit,
              !needsAIConnectionNotice else {
            return
        }
        let activeRoute = routeForTab(activePrimaryTab)
        let usesOffline = activeRoute == .offline || (activeRoute == .inherit && connectionMode == .offline)
        let usesDeepL = activeRoute == .deepl
        guard !usesOffline, !usesDeepL else { return }
        if activePrimaryTab != .fix || (lastResult != nil && (lastResult?.explanations?.isEmpty ?? true)) {
            triggerImmediateAI()
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status != .notRegistered {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Sync back actual OS state if running outside a signed .app bundle or denied in System Settings
            let actual = SMAppService.mainApp.status == .enabled
            if actual != launchAtLogin {
                isRestoringSettings = true
                launchAtLogin = actual
                isRestoringSettings = false
            }
            errorMessage = "Move Lektor.app to /Applications to enable Launch at login."
        }
    }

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
        activeRewriteGeneration &+= 1
        streamingText = ""
        isLoading = false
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

    func routeForTab(_ tab: PrimaryTab) -> ActionRoute {
        switch tab {
        case .fix: return fixRoute
        case .rewrite: return rewriteRoute
        case .translate: return translateRoute
        }
    }

    func effectiveRoute(for tab: PrimaryTab) -> ActionRoute {
        if let ov = sessionEngineOverrides[tab] {
            return ov.route
        }
        let r = routeForTab(tab)
        if r != .inherit { return r }
        switch connectionMode {
        case .offline: return .offline
        case .gateway: return .gateway
        case .direct: return ActionRoute(rawValue: directPreset.rawValue) ?? .ollama
        }
    }

    func effectiveGatewayProvider(for tab: PrimaryTab) -> String {
        if let ov = sessionEngineOverrides[tab], ov.route == .gateway, let pid = ov.gatewayProviderId {
            return pid
        }
        return selectedProvider
    }

    func effectiveModel(for tab: PrimaryTab, route: ActionRoute) -> String {
        if let ov = sessionEngineOverrides[tab], ov.route == route, let mid = ov.modelId, !mid.isEmpty {
            return mid
        }
        return model(for: route)
    }

    private func shortModelTag(_ raw: String) -> String {
        let base = raw.split(separator: "/").last.map(String.init) ?? raw
        let cleaned = base.replacingOccurrences(
            of: "(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns all ready/configured engines the user can switch to directly from the HUD header pill.
    func availableEngineOptions(for tab: PrimaryTab) -> [SwitchableEngineOption] {
        var opts: [SwitchableEngineOption] = []

        if tab == .fix {
            opts.append(SwitchableEngineOption(
                id: "offline",
                label: "Offline (0 ms)",
                route: .offline,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        // Self-Hosted Gateway (included whenever Gateway is configured or verified)
        let hasGateway = !gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (
            connectionMode == .gateway
            || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !providers.isEmpty
            || verifiedStatuses["gateway"] != nil
            || activeRoutedProviders.contains(.gateway)
        )
        if hasGateway {
            let tabProviders = providers.filter { p in
                let isTranslateOnly = (p.translateOnly ?? false) || p.id.lowercased() == "deepl"
                return !isTranslateOnly || tab == .translate
            }
            if tabProviders.count > 1 {
                for p in tabProviders {
                    let key = p.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let isSelfHosted = key == "homelab" || key == "self-hosted" || key == "self_hosted" || key.hasPrefix("self-hosted:")
                    let name = isSelfHosted ? "Self-Hosted" : p.label
                    let shortMod = key == "deepl" ? "" : shortModelTag(p.model)
                    opts.append(SwitchableEngineOption(
                        id: "gateway:\(p.id)",
                        label: shortMod.isEmpty ? name : "\(name) (\(shortMod))",
                        route: .gateway,
                        gatewayProviderId: p.id,
                        modelId: nil
                    ))
                }
            } else {
                let first = tabProviders.first ?? providers.first
                let shortMod = shortModelTag(first?.model ?? "")
                opts.append(SwitchableEngineOption(
                    id: "gateway",
                    label: shortMod.isEmpty ? "Self-Hosted Gateway" : "Self-Hosted (\(shortMod))",
                    route: .gateway,
                    gatewayProviderId: first?.id,
                    modelId: nil
                ))
            }
        }

        // Local Model (Ollama / LM Studio / MLX / vLLM / Local)
        let ollamaURL = baseURL(for: .ollama).trimmingCharacters(in: .whitespacesAndNewlines)
        let localModels = availableModels(for: "ollama")
        let hasLocal = !ollamaURL.isEmpty && (
            (connectionMode == .direct && directPreset == .ollama)
            || verifiedStatuses["ollama"] != nil
            || !localModels.isEmpty
            || activeRoutedProviders.contains(.ollama)
            || !(routeBaseURLs["ollama"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        if hasLocal {
            let runtime = DirectProviderPreset.localRuntimeLabel(for: ollamaURL)
            if localModels.count > 1 {
                for m in localModels.prefix(8) {
                    let shortMod = shortModelTag(m)
                    opts.append(SwitchableEngineOption(
                        id: "ollama:\(m)",
                        label: shortMod.isEmpty ? runtime : "\(runtime) (\(shortMod))",
                        route: .ollama,
                        gatewayProviderId: nil,
                        modelId: m
                    ))
                }
            } else {
                let shortMod = shortModelTag(model(for: .ollama))
                opts.append(SwitchableEngineOption(
                    id: "ollama",
                    label: shortMod.isEmpty ? runtime : "\(runtime) (\(shortMod))",
                    route: .ollama,
                    gatewayProviderId: nil,
                    modelId: nil
                ))
            }
        }

        // Configured Cloud & Custom APIs (only those with an API key or explicitly configured)
        for route in [ActionRoute.gemini, .claude, .openai, .mistral, .custom] {
            let key = apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines)
            let isConfigured: Bool = {
                if route == .custom {
                    return (connectionMode == .direct && directPreset == .custom)
                        || verifiedStatuses["custom"] != nil
                        || !key.isEmpty
                        || activeRoutedProviders.contains(.custom)
                        || !(routeBaseURLs["custom"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                return !key.isEmpty
            }()
            guard isConfigured else { continue }
            let name = route.directPreset?.shortLabel ?? route.label
            let shortMod = shortModelTag(model(for: route))
            opts.append(SwitchableEngineOption(
                id: route.rawValue,
                label: shortMod.isEmpty ? name : "\(name) (\(shortMod))",
                route: route,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        // DeepL API (strictly on Translate tab when configured)
        if tab == .translate && !deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            opts.append(SwitchableEngineOption(
                id: "deepl",
                label: "DeepL API",
                route: .deepl,
                gatewayProviderId: nil,
                modelId: nil
            ))
        }

        return opts
    }

    func isEngineOptionSelected(_ opt: SwitchableEngineOption, for tab: PrimaryTab) -> Bool {
        guard let ov = sessionEngineOverrides[tab] else { return false }
        return ov.id == opt.id
    }

    /// Session-only HUD engine switch for the active tab (never mutates saved Settings/UserDefaults).
    /// Pass `nil` to return to `Auto (Default)`.
    func selectEngineOption(_ opt: SwitchableEngineOption?, for tab: PrimaryTab) {
        if let opt {
            sessionEngineOverrides[tab] = opt
        } else {
            sessionEngineOverrides.removeValue(forKey: tab)
        }
        let eff = effectiveRoute(for: tab)
        if eff == .offline {
            cancelInFlightAI()
            return
        }
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && (tab != .fix || lastResult != nil || liveAIEnabled) {
            triggerImmediateAI()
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
                directPreset = .ollama
                directBaseURL = first.baseURL
                if !first.recommendedModel.isEmpty {
                    directModel = first.recommendedModel
                }
            }
            var allLocalModels: [String] = []
            var seen = Set<String>()
            for srv in found {
                for m in srv.models where seen.insert(m).inserted {
                    allLocalModels.append(m)
                }
            }
            if !allLocalModels.isEmpty {
                fetchedModelsByProvider["ollama"] = allLocalModels
            }
            let count = first.models.count
            localAIStatusText = "Found \(first.label) (\(count) model\(count == 1 ? "" : "s"))"
            recordVerified(for: "ollama", message: "Connected · \(first.label) (\(count) model\(count == 1 ? "" : "s"))")
        }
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
        streamingText = ""
        defer {
            if activeRewriteGeneration == gen {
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
                    guard let self, self.activeRewriteGeneration == gen, self.inputText == snapshot else { return }
                    self.streamingText += delta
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
                    guard let self, self.activeRewriteGeneration == gen, self.inputText == snapshot else { return }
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
    }

    func applyToSourceApp(text: String) -> Bool {
        let ok = GlobalHotkeyManager.pasteInto(app: sourceApp, text: text)
        if !ok {
            errorMessage = "Copied to clipboard! To auto-paste, allow Lektor in System Settings → Privacy & Security → Accessibility."
        }
        return ok
    }
}
