import SwiftUI

struct OnboardingView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Welcome to Lektor").font(.title3.bold())
            Text("Zero telemetry. Zero data retention. Local spelling, indentation & grammar run 100% offline (0 ms). AI Rewrite & Translate send text only to the engine you choose.")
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
                Button("Enable Shortcut Permission") {
                    _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                Spacer()
                Button("Start Writing") {
                    state.showOnboarding = false
                    Task { await state.refreshProviders() }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .primary))
            }
        }
    }
}
