import AppKit
import LektorCore
import SwiftUI

/// Calm, Editorial Ink & Teal 3-step First-Launch Onboarding hosted inside `LektorFloatingPanel`.
/// Uses a fixed-height content stage so horizontal step transitions glide smoothly with zero
/// vertical panel jump (`UX-04`) and strictly zero view-local SwiftUI state properties (`CODE-02`).
struct OnboardingView: View {
    @ObservedObject var state: AppState

    private var stepTransition: AnyTransition {
        let insertEdge: Edge = state.onboardingDirectionForward ? .trailing : .leading
        let removeEdge: Edge = state.onboardingDirectionForward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertEdge).combined(with: .opacity),
            removal: .move(edge: removeEdge).combined(with: .opacity)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top step indicator + Skip (hidden on final step)
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx == state.onboardingStep ? LektorTheme.accent : LektorTheme.borderControl)
                            .frame(width: idx == state.onboardingStep ? 20 : 6, height: 5)
                            .animation(.easeInOut(duration: 0.22), value: state.onboardingStep)
                    }
                }
                Text("\(state.onboardingStep + 1) / 3")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundColor(.secondary)
                Spacer()
                if state.onboardingStep < 2 {
                    Button(state.t("onboarding.skip")) {
                        if state.connectionMode != .offline && !state.hasConfiguredCredentials(for: state.defaultEngineChoice) {
                            state.connectionMode = .offline
                        }
                        state.completeOnboarding(openSettings: false, loadSample: false)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
                }
            }

            if state.isRunningFromDiskImage {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 12))
                        .foregroundColor(LektorTheme.accentInk)
                    Text(state.t("onboarding.dmgTip"))
                        .font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.accent.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(LektorTheme.accent.opacity(0.32), lineWidth: 0.75)
                )
            }

            // Fixed-height animated stage prevents any vertical window jump between steps
            ZStack(alignment: .topLeading) {
                if state.onboardingStep == 0 {
                    stepEngineView
                        .id("step-0")
                        .transition(stepTransition)
                } else if state.onboardingStep == 1 {
                    stepPermissionsView
                        .id("step-1")
                        .transition(stepTransition)
                } else {
                    stepReadyView
                        .id("step-2")
                        .transition(stepTransition)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 292, alignment: .topLeading)
            .clipped()

            Divider()

            // Footer navigation
            HStack(spacing: 8) {
                if state.onboardingStep > 0 {
                    Button(state.t("onboarding.back")) {
                        state.goToOnboardingStep(state.onboardingStep - 1)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
                Spacer()
                if state.onboardingStep < 2 {
                    let step0Blocked: Bool = {
                        guard state.onboardingStep == 0 else { return false }
                        if state.defaultEngineChoice == .ollama {
                            return state.directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || state.directModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        }
                        if state.defaultEngineChoice == .gateway {
                            return state.gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        }
                        return false
                    }()
                    Button(state.t("onboarding.continue")) {
                        state.goToOnboardingStep(state.onboardingStep + 1)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                    .disabled(step0Blocked)
                    .opacity(step0Blocked ? 0.5 : 1.0)
                } else {
                    let needsCreds = !state.hasConfiguredCredentials(for: state.defaultEngineChoice)
                    if needsCreds {
                        Button(state.t("onboarding.configureInSettings")) {
                            state.completeOnboarding(openSettings: true, loadSample: false)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                    } else {
                        Button(state.t("onboarding.trySample")) {
                            state.completeOnboarding(openSettings: false, loadSample: true)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))

                        Button(state.t("btn.startWriting")) {
                            state.completeOnboarding(openSettings: false, loadSample: false)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                    }
                }
            }
        }
        .task(id: state.onboardingStep) {
            if state.onboardingStep == 0 && state.discoveredLocalServers.isEmpty {
                state.detectLocalAI(autoApply: false)
            }
            if state.onboardingStep == 1 {
                state.refreshAccessibilityStatus()
                while !Task.isCancelled && state.showOnboarding && state.onboardingStep == 1 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    state.refreshAccessibilityStatus()
                }
            }
        }
    }

    // MARK: - Step 1: Welcome & Engine

    private var stepEngineView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.t("onboarding.welcomeTitle"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.welcomeSub"))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 7) {
                engineOptionRow(
                    icon: "checkmark.shield",
                    title: state.t("onboarding.engineOfflineTitle"),
                    subtitle: state.t("onboarding.engineOfflineSub"),
                    isSelected: state.defaultEngineChoice == .offline
                ) {
                    state.defaultEngineChoice = .offline
                }

                let localSub: String = {
                    if let first = state.discoveredLocalServers.first {
                        let count = first.models.count
                        return "\(first.label) · \(count) \(count == 1 ? "model" : "models") detected"
                    }
                    return state.t("onboarding.engineLocalSub")
                }()
                engineOptionRow(
                    icon: "cpu",
                    title: state.t("onboarding.engineLocalTitle"),
                    subtitle: localSub,
                    badge: state.discoveredLocalServers.isEmpty ? nil : state.t("onboarding.detectedBadge"),
                    isSelected: state.defaultEngineChoice == .ollama
                ) {
                    state.defaultEngineChoice = .ollama
                    if let first = state.discoveredLocalServers.first {
                        state.directBaseURL = first.baseURL
                        if !first.recommendedModel.isEmpty {
                            state.directModel = first.recommendedModel
                        }
                    } else {
                        state.detectLocalAI(autoApply: true)
                    }
                }

                engineOptionRow(
                    icon: "key",
                    title: state.t("onboarding.engineCloudTitle"),
                    subtitle: state.t("onboarding.engineCloudSub"),
                    isSelected: [.gemini, .claude, .openai, .mistral, .custom].contains(state.defaultEngineChoice)
                ) {
                    if ![.gemini, .claude, .openai, .mistral, .custom].contains(state.defaultEngineChoice) {
                        state.defaultEngineChoice = .gemini
                    }
                }

                engineOptionRow(
                    icon: "server.rack",
                    title: state.t("onboarding.engineGatewayTitle"),
                    subtitle: state.t("onboarding.engineGatewaySub"),
                    isSelected: state.defaultEngineChoice == .gateway
                ) {
                    state.defaultEngineChoice = .gateway
                }
            }

            if state.defaultEngineChoice == .ollama {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(state.t("onboarding.engineLocalTitle"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.primary)
                        Spacer()
                        if !state.localAIStatusText.isEmpty {
                            Text(state.localAIStatusText)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(
                                    state.isDetectingLocalAI
                                        ? .secondary
                                        : (state.discoveredLocalServers.isEmpty ? LektorTheme.spelling : LektorTheme.suggestion)
                                )
                                .lineLimit(1)
                        }
                        Button(state.isDetectingLocalAI ? state.t("btn.scanning") : state.t("btn.detectLocal")) {
                            state.detectLocalAI(autoApply: true)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.isDetectingLocalAI)
                    }
                    HStack(spacing: 8) {
                        TextField("http://127.0.0.1:11434/v1", text: $state.directBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        TextField("qwen2.5:7b-instruct", text: $state.directModel)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                    }
                }
                .padding(9)
                .background(LektorTheme.surfaceQuiet)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                )
            } else if state.defaultEngineChoice == .gateway {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(state.t("onboarding.engineGatewayTitle"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.primary)
                        Spacer()
                        if case .ok(let msg) = state.gatewayTestStatus {
                            Text("● \(msg)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(LektorTheme.suggestion)
                                .lineLimit(1)
                        } else if case .failed(let msg) = state.gatewayTestStatus {
                            Text(msg)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(LektorTheme.spelling)
                                .lineLimit(1)
                        }
                        Button(state.gatewayTestStatus == .testing ? state.t("btn.testing") : state.t("btn.test")) {
                            Task { await state.refreshProviders(userInitiated: true) }
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.gatewayTestStatus == .testing)
                    }
                    HStack(spacing: 8) {
                        TextField("https://your-gateway.example.com", text: $state.gatewayURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        SecureField("Paste LEKTOR_API_KEY…", text: $state.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                    }
                    if !state.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack {
                            Text("● \(state.t("settings.savedKeychain"))")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button(state.t("btn.clearKey")) {
                                state.apiKey = ""
                                state.selectedProvider = ""
                                state.providers = []
                                state.gatewayTestStatus = .idle
                                state.flushSecretsNow()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.secondary)
                        }
                    }
                    if !state.providers.isEmpty {
                        Picker("Model", selection: $state.selectedProvider) {
                            Text("Auto (Server Default)").tag("")
                            ForEach(state.providers) { p in
                                let display = p.model.isEmpty || p.label.localizedCaseInsensitiveContains(p.model)
                                    ? p.label
                                    : "\(p.label) (\(p.model))"
                                Text(display).tag(p.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 11.5))
                    }
                }
                .padding(9)
                .background(LektorTheme.surfaceQuiet)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                )
            }
        }
    }

    private func engineOptionRow(
        icon: String,
        title: String,
        subtitle: String,
        badge: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? LektorTheme.accent.opacity(0.16) : LektorTheme.surfaceQuiet)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(isSelected ? LektorTheme.accent.opacity(0.32) : LektorTheme.borderSubtle, lineWidth: 0.75)
                        )
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(isSelected ? LektorTheme.accentInk : .secondary)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.primary)
                        if let badge {
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(LektorTheme.accentInk)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(LektorTheme.accent.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundColor(isSelected ? LektorTheme.accent : LektorTheme.borderControl)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isSelected ? LektorTheme.surfaceElevated : LektorTheme.surfaceQuiet)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? LektorTheme.accent.opacity(0.32) : LektorTheme.borderSubtle, lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 2: Global Hotkeys & Accessibility

    private var stepPermissionsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.t("onboarding.permTitle"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.permSub"))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 7) {
                shortcutPreviewRow(keys: "⌥⌘L", label: state.t("tab.fix"))
                shortcutPreviewRow(keys: "⌃⌥R", label: state.t("tab.rewrite"))
                shortcutPreviewRow(keys: "⌃⌥T", label: state.t("tab.translate"))
            }
            .padding(11)
            .background(LektorTheme.surfaceQuiet)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.t("settings.shortcutPermission"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.primary)
                    Text(state.t("onboarding.permPrivacyNote"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if state.onboardingAccessibilityGranted {
                    activeStatusPill
                } else {
                    Button(state.t("onboarding.permGrant")) {
                        _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                        GlobalHotkeyManager.openAccessibilitySettings()
                        state.refreshAccessibilityStatus()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                }
            }
            .padding(11)
            .background(LektorTheme.surfaceQuiet)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )
        }
    }

    private var activeStatusPill: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 11))
            Text(state.t("onboarding.permActive"))
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundColor(LektorTheme.suggestion)
    }

    private func shortcutPreviewRow(keys: String, label: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary)
            Spacer()
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(LektorTheme.accentInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(LektorTheme.accent.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    // MARK: - Step 3: Ready Summary

    private var stepReadyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.t("onboarding.readyTitle"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.readySub"))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 9) {
                summaryRow(
                    label: state.t("onboarding.summaryEngine"),
                    value: state.defaultEngineChoice.label
                )
                Divider()
                summaryRow(
                    label: state.t("settings.languagePair"),
                    value: "\(state.primaryLanguage.displayName) ⇄ \(state.secondaryLanguage.displayName)"
                )
                Divider()
                HStack {
                    Text(state.t("settings.shortcutPermission"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    if state.onboardingAccessibilityGranted {
                        activeStatusPill
                    } else {
                        Text(state.t("onboarding.permOptional"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                Divider()
                HStack(spacing: 6) {
                    Text(state.t("onboarding.browserExtensions"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    browserStoreLink(
                        title: "Chrome",
                        urlString: "https://chromewebstore.google.com/detail/lektor/kiihcfacgomnimolaofkimicpfnnodjo"
                    )
                    Text("·")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    browserStoreLink(
                        title: "Edge",
                        urlString: "https://microsoftedge.microsoft.com/addons/detail/cdjnkdcnhefhdiflpalkimlofkcmcfpm"
                    )
                    Text("·")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    browserStoreLink(
                        title: "Firefox",
                        urlString: "https://addons.mozilla.org/en-US/firefox/addon/lektor/"
                    )
                }
            }
            .padding(12)
            .background(LektorTheme.surfaceQuiet)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )
        }
    }

    private func browserStoreLink(title: String, urlString: String) -> some View {
        Button {
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 2.5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundColor(LektorTheme.accentInk)
        }
        .buttonStyle(.plain)
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary)
        }
    }
}
