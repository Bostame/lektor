import LektorCore
import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var state: AppState
    var onDismissPanel: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            if state.showSettings {
                settingsSection
            } else {
                controlsSection
                editorSection
                if !state.localHints.isEmpty {
                    localHintsBar
                }
                if let error = state.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if state.isLoading && !state.streamingText.isEmpty {
                    streamingPreviewSection(state.streamingText)
                } else if let result = state.lastResult {
                    diffResultSection(result)
                }
            }
        }
        .padding(16)
        .frame(width: 540, alignment: .top)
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
            .help("Automatically fetch AI suggestions ~0.9s after you pause typing")

            Button {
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

    private var controlsSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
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
                .frame(width: 140)
            }

            HStack(spacing: 8) {
                Picker("Formality", selection: $state.selectedFormality) {
                    ForEach(FormalityLevel.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .labelsHidden()
                .frame(width: 140)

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
                onSubmit: { Task { await state.runRewrite() } }
            )
            .frame(height: 112)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.45))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
            )

            HStack {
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

                if state.isLoading {
                    ProgressView()
                        .scaleEffect(0.75)
                }

                Button {
                    Task { await state.runRewrite() }
                } label: {
                    Label("AI Rewrite", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(state.isLoading || state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(hintColor(hint.kind).opacity(0.12))
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            .help(hint.reason)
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

    private func streamingPreviewSection(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("Streaming Suggestion…")
                    .font(.headline)
                Spacer()
                ProgressView()
                    .scaleEffect(0.65)
            }

            ScrollView(.vertical, showsIndicators: true) {
                Text(text)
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
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )
        }
    }

    private func diffResultSection(_ result: RewriteResponsePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text(result.changed ? "Suggested Changes" : "Looks great — no changes needed")
                    .font(.headline)

                Spacer()

                Picker("View", selection: $state.showCleanResult) {
                    Text("Diff").tag(false)
                    Text("Clean").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)

                Text("\(result.provider) • \(result.latencyMs) ms")
                    .font(.caption)
                    .foregroundColor(.secondary)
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
                Spacer()
                Text("⌥⌘L global · ⌘↩ AI")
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

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Gateway Connection").font(.headline)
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
