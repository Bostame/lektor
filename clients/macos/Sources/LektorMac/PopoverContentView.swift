import AppKit
import LektorCore
import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var state: AppState
    var onDismissPanel: (() -> Void)? = nil
    @Namespace private var primaryTabNamespace
    @Namespace private var styleSubNamespace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            Group {
                if state.showSettings || state.showOnboarding {
                    SettingsView(state: state)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if state.showShortcutGuide {
                    ShortcutGuideView()
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    VStack(alignment: .leading, spacing: 11) {
                        primaryTabBar
                        if state.activePrimaryTab == .rewrite {
                            VStack(spacing: 6) {
                                rewriteStyleStrip
                                customInstructionBar
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        secondaryControlsRow
                        if state.needsAIConnectionNotice {
                            aiRequiredNoticeCard
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        editorSection
                        if state.activePrimaryTab == .fix
                            && !state.localHints.isEmpty
                            && state.lastResult == nil
                            && !(state.isLoading && !state.streamingText.isEmpty) {
                            localHintsBar
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if let error = state.errorMessage {
                            errorBannerSection(error)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if state.isLoading && !state.streamingText.isEmpty {
                            streamingPreviewSection(state.streamingText)
                                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                        } else if let result = state.lastResult {
                            diffResultSection(result)
                                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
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
        .animation(.spring(response: 0.26, dampingFraction: 0.85), value: state.showOnboarding)
        .animation(.spring(response: 0.26, dampingFraction: 0.85), value: state.showSettings)
        .animation(.spring(response: 0.26, dampingFraction: 0.85), value: state.showShortcutGuide)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: state.selectedMode)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: state.localHints.count)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: state.lastResult?.requestId)
        .animation(.easeOut(duration: 0.18), value: state.isLoading)
        .task {
            await state.refreshProviders()
        }
        .onChange(of: state.inputText) { _ in
            state.handleInputChanged()
        }
        .onChange(of: state.selectedMode) { _ in
            state.handleControlChanged()
        }
        .onChange(of: state.selectedLanguage) { _ in
            state.handleControlChanged()
        }
        .onChange(of: state.selectedFormality) { _ in
            state.handleControlChanged()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                LektorBrandMark()
                    .frame(width: 19, height: 19)
                Text("Lektor")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(.primary)
            }

            Spacer()

            headerProviderChip

            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 1, height: 14)
                .padding(.horizontal, 2)

            HStack(spacing: 2) {
                LektorToolbarIconButton(
                    systemName: state.isPinned ? "pin.fill" : "pin",
                    isActive: state.isPinned,
                    helpText: state.isPinned
                        ? "Pinned on top — click to auto-hide when clicking another app"
                        : "Auto-hides when clicking away — click to pin window on top"
                ) {
                    state.isPinned.toggle()
                }

                LektorToolbarIconButton(
                    systemName: state.showShortcutGuide ? "xmark.circle" : "questionmark.circle",
                    isActive: false,
                    helpText: "Keyboard Shortcuts"
                ) {
                    state.showSettings = false
                    state.showOnboarding = false
                    state.showShortcutGuide.toggle()
                }

                let isSettingsOpen = state.showSettings || state.showOnboarding
                let settingsIcon: String = {
                    if isSettingsOpen { return "checkmark.circle" }
                    switch state.settingsSaveFeedback {
                    case .saved: return "checkmark.circle.fill"
                    case .failed: return "xmark.circle.fill"
                    case .none: return "gearshape"
                    }
                }()
                let settingsTint: Color? = {
                    if isSettingsOpen { return nil }
                    switch state.settingsSaveFeedback {
                    case .saved: return LektorTheme.suggestion
                    case .failed: return LektorTheme.spelling
                    case .none: return nil
                    }
                }()
                let settingsHelpText: String = {
                    if isSettingsOpen { return "Save & Done" }
                    switch state.settingsSaveFeedback {
                    case .saved: return "Settings saved"
                    case .failed: return state.errorMessage ?? "Settings could not be saved — check URL"
                    case .none: return "Settings"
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
                        let validationError: String? = {
                            if state.connectionMode == .gateway {
                                let raw = state.gatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let u = URL(string: raw), let s = u.scheme?.lowercased(), (s == "http" || s == "https"), u.host != nil else {
                                    return "Invalid Gateway URL — enter a valid http:// or https:// address in Settings."
                                }
                            } else if state.connectionMode == .direct && !state.directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                let raw = state.directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let u = URL(string: raw), let s = u.scheme?.lowercased(), (s == "http" || s == "https"), u.host != nil else {
                                    return "Invalid Base URL — enter a valid http:// or https:// address in Settings."
                                }
                            }
                            return nil
                        }()
                        state.showSettings = false
                        state.showOnboarding = false
                        state.errorMessage = validationError
                        withAnimation(.easeOut(duration: 0.16)) {
                            state.settingsSaveFeedback = validationError != nil ? .failed : .saved
                        }
                        Task {
                            await state.refreshProviders()
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            await MainActor.run {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    state.settingsSaveFeedback = .none
                                }
                            }
                        }
                    } else {
                        state.settingsSaveFeedback = .none
                        state.showSettings = true
                    }
                }

                LektorToolbarIconButton(
                    systemName: "power",
                    isDestructive: true,
                    helpText: "Quit Lektor"
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }

    @ViewBuilder
    private var headerProviderChip: some View {
        if state.connectionMode == .gateway {
            Menu {
                Button("Default Provider") { state.selectedProvider = "" }
                ForEach(state.providers) { p in
                    let key = p.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let menuLabel = (key == "homelab" || key == "self-hosted" || key == "self_hosted")
                        ? "Self-Hosted AI"
                        : p.label
                    Button("\(menuLabel) (\(p.model))") { state.selectedProvider = p.id }
                }
            } label: {
                providerChipContent(text: activeProviderLabel, connected: !state.providers.isEmpty)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .modifier(PillChipSurface(showChevron: true))
            .help("Active AI Provider (click to switch)")
        } else {
            Button {
                state.showShortcutGuide = false
                state.showSettings = true
            } label: {
                providerChipContent(
                    text: state.connectionMode == .offline ? "Offline" : state.directPreset.shortLabel,
                    connected: state.connectionMode == .direct
                )
                .modifier(PillChipSurface())
            }
            .buttonStyle(.plain)
            .help("Active AI Engine (click to configure in Settings)")
        }
    }

    /// 3-Pillar Primary Bar: Fix (⌘1) · Rewrite (⌘2) · Translate (⌘3).
    /// Calm, native elevated tab surface + Editorial Teal active icon (zero neon glow).
    private var primaryTabBar: some View {
        HStack(spacing: 3) {
            ForEach(Array(PrimaryTab.allCases.enumerated()), id: \.element.id) { idx, tab in
                let isSelected = state.activePrimaryTab == tab
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        state.selectPrimaryTab(tab)
                    }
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
                        Text(tab.label)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(LektorTheme.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                        .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                                )
                                .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "primaryTabPill", in: primaryTabNamespace)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("\(tab.label) (⌘\(idx + 1))")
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

    /// Contextual Rewrite Style Strip — glides in only when Rewrite (⌘2) is active.
    /// Formal automatically maps to German 'Sie'; Casual maps to German 'du'.
    private var rewriteStyleStrip: some View {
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
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                        state.selectedMode = mode
                    }
                } label: {
                    Text(mode.shortLabel)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "rewriteStylePill", in: styleSubNamespace)
                            }
                        }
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
    private var customInstructionBar: some View {
        let canRun = !state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !state.isLoading
        return HStack(spacing: 7) {
            Image(systemName: "text.bubble")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(state.customInstruction.isEmpty ? .secondary : LektorTheme.accentInk)
            TextField(
                "Optional instruction (e.g. \"turn into 3 bullets\")…",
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
                Text("Run")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(canRun ? LektorTheme.accentInk : .secondary.opacity(0.6))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(canRun ? LektorTheme.accent.opacity(0.20) : Color.primary.opacity(0.06))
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

    /// Inline Segmented Pill Group for Language: [🌐 Auto | EN | DE] (1-click, matching Browser Extension & PWA).
    private var languagePillGroup: some View {
        HStack(spacing: 2) {
            ForEach(LanguageCode.allCases) { lang in
                let isSelected = state.selectedLanguage == lang
                let label: String = {
                    switch lang {
                    case .auto: return "Auto"
                    case .en: return "EN"
                    case .de: return "DE"
                    }
                }()
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        state.selectedLanguage = lang
                    }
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
                ? "Target language (Auto flips EN ⇄ DE)"
                : "Input language (Auto never translates)"
        )
    }

    /// Inline Segmented Pill Group for Translation Tone: [👥 Auto | Formal | Casual] (German Sie / du).
    private var tonePillGroup: some View {
        let items: [(FormalityLevel, String)] = [(.auto, "Auto"), (.formal, "Formal"), (.informal, "Casual")]
        return HStack(spacing: 2) {
            ForEach(items, id: \.0) { formality, title in
                let isSelected = state.selectedFormality == formality
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        state.selectedFormality = formality
                    }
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
        .help("Translation tone: Auto, Formal (Sie), or Casual (du)")
    }

    /// Unified Utility Row — 1-click inline Auto/EN/DE & Tone pills matching Browser Extension & PWA.
    private var secondaryControlsRow: some View {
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
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                state.applyPreset(preset)
                            }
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
            .help("Saved Styles")

            // Compact Explain Toggle (matching capsule surface & height)
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    state.explainChanges.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: state.explainChanges ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 10.5))
                    if state.explainChanges {
                        Text("Why")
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

    private func shortModelName(_ model: String) -> String {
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

    private func formatProviderBadge(provider: String, model: String) -> String {
        let key = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key == "self-hosted" || key == "self_hosted" || key == "homelab" {
            let short = shortModelName(model)
            return short.isEmpty ? "Self-Hosted" : "Self-Hosted (\(short))"
        }
        return provider
    }

    private var activeProviderLabel: String {
        let active: ProviderInfo? = {
            if let found = state.providers.first(where: { $0.id == state.selectedProvider }) {
                return found
            }
            return state.providers.first(where: { $0.isDefault })
        }()
        guard let provider = active else { return "Gateway" }
        let key = provider.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key == "self-hosted" || key == "self_hosted" || key == "homelab" {
            let short = shortModelName(provider.model)
            return short.isEmpty ? "Self-Hosted" : "Self-Hosted (\(short))"
        }
        return provider.label
            .replacingOccurrences(of: "Google ", with: "")
            .replacingOccurrences(of: "Anthropic ", with: "")
            .replacingOccurrences(of: " AI", with: "")
    }

    private func providerChipContent(text: String, connected: Bool) -> some View {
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

    private var editorSection: some View {
        let hasFixable = state.localHints.contains { $0.isAutoFixable }
        return VStack(alignment: .leading, spacing: 8) {
            LektorTextView(
                text: $state.inputText,
                hasAutoFixableHint: hasFixable,
                onAcceptFirstHint: { state.applyFirstAutoFixableHint() },
                onFixAllLocal: { state.fixAllLocal() },
                onApplyToSource: {
                    guard state.sourceApp != nil else { return }
                    let targetText = state.lastResult?.rewrittenText ?? state.inputText
                    onDismissPanel?()
                    _ = state.applyToSourceApp(text: targetText)
                },
                onSubmit: { Task { await state.runRewrite() } },
                onSelectModeIndex: { idx in
                    let tabs = PrimaryTab.allCases
                    guard idx >= 0, idx < tabs.count else { return }
                    let target = tabs[idx]
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        if target == .rewrite && state.activePrimaryTab == .rewrite {
                            let styles = RewriteMode.rewriteStyles
                            let cur = styles.firstIndex(of: state.selectedMode) ?? 0
                            state.selectedMode = styles[(cur + 1) % styles.count]
                        } else {
                            state.selectPrimaryTab(target)
                        }
                    }
                },
                onToggleTranslate: {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        state.selectPrimaryTab(state.activePrimaryTab == .translate ? .fix : .translate)
                    }
                },
                onToggleExplain: {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        state.explainChanges.toggle()
                    }
                },
                onCycleMode: { delta in
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        if state.activePrimaryTab == .rewrite {
                            let styles = RewriteMode.rewriteStyles
                            let cur = styles.firstIndex(of: state.selectedMode) ?? 0
                            state.selectedMode = styles[(cur + delta + styles.count) % styles.count]
                        } else {
                            let tabs = PrimaryTab.allCases
                            let cur = tabs.firstIndex(of: state.activePrimaryTab) ?? 0
                            state.selectPrimaryTab(tabs[(cur + delta + tabs.count) % tabs.count])
                        }
                    }
                }
            )
            .frame(height: state.editorHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.56))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        state.isOverAILimit ? LektorTheme.spelling.opacity(0.6) : LektorTheme.borderSubtle,
                        lineWidth: 0.75
                    )
            )

            if state.isOverAILimit {
                HStack(spacing: 6) {
                    Image(systemName: "text.badge.xmark")
                        .font(.caption)
                        .foregroundColor(LektorTheme.grammar)
                    Text("Long text (\(state.charCount) / \(LektorLimits.maxAIInputChars) chars) — select a shorter section for fast, accurate AI results.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.grammar.opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if state.isLoading {
                ShimmerLoadingBar()
                    .padding(.vertical, 2)
                    .transition(.opacity)
            }

            HStack(spacing: 8) {
                if state.lastResult == nil {
                    if let app = state.sourceApp, let name = app.localizedName {
                        Button("Apply to \(name)") {
                            onDismissPanel?()
                            _ = state.applyToSourceApp(text: state.inputText)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                        .disabled(state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Replace original selection in \(name) (⇧⌘↩)")
                    } else {
                        Button("Rewrite Clipboard") {
                            Task { await state.loadFromClipboardAndRewrite() }
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                        .disabled(state.isLoading)
                    }
                }

                if !state.inputText.isEmpty {
                    Button("Clear") {
                        state.inputText = ""
                        state.localHints = []
                        state.lastResult = nil
                        state.errorMessage = nil
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(.secondary)
                }

                Spacer()

                if state.wordCount > 0 {
                    let countText = (state.isNearAILimit || state.isOverAILimit)
                        ? "\(state.charCount) / \(LektorLimits.maxAIInputChars)c"
                        : "\(state.wordCount)w · \(state.charCount)c"
                    Text(countText)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(
                            state.isOverAILimit ? LektorTheme.spelling : (state.isNearAILimit ? LektorTheme.grammar : .secondary)
                        )
                }

                if state.isLoading {
                    ProgressView()
                        .scaleEffect(0.75)
                }

                Button {
                    Task { await state.runRewrite() }
                } label: {
                    if state.selectedMode == .translate {
                        Label("Translate", systemImage: "arrow.left.arrow.right")
                            .lineLimit(1)
                    } else {
                        Label("AI \(state.selectedMode.shortLabel)", systemImage: "sparkles")
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: state.lastResult == nil ? .primary : .secondary))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(
                    state.isLoading
                        || state.isOverAILimit
                        || state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
    }

    private var localHintsBar: some View {
        let fixableCount = state.localHints.filter { $0.isAutoFixable }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.caption2)
                    .foregroundColor(LektorTheme.grammar)
                Text(
                    state.activeDeepEngine.isEmpty
                        ? "Instant Hints (Local • 0 ms)"
                        : "Instant Hints (Local + \(state.activeDeepEngine))"
                )
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Spacer()
                if fixableCount > 0 {
                    Text("Tab fix · ⇧⌘F all")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Button("Fix All (\(fixableCount))") {
                        state.fixAllLocal()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(state.localHints) { hint in
                        if hint.isAutoFixable {
                            HStack(spacing: 4) {
                                Button {
                                    state.applyLocalHint(hint)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(displayHintToken(hint.original))
                                            .strikethrough()
                                            .foregroundColor(hintColor(hint.kind))
                                        if !hint.suggestion.isEmpty {
                                            Text("→")
                                                .foregroundColor(.secondary.opacity(0.75))
                                            Text(displayHintToken(hint.suggestion))
                                                .fontWeight(.semibold)
                                                .foregroundColor(LektorTheme.suggestion)
                                        } else {
                                            Text("✕")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .help(hint.reason)

                                if hint.kind == .spelling {
                                    Button {
                                        state.ignoreWord(hint.original)
                                    } label: {
                                        Image(systemName: "plus.circle")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Add '\(hint.original)' to Personal Dictionary")
                                }
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(LektorTheme.surfaceQuiet)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                            )
                        } else {
                            HStack(spacing: 4) {
                                Text(hint.original)
                                    .fontWeight(.semibold)
                                    .foregroundColor(LektorTheme.grammar)
                                Text("· \(hint.suggestion)")
                                    .foregroundColor(.secondary)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(LektorTheme.surfaceQuiet)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                            )
                        }
                    }
                }
            }
        }
    }

    private func displayHintToken(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if raw.contains("\n") { return "↵" }
            if raw.contains("\t") { return "↹" }
            return raw.count >= 2 ? "␣␣" : "␣"
        }
        return raw
    }

    private func hintColor(_ kind: LocalHintKind) -> Color {
        switch kind {
        case .spelling: return LektorTheme.spelling
        case .grammar: return LektorTheme.grammar
        case .format: return LektorTheme.format
        }
    }

    private var aiRequiredNoticeCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.callout)
                .foregroundColor(LektorTheme.accentInk)
            Text(state.aiConnectionNoticeText)
                .font(.caption)
                .foregroundColor(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Open Settings") {
                state.showSettings = true
            }
            .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(LektorTheme.accent.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.accent.opacity(0.28), lineWidth: 0.75)
        )
    }

    private func errorBannerSection(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundColor(LektorTheme.spelling)
                Text(error)
                    .font(.callout)
                    .foregroundColor(.primary.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button {
                    state.errorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if error.contains("Accessibility") {
                    Button("Open Accessibility Settings") {
                        GlobalHotkeyManager.openAccessibilitySettings()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                } else if let alt = state.alternateGatewayProvider {
                    Button("Retry with \(alt.label)") {
                        Task { await state.retryWithProvider(alt.id) }
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                }
                Button("Open Settings") {
                    state.showSettings = true
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
            }
        }
        .padding(10)
        .background(LektorTheme.spelling.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.spelling.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func streamingPreviewSection(_ text: String) -> some View {
        let displayText: String = {
            if let regex = try? NSRegularExpression(pattern: #"-{2,}\s*EXPLAIN\s*-{0,}"#, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return text
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundColor(LektorTheme.accentInk)
                Text("Streaming Suggestion…")
                    .font(.headline)
                Spacer()
                Text(state.connectionMode == .direct ? state.directPreset.shortLabel : activeProviderLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                ProgressView()
                    .scaleEffect(0.65)
            }

            ScrollView(.vertical, showsIndicators: true) {
                Text(displayText)
                    .font(.system(size: 14))
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
            }
            .frame(minHeight: 54, maxHeight: state.resultMaxHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.58))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(LektorTheme.accent.opacity(0.38), lineWidth: 0.75)
            )
        }
    }

    private func diffResultSection(_ result: RewriteResponsePayload) -> some View {
        let isFallback = (result.fallbackFrom?.isEmpty == false)
        let isTranslation = (result.mode == RewriteMode.translate.rawValue)
        let providerLabel = formatProviderBadge(provider: result.provider, model: result.model)
        let badgeText = isFallback
            ? "\(providerLabel) (fallback) • \(result.latencyMs) ms"
            : "\(providerLabel) • \(result.latencyMs) ms"

        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 8) {
                Text(
                    isTranslation
                        ? "Translation (EN ⇄ DE)"
                        : (result.changed ? "Suggested Changes" : "Looks great — no changes needed")
                )
                    .font(.headline)

                Spacer()

                // Unified architectural Diff / Clean toggle (7 pt squircle, matches Auto/EN/DE, Browser & PWA)
                HStack(spacing: 2) {
                    ForEach([(false, "Diff"), (true, "Clean")], id: \.0) { isClean, title in
                        let isSelected = state.showCleanResult == isClean
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                state.showCleanResult = isClean
                            }
                        } label: {
                            Text(title)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .padding(.horizontal, 9)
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

                Text(badgeText)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(isFallback ? LektorTheme.grammar : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(isFallback ? LektorTheme.grammar.opacity(0.14) : LektorTheme.surfaceQuiet)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isFallback ? LektorTheme.grammar.opacity(0.28) : LektorTheme.borderSubtle, lineWidth: 0.75)
                    )
                    .help(isFallback ? "Automatically fell back from \(result.fallbackFrom ?? "primary")" : result.model)

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.archiveAndClearLastResult()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.8))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Dismiss suggestion and return to local draft")
            }

            let estimatedResultHeight: CGFloat = {
                let charsPerLine = max(56.0, Double(state.panelWidth) / 8.8)
                let lineEstimate = max(1, Int(ceil(Double(result.rewrittenText.count) / charsPerLine)) + result.rewrittenText.filter { $0 == "\n" }.count)
                return min(state.resultMaxHeight, max(54, CGFloat(lineEstimate) * 23.0 + 26.0))
            }()

            ScrollView(.vertical, showsIndicators: true) {
                Group {
                    if state.showCleanResult {
                        Text(result.rewrittenText)
                            .font(.system(size: 14))
                            .lineSpacing(5)
                    } else {
                        buildDiffText(result.diffs)
                            .font(.system(size: 14))
                            .lineSpacing(5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(12)
            }
            .frame(height: estimatedResultHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.58))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            if let bullets = result.explanations, !bullets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Why")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(LektorTheme.accentInk)
                    ForEach(bullets, id: \.self) { bullet in
                        Text("• \(bullet)")
                            .font(.caption)
                            .foregroundColor(.primary.opacity(0.86))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.accent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(LektorTheme.accent.opacity(0.22), lineWidth: 0.75)
                )
            }

            HStack(spacing: 8) {
                if let app = state.sourceApp, let name = app.localizedName {
                    Button("Apply to \(name)") {
                        onDismissPanel?()
                        _ = state.applyToSourceApp(text: result.rewrittenText)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary))
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                }

                Button(state.copiedFeedback ? "Copied!" : "Copy Result") {
                    state.copyRewrittenToClipboard()
                    state.copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        state.copiedFeedback = false
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary))

                Button("Use as Input") {
                    state.inputText = result.rewrittenText
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary))

                if !state.history.isEmpty {
                    Button("← Prev") {
                        state.restorePreviousFromHistory()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Restore previous rewrite from local in-memory history")
                }
                Spacer()
                Text("⇧⌘↩ apply · ⌘↩ AI")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func buildDiffText(_ diffs: [DiffOp]) -> Text {
        var result = Text("")
        for (index, op) in diffs.enumerated() {
            switch op.op {
            case "delete":
                result = result + Text(op.text).strikethrough().foregroundColor(LektorTheme.spelling)
                if index + 1 < diffs.count && diffs[index + 1].op == "insert" {
                    result = result + Text(" ")
                }
            case "insert":
                result = result + Text(op.text).fontWeight(.semibold).foregroundColor(LektorTheme.suggestion)
            default:
                result = result + Text(op.text)
            }
        }
        return result
    }
}

private struct MeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Keeps the unified floating NSPanel sized to the screen-adaptive width and exact
/// measured SwiftUI content height (top-anchored so header & footer never clip).
private struct AutoSizingWindowBridge: NSViewRepresentable {
    let targetWidth: CGFloat
    let targetHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            resize(window: view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in
            resize(window: nsView?.window)
        }
    }

    private func resize(window: NSWindow?) {
        guard let window, targetHeight > 120 else { return }
        let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let clampedWidth = max(420, min(ceil(targetWidth), visibleFrame.width - 32))
        let clampedContentHeight = min(ceil(targetHeight) + 6, visibleFrame.height - 60)
        let neededFrame = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: clampedWidth, height: clampedContentHeight)
        )
        guard abs(window.frame.height - neededFrame.height) > 1.5 || abs(window.frame.width - neededFrame.width) > 1.5 else {
            return
        }
        var frame = window.frame
        let topY = frame.maxY
        frame.size = neededFrame.size
        frame.origin.x = min(max(frame.origin.x, visibleFrame.minX + 10), visibleFrame.maxX - neededFrame.width - 10)
        frame.origin.y = max(visibleFrame.minY + 12, topY - neededFrame.height)
        window.setFrame(frame, display: true, animate: false)
    }
}

/// Transparent adaptive Lektor fountain-pen mark (matches Browser HUD, Extension Popup, /app PWA, and Website).
/// Uses `.primary` ink + knockout slit so it stays crisp over frosted glass in both Light and Dark Mode.
private struct LektorBrandMark: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 32.0
            let h = geo.size.height / 32.0
            ZStack {
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 16 * w, y: 3.5 * h))
                        p.addLine(to: CGPoint(x: 23 * w, y: 15.2 * h))
                        p.addLine(to: CGPoint(x: 19.4 * w, y: 23.8 * h))
                        p.addLine(to: CGPoint(x: 12.6 * w, y: 23.8 * h))
                        p.addLine(to: CGPoint(x: 9 * w, y: 15.2 * h))
                        p.closeSubpath()
                    }
                    .fill(Color.primary)

                    Path { p in
                        p.move(to: CGPoint(x: 16 * w, y: 3.5 * h))
                        p.addLine(to: CGPoint(x: 16 * w, y: 14.2 * h))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1.7 * w, lineCap: .round))
                    .blendMode(.destinationOut)

                    Circle()
                        .frame(width: 3.6 * w, height: 3.6 * h)
                        .position(x: 16 * w, y: 15.2 * h)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()

                RoundedRectangle(cornerRadius: 1.2 * h, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [LektorTheme.format, LektorTheme.suggestion],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 17 * w, height: 2.4 * h)
                    .position(x: 16 * w, y: 27.5 * h)
            }
        }
    }
}

