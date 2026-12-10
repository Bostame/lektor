import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            if state.showSettings {
                settingsSection
            } else {
                controlsSection
                editorSection
                if let error = state.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .textSelection(.enabled)
                }
                if let result = state.lastResult {
                    diffResultSection(result)
                }
            }
        }
        .padding(14)
        .frame(width: 440)
        .task {
            await state.refreshProviders()
        }
    }

    private var headerBar: some View {
        HStack {
            Label("Lektor", systemImage: "pencil.and.outline")
                .font(.headline)
            Spacer()
            Button {
                state.showSettings.toggle()
            } label: {
                Image(systemName: state.showSettings ? "checkmark.circle" : "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit Lektor")
        }
    }

    private var controlsSection: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Mode", selection: $state.selectedMode) {
                    ForEach(RewriteMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()

                Picker("Language", selection: $state.selectedLanguage) {
                    ForEach(LanguageCode.allCases) { lang in
                        Text(lang.label).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 125)
            }

            HStack {
                Picker("Formality", selection: $state.selectedFormality) {
                    ForEach(FormalityLevel.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .labelsHidden()

                Picker("Provider", selection: $state.selectedProvider) {
                    Text("Default Provider").tag("")
                    ForEach(state.providers) { p in
                        Text("\(p.label) (\(p.model))").tag(p.id)
                    }
                }
                .labelsHidden()
            }
        }
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $state.inputText)
                .font(.body)
                .frame(height: 90)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )

            HStack {
                Button("Rewrite Clipboard") {
                    Task { await state.loadFromClipboardAndRewrite() }
                }
                .disabled(state.isLoading)

                Spacer()

                if state.isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                }

                Button("Rewrite") {
                    Task { await state.runRewrite() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.isLoading || state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func diffResultSection(_ result: RewriteResponsePayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text(result.changed ? "Suggested Changes" : "Looks great — no changes needed")
                    .font(.subheadline.bold())
                Spacer()
                Text("\(result.provider) • \(result.latencyMs) ms")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            ScrollView {
                buildDiffText(result.diffs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
            .frame(maxHeight: 130)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(6)

            HStack {
                Button(state.copiedFeedback ? "Copied!" : "Copy Result") {
                    state.copyRewrittenToClipboard()
                    state.copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        state.copiedFeedback = false
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("Use as Input") {
                    state.inputText = result.rewrittenText
                }
                Spacer()
            }
        }
    }

    private func buildDiffText(_ diffs: [DiffOp]) -> Text {
        diffs.reduce(Text("")) { partial, op in
            switch op.op {
            case "delete":
                return partial + Text(op.text).strikethrough().foregroundColor(.red)
            case "insert":
                return partial + Text(op.text).bold().foregroundColor(.green)
            default:
                return partial + Text(op.text)
            }
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Gateway Connection").font(.subheadline.bold())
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

            Divider()
            Text("Tip: Install Harper (writewithharper.com) for <10ms local English underlines alongside Lektor AI rewrites.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}
