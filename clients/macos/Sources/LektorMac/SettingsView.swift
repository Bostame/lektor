import SwiftUI

private final class GlossaryDraftBox: ObservableObject {
    @Published var text = ""
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @StateObject private var glossaryDraft = GlossaryDraftBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Clean Settings / First-Run Welcome Header
            if state.showOnboarding {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to Lektor")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("Local checks run 100% offline (0 ms). Choose your AI engine below or start offline anytime.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text("Settings")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer()
                    Button("Cancel") {
                        state.cancelSettings()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                    .help("Discard unsaved changes and return")
                }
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

            // Card 1: Connection Mode & AI Engine
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("CONNECTION")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(.secondary)

                    // Native 3-Segment Pill Bar (eliminates legacy Aqua blue dropdowns)
                    HStack(spacing: 3) {
                        ForEach(ConnectionMode.allCases) { mode in
                            let isSelected = state.connectionMode == mode
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    state.connectionMode = mode
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(isSelected ? LektorTheme.accentInk : Color.clear)
                                        .frame(width: 5, height: 5)
                                    Text(shortConnectionLabel(mode))
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 27)
                                .foregroundColor(isSelected ? .primary : .secondary)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? LektorTheme.surfaceElevated : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(isSelected ? LektorTheme.borderControl : Color.clear, lineWidth: 0.75)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                    )

                    if state.connectionMode == .direct {
                        // AI Provider selector + unified Secondary Neutral Glass Detect Local button
                        VStack(alignment: .leading, spacing: 5) {
                            fieldLabel("AI Provider")
                            HStack(spacing: 8) {
                                ZStack(alignment: .trailing) {
                                    Menu {
                                        ForEach(DirectProviderPreset.allCases) { preset in
                                            Button {
                                                state.directPreset = preset
                                            } label: {
                                                HStack {
                                                    Text("\(preset.label) (\(preset.defaultModel))")
                                                    if state.directPreset == preset {
                                                        Image(systemName: "checkmark")
                                                    }
                                                }
                                            }
                                        }
                                    } label: {
                                        Text(state.directPreset.label)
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
                                        Text(state.isDetectingLocalAI ? "Scanning…" : "Detect Local")
                                    }
                                }
                                .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                                .disabled(state.isDetectingLocalAI)
                                .help("Auto-detect local Ollama, LM Studio, or MLX on 127.0.0.1")
                            }
                        }

                        if state.directPreset.requiresBaseURLInput {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 5) {
                                    fieldLabel("Base URL")
                                    styledTextField(
                                        state.directPreset.defaultBaseURL,
                                        text: $state.directBaseURL
                                    )
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    fieldLabel("Model")
                                    ZStack(alignment: .trailing) {
                                        TextField(state.directPreset.defaultModel, text: $state.directModel)
                                            .textFieldStyle(.plain)
                                            .font(.system(size: 12.5))
                                            .padding(.leading, 10)
                                            .padding(.trailing, state.detectedLocalModels.isEmpty ? 10 : 28)
                                            .frame(height: 30)

                                        if !state.detectedLocalModels.isEmpty {
                                            Menu {
                                                ForEach(state.detectedLocalModels, id: \.self) { m in
                                                    Button {
                                                        state.directModel = m
                                                    } label: {
                                                        HStack {
                                                            Text(m)
                                                            if state.directModel == m {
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
                                            .help("Pick from \(state.detectedLocalModels.count) detected local model(s)")
                                        }
                                    }
                                    .background(Color(nsColor: .textBackgroundColor).opacity(0.52))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                                    )
                                }
                                .frame(width: 184)
                            }
                            if !state.localAIStatusText.isEmpty {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(state.discoveredLocalServers.isEmpty ? Color.secondary.opacity(0.5) : LektorTheme.suggestion)
                                        .frame(width: 5.5, height: 5.5)
                                    Text(state.localAIStatusText)
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                                .padding(.top, 1)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 5) {
                                fieldLabel("Model")
                                styledTextField(
                                    state.directPreset.defaultModel,
                                    text: $state.directModel
                                )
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

                        HStack(spacing: 8) {
                            Button("Test Connection") {
                                state.testDirectProvider()
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(state.routeTestStatus["direct"] == .testing)
                            Spacer()
                            routeTestBadge(for: "direct")
                        }
                    } else if state.connectionMode == .gateway {
                        VStack(alignment: .leading, spacing: 4) {
                            fieldLabel("Gateway URL")
                            styledTextField(
                                "http://127.0.0.1:8090 or WireGuard IP",
                                text: $state.gatewayURL
                            )
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            fieldLabel("Bearer API Key (LEKTOR_API_KEY)")
                            styledSecureField("Paste LEKTOR_API_KEY…", text: $state.apiKey)
                        }
                        HStack {
                            Button("Test & Refresh Providers") {
                                Task { await state.refreshProviders() }
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            Spacer()
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(state.providers.isEmpty ? Color.secondary.opacity(0.5) : LektorTheme.suggestion)
                                    .frame(width: 6, height: 6)
                                Text("\(state.providers.count) provider(s)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.shield")
                                .font(.system(size: 13))
                                .foregroundColor(LektorTheme.accentInk)
                            Text("100% offline 0 ms spelling, formatting & grammar. Rewrite and Translate require Direct AI or Gateway.")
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
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                state.showPerActionRouting.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: state.showPerActionRouting ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(.secondary)
                                Text("Per-Action Routing")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(.primary)
                                if state.hasCustomActionRoutes {
                                    Text("Custom")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(LektorTheme.accentInk)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(LektorTheme.accent.opacity(0.16))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                Spacer()
                                Text("Optional")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if state.showPerActionRouting {
                            HStack(spacing: 8) {
                                routeMenu(title: "Fix", selection: $state.fixRoute, options: ActionRoute.options(for: .fix))
                                routeMenu(title: "Rewrite", selection: $state.rewriteRoute, options: ActionRoute.options(for: .rewrite))
                                routeMenu(title: "Translate", selection: $state.translateRoute, options: ActionRoute.options(for: .translate))
                            }
                            ForEach(state.activeRoutedProviders) { route in
                                routedProviderCredentialRow(for: route)
                            }
                        }
                    }
                }
            }

            // Card 2: Preferences & Dictionary
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Live AI while typing")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text("Auto-run AI ~0.45s after pausing (best with free local models)")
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
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Remember tone per app")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(
                                    state.appProfiles.isEmpty
                                        ? "Auto-recalls Formal/Casual & language per app (stored locally)"
                                        : "Auto-recalls Formal/Casual & language (\(state.appProfiles.count) app\(state.appProfiles.count == 1 ? "" : "s") remembered)"
                                )
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !state.appProfiles.isEmpty {
                                Button("Reset") {
                                    state.clearAppProfiles()
                                }
                                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            }
                            Toggle("", isOn: $state.rememberPerAppTone)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(LektorTheme.accent)
                        }

                        if !state.appProfiles.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(state.appProfiles.keys.sorted(), id: \.self) { bundleId in
                                        if let prof = state.appProfiles[bundleId] {
                                            let displayName = prof.appName
                                                ?? bundleId.components(separatedBy: ".").last
                                                ?? bundleId
                                            HStack(spacing: 4) {
                                                Text("\(displayName) · \(prof.summaryBadge)")
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundColor(.primary.opacity(0.9))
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
                            }
                        }
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Protected Terms (Glossary)")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                Text("Never flagged locally or altered/translated by AI (\(state.protectedTerms.count)/50)")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !state.protectedTerms.isEmpty || !state.ignoredWords.isEmpty {
                                Button("Clear") {
                                    state.clearIgnoredWords()
                                }
                                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            }
                        }

                        HStack(spacing: 6) {
                            TextField("Add brand or term (e.g. Ollama, WireGuard)…", text: $glossaryDraft.text)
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
                            Button("Add") {
                                let val = glossaryDraft.text
                                glossaryDraft.text = ""
                                state.addProtectedTerm(val)
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                            .disabled(glossaryDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !state.protectedTerms.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(state.protectedTerms, id: \.self) { term in
                                        HStack(spacing: 4) {
                                            Text(term)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(.primary.opacity(0.9))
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
                            }
                        }
                    }

                    Rectangle()
                        .fill(LektorTheme.borderSubtle)
                        .frame(height: 0.75)

                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Shortcut Permission")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.primary)
                            Text("Global hotkeys ⌥⌘L, ⌃⌥R, ⌃⌥T across all apps")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if GlobalHotkeyManager.hasAccessibilityPermission(prompt: false) {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.shield")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(LektorTheme.suggestion)
                                Text("Active")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(LektorTheme.suggestion)
                            }
                        } else {
                            Button("Enable") {
                                _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                            }
                            .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        }
                    }
                }
            }

            // Dedicated Quiet Footer Bar (or first-run Start Writing CTA)
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 10.5))
                            .foregroundColor(LektorTheme.suggestion)
                        Text("Keys encrypted in macOS Keychain")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10.5))
                            .foregroundColor(LektorTheme.accentInk)
                        Text(
                            state.activeDeepEngine == "LanguageTool"
                                ? "Grammar: LektorCore + LanguageTool (EN + DE)"
                                : (HarperBridge.isAvailable
                                    ? "Grammar: LektorCore + Harper (EN)"
                                    : "Grammar: LektorCore (optional: brew install harper)")
                        )
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    }
                }
                Spacer()
                if state.showOnboarding {
                    Button("Start Writing") {
                        _ = state.commitSettings()
                        Task { await state.refreshProviders() }
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary))
                } else {
                    HStack(spacing: 8) {
                        updateCheckerControl
                        Text("·")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.45))
                        Text("v\(appVersion)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var updateCheckerControl: some View {
        switch state.updateStatus {
        case .idle:
            Button("Check for Updates") {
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
                Text("Checking…")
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
                    Text("Up to date")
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
                    Text("Install v\(release.version)")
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
            Button("Retry update") {
                state.checkForUpdates()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundColor(.secondary.opacity(0.8))
            .help(reason)
        }
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.6.8"
    }

    private func shortConnectionLabel(_ mode: ConnectionMode) -> String {
        switch mode {
        case .offline: return "Offline (0 ms)"
        case .direct: return "Direct AI"
        case .gateway: return "Gateway"
        }
    }

    @ViewBuilder
    private func routedProviderCredentialRow(for route: ActionRoute) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                fieldLabel(
                    route == .deepl
                        ? "DeepL API Key (Free :fx or Pro)"
                        : (route == .ollama ? "Local Ollama Base URL" : "\(route.label) API Key")
                )
                Spacer()
                routeTestBadge(for: route.rawValue)
            }
            if route.needsBaseURL {
                HStack(spacing: 6) {
                    styledTextField(
                        route.directPreset?.defaultBaseURL ?? "http://127.0.0.1:11434/v1",
                        text: Binding(
                            get: { state.baseURL(for: route) },
                            set: { state.setBaseURL($0, for: route) }
                        )
                    )
                    Button("Test") {
                        state.testProviderRoute(route)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.routeTestStatus[route.rawValue] == .testing)
                }
            }
            if route.needsAPIKey {
                HStack(spacing: 6) {
                    styledSecureField(
                        route == .custom
                            ? "Optional Bearer key…"
                            : (route == .deepl ? "Paste DeepL auth key…" : "Paste \(route.label) API key…"),
                        text: Binding(
                            get: { state.apiKey(for: route) },
                            set: { state.setAPIKey($0, for: route) }
                        )
                    )
                    if !route.needsBaseURL {
                        Button("Test") {
                            state.testProviderRoute(route)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                        .disabled(state.routeTestStatus[route.rawValue] == .testing)
                    }
                }
            }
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
