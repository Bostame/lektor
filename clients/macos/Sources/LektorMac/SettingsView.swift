import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("Connection Mode").font(.headline)
                Spacer()
                Text("v\(appVersion)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(LektorTheme.surfaceQuiet)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(LektorTheme.borderSubtle, lineWidth: 0.75))
            }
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
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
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
                Text("Offline Mode: 0 ms local spelling, indentation, and grammar active. Rewrite & Translate require an AI engine.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Divider()
            Toggle(isOn: $state.liveAIEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Live AI while typing")
                        .font(.caption.weight(.medium))
                    Text("Auto-run AI ~0.45s after pausing (best with free local models)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(LektorTheme.accent)

            Divider()
            HStack {
                Image(systemName: "lock.shield")
                    .font(.caption2)
                    .foregroundColor(LektorTheme.suggestion)
                Text("API keys stored encrypted in macOS Keychain")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
            }
            HStack {
                Text(
                    state.activeDeepEngine == "LanguageTool"
                        ? "Grammar Engine: LektorCore + LanguageTool (EN + DE) ✓"
                        : (HarperBridge.isAvailable
                            ? "Grammar Engine: LektorCore + Harper (EN) ✓"
                            : "Grammar Engine: LektorCore (Optional: brew install harper)")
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
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                if !state.ignoredWords.isEmpty {
                    Button("Reset Dictionary") {
                        state.clearIgnoredWords()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
            }
        }
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.4.2"
    }
}
