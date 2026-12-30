import AppKit
import LektorCore
import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var state: AppState
    var onDismissPanel: (() -> Void)? = nil
    var onRepositionPanel: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 10) {
                headerBar
                Rectangle()
                    .fill(LektorTheme.borderSubtle)
                    .frame(height: 0.75)
                    .padding(.horizontal, -16)
            }

            Group {
                if state.showOnboarding {
                    OnboardingView(state: state)
                        .transition(.opacity)
                } else if state.showSettings {
                    SettingsView(state: state)
                        .transition(.opacity)
                } else if state.showShortcutGuide {
                    ShortcutGuideView(
                        isGerman: state.uiLanguage == .de
                            || (state.uiLanguage == .auto && (Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false)),
                        onOpenWelcomeGuide: {
                            state.showShortcutGuide = false
                            state.onboardingStep = 0
                            state.refreshAccessibilityStatus()
                            state.showOnboarding = true
                            onRepositionPanel?()
                        },
                        welcomeGuideLabel: state.t("onboarding.replayButton")
                    )
                    .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: 11) {
                        primaryTabBar
                        if state.activePrimaryTab == .rewrite {
                            VStack(spacing: 6) {
                                rewriteStyleStrip
                                customInstructionBar
                            }
                            .transition(.opacity)
                        }
                        secondaryControlsRow
                        if state.needsPermissionRefresh {
                            permissionRefreshBanner
                                .transition(.opacity)
                        }
                        if state.needsAIConnectionNotice {
                            aiRequiredNoticeCard
                                .transition(.opacity)
                        }
                        editorSection
                        if state.activePrimaryTab == .fix
                            && !state.localHints.isEmpty
                            && state.lastResult == nil
                            && !(state.isLoading && !state.streamingText.isEmpty) {
                            localHintsBar
                                .transition(.opacity)
                        }
                        if let error = state.errorMessage {
                            errorBannerSection(error)
                                .transition(.opacity)
                        }
                        if state.isLoading && !state.streamingText.isEmpty {
                            streamingPreviewSection(state.streamingText)
                                .transition(.opacity)
                        } else if let result = state.lastResult {
                            diffResultSection(result)
                                .transition(.opacity)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(width: state.panelWidth, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: MeasuredHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(MeasuredHeightKey.self) { height in
            guard height > 120, abs(state.measuredContentHeight - height) > 1.0 else { return }
            state.measuredContentHeight = height
        }
        .background(AutoSizingWindowBridge(targetWidth: state.panelWidth, targetHeight: state.measuredContentHeight))
        .task {
            await state.refreshProviders()
        }
        .onChange(of: state.inputText) { _ in
            guard !state.isApplyingHotkeyCapture else { return }
            state.handleInputChanged()
        }
        .onChange(of: state.selectedMode) { _ in
            guard !state.isApplyingHotkeyCapture else { return }
            state.handleControlChanged()
        }
        .onChange(of: state.selectedLanguage) { _ in
            guard !state.isApplyingHotkeyCapture else { return }
            state.handleControlChanged()
        }
        .onChange(of: state.selectedFormality) { _ in
            guard !state.isApplyingHotkeyCapture else { return }
            state.handleControlChanged()
        }
        .onChange(of: state.showOnboarding) { _ in
            onRepositionPanel?()
        }
    }

    var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Button {
                    if state.showSettings {
                        state.cancelSettings()
                    } else if state.showShortcutGuide {
                        state.showShortcutGuide = false
                    }
                } label: {
                    HStack(spacing: 7) {
                        LektorBrandMark()
                            .frame(width: 19, height: 19)
                        Text("Lektor")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundColor(.primary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!(state.showSettings || state.showShortcutGuide))
                if let release = state.availableUpdate, !(state.showSettings || state.showOnboarding) {
                    Button {
                        state.beginEditingSettings()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("v\(release.version)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        }
                        .foregroundColor(LektorTheme.accentInk)
                        .padding(.horizontal, 6.5)
                        .frame(height: 19)
                        .background(
                            Capsule()
                                .fill(LektorTheme.accent.opacity(0.16))
                        )
                        .overlay(
                            Capsule()
                                .stroke(LektorTheme.accent.opacity(0.35), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Update available: Lektor v\(release.version) — click to install in Settings")
                }
            }

            Spacer()

            if !(state.showSettings || state.showOnboarding) {
                headerProviderChip

                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)
            }

            HStack(spacing: 2) {
                if !state.showOnboarding {
                if state.showSettings || state.showShortcutGuide {
                    LektorToolbarIconButton(
                        systemName: "house",
                        isActive: false,
                        helpText: state.t("tooltip.home")
                    ) {
                        if state.showSettings {
                            state.cancelSettings()
                        } else {
                            state.showShortcutGuide = false
                        }
                    }
                }

                LektorToolbarIconButton(
                    systemName: state.isPinned ? "pin.fill" : "pin",
                    isActive: state.isPinned,
                    helpText: state.isPinned
                        ? state.t("tooltip.unpin")
                        : state.t("tooltip.pin")
                ) {
                    state.isPinned.toggle()
                }

                LektorToolbarIconButton(
                    systemName: state.showShortcutGuide ? "xmark.circle" : "questionmark.circle",
                    isActive: false,
                    helpText: state.t("tooltip.shortcuts")
                ) {
                    if state.isEditingSettings {
                        state.cancelSettings()
                    } else {
                        state.showSettings = false
                        state.showOnboarding = false
                    }
                    state.showShortcutGuide.toggle()
                }

                let isSettingsOpen = state.showSettings || state.showOnboarding
                let settingsIcon: String = {
                    if state.settingsSaveFeedback == .failed { return "xmark.circle.fill" }
                    if isSettingsOpen { return "checkmark.circle" }
                    switch state.settingsSaveFeedback {
                    case .saved: return "checkmark.circle.fill"
                    case .failed: return "xmark.circle.fill"
                    case .none: return "gearshape"
                    }
                }()
                let settingsTint: Color? = {
                    if state.settingsSaveFeedback == .failed { return LektorTheme.spelling }
                    if isSettingsOpen { return nil }
                    switch state.settingsSaveFeedback {
                    case .saved: return LektorTheme.suggestion
                    case .failed: return LektorTheme.spelling
                    case .none: return nil
                    }
                }()
                let settingsHelpText: String = {
                    if state.settingsSaveFeedback == .failed {
                        return state.errorMessage ?? "Settings could not be saved — check URL"
                    }
                    if isSettingsOpen { return state.t("tooltip.saveDone") }
                    switch state.settingsSaveFeedback {
                    case .saved: return "Settings saved"
                    case .failed: return state.errorMessage ?? "Settings could not be saved — check URL"
                    case .none:
                        if let release = state.availableUpdate {
                            return "\(state.t("tooltip.settings")) (Update v\(release.version))"
                        }
                        return state.t("tooltip.settings")
                    }
                }()
                LektorToolbarIconButton(
                    systemName: settingsIcon,
                    isActive: false,
                    feedbackTint: settingsTint,
                    helpText: settingsHelpText
                ) {
                    state.showShortcutGuide = false
                    if isSettingsOpen {
                        let validationError = state.commitSettings()
                        state.errorMessage = validationError
                        withAnimation(.easeOut(duration: 0.16)) {
                            state.settingsSaveFeedback = validationError != nil ? .failed : .saved
                        }
                        Task {
                            if validationError == nil {
                                await state.refreshProviders()
                            }
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            await MainActor.run {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    state.settingsSaveFeedback = .none
                                }
                            }
                        }
                    } else {
                        state.beginEditingSettings()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if state.availableUpdate != nil && !isSettingsOpen {
                        Circle()
                            .fill(LektorTheme.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: -3, y: 3)
                            .allowsHitTesting(false)
                    }
                }
                }

                LektorToolbarIconButton(
                    systemName: "power",
                    isDestructive: true,
                    helpText: state.t("tooltip.quit")
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .background(WindowDragHandle())
    }

    @ViewBuilder
    var headerProviderChip: some View {
        let tab = state.activePrimaryTab
        let effRoute = state.effectiveRoute(for: tab)
        let chipText: String = {
            switch effRoute {
            case .offline:
                return "Offline (0 ms)"
            case .gateway:
                if let ov = state.sessionEngineOverrides[tab], ov.route == .gateway {
                    return ov.label
                }
                return activeProviderLabel
            case .deepl:
                return "DeepL API"
            case .ollama:
                let runtime = DirectProviderPreset.localRuntimeLabel(for: state.baseURL(for: .ollama))
                let shortMod = shortModelName(state.effectiveModel(for: tab, route: .ollama))
                return shortMod.isEmpty ? runtime : "\(runtime) (\(shortMod))"
            default:
                let shortMod = shortModelName(state.effectiveModel(for: tab, route: effRoute))
                let name = effRoute.directPreset?.shortLabel ?? effRoute.label
                return shortMod.isEmpty ? name : "\(name) (\(shortMod))"
            }
        }()
        let isReady: Bool = {
            switch effRoute {
            case .offline: return false
            case .gateway:
                if case .failed = state.gatewayTestStatus { return false }
                if case .ok = state.gatewayTestStatus { return true }
                return !state.providers.isEmpty
            case .deepl: return !state.deeplAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .ollama, .custom: return !state.baseURL(for: effRoute).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            default: return !state.apiKey(for: effRoute).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }()
        let options = state.availableEngineOptions(for: tab)

        Menu {
            Button {
                state.selectEngineOption(nil, for: tab)
            } label: {
                if state.sessionEngineOverrides[tab] == nil {
                    Label(state.t("engine.autoDefault"), systemImage: "checkmark")
                } else {
                    Text(state.t("engine.autoDefault"))
                }
            }
            if !options.isEmpty {
                Divider()
            }
            ForEach(options) { opt in
                Button {
                    state.selectEngineOption(opt, for: tab)
                } label: {
                    if state.isEngineOptionSelected(opt, for: tab) {
                        Label(opt.label, systemImage: "checkmark")
                    } else {
                        Text(opt.label)
                    }
                }
            }
            if !options.isEmpty {
                Divider()
            }
            Button(state.t("engine.configure")) {
                state.beginEditingSettings()
                state.showPerActionRouting = true
            }
        } label: {
            providerChipContent(text: chipText, connected: isReady)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(PillChipSurface(showChevron: true))
        .help("\(tab.label): \(chipText) — click to switch engine (\(allTabsEngineSummary))")
    }

    private var allTabsEngineSummary: String {
        let labelFor: (PrimaryTab) -> String = { tab in
            let r = state.routeForTab(tab)
            if r == .gateway || (r == .inherit && state.connectionMode == .gateway) {
                return activeProviderLabel
            }
            if r == .offline || (r == .inherit && state.connectionMode == .offline) {
                return "Offline"
            }
            if r == .deepl { return "DeepL API" }
            if r != .inherit {
                if r == .ollama {
                    return DirectProviderPreset.localRuntimeLabel(for: state.baseURL(for: .ollama))
                }
                return r.directPreset?.shortLabel ?? r.label
            }
            if state.directPreset == .ollama {
                return DirectProviderPreset.localRuntimeLabel(for: state.directBaseURL)
            }
            return state.directPreset.shortLabel
        }
        return "Fix: \(labelFor(.fix)) · Rewrite: \(labelFor(.rewrite)) · Translate: \(labelFor(.translate))"
    }

    /// 3-Pillar Primary Bar: Fix (⌘1) · Rewrite (⌘2) · Translate (⌘3).
    /// Calm, native elevated tab surface + Editorial Teal active icon (zero neon glow).
    var primaryTabBar: some View {
        HStack(spacing: 3) {
            ForEach(Array(PrimaryTab.allCases.enumerated()), id: \.element.id) { idx, tab in
                let isSelected = state.activePrimaryTab == tab
                Button {
                    state.selectPrimaryTab(tab)
                } label: {
                    HStack(spacing: 5.5) {
                        Group {
                            if tab == .rewrite {
                                RewritePencilIcon()
                                    .frame(width: 12.5, height: 12.5)
                            } else {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .foregroundColor(isSelected ? LektorTheme.accentInk : .secondary)
                        Text(L10n.tabLabel(tab, locale: state.uiLanguage))
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(isSelected ? LektorTheme.surfaceElevated : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
                            )
                            .shadow(color: isSelected ? Color.black.opacity(0.18) : Color.clear, radius: 2, y: 1)
                            .animation(.easeOut(duration: 0.15), value: isSelected)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("\(L10n.tabLabel(tab, locale: state.uiLanguage)) (⌘\(idx + 1))")
            }
        }
        .padding(3)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    /// Contextual Rewrite Style Strip — appears cleanly below primary tabs when Rewrite (⌘2) is active.
    /// Formal automatically maps to German 'Sie'; Casual maps to German 'du'.
    var rewriteStyleStrip: some View {
        HStack(spacing: 3) {
            ForEach(RewriteMode.rewriteStyles) { mode in
                let isSelected = state.selectedMode == mode
                let tooltip: String = {
                    switch mode {
                    case .professional: return "Formal tone (German: Sie / Ihr)"
                    case .casual: return "Casual tone (German: du / ihr)"
                    default: return mode.label
                    }
                }()
                Button {
                    state.selectedMode = mode
                } label: {
                    Text(L10n.styleLabel(mode, locale: state.uiLanguage))
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.primary.opacity(0.12) : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isSelected ? Color.primary.opacity(0.14) : Color.clear, lineWidth: 0.75)
                                )
                                .animation(.easeOut(duration: 0.14), value: isSelected)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(tooltip)
            }
        }
        .padding(2.5)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// Optional 1-line custom editing instruction ("Ask Lektor") under Rewrite.
    /// Wrapped inside sanitized <instruction>...</instruction> framing (never logged, prompt-injection safe).
    var customInstructionBar: some View {
        let canRun = !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !state.isLoading
        return HStack(spacing: 7) {
            Image(systemName: "text.bubble")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(state.customInstruction.isEmpty ? .secondary : LektorTheme.accentInk)
            TextField(
                state.t("placeholder.askLektor"),
                text: $state.customInstruction
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .onSubmit {
                if canRun { state.triggerImmediateAI() }
            }
            if !state.customInstruction.isEmpty {
                Button {
                    state.customInstruction = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help("Clear instruction")
            }
            Button {
                state.triggerImmediateAI()
            } label: {
                Text(state.t("btn.run"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(canRun ? .primary : .secondary.opacity(0.6))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(canRun ? 0.10 : 0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.primary.opacity(canRun ? 0.16 : 0.08), lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canRun)
            .help("Apply instruction (Enter)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .frame(height: 30)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    state.customInstruction.isEmpty ? LektorTheme.borderSubtle : LektorTheme.accent.opacity(0.42),
                    lineWidth: 0.75
                )
        )
    }

    /// Inline Segmented Pill Group for Language: [🌐 Auto | L1 | L2] (1-click, dynamic pair).
    private var languagePillGroup: some View {
        HStack(spacing: 2) {
            ForEach(state.hudLanguageOptions) { lang in
                let isSelected = state.selectedLanguage == lang
                let label = lang.shortCode
                Button {
                    state.selectedLanguage = lang
                } label: {
                    HStack(spacing: 4) {
                        if lang == .auto {
                            Image(systemName: "globe")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        Text(label)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, lang == .auto ? 8 : 7.5)
                    .frame(height: 20)
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .background(isSelected ? Color.primary.opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: 24)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(LektorTheme.borderSubtle, lineWidth: 0.75))
        .fixedSize()
        .help(
            state.activePrimaryTab == .translate
                ? "Target language (Auto flips \(state.primaryLanguage.shortCode) ⇄ \(state.secondaryLanguage.shortCode))"
                : "Input language (Auto never translates)"
        )
    }

    /// Inline Segmented Pill Group for Translation Tone: [👥 Auto | Formal | Casual] (German Sie / du).
    private var tonePillGroup: some View {
        let items: [(FormalityLevel, String)] = [
            (.auto, state.t("tone.auto")),
            (.formal, state.t("tone.formal")),
            (.informal, state.t("tone.casual")),
        ]
        return HStack(spacing: 2) {
            ForEach(items, id: \.0) { formality, title in
                let isSelected = state.selectedFormality == formality
                Button {
                    state.selectedFormality = formality
                } label: {
                    HStack(spacing: 4) {
                        if formality == .auto {
                            Image(systemName: "person.2")
                                .font(.system(size: 10, weight: .medium))
                        }
                        Text(title)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7.5)
                    .frame(height: 20)
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .background(isSelected ? Color.primary.opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: 24)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(LektorTheme.borderSubtle, lineWidth: 0.75))
        .fixedSize()
        .help({
            let hintLang = state.selectedLanguage != .auto
                ? state.selectedLanguage
                : (state.secondaryLanguage != .en ? state.secondaryLanguage : state.primaryLanguage)
            return "Translation tone: Auto, Formal, or Casual (\(hintLang.registerHint))"
        }())
    }

    /// Unified Utility Row — 1-click inline Auto/EN/DE & Tone pills matching Browser Extension & PWA.
    var secondaryControlsRow: some View {
        HStack(spacing: 6) {
            languagePillGroup

            if state.activePrimaryTab == .translate {
                tonePillGroup
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }

            Spacer()

            // Saved Styles Icon Chip (matching capsule surface)
            Menu {
                Section("Quick Styles") {
                    ForEach(state.allPresets) { preset in
                        Button(preset.name) {
                            state.applyPreset(preset)
                        }
                    }
                }
                Divider()
                Button("Save Current Style") {
                    state.saveCurrentAsPreset()
                }
                if !state.customPresets.isEmpty {
                    Menu("Remove Custom") {
                        ForEach(state.customPresets) { p in
                            Button("Delete \(p.name)", role: .destructive) {
                                state.deleteCustomPreset(id: p.id)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "bookmark")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .modifier(PillChipSurface(showChevron: true))
            .help(state.t("tooltip.savedStyles"))

            // Compact Explain Toggle (matching capsule surface & height)
            Button {
                state.toggleExplainChanges()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: state.explainChanges ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 10.5))
                    if state.explainChanges {
                        Text(state.t("btn.why"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundColor(state.explainChanges ? LektorTheme.accentInk : .secondary)
                .modifier(PillChipSurface(isActive: state.explainChanges))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Explain changes: include 1–3 brief 'Why' bullets after AI output (⌘E)")
        }
    }

    func shortModelName(_ model: String) -> String {
        let base = model.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/")
            .last
            .map(String.init) ?? ""
        guard !base.isEmpty else { return "" }
        let pattern = #"(:latest|-(instruct|chat|latest|preview|it|q[0-9][a-z0-9_]*|fp16|bf16))+$"#
        return base
            .replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func formatProviderBadge(provider: String, model: String) -> String {
        let key = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let short = shortModelName(model)
        if key == "offline" {
            return model.isEmpty ? "Offline (0 ms)" : "Offline (\(model))"
        }
        if key == "deepl" {
            return "DeepL API"
        }
        if key == "self-hosted" || key == "self_hosted" || key == "homelab" || key.hasPrefix("self-hosted:") {
            return short.isEmpty ? "Self-Hosted" : "Self-Hosted (\(short))"
        }
        if key == "ollama" {
            let runtime = DirectProviderPreset.localRuntimeLabel(for: state.baseURL(for: .ollama))
            return short.isEmpty ? runtime : "\(runtime) (\(short))"
        }
        let niceNames: [String: String] = [
            "gemini": "Gemini",
            "claude": "Claude",
            "openai": "OpenAI",
            "mistral": "Mistral",
            "custom": "Custom",
        ]
        if let name = niceNames[key] {
            return short.isEmpty ? name : "\(name) (\(short))"
        }
        return short.isEmpty ? provider : "\(provider) (\(short))"
    }

    var activeProviderLabel: String {
        let active: ProviderInfo? = {
            if let found = state.providers.first(where: { $0.id == state.selectedProvider }) {
                return found
            }
            return state.providers.first(where: { $0.isDefault })
        }()
        guard let provider = active else { return "Gateway" }
        let key = provider.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key == "self-hosted" || key == "self_hosted" || key == "homelab" || key.hasPrefix("self-hosted:") {
            let short = shortModelName(provider.model)
            return short.isEmpty ? "Self-Hosted" : "Self-Hosted (\(short))"
        }
        return provider.label
            .replacingOccurrences(of: "Google ", with: "")
            .replacingOccurrences(of: "Anthropic ", with: "")
            .replacingOccurrences(of: " AI", with: "")
    }

    func providerChipContent(text: String, connected: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(connected ? LektorTheme.suggestion : Color.secondary.opacity(0.45))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary.opacity(0.92))
                .lineLimit(1)
        }
        .fixedSize()
    }

}