/// Pixel-identical diagonal pencil icon for the Rewrite tab (matches Browser Extension, /app PWA, and Website).
private struct RewritePencilIcon: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 16.0
            let h = geo.size.height / 16.0
            Path { p in
                // Pencil body: M11.2 2.4 L13.6 4.8 L6.2 12.2 L3.2 12.8 L3.8 9.8 Z
                p.move(to: CGPoint(x: 11.2 * w, y: 2.4 * h))
                p.addLine(to: CGPoint(x: 13.6 * w, y: 4.8 * h))
                p.addLine(to: CGPoint(x: 6.2 * w, y: 12.2 * h))
                p.addLine(to: CGPoint(x: 3.2 * w, y: 12.8 * h))
                p.addLine(to: CGPoint(x: 3.8 * w, y: 9.8 * h))
                p.closeSubpath()
                // Collar line: M9.6 4 L12 6.4
                p.move(to: CGPoint(x: 9.6 * w, y: 4.0 * h))
                p.addLine(to: CGPoint(x: 12.0 * w, y: 6.4 * h))
            }
            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct PillChipSurface: ViewModifier {
    var isActive: Bool = false
    var showChevron: Bool = false

    func body(content: Content) -> some View {
        HStack(spacing: 4) {
            content
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.75))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8.5)
        .frame(height: 24)
        .background(isActive ? LektorTheme.accent.opacity(0.16) : LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(
                isActive ? LektorTheme.accent.opacity(0.38) : LektorTheme.borderSubtle,
                lineWidth: 0.75
            )
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
