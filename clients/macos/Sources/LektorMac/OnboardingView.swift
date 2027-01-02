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
                        state.skipOnboarding()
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
                        if state.ollamaPullingModel != nil { return true }
                        if state.defaultEngineChoice == .ollama {
                            if state.onboardingLocalRuntime != .custom {
                                let matched = state.discoveredLocalServers.first(where: { $0.id == state.onboardingLocalRuntime.rawValue })
                                guard matched != nil else { return true }
                            }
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
        .task(id: "\(state.onboardingStep)-\(state.defaultEngineChoice.rawValue)-\(state.onboardingLocalRuntime.rawValue)-\(state.discoveredLocalServers.count)-\(state.ollamaRunning)-\(state.ollamaPullingModel ?? "")") {
            let needsPoll: Bool = {
                guard state.showOnboarding,
                      state.onboardingStep == 0,
                      state.defaultEngineChoice == .ollama,
                      state.onboardingLocalRuntime != .custom,
                      state.ollamaPullingModel == nil else {
                    return false
                }
                let matched = state.discoveredLocalServers.contains(where: { $0.id == state.onboardingLocalRuntime.rawValue })
                if matched { return false }
                if state.onboardingLocalRuntime == .ollama && state.ollamaRunning { return false }
                return true
            }()
            guard needsPoll else { return }
            while !Task.isCancelled, state.showOnboarding, state.onboardingStep == 0,
                  state.defaultEngineChoice == .ollama, state.ollamaPullingModel == nil {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { break }
                state.detectLocalAI(autoApply: true, silent: true)
            }
        }
        .onAppear {
            state.captureOnboardingEngineSnapshot()
        }
        .onDisappear {
            state.cancelOllamaModelPull()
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
                    state.cancelOllamaModelPull()
                    state.defaultEngineChoice = .offline
                }

                let localSub: String = {
                    if let first = state.discoveredLocalServers.first {
                        let count = first.models.count
                        return "\(first.label) · \(count) \(count == 1 ? "model" : "models") detected"
                    }
                    if state.ollamaRunning {
                        return state.t("onboarding.ollamaNoModelsTitle")
                    }
                    return state.t("onboarding.engineLocalSub")
                }()
                engineOptionRow(
                    icon: "cpu",
                    title: state.t("onboarding.engineLocalTitle"),
                    subtitle: localSub,
                    badge: (state.discoveredLocalServers.isEmpty && !state.ollamaRunning) ? nil : state.t("onboarding.detectedBadge"),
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
                    state.cancelOllamaModelPull()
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
                    state.cancelOllamaModelPull()
                    state.defaultEngineChoice = .gateway
                }
            }

            if state.defaultEngineChoice == .ollama {
                onboardingLocalSetupCard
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

    private var onboardingLocalSetupCard: some View {
        let runtime = state.onboardingLocalRuntime
        let matchedServer = state.discoveredLocalServers.first(where: { $0.id == runtime.rawValue })

        return VStack(alignment: .leading, spacing: 10) {
            // Segmented Local Runtime Picker + Detect button (single clean architectural bar)
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    runtimeTabButton(.ollama, title: "Ollama")
                    runtimeTabButton(.lmstudio, title: "LM Studio")
                    runtimeTabButton(.mlx, title: "MLX / llama.cpp")
                    runtimeTabButton(.custom, title: state.t("onboarding.runtimeCustom"))
                }
                .padding(2)
                .background(LektorTheme.surfaceQuiet)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                )

                Spacer(minLength: 4)

                Button(state.isDetectingLocalAI ? state.t("btn.scanning") : state.t("btn.detectLocal")) {
                    state.detectLocalAI(autoApply: true)
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                .disabled(state.isDetectingLocalAI || state.ollamaPullingModel != nil)
            }

            // Contextual single-level body for ONLY the chosen local runtime
            switch runtime {
            case .ollama:
                if let srv = matchedServer {
                    connectedLocalRuntimeBody(server: srv)
                } else if state.ollamaRunning {
                    ollamaModelPickerBody
                } else {
                    ollamaInstallGuideBody
                }
            case .lmstudio:
                if let srv = matchedServer {
                    connectedLocalRuntimeBody(server: srv)
                } else {
                    lmStudioGuideBody
                }
            case .mlx:
                if let srv = matchedServer {
                    connectedLocalRuntimeBody(server: srv)
                } else {
                    mlxGuideBody
                }
            case .custom:
                customLocalBody
            }
        }
        .padding(10)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    private func runtimeTabButton(_ runtime: AppState.OnboardingLocalRuntime, title: String) -> some View {
        let isSelected = state.onboardingLocalRuntime == runtime
        let isDetected = state.discoveredLocalServers.contains(where: { $0.id == runtime.rawValue })
            || (runtime == .ollama && state.ollamaRunning)
        return Button {
            if runtime != .ollama {
                state.cancelOllamaModelPull()
            }
            state.onboardingLocalRuntime = runtime
            if let srv = state.discoveredLocalServers.first(where: { $0.id == runtime.rawValue }) {
                state.directBaseURL = srv.baseURL
                if !srv.recommendedModel.isEmpty {
                    state.directModel = srv.recommendedModel
                }
            } else if runtime == .lmstudio {
                state.directBaseURL = "http://127.0.0.1:1234/v1"
            } else if runtime == .mlx {
                state.directBaseURL = "http://127.0.0.1:8080/v1"
            } else if runtime == .ollama {
                state.directBaseURL = "http://127.0.0.1:11434/v1"
            }
        } label: {
            HStack(spacing: 4) {
                if isDetected {
                    Circle()
                        .fill(LektorTheme.suggestion)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(isSelected ? LektorTheme.surfaceElevated : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func connectedLocalRuntimeBody(server: DiscoveredLocalServer) -> some View {
        let count = server.models.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(LektorTheme.suggestion)
                    .frame(width: 6.5, height: 6.5)
                Text("\(server.label) · \(count) \(count == 1 ? "model" : "models")")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(LektorTheme.suggestion)
                Spacer()
                Text(server.baseURL)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            if !server.models.isEmpty {
                Picker("Model", selection: $state.directModel) {
                    ForEach(server.models, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11.5))
            }
        }
    }

    private var ollamaInstallGuideBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.t("onboarding.ollamaNotRunningTitle"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.ollamaNotRunningSub"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                Button(state.t("onboarding.downloadOllama")) {
                    if let url = URL(string: "https://ollama.com/download") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))

                copyableCommandBar("brew install --cask ollama")
            }
            waitingStatusLine(state.t("onboarding.waitingOllama"))
        }
    }

    private var lmStudioGuideBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.t("onboarding.lmStudioTitle"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.lmStudioSub"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(state.t("onboarding.downloadLmStudio")) {
                    if let url = URL(string: "https://lmstudio.ai") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                Spacer()
                waitingStatusLine(state.t("onboarding.waitingLmStudio"))
            }
        }
    }

    private var mlxGuideBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.t("onboarding.mlxTitle"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("onboarding.mlxSub"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            copyableCommandBar("mlx_lm.server --model mlx-community/Qwen2.5-7B-Instruct-4bit --port 8080")
            waitingStatusLine(state.t("onboarding.waitingMlx"))
        }
    }

    private var customLocalBody: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(state.t("onboarding.customLocalSub"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            HStack(spacing: 8) {
                TextField("http://127.0.0.1:11434/v1", text: $state.directBaseURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                TextField("qwen2.5:7b-instruct", text: $state.directModel)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
            }
        }
    }

    private var ollamaModelPickerBody: some View {
        let recTier = LocalAIDiscovery.recommendedOllamaTier(
            forSystemRamGB: LocalAIDiscoveryService.systemRamGB()
        )
        return VStack(alignment: .leading, spacing: 7) {
            Text(state.t("onboarding.ollamaNoModelsTitle"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.primary)

            ForEach(LocalAIDiscovery.curatedOllamaModels) { item in
                let isLite = item.tier == "lite"
                let isRecommended = item.tier == recTier
                let isPullingThis = state.ollamaPullingModel == item.id
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(state.t(isLite ? "onboarding.ollamaLiteTitle" : "onboarding.ollamaBalancedTitle"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.primary)
                            if isRecommended {
                                Text(state.t("onboarding.recommended"))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(LektorTheme.accentInk)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(LektorTheme.accent.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }
                        Text(state.t(isLite ? "onboarding.ollamaLiteSub" : "onboarding.ollamaBalancedSub"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if isPullingThis {
                        Button(state.t("btn.cancel")) {
                            state.cancelOllamaModelPull()
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                    } else {
                        Button(state.t("onboarding.pullModel")) {
                            state.startOllamaModelPull(item.id)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.ollamaPullingModel != nil)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(LektorTheme.surfaceElevated.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                )
            }

            if state.ollamaPullingModel != nil {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: state.ollamaPullPercent ?? 0, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(LektorTheme.accent)
                    if !state.ollamaPullStatus.isEmpty {
                        Text(state.ollamaPullStatus)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            } else if !state.ollamaPullError.isEmpty {
                Text(state.ollamaPullError)
                    .font(.system(size: 10.5))
                    .foregroundColor(LektorTheme.spelling)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func copyableCommandBar(_ command: String) -> some View {
        HStack(spacing: 5) {
            Text(command)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.primary.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button(state.copiedOllamaCommand ? "✓ \(state.t("btn.copied"))" : state.t("btn.copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                state.copiedOllamaCommand = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    state.copiedOllamaCommand = false
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(state.copiedOllamaCommand ? LektorTheme.suggestion : LektorTheme.accentInk)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(LektorTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    private func waitingStatusLine(_ text: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(LektorTheme.accentInk)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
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
