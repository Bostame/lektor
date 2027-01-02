import SwiftUI

final class GlossaryDraftBox: ObservableObject {
    @Published var text = ""
    @Published var inlineSaveFlash = false
    @Published var cardsContentHeight: CGFloat = 0
    @Published var showAppProfilesDrawer = false
    @Published var showProtectedTermsDrawer = false
}

private struct SettingsBodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @StateObject var glossaryDraft = GlossaryDraftBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Clean Settings Header
            HStack(alignment: .center, spacing: 8) {
                Text(state.t("settings.title"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Button(state.t("btn.cancel")) {
                    state.cancelSettings()
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                .help("Discard unsaved changes and return")

                Button {
                    if let err = state.commitSettings(closeAfter: false) {
                        state.errorMessage = err
                    } else {
                        state.errorMessage = nil
                        glossaryDraft.inlineSaveFlash = true
                        Task { await state.refreshProviders() }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            glossaryDraft.inlineSaveFlash = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if glossaryDraft.inlineSaveFlash {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(LektorTheme.suggestion)
                            Text(state.t("btn.saved"))
                                .foregroundColor(LektorTheme.suggestion)
                        } else {
                            Text(state.t("btn.save"))
                        }
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                .help("Save changes and stay in Settings")
            }

            // Pinned 3-Tab Segmented Settings Bar (Engines · Writing · General)
            settingsTabBar

            if let err = state.errorMessage, !err.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(LektorTheme.spelling)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.spelling.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            // Bounded scrollable cards region between pinned Settings tab bar & pinned footer.
            let hasErrorBanner = !(state.errorMessage ?? "").isEmpty
            let maxCardsHeight = max(200, state.settingsScrollMaxHeight - (hasErrorBanner ? 48 : 0))
            let measured = glossaryDraft.cardsContentHeight
            let needsScroll = measured > maxCardsHeight + 2
            // Content-hugging height: each tab fits its cards exactly (zero empty voids),
            // scrolling only once drawers or Per-Action Routing exceed the Dock-safe max.
            let initialHeight = min(CGFloat(300), maxCardsHeight)
            let resolvedScrollHeight = measured > 40 ? min(ceil(measured), maxCardsHeight) : initialHeight

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: needsScroll) {
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: 0)
                            .id("settings-scroll-top")
                        settingsCardsBody
                    }
                    .padding(.trailing, needsScroll ? 6 : 0)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: SettingsBodyHeightKey.self, value: geo.size.height)
                        }
                    )
                }
                .onChange(of: state.activeSettingsTab) { _ in
                    scrollProxy.scrollTo("settings-scroll-top", anchor: .top)
                }
            }
            .frame(height: resolvedScrollHeight)
            .onPreferenceChange(SettingsBodyHeightKey.self) { height in
                guard height > 40, abs(glossaryDraft.cardsContentHeight - height) > 1.0 else { return }
                glossaryDraft.cardsContentHeight = height
            }

            if needsScroll {
                Divider()
                    .opacity(0.45)
            }

            settingsFooterBar
        }
    }

    private var settingsTabBar: some View {
        HStack(spacing: 3) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = state.activeSettingsTab == tab
                Button {
                    state.activeSettingsTab = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(isSelected ? LektorTheme.accentInk : .secondary)
                        Text(state.t(tab.titleKey))
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundColor(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? LektorTheme.surfaceElevated : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var settingsCardsBody: some View {
        switch state.activeSettingsTab {
        case .engines:
            enginesTabBody
        case .writing:
            writingTabBody
        case .general:
            generalTabBody
        }
    }

    private func disclosureCountPill(label: String, isOpen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.primary.opacity(0.88))
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7.5)
            .frame(height: 22)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func settingsLocalPresetChip(_ title: String, url: String) -> some View {
        let isActive = state.directBaseURL.trimmingCharacters(in: .whitespacesAndNewlines) == url
        return Button(title) {
            state.directBaseURL = url
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .medium))
        .foregroundColor(isActive ? LektorTheme.accentInk : .secondary)
        .padding(.horizontal, 7)
        .frame(height: 21)
        .background(isActive ? LektorTheme.accent.opacity(0.14) : Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isActive ? LektorTheme.accent.opacity(0.32) : LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    private var enginesTabBody: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Card 1: Unified Default Engine & Per-Action Routing
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    // Header row: Kicker + Persistent Status + Test + subtle Reset icon
                    HStack(spacing: 6) {
                        Text(state.t("settings.defaultEngine"))
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundColor(.secondary)
                        Spacer()
                        if state.connectionMode == .gateway {
                            gatewayStatusView
                            Button {
                                Task { await state.refreshProviders(userInitiated: true) }
                            } label: {
                                Text(state.gatewayTestStatus == .testing ? state.t("btn.testing") : state.t("btn.test"))
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(state.gatewayTestStatus == .testing)
                            .help("Verify Gateway connection and refresh providers (0 tokens)")
                            resetIconButton(helpText: "Reset Gateway URL & key to defaults") {
                                state.resetGatewaySettings()
                            }
                        } else if state.connectionMode == .direct {
                            routeTestBadge(for: "direct")
                            Button(state.t("btn.test")) {
                                state.testDirectProvider()
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(state.routeTestStatus["direct"] == .testing)
                            .help("Verify connection and fetch live models (0 tokens)")
                            resetIconButton(helpText: "Reset \(state.directPreset.label) URL, model & key to defaults") {
                                state.resetDirectProviderSettings()
                            }
                        }
                    }

                    // Unified Engine Selector + Detect Local
                    HStack(spacing: 8) {
                        ZStack(alignment: .trailing) {
                            Menu {
                                ForEach(DefaultEngineChoice.allCases) { choice in
                                    Button {
                                        state.defaultEngineChoice = choice
                                    } label: {
                                        if state.defaultEngineChoice == choice {
                                            Label(choice.label, systemImage: "checkmark")
                                        } else {
                                            Text(choice.label)
                                        }
                                    }
                                }
                            } label: {
                                Text(state.defaultEngineChoice.label)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 10)
                            .padding(.trailing, 26)
                            .frame(height: 30)

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                                .padding(.trailing, 10)
                                .allowsHitTesting(false)
                        }
                        .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                        )

                        if state.defaultEngineChoice == .ollama {
                            Button {
                                state.detectLocalAI(autoApply: true)
                            } label: {
                                HStack(spacing: 5) {
                                    if state.isDetectingLocalAI {
                                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                                    } else {
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: 10.5, weight: .medium))
                                    }
                                    Text(state.isDetectingLocalAI ? state.t("btn.scanning") : state.t("btn.detectLocal"))
                                }
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                            .disabled(state.isDetectingLocalAI)
                            .help("Auto-detect local Ollama, LM Studio, or MLX on 127.0.0.1")
                        }
                    }

                    if state.connectionMode == .direct {
                        let liveModels = state.availableModels(for: state.directPreset.rawValue)
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel("Base URL")
                                styledTextField(
                                    state.directPreset.defaultBaseURL,
                                    text: $state.directBaseURL
                                )
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel("Model")
                                modelPickerField(
                                    placeholder: state.directPreset.defaultModel,
                                    text: $state.directModel,
                                    models: liveModels
                                )
                            }
                            .frame(width: 196)
                        }
                        if state.directPreset == .ollama {
                            HStack(spacing: 5) {
                                settingsLocalPresetChip("Ollama :11434", url: "http://127.0.0.1:11434/v1")
                                settingsLocalPresetChip("LM Studio :1234", url: "http://127.0.0.1:1234/v1")
                                settingsLocalPresetChip("MLX :8080", url: "http://127.0.0.1:8080/v1")
                                Spacer(minLength: 4)
                                if state.discoveredLocalServers.isEmpty {
                                    Button {
                                        if let url = URL(string: "https://ollama.com/download") {
                                            NSWorkspace.shared.open(url)
                                        }
                                    } label: {
                                        Text("Ollama ↗")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundColor(LektorTheme.accentInk)
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        if let url = URL(string: "https://lmstudio.ai") {
                                            NSWorkspace.shared.open(url)
                                        }
                                    } label: {
                                        Text("LM Studio ↗")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundColor(LektorTheme.accentInk)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !state.localAIStatusText.isEmpty && state.directPreset.requiresBaseURLInput {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(state.discoveredLocalServers.isEmpty ? Color.secondary.opacity(0.5) : LektorTheme.suggestion)
                                    .frame(width: 5.5, height: 5.5)
                                Text(state.localAIStatusText)
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                        }

                        if state.directPreset.showsAPIKeyInput {
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel(
                                    state.directPreset == .custom
                                        ? "API Key (optional)"
                                        : "\(state.directPreset.label) API Key"
                                )
                                styledSecureField(
                                    state.directPreset == .custom ? "Optional Bearer key…" : "Paste API key…",
                                    text: $state.directAPIKey
                                )
                            }
                        }
                    } else if state.connectionMode == .gateway {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel("Gateway URL")
                                styledTextField(
                                    "http://127.0.0.1:8090",
                                    text: $state.gatewayURL
                                )
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel("Bearer API Key")
                                styledSecureField("Paste LEKTOR_API_KEY…", text: $state.apiKey)
                            }
                        }

                        if !state.providers.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                fieldLabel("Gateway Provider / Model")
                                ZStack(alignment: .trailing) {
                                    Menu {
                                        Button {
                                            state.selectedProvider = ""
                                        } label: {
                                            if state.selectedProvider.isEmpty {
                                                Label("Auto (Server Default)", systemImage: "checkmark")
                                            } else {
                                                Text("Auto (Server Default)")
                                            }
                                        }
                                        ForEach(state.providers) { p in
                                            let display = p.model.isEmpty || p.label.localizedCaseInsensitiveContains(p.model)
                                                ? p.label
                                                : "\(p.label) (\(p.model))"
                                            Button {
                                                state.selectedProvider = p.id
                                            } label: {
                                                if state.selectedProvider == p.id {
                                                    Label(display, systemImage: "checkmark")
                                                } else {
                                                    Text(display)
                                                }
                                            }
                                        }
                                    } label: {
                                        let activeLabel: String = {
                                            if let p = state.providers.first(where: { $0.id == state.selectedProvider }) {
                                                return p.model.isEmpty || p.label.localizedCaseInsensitiveContains(p.model)
                                                    ? p.label
                                                    : "\(p.label) (\(p.model))"
                                            }
                                            return "Auto (Server Default)"
                                        }()
                                        Text(activeLabel)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                    }
                                    .menuStyle(.borderlessButton)
                                    .menuIndicator(.hidden)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 10)
                                    .padding(.trailing, 26)
                                    .frame(height: 29)

                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.secondary)
                                        .padding(.trailing, 10)
                                        .allowsHitTesting(false)
                                }
                                .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                                )
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.shield")
                                .font(.system(size: 13))
                                .foregroundColor(LektorTheme.accentInk)
                            Text("100% offline 0 ms spelling, formatting & grammar. Pick an AI engine above (or in Per-Action Routing) for Rewrite and Translate.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }

                    // Collapsed-by-default Per-Action Routing (keeps default UX 100% clean)
                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Button {
                                state.showPerActionRouting.toggle()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: state.showPerActionRouting ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundColor(.secondary)
                                    Text(state.t("settings.perActionRouting"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(.primary)
                                    if state.hasCustomActionRoutes {
                                        Text(state.t("settings.custom"))
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(LektorTheme.accentInk)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(LektorTheme.accent.opacity(0.16))
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    }
                                    Spacer()
                                    if !state.hasCustomActionRoutes {
                                        Text(state.t("settings.optional"))
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if state.hasCustomActionRoutes {
                                resetIconButton(helpText: "Reset Fix, Rewrite, and Translate back to Default") {
                                    state.resetAllActionRoutes()
                                }
                            }
                        }

                        if state.showPerActionRouting {
                            HStack(spacing: 8) {
                                routeMenu(title: state.t("tab.fix"), selection: $state.fixRoute, options: ActionRoute.options(for: .fix))
                                routeMenu(title: state.t("tab.rewrite"), selection: $state.rewriteRoute, options: ActionRoute.options(for: .rewrite))
                                routeMenu(title: state.t("tab.translate"), selection: $state.translateRoute, options: ActionRoute.options(for: .translate))
                            }
                            ForEach(state.activeRoutedProviders) { route in
                                routedProviderCredentialRow(for: route)
                            }
                        }
                    }
                }
            }
        }
    }

    private var writingTabBody: some View {
        VStack(alignment: .leading, spacing: 11) {
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("settings.writing"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.languagePair"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(
                                state.t(
                                    "settings.languagePairSub",
                                    ["l1": state.primaryLanguage.shortCode, "l2": state.secondaryLanguage.shortCode]
                                )
                            )
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        }
                        HStack(spacing: 6) {
                            languagePickerMenu(
                                selection: $state.primaryLanguage,
                                helpText: "Primary language"
                            )

                            Button {
                                state.swapLanguagePair()
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(LektorTheme.accentInk)
                                    .frame(width: 28, height: 28)
                                    .background(LektorTheme.accent.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(LektorTheme.accent.opacity(0.32), lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(state.t("tooltip.swapPair"))

                            languagePickerMenu(
                                selection: $state.secondaryLanguage,
                                helpText: "Secondary language"
                            )
                        }
                        if state.translateRoute == .deepl,
                           let unsupported = [state.primaryLanguage, state.secondaryLanguage].first(where: { !$0.supportsDeepL }) {
                            HStack(spacing: 5) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 10.5))
                                Text("DeepL API doesn't support \(unsupported.displayName) yet — switch Translate to an AI engine.")
                                    .font(.system(size: 10.5))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundColor(LektorTheme.grammar)
                            .padding(.top, 2)
                        }
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.liveAI"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(state.t("settings.liveAISub"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $state.liveAIEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(LektorTheme.accent)
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.t("settings.rememberToneApp"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(state.t("settings.rememberToneAppSub"))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if state.rememberPerAppTone && !state.appProfiles.isEmpty {
                                let count = state.appProfiles.count
                                let countLabel = count == 1
                                    ? state.t("settings.appsCountOne")
                                    : state.t("settings.appsCount", ["count": "\(count)"])
                                disclosureCountPill(
                                    label: countLabel,
                                    isOpen: glossaryDraft.showAppProfilesDrawer
                                ) {
                                    glossaryDraft.showAppProfilesDrawer.toggle()
                                }
                                resetIconButton(helpText: "Forget all remembered app preferences") {
                                    state.clearAppProfiles()
                                    glossaryDraft.showAppProfilesDrawer = false
                                }
                            }
                            Toggle("", isOn: $state.rememberPerAppTone)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(LektorTheme.accent)
                        }

                        if state.rememberPerAppTone && !state.appProfiles.isEmpty && glossaryDraft.showAppProfilesDrawer {
                            FlowWrapLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                                ForEach(state.appProfiles.keys.sorted(), id: \.self) { bundleId in
                                    if let prof = state.appProfiles[bundleId] {
                                        let displayName = prof.appName
                                            ?? bundleId.components(separatedBy: ".").last
                                            ?? bundleId
                                        HStack(spacing: 4) {
                                            Text("\(displayName) · \(prof.summaryBadge)")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(.primary.opacity(0.9))
                                                .lineLimit(1)
                                            Button {
                                                state.removeAppProfile(bundleId: bundleId)
                                                if state.appProfiles.isEmpty {
                                                    glossaryDraft.showAppProfilesDrawer = false
                                                }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 8.5, weight: .semibold))
                                                    .foregroundColor(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Forget saved preference for \(displayName)")
                                        }
                                        .padding(.horizontal, 7.5)
                                        .frame(height: 22)
                                        .background(Color.primary.opacity(0.07))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                                        )
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.t("settings.protectedTerms"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(state.t("settings.protectedTermsSub", ["count": "\(state.protectedTerms.count)"]))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !state.protectedTerms.isEmpty {
                                let count = state.protectedTerms.count
                                let countLabel = count == 1
                                    ? state.t("settings.termsCountOne")
                                    : state.t("settings.termsCount", ["count": "\(count)"])
                                disclosureCountPill(
                                    label: countLabel,
                                    isOpen: glossaryDraft.showProtectedTermsDrawer
                                ) {
                                    glossaryDraft.showProtectedTermsDrawer.toggle()
                                }
                            }
                            if !state.protectedTerms.isEmpty || !state.ignoredWords.isEmpty {
                                resetIconButton(helpText: "Clear all protected terms") {
                                    state.clearIgnoredWords()
                                    glossaryDraft.showProtectedTermsDrawer = false
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            TextField(state.t("placeholder.glossary"), text: $glossaryDraft.text)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                                )
                                .onSubmit {
                                    let val = glossaryDraft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !val.isEmpty else { return }
                                    glossaryDraft.text = ""
                                    state.addProtectedTerm(val)
                                    glossaryDraft.showProtectedTermsDrawer = true
                                }
                            Button(state.t("btn.add")) {
                                let val = glossaryDraft.text
                                glossaryDraft.text = ""
                                state.addProtectedTerm(val)
                                glossaryDraft.showProtectedTermsDrawer = true
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(glossaryDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !state.protectedTerms.isEmpty && glossaryDraft.showProtectedTermsDrawer {
                            FlowWrapLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                                ForEach(state.protectedTerms, id: \.self) { term in
                                    HStack(spacing: 4) {
                                        Text(term)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.primary.opacity(0.9))
                                            .lineLimit(1)
                                        Button {
                                            state.removeProtectedTerm(term)
                                            if state.protectedTerms.isEmpty {
                                                glossaryDraft.showProtectedTermsDrawer = false
                                            }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundColor(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Remove \(term)")
                                    }
                                    .padding(.horizontal, 7.5)
                                    .frame(height: 22)
                                    .background(Color.primary.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private var generalTabBody: some View {
        VStack(alignment: .leading, spacing: 11) {
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("settings.appearance"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(.secondary)

                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(state.t("settings.uiLanguage"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            uiLanguageMenu
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(state.t("settings.theme"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            themeModeMenu
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("settings.system"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(.secondary)

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.selectionQuickBtn"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(state.t("settings.selectionQuickBtnSub"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $state.selectionQuickButtonEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(LektorTheme.accent)
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.clipboardOCR"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(state.t("settings.clipboardOCRSub"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $state.clipboardOCREnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(LektorTheme.accent)
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.launchAtLogin"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(state.t("settings.launchAtLoginSub"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $state.launchAtLogin)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(LektorTheme.accent)
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.t("settings.shortcutPermission"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text(state.t("settings.shortcutPermissionSub"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if GlobalHotkeyManager.hasAccessibilityPermission(prompt: false) {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.shield")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(LektorTheme.suggestion)
                                Text(state.t("btn.active"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(LektorTheme.suggestion)
                            }
                        } else if state.needsPermissionRefresh {
                            HStack(spacing: 6) {
                                if state.permissionRefreshNeedsManualFallback {
                                    Button(state.permissionCommandCopied ? state.t("btn.copied") : state.t("perm.copyCommand")) {
                                        state.copyManualTCCResetCommand()
                                    }
                                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                                    .help(GlobalHotkeyManager.manualTCCResetCommand)
                                }
                                Button(state.isRefreshingPermission ? state.t("perm.refreshing") : state.t("perm.refreshButton")) {
                                    state.refreshPostUpdateAccessibilityPermission()
                                }
                                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                                .disabled(state.isRefreshingPermission)
                            }
                        } else {
                            Button(state.t("btn.enable")) {
                                _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        }
                    }
                }
            }
        }
    }

}
