import AppKit
import LektorCore
import SwiftUI

extension SettingsView {
    var settingsFooterBar: some View {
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
    var updateCheckerControl: some View {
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

    var themeModeMenu: some View {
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

    var uiLanguageMenu: some View {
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

    var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.1"
    }

    func languagePickerMenu(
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
    var gatewayStatusView: some View {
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

    func resetIconButton(helpText: String, action: @escaping () -> Void) -> some View {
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

    func modelPickerField(placeholder: String, text: Binding<String>, models: [String]) -> some View {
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
    func routedProviderCredentialRow(for route: ActionRoute) -> some View {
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
    func routeTestBadge(for key: String) -> some View {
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

    func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
    }

    func routeMenu(title: String, selection: Binding<ActionRoute>, options: [ActionRoute]) -> some View {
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

    func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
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

    func styledTextField(_ placeholder: String, text: Binding<String>) -> some View {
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

    func styledSecureField(_ placeholder: String, text: Binding<String>) -> some View {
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
struct FlowWrapLayout: Layout {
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
