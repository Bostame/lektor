import SwiftUI

private final class GlossaryDraftBox: ObservableObject {
    @Published var text = ""
    @Published var inlineSaveFlash = false
    @Published var cardsContentHeight: CGFloat = 0
}

private struct SettingsBodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @StateObject private var glossaryDraft = GlossaryDraftBox()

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

            // Bounded scrollable cards region between pinned Settings header & pinned footer.
            // Shrinks tightly to content when compact; scrolls cleanly above the macOS Dock when expanded.
            let maxCardsHeight = state.settingsScrollMaxHeight
            let measured = glossaryDraft.cardsContentHeight
            let needsScroll = measured > maxCardsHeight + 2
            let resolvedScrollHeight = measured > 40 ? min(ceil(measured), maxCardsHeight) : min(460, maxCardsHeight)

            ScrollView(.vertical, showsIndicators: needsScroll) {
                settingsCardsBody
                    .padding(.trailing, needsScroll ? 6 : 0)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: SettingsBodyHeightKey.self, value: geo.size.height)
                        }
                    )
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

    private var settingsCardsBody: some View {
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

            // Card 2: Language & Appearance
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("settings.languageAppearance"))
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

            // Card 3: Writing & Shortcuts
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("settings.writingShortcuts"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(.secondary)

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

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.t("settings.rememberToneApp"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(
                                    state.appProfiles.isEmpty
                                        ? state.t("settings.rememberToneAppSub")
                                        : state.t("settings.rememberToneAppCount", ["count": "\(state.appProfiles.count)"])
                                )
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            }
                            Spacer()
                            if state.rememberPerAppTone && !state.appProfiles.isEmpty {
                                resetIconButton(helpText: "Forget all remembered app preferences") {
                                    state.clearAppProfiles()
                                }
                            }
                            Toggle("", isOn: $state.rememberPerAppTone)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(LektorTheme.accent)
                        }

                        if state.rememberPerAppTone && !state.appProfiles.isEmpty {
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

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.t("settings.protectedTerms"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(state.t("settings.protectedTermsSub", ["count": "\(state.protectedTerms.count)"]))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !state.protectedTerms.isEmpty || !state.ignoredWords.isEmpty {
                                resetIconButton(helpText: "Clear all protected terms") {
                                    state.clearIgnoredWords()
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
                                    let val = glossaryDraft.text
                                    glossaryDraft.text = ""
                                    state.addProtectedTerm(val)
                                }
                            Button(state.t("btn.add")) {
                                let val = glossaryDraft.text
                                glossaryDraft.text = ""
                                state.addProtectedTerm(val)
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(glossaryDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !state.protectedTerms.isEmpty {
                            FlowWrapLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                                ForEach(state.protectedTerms, id: \.self) { term in
                                    HStack(spacing: 4) {
                                        Text(term)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.primary.opacity(0.9))
                                            .lineLimit(1)
                                        Button {
                                            state.removeProtectedTerm(term)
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

    private var settingsFooterBar: some View {
        // Dedicated Quiet Footer Bar (always pinned below the scrollable Settings cards)
        HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 10.5))
                            .foregroundColor(LektorTheme.suggestion)
                        Text(state.t("settings.keysEncrypted"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10.5))
                            .foregroundColor(LektorTheme.accentInk)
                        Text(
                            state.activeDeepEngine == "LanguageTool"
                                ? "\(state.t("settings.grammarPrefix")): LektorCore + LanguageTool"
                                : (HarperBridge.isAvailable
                                    ? "\(state.t("settings.grammarPrefix")): LektorCore + Harper (EN)"
                                    : "\(state.t("settings.grammarPrefix")): LektorCore (optional: brew install harper)")
                        )
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    }
                }
                Spacer()
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        updateCheckerControl
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                        Rectangle()
                            .fill(LektorTheme.borderSubtle)
                            .frame(width: 0.75, height: 11)
                        Button {
                            state.autoCheckUpdates.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(state.autoCheckUpdates ? LektorTheme.accent : Color.secondary.opacity(0.45))
                                    .frame(width: 5.5, height: 5.5)
                                Text(state.t("btn.auto"))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(state.autoCheckUpdates ? LektorTheme.accentInk : .secondary)
                            }
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(state.t("settings.autoUpdatesSub"))
                    }
                    .background(LektorTheme.surfaceQuiet)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                    )
            Text("v\(appVersion)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundColor(.secondary.opacity(0.75))
        }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var updateCheckerControl: some View {
        switch state.updateStatus {
        case .idle:
            Button(state.t("btn.checkUpdatesShort")) {
                state.checkForUpdates()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
            .help("On-demand check against GitHub Releases (zero telemetry)")
        case .checking:
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
                Text(state.t("btn.checking"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        case .upToDate:
            Button {
                state.checkForUpdates()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                    Text(state.t("btn.upToDate"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(LektorTheme.suggestion)
            }
            .buttonStyle(.plain)
            .help("Click to check again")
        case let .available(release):
            Button {
                state.installUpdate(release)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(state.t("btn.installVersion", ["version": release.version]))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(LektorTheme.accentInk)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(LektorTheme.accent.opacity(0.18))
                )
            }
            .buttonStyle(.plain)
            .help("Download, verify SHA-256, and install Lektor v\(release.version). Tip: after relaunch, click Always Allow if macOS asks to unlock your saved Lektor API Keys.")
        case let .installing(version):
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
                Text("Installing v\(version)…")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        case let .installReady(version, url):
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 10))
                    Text("Verified v\(version) in Finder")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(LektorTheme.suggestion)
            }
            .buttonStyle(.plain)
            .help("Verified Lektor.app ready to drag into Applications")
        case let .failed(reason):
            Button(state.t("btn.retryUpdate")) {
                state.checkForUpdates()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundColor(.secondary.opacity(0.8))
            .help(reason)
        }
    }

    private var themeModeMenu: some View {
        HStack(spacing: 2) {
            ForEach(ThemeMode.allCases) { mode in
                let isSelected = state.themeMode == mode
                let shortTitle: String = {
                    switch mode {
                    case .auto: return state.t("btn.auto")
                    case .dark: return state.t("theme.dark")
                    case .light: return state.t("theme.light")
                    }
                }()
                Button {
                    state.themeMode = mode
                } label: {
                    Text(shortTitle)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? LektorTheme.surfaceElevated : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 28)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    private var uiLanguageMenu: some View {
        HStack(spacing: 2) {
            ForEach(UILanguage.allCases) { lang in
                let isSelected = state.uiLanguage == lang
                let shortTitle: String = {
                    switch lang {
                    case .auto: return state.t("btn.auto")
                    case .en: return "English"
                    case .de: return "Deutsch"
                    }
                }()
                Button {
                    state.uiLanguage = lang
                } label: {
                    Text(shortTitle)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? LektorTheme.surfaceElevated : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 28)
        .background(LektorTheme.surfaceQuiet)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
        )
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.1"
    }

    private func languagePickerMenu(
        selection: Binding<LanguageCode>,
        helpText: String
    ) -> some View {
        ZStack(alignment: .trailing) {
            Menu {
                ForEach(LanguageCode.configurableLanguages) { lang in
                    Button {
                        selection.wrappedValue = lang
                    } label: {
                        if selection.wrappedValue == lang {
                            Label(lang.displayName, systemImage: "checkmark")
                        } else {
                            Text(lang.displayName)
                        }
                    }
                }
            } label: {
                Text(selection.wrappedValue.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.trailing, 24)
            .frame(height: 28)

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.trailing, 9)
                .allowsHitTesting(false)
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(LektorTheme.borderControl, lineWidth: 0.75)
        )
        .help(helpText)
    }

    @ViewBuilder
    private var gatewayStatusView: some View {
        switch state.gatewayTestStatus {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
                Text("Checking…")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
        case let .ok(msg):
            HStack(spacing: 4) {
                Circle().fill(LektorTheme.suggestion).frame(width: 5.5, height: 5.5)
                Text(msg)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(LektorTheme.suggestion)
                    .lineLimit(1)
            }
        case let .failed(msg):
            HStack(spacing: 4) {
                Circle().fill(LektorTheme.spelling).frame(width: 5.5, height: 5.5)
                Text(msg)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(LektorTheme.spelling)
                    .lineLimit(1)
            }
        }
    }

    private func resetIconButton(helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.secondary)
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func modelPickerField(placeholder: String, text: Binding<String>, models: [String]) -> some View {
        ZStack(alignment: .trailing) {
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.leading, 10)
                .padding(.trailing, models.isEmpty ? 10 : 28)
                .frame(height: 30)

            if !models.isEmpty {
                Menu {
                    ForEach(models, id: \.self) { m in
                        Button {
                            text.wrappedValue = m
                        } label: {
                            HStack {
                                Text(m)
                                if text.wrappedValue == m {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.trailing, 3)
                .help("Pick from \(models.count) live model(s)")
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.borderControl, lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func routedProviderCredentialRow(for route: ActionRoute) -> some View {
        let rid = route.rawValue
        let liveModels = state.availableModels(for: rid)
        if state.isSameAsDefaultEngine(route) {
            // Avoid duplicating inputs when this route uses the exact engine already shown in Default Engine above
            HStack(spacing: 6) {
                Text(route.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.primary)
                Text(state.t("route.usesDefaultAbove"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                if route == .gateway {
                    gatewayStatusView
                } else {
                    routeTestBadge(for: "direct")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.025))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.6)
            )
        } else {
            // Unified card anatomy across every provider:
            // Header: Provider Title + Persistent Status + [Test] + [↺]
            // Body: Labeled 2-column fields (Left = Base URL, Right = Model or API Key; Row 2 = API Key for LLMs)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(route == .deepl ? "DeepL API" : route.label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer()
                    if route == .gateway {
                        gatewayStatusView
                        Button {
                            state.testProviderRoute(.gateway)
                        } label: {
                            Text(state.gatewayTestStatus == .testing ? "Testing…" : "Test")
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.gatewayTestStatus == .testing)
                        resetIconButton(helpText: "Reset Gateway URL & API key to defaults") {
                            state.resetRouteSettings(.gateway)
                        }
                    } else {
                        routeTestBadge(for: rid)
                        Button("Test") {
                            state.testProviderRoute(route)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.routeTestStatus[rid] == .testing)
                        resetIconButton(helpText: "Reset \(route.label) fields to defaults") {
                            state.resetRouteSettings(route)
                        }
                    }
                }

                if route == .gateway {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Gateway URL")
                            styledTextField("http://127.0.0.1:8090", text: $state.gatewayURL)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Bearer API Key")
                            styledSecureField("Paste LEKTOR_API_KEY…", text: $state.apiKey)
                        }
                    }
                } else if route == .deepl {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Endpoint (optional)")
                            styledTextField(
                                "Auto (Free :fx / Pro)",
                                text: Binding(
                                    get: { state.baseURL(for: .deepl) },
                                    set: { state.setBaseURL($0, for: .deepl) }
                                )
                            )
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("API Key (Free :fx or Pro)")
                            styledSecureField(
                                "Paste DeepL auth key…",
                                text: Binding(
                                    get: { state.apiKey(for: .deepl) },
                                    set: { state.setAPIKey($0, for: .deepl) }
                                )
                            )
                        }
                    }
                } else if route == .ollama {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Base URL")
                            styledTextField(
                                route.directPreset?.defaultBaseURL ?? "http://127.0.0.1:11434/v1",
                                text: Binding(
                                    get: { state.baseURL(for: .ollama) },
                                    set: { state.setBaseURL($0, for: .ollama) }
                                )
                            )
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Model")
                            modelPickerField(
                                placeholder: route.directPreset?.defaultModel ?? "qwen2.5:7b-instruct",
                                text: Binding(
                                    get: { state.displayModel(for: .ollama) },
                                    set: { state.setModel($0, for: .ollama) }
                                ),
                                models: liveModels
                            )
                        }
                        .frame(width: 196)
                    }
                } else {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Base URL")
                            styledTextField(
                                route.directPreset?.defaultBaseURL ?? "",
                                text: Binding(
                                    get: { state.baseURL(for: route) },
                                    set: { state.setBaseURL($0, for: route) }
                                )
                            )
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            fieldLabel("Model")
                            let hasRouteKey = route == .custom || !state.apiKey(for: route).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            modelPickerField(
                                placeholder: hasRouteKey ? (route.directPreset?.defaultModel ?? "Model ID") : "Add API key & click Test…",
                                text: Binding(
                                    get: { state.displayModel(for: route) },
                                    set: { state.setModel($0, for: route) }
                                ),
                                models: liveModels
                            )
                        }
                        .frame(width: 196)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        fieldLabel(route == .custom ? "API Key (optional)" : "\(route.label) API Key")
                        styledSecureField(
                            route == .custom ? "Optional Bearer key…" : "Paste \(route.label) API key…",
                            text: Binding(
                                get: { state.apiKey(for: route) },
                                set: { state.setAPIKey($0, for: route) }
                            )
                        )
                    }
                }
            }
            .padding(9)
            .background(Color.primary.opacity(0.025))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.6)
            )
        }
    }

    @ViewBuilder
    private func routeTestBadge(for key: String) -> some View {
        switch state.routeTestStatus[key] ?? .idle {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text("Testing…")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
        case let .ok(msg):
            HStack(spacing: 4) {
                Circle()
                    .fill(LektorTheme.suggestion)
                    .frame(width: 5.5, height: 5.5)
                Text(msg)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(LektorTheme.suggestion)
                    .lineLimit(1)
            }
        case let .failed(msg):
            HStack(spacing: 4) {
                Circle()
                    .fill(LektorTheme.spelling)
                    .frame(width: 5.5, height: 5.5)
                Text(msg)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(LektorTheme.spelling)
                    .lineLimit(1)
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
    }

    private func routeMenu(title: String, selection: Binding<ActionRoute>, options: [ActionRoute]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            fieldLabel(title)
            ZStack(alignment: .trailing) {
                Menu {
                    ForEach(options) { opt in
                        Button {
                            selection.wrappedValue = opt
                        } label: {
                            HStack {
                                Text(opt.label)
                                if selection.wrappedValue == opt {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(selection.wrappedValue.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.trailing, 20)
                .frame(height: 26)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.trailing, 7)
                    .allowsHitTesting(false)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(LektorTheme.borderControl, lineWidth: 0.75)
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )
    }

    private func styledTextField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderControl, lineWidth: 0.75)
            )
    }

    private func styledSecureField(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderControl, lineWidth: 0.75)
            )
    }
}

/// Native macOS 13+ wrapping chip layout so remembered apps & glossary tags flow cleanly onto new lines
/// without ever clipping at the card border.
private struct FlowWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 480
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
