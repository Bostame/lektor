import AppKit
import CryptoKit
import Foundation
import LektorCore
import ServiceManagement

enum SettingsTab: String, CaseIterable, Identifiable {
    case engines
    case writing
    case general

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .engines: return "settings.tabEngines"
        case .writing: return "settings.tabWriting"
        case .general: return "settings.tabGeneral"
        }
    }

    var systemImage: String {
        switch self {
        case .engines: return "sparkles"
        case .writing: return "pencil"
        case .general: return "gearshape"
        }
    }
}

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
    var verifiedStatuses: [String: VerifiedConnectionRecord] = [:]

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

    func credentialFingerprint(url: String, key: String) -> String {
        let normURL = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = SHA256.hash(data: Data("\(normURL)|\(normKey)".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    func currentFingerprint(for keyId: String) -> String {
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

    func saveVerifiedStatuses() {
        if !isEditingSettings, let data = try? JSONEncoder().encode(verifiedStatuses) {
            UserDefaults.standard.set(data, forKey: "lektor.verifiedStatuses")
        }
    }

    func recordVerified(for keyId: String, message: String) {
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

    func clearVerified(for keyId: String) {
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

    func hydrateVerifiedStatus(for keyId: String) {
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
    func recordVerifiedIfNeeded(for keyId: String, fallbackMessage: String) {
        let storeKey = (keyId == "direct") ? directPreset.rawValue : keyId
        let fp = currentFingerprint(for: keyId)
        if let existing = verifiedStatuses[storeKey], existing.fingerprint == fp {
            hydrateVerifiedStatus(for: keyId)
            return
        }
        recordVerified(for: keyId, message: fallbackMessage)
    }

    func saveFetchedModels() {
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
    @Published var ollamaRunning: Bool = false
    @Published var ollamaPullingModel: String? = nil
    @Published var ollamaPullStatus: String = ""
    @Published var ollamaPullPercent: Double? = nil
    @Published var ollamaPullError: String = ""
    enum OnboardingLocalRuntime: String, CaseIterable, Identifiable {
        case ollama
        case lmstudio
        case mlx
        case custom
        var id: String { rawValue }
    }
    @Published var onboardingLocalRuntime: OnboardingLocalRuntime = .ollama
    @Published var copiedOllamaCommand: Bool = false
    @Published var showManualLocalFieldsInOnboarding: Bool = false
    var ollamaPullTask: Task<Void, Never>?
    @Published var showPerActionRouting: Bool = false
    @Published var showOnboarding: Bool {
        didSet { UserDefaults.standard.set(!showOnboarding, forKey: "lektor.onboarded") }
    }
    struct OnboardingEngineSnapshot {
        let connectionMode: ConnectionMode
        let directPreset: DirectProviderPreset
        let directBaseURL: String
        let directModel: String
        let gatewayURL: String
    }
    var onboardingEngineSnapshot: OnboardingEngineSnapshot?
    @Published var onboardingStep: Int = 0
    @Published var onboardingDirectionForward: Bool = true
    @Published var onboardingAccessibilityGranted: Bool = false

    var isRunningFromDiskImage: Bool {
        Bundle.main.bundlePath.hasPrefix("/Volumes/")
    }

    func goToOnboardingStep(_ next: Int) {
        let clamped = max(0, min(2, next))
        guard clamped != onboardingStep else { return }
        if clamped != 0 {
            cancelOllamaModelPull()
        }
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

    func captureOnboardingEngineSnapshot() {
        onboardingEngineSnapshot = OnboardingEngineSnapshot(
            connectionMode: connectionMode,
            directPreset: directPreset,
            directBaseURL: directBaseURL,
            directModel: directModel,
            gatewayURL: gatewayURL
        )
    }

    func skipOnboarding() {
        cancelOllamaModelPull()
        if let snap = onboardingEngineSnapshot {
            connectionMode = snap.connectionMode
            directPreset = snap.directPreset
            directBaseURL = snap.directBaseURL
            directModel = snap.directModel
            gatewayURL = snap.gatewayURL
            onboardingEngineSnapshot = nil
        } else if connectionMode != .offline && !hasConfiguredCredentials(for: defaultEngineChoice) {
            connectionMode = .offline
        }
        completeOnboarding(openSettings: false, loadSample: false)
    }

    func completeOnboarding(openSettings: Bool = false, loadSample: Bool = false) {
        cancelOllamaModelPull()
        onboardingEngineSnapshot = nil
        showManualLocalFieldsInOnboarding = false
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
    @Published var panelWidth: CGFloat = 604
    @Published var editorHeight: CGFloat = 100
    @Published var resultMaxHeight: CGFloat = 175
    @Published var settingsScrollMaxHeight: CGFloat = 520

    func adaptLayout(for screen: NSScreen?) {
        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetWidth: CGFloat
        let targetEditor: CGFloat
        let targetResultMax: CGFloat

        if visible.width <= 1520 {
            targetWidth = 584
            targetEditor = 96
            targetResultMax = 160
        } else if visible.width <= 2040 {
            targetWidth = 604
            targetEditor = 100
            targetResultMax = 175
        } else {
            targetWidth = 640
            targetEditor = 112
            targetResultMax = 215
        }

        let clampedWidth = max(420, min(targetWidth, visible.width - 32))
        // Reserve space for panel header, pinned Settings header + 3-tab bar + footer, and Dock/menu-bar breathing room.
        let targetSettingsMax = max(240, min(floor(visible.height - 285), 720))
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
    @Published var needsPermissionRefresh: Bool = false
    @Published var isRefreshingPermission: Bool = false
    @Published var permissionRefreshNeedsManualFallback: Bool = false
    @Published var permissionCommandCopied: Bool = false
    var dismissedPermissionRefreshThisSession: Bool = false
    var permissionPollTask: Task<Void, Never>?
    static let updateCheckIntervalSeconds: TimeInterval = 24 * 60 * 60
    static let lastUpdateCheckKey = "lektor.lastUpdateCheckAt"
    static let lastTrustedVersionKey = "lektor.lastTrustedAppVersion"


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
    @Published var clipboardHasImage: Bool = false
    @Published var isExtractingOCR: Bool = false
    /// Tracks the clipboard `changeCount` of the last image already extracted so the
    /// contextual `Extract Text` button hides immediately after extraction until a new image is copied.
    var lastExtractedClipboardChangeCount: Int? = nil
    @Published var errorMessage: String?
    @Published var showSettings: Bool = false
    @Published var activeSettingsTab: SettingsTab = .engines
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
    /// Enable offline Apple Vision OCR for screenshots/images in the clipboard.
    @Published var clipboardOCREnabled: Bool {
        didSet {
            if !isEditingSettings {
                UserDefaults.standard.set(clipboardOCREnabled, forKey: "lektor.clipboardOCREnabled")
                refreshClipboardImageState()
            }
        }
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
    var isApplyingAppProfile = false
    /// Suppresses SwiftUI `.onChange` duplicate triggers during atomic global hotkey capture (`⌥⌘L`, `⌃⌥R`, `⌃⌥T`).
    var isApplyingHotkeyCapture = false
    /// Explicit Settings draft mode: edits made in Settings only persist when Save (`✓`) is clicked; Cancel reverts.
    var isEditingSettings = false
    var isRestoringSettings = false

    struct SettingsSnapshot {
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
        let clipboardOCREnabled: Bool
        let launchAtLogin: Bool
        let primaryLanguage: LanguageCode
        let secondaryLanguage: LanguageCode
        let verifiedStatuses: [String: VerifiedConnectionRecord]
        let fetchedModelsByProvider: [String: [String]]
    }
    var settingsSnapshot: SettingsSnapshot?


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

    let client = GatewayClient()
    var debounceTask: Task<Void, Never>?
    var localSpellCheckTask: Task<Void, Never>?
    var deepCheckTask: Task<Void, Never>?
    var activeRewriteTask: Task<Void, Never>?
    var activeRewriteGeneration: UInt64 = 0
    var streamBuffer: String = ""
    var streamFlushTask: Task<Void, Never>?
    var secretSaveTask: Task<Void, Never>?
    var lastPersistedSecrets = LektorSecretBundle()
    var lastRewrittenInput: String = ""

    func scheduleSecretSave() {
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
        if UserDefaults.standard.object(forKey: "lektor.clipboardOCREnabled") == nil {
            self.clipboardOCREnabled = true
        } else {
            self.clipboardOCREnabled = UserDefaults.standard.bool(forKey: "lektor.clipboardOCREnabled")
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

    func applyLaunchAtLogin(_ enabled: Bool) {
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
}
