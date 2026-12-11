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
                if state.showOnboarding {
                    onboardingSection
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if state.showSettings {
                    settingsSection
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if state.showShortcutGuide {
                    shortcutGuideSection
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    VStack(alignment: .leading, spacing: 11) {
                        primaryTabBar
                        if state.activePrimaryTab == .rewrite {
                            rewriteStyleStrip
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        } else if state.activePrimaryTab == .translate {
                            translateContextStrip
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        secondaryControlsRow
                        editorSection
                        if !state.localHints.isEmpty {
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
        .padding(16)
        .frame(width: 572, alignment: .top)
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
            state.handleInputChanged(forceAI: true)
        }
        .onChange(of: state.selectedLanguage) { _ in
            state.handleInputChanged(forceAI: true)
        }
        .onChange(of: state.selectedFormality) { _ in
            state.handleInputChanged(forceAI: true)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Label("Lektor", systemImage: "pencil.and.outline")
                .font(.title3.bold())
            Spacer()

            Toggle(isOn: $state.liveAIEnabled) {
                Text("Live AI")
                    .font(.caption.bold())
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help("Automatically fetch AI suggestions ~0.45s after you pause typing")

            Button {
                state.showSettings = false
                state.showShortcutGuide.toggle()
            } label: {
                Image(systemName: state.showShortcutGuide ? "xmark.circle" : "questionmark.circle")
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help("Keyboard Shortcuts")

            Button {
                state.showShortcutGuide = false
                state.showSettings.toggle()
            } label: {
                Image(systemName: state.showSettings ? "checkmark.circle" : "gearshape")
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help("Settings")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help("Quit Lektor")
        }
    }

    /// 3-Pillar Primary Bar: Fix (⌘1) · Rewrite (⌘2) · Translate (⌘3).
    private var primaryTabBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(PrimaryTab.allCases.enumerated()), id: \.element.id) { idx, tab in
                let isSelected = state.activePrimaryTab == tab
                let activeColors: [Color] = tab == .translate
                    ? [Color.indigo, Color.indigo.opacity(0.84)]
                    : [Color.accentColor, Color.accentColor.opacity(0.86)]
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        state.selectPrimaryTab(tab)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.label)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(isSelected ? .white : .primary.opacity(0.82))
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: activeColors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(
                                    color: (tab == .translate ? Color.indigo : Color.accentColor).opacity(0.30),
                                    radius: 4,
                                    y: 1
                                )
                                .matchedGeometryEffect(id: "primaryTabPill", in: primaryTabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("\(tab.label) (⌘\(idx + 1))")
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.065))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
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
                        .padding(.vertical, 4.5)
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
                }
                .buttonStyle(.plain)
                .help(tooltip)
            }
        }
        .padding(2.5)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// Contextual Translate Strip — direction (Auto / → EN / → DE) + register (Auto / Sie / du).
    private var translateContextStrip: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                translateDirectionPill(.auto, label: "Auto EN⇄DE")
                translateDirectionPill(.en, label: "→ EN")
                translateDirectionPill(.de, label: "→ DE")
            }
            .padding(2)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            Spacer()

            HStack(spacing: 2) {
                translateFormalityPill(.auto, label: "Auto", tip: "Match original tone")
                translateFormalityPill(.formal, label: "Formal (Sie)", tip: "Formal register (German: Sie)")
                translateFormalityPill(.informal, label: "Casual (du)", tip: "Casual register (German: du)")
            }
            .padding(2)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func translateDirectionPill(_ lang: LanguageCode, label: String) -> some View {
        let isSelected = state.selectedLanguage == lang
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                state.selectedLanguage = lang
            }
        } label: {
            Text(label)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundColor(isSelected ? .primary : .secondary)
                .background(
                    isSelected
                        ? RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color.primary.opacity(0.12))
                        : nil
                )
        }
        .buttonStyle(.plain)
    }

    private func translateFormalityPill(_ level: FormalityLevel, label: String, tip: String) -> some View {
        let isSelected = state.selectedFormality == level
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                state.selectedFormality = level
            }
        } label: {
            Text(label)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .foregroundColor(isSelected ? .primary : .secondary)
                .background(
                    isSelected
                        ? RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color.primary.opacity(0.12))
                        : nil
                )
        }
        .buttonStyle(.plain)
        .help(tip)
    }

    /// Minimal Utility Row: Language (on Fix/Rewrite) + Provider on left; quiet Styles & Explain icons on right.
    private var secondaryControlsRow: some View {
        HStack(spacing: 6) {
            if state.activePrimaryTab != .translate {
                Menu {
                    ForEach(LanguageCode.allCases) { lang in
                        Button {
                            state.selectedLanguage = lang
                        } label: {
                            HStack {
                                Text(lang.label)
                                if state.selectedLanguage == lang {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    chipLabel(icon: "globe", text: state.compactLanguageLabel)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Input language (Auto never translates)")
            }

            if state.connectionMode == .gateway {
                Menu {
                    Button("Default Provider") { state.selectedProvider = "" }
                    ForEach(state.providers) { p in
                        Button("\(p.label) (\(p.model))") { state.selectedProvider = p.id }
                    }
                } label: {
                    providerChipLabel(text: activeProviderLabel, connected: !state.providers.isEmpty)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            } else {
                providerChipLabel(
                    text: state.connectionMode == .offline ? "Offline" : state.directPreset.shortLabel,
                    connected: state.connectionMode == .direct,
                    showChevron: false
                )
            }

            Spacer()

            // Quiet Icon-Only Saved Styles Menu (editorial presets + custom combos)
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
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Saved Styles")

            // Compact Explain Toggle — quiet icon when off, gentle glow + 'Why' when active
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
                .padding(.horizontal, state.explainChanges ? 9 : 8)
                .padding(.vertical, 4.5)
                .background(
                    state.explainChanges
                        ? Color.accentColor.opacity(0.22)
                        : Color.primary.opacity(0.06)
                )
                .foregroundColor(state.explainChanges ? .accentColor : .secondary)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(
                        state.explainChanges ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                        lineWidth: 0.75
                    )
                )
            }
            .buttonStyle(.plain)
            .help("Explain changes: include 1–3 brief 'Why' bullets after AI output (⌘E)")
        }
    }

    private var activeProviderLabel: String {
        let raw: String = {
            if let found = state.providers.first(where: { $0.id == state.selectedProvider }) {
                return found.label
            }
            if let def = state.providers.first(where: { $0.isDefault }) {
                return def.label
            }
            return "Gateway"
        }()
        return raw
            .replacingOccurrences(of: "Google ", with: "")
            .replacingOccurrences(of: "Anthropic ", with: "")
            .replacingOccurrences(of: " AI", with: "")
    }

    private func providerChipLabel(text: String, connected: Bool, showChevron: Bool = true) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(connected ? Color.green.opacity(0.85) : Color.secondary.opacity(0.45))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary.opacity(0.9))
                .lineLimit(1)
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
        }
        .fixedSize()
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(Color.primary.opacity(0.06))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.75))
    }

    private func chipLabel(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary.opacity(0.9))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .fixedSize()
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(Color.primary.opacity(0.06))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.75))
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
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        state.selectPrimaryTab(tabs[idx])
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
            .frame(height: 114)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.44))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        state.isOverAILimit ? Color.red.opacity(0.55) : Color.primary.opacity(0.12),
                        lineWidth: 0.75
                    )
            )

            if state.isOverAILimit {
                HStack(spacing: 6) {
                    Image(systemName: "text.badge.xmark")
                        .font(.caption)
                        .foregroundColor(.orange)
                    Text("Long text (\(state.charCount) / \(LektorLimits.maxAIInputChars) chars) — select a shorter section for fast, accurate AI results.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if state.isLoading {
                ShimmerLoadingBar()
                    .padding(.vertical, 2)
                    .transition(.opacity)
            }

            HStack(spacing: 8) {
                if let app = state.sourceApp, let name = app.localizedName {
                    Button("Apply to \(name)") {
                        onDismissPanel?()
                        _ = state.applyToSourceApp(text: state.inputText)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Replace original selection in \(name) (⇧⌘↩)")
                } else {
                    Button("Rewrite Clipboard") {
                        Task { await state.loadFromClipboardAndRewrite() }
                    }
                    .disabled(state.isLoading)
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
                            state.isOverAILimit ? .red : (state.isNearAILimit ? .orange : .secondary)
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
                    } else {
                        Label("AI \(state.selectedMode.shortLabel)", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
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
                    .foregroundColor(.orange)
                Text("Instant Hints (Local • 0 ms)")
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
                    .font(.caption.bold())
                    .controlSize(.small)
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
                                        Text(hint.original)
                                            .strikethrough()
                                            .foregroundColor(hintColor(hint.kind))
                                        if !hint.suggestion.isEmpty {
                                            Text("→")
                                                .foregroundColor(.secondary)
                                            Text(hint.suggestion)
                                                .bold()
                                                .foregroundColor(.green)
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
                            .background(hintColor(hint.kind).opacity(0.12))
                            .cornerRadius(6)
                        } else {
                            HStack(spacing: 4) {
                                Text(hint.original)
                                    .bold()
                                    .foregroundColor(.orange)
                                Text("· \(hint.suggestion)")
                                    .foregroundColor(.secondary)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.12))
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
    }

    private func hintColor(_ kind: LocalHintKind) -> Color {
        switch kind {
        case .spelling: return .red.opacity(0.9)
        case .grammar: return .orange
        case .format: return .blue
        }
    }

    private func errorBannerSection(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundColor(.red.opacity(0.9))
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
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                } else if let alt = state.alternateGatewayProvider {
                    Button("Retry with \(alt.label)") {
                        Task { await state.retryWithProvider(alt.id) }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                Button("Open Settings") {
                    state.showSettings = true
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(Color.red.opacity(0.11))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.red.opacity(0.28), lineWidth: 1)
        )
    }

    private func streamingPreviewSection(_ text: String) -> some View {
        let displayText: String = {
            if let range = text.range(of: "---EXPLAIN---") {
                return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return text
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundColor(.accentColor)
                Text("Streaming Suggestion…")
                    .font(.headline)
                Spacer()
                Text(state.connectionMode == .direct ? state.directPreset.shortLabel : activeProviderLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(Capsule())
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
            .frame(minHeight: 130, maxHeight: 260)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
            )
        }
    }

    private func diffResultSection(_ result: RewriteResponsePayload) -> some View {
        let isFallback = (result.fallbackFrom?.isEmpty == false)
        let isTranslation = (result.mode == RewriteMode.translate.rawValue)
        let badgeText = isFallback
            ? "\(result.provider) (fallback) • \(result.latencyMs) ms"
            : "\(result.provider) • \(result.latencyMs) ms"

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

                Picker("View", selection: $state.showCleanResult) {
                    Text("Diff").tag(false)
                    Text("Clean").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)

                Text(badgeText)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(isFallback ? .orange : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(isFallback ? Color.orange.opacity(0.14) : Color.primary.opacity(0.06))
                    .clipShape(Capsule())
                    .help(isFallback ? "Automatically fell back from \(result.fallbackFrom ?? "primary")" : result.model)
            }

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
            .frame(minHeight: 130, maxHeight: 260)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )

            if let bullets = result.explanations, !bullets.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Why:")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    ForEach(bullets, id: \.self) { bullet in
                        Text("• \(bullet)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.08))
                .cornerRadius(6)
            }

            HStack(spacing: 10) {
                if let app = state.sourceApp, let name = app.localizedName {
                    Button("Apply to \(name)") {
                        onDismissPanel?()
                        _ = state.applyToSourceApp(text: result.rewrittenText)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(state.copiedFeedback ? "Copied!" : "Copy Result") {
                    state.copyRewrittenToClipboard()
                    state.copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        state.copiedFeedback = false
                    }
                }
                .buttonStyle(.bordered)

                Button("Use as Input") {
                    state.inputText = result.rewrittenText
                }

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
                result = result + Text(op.text).strikethrough().foregroundColor(.red.opacity(0.9))
                if index + 1 < diffs.count && diffs[index + 1].op == "insert" {
                    result = result + Text(" ")
                }
            case "insert":
                result = result + Text(op.text).bold().foregroundColor(.green)
            default:
                result = result + Text(op.text)
            }
        }
        return result
    }

    private var shortcutGuideSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keyboard Shortcuts").font(.headline)
            shortcutRow("⌥⌘L", "Capture highlighted text from any Mac app")
            shortcutRow("⌘1–⌘3", "Switch pillar: Fix · Rewrite · Translate")
            shortcutRow("⌘[ / ⌘]", "Cycle Rewrite styles (or primary tabs)")
            shortcutRow("⌘T", "Quick-toggle Translate (EN ⇄ DE)")
            shortcutRow("⌘E", "Toggle Explain ('Why' bullets)")
            shortcutRow("Tab", "Accept the next instant local hint (0 ms)")
            shortcutRow("⇧⌘F", "Fix all instant local spelling & formatting hints")
            shortcutRow("⌘↩", "Run AI Fix, Rewrite, or Translate")
            shortcutRow("⇧⌘↩", "Apply result directly back into the calling app")
            shortcutRow("Esc", "Dismiss floating panel")
            Divider()
            Text("Zero Data Retention: Local checks never leave your Mac. AI sends text only to the provider you select.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(.caption, design: .monospaced).bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.18))
                .cornerRadius(5)
                .frame(width: 64, alignment: .center)
            Text(desc)
                .font(.callout)
            Spacer()
        }
    }

    private var onboardingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Welcome to Lektor").font(.title3.bold())
            Text("Zero telemetry. Zero data retention. Local spelling, indentation & grammar run 100% offline (0 ms). AI Rewrite sends text only to the backend you choose.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Connection", selection: $state.connectionMode) {
                ForEach(ConnectionMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.radioGroup)

            if state.connectionMode == .direct {
                Picker("Provider", selection: $state.directPreset) {
                    ForEach(DirectProviderPreset.allCases) { p in
                        Text("\(p.label) (\(p.defaultModel))").tag(p)
                    }
                }
                if state.directPreset.requiresBaseURLInput {
                    TextField("Base URL (default: \(state.directPreset.defaultBaseURL))", text: $state.directBaseURL)
                        .textFieldStyle(.roundedBorder)
                }
                if state.directPreset.showsAPIKeyInput {
                    SecureField(
                        state.directPreset == .custom ? "API Key (optional)" : "Paste \(state.directPreset.label) API Key",
                        text: $state.directAPIKey
                    )
                    .textFieldStyle(.roundedBorder)
                }
            } else if state.connectionMode == .gateway {
                TextField("Gateway URL (e.g. http://127.0.0.1:8090)", text: $state.gatewayURL)
                    .textFieldStyle(.roundedBorder)
                SecureField("Bearer API Key (LEKTOR_API_KEY)", text: $state.apiKey)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button("Enable ⌥⌘L Permission") {
                    _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                }
                .controlSize(.small)
                Spacer()
                Button("Start Writing") {
                    state.showOnboarding = false
                    Task { await state.refreshProviders() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connection Mode").font(.headline)
            Picker("Mode", selection: $state.connectionMode) {
                ForEach(ConnectionMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .labelsHidden()

            if state.connectionMode == .gateway {
                TextField("Gateway URL (e.g. http://127.0.0.1:8090 or WireGuard IP)", text: $state.gatewayURL)
                    .textFieldStyle(.roundedBorder)
                SecureField("Bearer API Key (LEKTOR_API_KEY)", text: $state.apiKey)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("Test & Refresh Providers") {
                        Task { await state.refreshProviders() }
                    }
                    Spacer()
                    Text("\(state.providers.count) provider(s)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else if state.connectionMode == .direct {
                Picker("AI Provider", selection: $state.directPreset) {
                    ForEach(DirectProviderPreset.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                if state.directPreset.requiresBaseURLInput {
                    TextField("Base URL (default: \(state.directPreset.defaultBaseURL))", text: $state.directBaseURL)
                        .textFieldStyle(.roundedBorder)
                }
                TextField("Model (default: \(state.directPreset.defaultModel))", text: $state.directModel)
                    .textFieldStyle(.roundedBorder)
                if state.directPreset.showsAPIKeyInput {
                    SecureField(
                        state.directPreset == .custom ? "API Key (optional)" : "\(state.directPreset.label) API Key",
                        text: $state.directAPIKey
                    )
                    .textFieldStyle(.roundedBorder)
                }
            } else {
                Text("Offline Mode: 0 ms local spelling, indentation, and formatting active. No network calls are made.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Divider()
            HStack {
                Image(systemName: "lock.shield")
                    .font(.caption2)
                    .foregroundColor(.green)
                Text("API keys stored encrypted in macOS Keychain")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
            }
            HStack {
                Text(
                    HarperBridge.isAvailable
                        ? "Local Engine: LektorCore + Harper ✓"
                        : "Local Engine: LektorCore (Optional: brew install harper)"
                )
                .font(.caption2)
                .foregroundColor(.secondary)
                Spacer()
            }

            HStack {
                Text("Personal Dictionary: \(state.ignoredWords.count) word(s)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Setup Wizard") {
                    state.showSettings = false
                    state.showOnboarding = true
                }
                .font(.caption)
                .controlSize(.small)
                if !state.ignoredWords.isEmpty {
                    Button("Reset Dictionary") {
                        state.clearIgnoredWords()
                    }
                    .font(.caption)
                    .controlSize(.small)
                }
            }
        }
    }
}
