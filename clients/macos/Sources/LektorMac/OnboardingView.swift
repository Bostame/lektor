import SwiftUI

struct OnboardingView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let hasPermission = GlobalHotkeyManager.hasAccessibilityPermission(prompt: false)

        VStack(alignment: .leading, spacing: 11) {
            // Welcome Header
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Lektor")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Text("Local spelling, indentation & grammar run 100% offline (0 ms). AI Rewrite & Translate send text only to the engine you choose.")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Grouped Connection Card (1:1 parity with SettingsView)
            VStack(alignment: .leading, spacing: 10) {
                Text("CONNECTION")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(.secondary)

                // 3-Segment Connection Mode Control (zero legacy Aqua radio buttons)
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
                    // Full-width dark-glass AI Provider selector (zero Aqua blue dropdown)
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("AI Provider")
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
                                Text("\(state.directPreset.label) (\(state.directPreset.defaultModel))")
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
                        .background(Color(nsColor: .textBackgroundColor).opacity(0.36))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                        )
                    }

                    if state.directPreset.requiresBaseURLInput {
                        VStack(alignment: .leading, spacing: 4) {
                            fieldLabel("Base URL")
                            styledTextField(
                                state.directPreset.defaultBaseURL,
                                text: $state.directBaseURL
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
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.shield")
                            .font(.system(size: 13))
                            .foregroundColor(LektorTheme.accentInk)
                        Text("100% offline 0 ms spelling, formatting & grammar. You can enable AI anytime in Settings.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.038))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            // Footer Actions
            HStack(spacing: 8) {
                if hasPermission {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 11))
                            .foregroundColor(LektorTheme.suggestion)
                        Text("Shortcut permission active")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                } else {
                    Button("Enable Shortcut Permission") {
                        _ = GlobalHotkeyManager.hasAccessibilityPermission(prompt: true)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
                Spacer()
                Button("Start Writing") {
                    state.showOnboarding = false
                    Task { await state.refreshProviders() }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .primary))
            }
            .padding(.top, 2)
        }
    }

    private func shortConnectionLabel(_ mode: ConnectionMode) -> String {
        switch mode {
        case .offline: return "Offline (0 ms)"
        case .direct: return "Direct AI"
        case .gateway: return "Gateway"
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
    }

    private func styledTextField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.36))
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
            .background(Color(nsColor: .textBackgroundColor).opacity(0.36))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(LektorTheme.borderControl, lineWidth: 0.75)
            )
    }
}
