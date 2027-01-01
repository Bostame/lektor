import AppKit
import LektorCore
import SwiftUI

extension PopoverContentView {
    var editorSection: some View {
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
                onSubmit: { state.triggerImmediateAI() },
                onSelectModeIndex: { idx in
                    let tabs = PrimaryTab.allCases
                    guard idx >= 0, idx < tabs.count else { return }
                    let target = tabs[idx]
                    if target == .rewrite && state.activePrimaryTab == .rewrite {
                        let styles = RewriteMode.rewriteStyles
                        let cur = styles.firstIndex(of: state.selectedMode) ?? 0
                        state.selectedMode = styles[(cur + 1) % styles.count]
                    } else {
                        state.selectPrimaryTab(target)
                    }
                },
                onToggleTranslate: {
                    state.selectPrimaryTab(state.activePrimaryTab == .translate ? .fix : .translate)
                },
                onToggleExplain: {
                    state.toggleExplainChanges()
                },
                onCycleMode: { delta in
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
            )
            .frame(height: state.editorHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.56))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        state.isOverAILimit ? LektorTheme.spelling.opacity(0.6) : LektorTheme.borderSubtle,
                        lineWidth: 0.75
                    )
            )

            if state.isOverAILimit {
                HStack(spacing: 6) {
                    Image(systemName: "text.badge.xmark")
                        .font(.caption)
                        .foregroundColor(LektorTheme.grammar)
                    Text("Long text (\(state.charCount) / \(LektorLimits.maxAIInputChars) chars) — select a shorter section for fast, accurate AI results.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.grammar.opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if state.isLoading {
                ShimmerLoadingBar()
                    .padding(.vertical, 2)
                    .transition(.opacity)
            }

            HStack(spacing: 8) {
                if state.lastResult == nil {
                    if let app = state.sourceApp, let name = app.localizedName {
                        Button(state.t("btn.applyTo", ["app": name])) {
                            onDismissPanel?()
                            _ = state.applyToSourceApp(text: state.inputText)
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                        .disabled(state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Replace original selection in \(name) (⇧⌘↩)")
                    } else {
                        Button(state.t("btn.rewriteClipboard")) {
                            Task { await state.loadFromClipboardAndRewrite() }
                        }
                        .buttonStyle(LektorActionButtonStyle(variant: .secondary))
                        .disabled(state.isLoading)
                    }
                }

                if state.clipboardHasImage || state.isExtractingOCR {
                    Button {
                        Task { await state.extractTextFromClipboardImage() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "text.viewfinder")
                                .font(.system(size: 11, weight: .medium))
                            Text(state.isExtractingOCR ? state.t("btn.extracting") : state.t("btn.extractText"))
                        }
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.isExtractingOCR || state.isLoading)
                    .help(state.t("tooltip.extractText"))
                }

                if !state.inputText.isEmpty {
                    Button(state.t("btn.clear")) {
                        state.archiveAndClearLastResult()
                        state.inputText = ""
                        state.localHints = []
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
                            state.isOverAILimit ? LektorTheme.spelling : (state.isNearAILimit ? LektorTheme.grammar : .secondary)
                        )
                }

                if state.isLoading {
                    ProgressView()
                        .scaleEffect(0.75)
                }

                Button {
                    state.triggerImmediateAI()
                } label: {
                    if state.selectedMode == .translate {
                        Label(state.t("btn.translate"), systemImage: "arrow.left.arrow.right")
                            .lineLimit(1)
                    } else if state.selectedMode == .fixGrammar && state.effectiveRoute(for: .fix) == .offline {
                        Label(state.t("tab.fix"), systemImage: "checkmark.circle")
                            .lineLimit(1)
                    } else {
                        Label(state.aiActionLabel(for: state.selectedMode), systemImage: "sparkles")
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: state.lastResult == nil ? .primary : .secondary))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(
                    state.isLoading
                        || state.isOverAILimit
                        || state.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
    }

    var localHintsBar: some View {
        let fixableCount = state.localHints.filter { $0.isAutoFixable }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.caption2)
                    .foregroundColor(LektorTheme.grammar)
                Text(
                    state.activeDeepEngine.isEmpty
                        ? state.t("result.instantHints")
                        : state.t("result.instantHintsEngine", ["engine": state.activeDeepEngine])
                )
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Spacer()
                if fixableCount > 0 {
                    Text("Tab fix · ⇧⌘F all")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Button(state.t("btn.fixAll", ["count": "\(fixableCount)"])) {
                        state.fixAllLocal()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
            }

            let maxVisibleHints = 10
            let visibleHints = Array(state.localHints.prefix(maxVisibleHints))
            let overflowCount = max(0, state.localHints.count - visibleHints.count)

            FlowWrapLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(visibleHints) { hint in
                    if hint.isAutoFixable {
                        HStack(spacing: 4) {
                            Button {
                                state.applyLocalHint(hint)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(displayHintToken(hint.original))
                                        .strikethrough()
                                        .foregroundColor(hintColor(hint.kind))
                                    if !hint.suggestion.isEmpty {
                                        Text("→")
                                            .foregroundColor(.secondary.opacity(0.75))
                                        Text(displayHintToken(hint.suggestion))
                                            .fontWeight(.semibold)
                                            .foregroundColor(LektorTheme.suggestion)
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
                        .background(LektorTheme.surfaceQuiet)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                        )
                    } else {
                        HStack(spacing: 4) {
                            Text(hint.original)
                                .fontWeight(.semibold)
                                .foregroundColor(LektorTheme.grammar)
                            Text("· \(hint.suggestion)")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(LektorTheme.surfaceQuiet)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
                        )
                    }
                }
                if overflowCount > 0 {
                    Text(state.t("badge.more", ["count": "\(overflowCount)"]))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func displayHintToken(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if raw.contains("\n") { return "↵" }
            if raw.contains("\t") { return "↹" }
            return raw.count >= 2 ? "␣␣" : "␣"
        }
        return raw
    }

    func hintColor(_ kind: LocalHintKind) -> Color {
        switch kind {
        case .spelling: return LektorTheme.spelling
        case .grammar: return LektorTheme.grammar
        case .format: return LektorTheme.format
        }
    }

    var permissionRefreshBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath.circle")
                .font(.callout)
                .foregroundColor(LektorTheme.accentInk)
            Text(
                state.permissionRefreshNeedsManualFallback
                    ? state.t("perm.manualFallback")
                    : state.t("perm.postUpdateTitle")
            )
            .font(.caption)
            .foregroundColor(.primary.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if state.permissionRefreshNeedsManualFallback {
                Button(state.permissionCommandCopied ? state.t("btn.copied") : state.t("perm.copyCommand")) {
                    state.copyManualTCCResetCommand()
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                .help(GlobalHotkeyManager.manualTCCResetCommand)
            } else {
                Button(state.isRefreshingPermission ? state.t("perm.refreshing") : state.t("perm.refreshButton")) {
                    state.refreshPostUpdateAccessibilityPermission()
                }
                .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                .disabled(state.isRefreshingPermission)
            }
            Button {
                state.dismissPermissionRefreshBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(LektorTheme.accent.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.accent.opacity(0.28), lineWidth: 0.75)
        )
    }

    var aiRequiredNoticeCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.callout)
                .foregroundColor(LektorTheme.accentInk)
            Text(state.aiConnectionNoticeText)
                .font(.caption)
                .foregroundColor(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(state.t("btn.openSettings")) {
                state.beginEditingSettings()
            }
            .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(LektorTheme.accent.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.accent.opacity(0.28), lineWidth: 0.75)
        )
    }

    func errorBannerSection(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundColor(LektorTheme.spelling)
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
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                } else if state.canRetryWithDefaultEngine {
                    Button(state.t("btn.retryDefaultEngine")) {
                        Task { await state.retryWithDefaultEngine() }
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                } else if let alt = state.alternateGatewayProvider {
                    Button(alt.isDefault ? state.t("btn.retryDefaultEngine") : "Retry with \(alt.label)") {
                        Task { await state.retryWithProvider(alt.id) }
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary, compact: true))
                }
                Button(state.t("btn.openSettings")) {
                    state.beginEditingSettings()
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
            }
        }
        .padding(10)
        .background(LektorTheme.spelling.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(LektorTheme.spelling.opacity(0.24), lineWidth: 0.75)
        )
    }

    private static let streamExplainRegex = try? NSRegularExpression(
        pattern: #"-{2,}\s*EXPLAIN\s*-{0,}"#,
        options: [.caseInsensitive]
    )

    func streamingPreviewSection(_ text: String) -> some View {
        let displayText: String = {
            if let regex = Self.streamExplainRegex,
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return text
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundColor(LektorTheme.accentInk)
                Text(state.t("result.streaming"))
                    .font(.headline)
                Spacer()
                let streamRoute = state.effectiveRoute(for: state.activePrimaryTab)
                let streamLabel: String = {
                    switch streamRoute {
                    case .gateway: return activeProviderLabel
                    case .deepl: return "DeepL API"
                    case .ollama: return DirectProviderPreset.localRuntimeLabel(for: state.baseURL(for: .ollama))
                    default: return streamRoute.directPreset?.shortLabel ?? streamRoute.label
                    }
                }()
                Text(streamLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
            .frame(minHeight: 54, maxHeight: state.resultMaxHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.58))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(LektorTheme.accent.opacity(0.38), lineWidth: 0.75)
            )
        }
    }

    func diffResultSection(_ result: RewriteResponsePayload) -> some View {
        let isFallback = (result.fallbackFrom?.isEmpty == false)
        let isTranslation = (result.mode == RewriteMode.translate.rawValue)
        let providerLabel = formatProviderBadge(provider: result.provider, model: result.model)
        let latencyText = result.latencyMs >= 1000
            ? String(format: "%.1f s", Double(result.latencyMs) / 1000.0)
            : "\(result.latencyMs) ms"
        let badgeText = isFallback
            ? "\(providerLabel) (fallback) · \(latencyText)"
            : "\(providerLabel) · \(latencyText)"

        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 8) {
                Text(
                    isTranslation
                        ? state.t("result.translation", ["pair": "\(state.primaryLanguage.shortCode) ⇄ \(state.secondaryLanguage.shortCode)"])
                        : (result.changed ? state.t("result.suggestedChanges") : state.t("result.looksGreat"))
                )
                    .font(.headline)

                Spacer()

                // Unified architectural Diff / Clean toggle (7 pt squircle, matches Auto/EN/DE, Browser & PWA)
                HStack(spacing: 2) {
                    ForEach([(false, state.t("btn.diff")), (true, state.t("btn.clean"))], id: \.0) { isClean, title in
                        let isSelected = state.showCleanResult == isClean
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                state.showCleanResult = isClean
                            }
                        } label: {
                            Text(title)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .frame(height: 20)
                                .foregroundColor(isSelected ? .primary : .secondary)
                                .background(isSelected ? Color.primary.opacity(0.14) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .frame(height: 24)
                .background(LektorTheme.surfaceQuiet)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(LektorTheme.borderSubtle, lineWidth: 0.75))

                Text(badgeText)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(isFallback ? LektorTheme.grammar : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(isFallback ? LektorTheme.grammar.opacity(0.14) : LektorTheme.surfaceQuiet)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isFallback ? LektorTheme.grammar.opacity(0.28) : LektorTheme.borderSubtle, lineWidth: 0.75)
                    )
                    .help(isFallback ? "Automatically fell back from \(result.fallbackFrom ?? "primary")" : result.model)

                Button {
                    state.archiveAndClearLastResult()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.8))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Dismiss suggestion and return to local draft")
            }

            let estimatedResultHeight: CGFloat = {
                let charsPerLine = max(56.0, Double(state.panelWidth) / 8.8)
                let lineEstimate = max(1, Int(ceil(Double(result.rewrittenText.count) / charsPerLine)) + result.rewrittenText.filter { $0 == "\n" }.count)
                return min(state.resultMaxHeight, max(54, CGFloat(lineEstimate) * 23.0 + 26.0))
            }()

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
            .frame(height: estimatedResultHeight)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.58))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            if let bullets = result.explanations, !bullets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 11, weight: .semibold))
                        Text(state.t("btn.why"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(LektorTheme.accentInk)
                    ForEach(bullets, id: \.self) { bullet in
                        Text("• \(bullet)")
                            .font(.caption)
                            .foregroundColor(.primary.opacity(0.86))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LektorTheme.accent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(LektorTheme.accent.opacity(0.22), lineWidth: 0.75)
                )
            }

            HStack(spacing: 8) {
                if let app = state.sourceApp, let name = app.localizedName {
                    Button(state.t("btn.applyTo", ["app": name])) {
                        onDismissPanel?()
                        _ = state.applyToSourceApp(text: result.rewrittenText)
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .primary))
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                }

                Button(state.copiedFeedback ? state.t("btn.copied") : state.t("btn.copyResult")) {
                    state.copyRewrittenToClipboard()
                    state.copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        state.copiedFeedback = false
                    }
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary))

                Button(state.t("btn.useAsInput")) {
                    state.inputText = result.rewrittenText
                }
                .buttonStyle(LektorActionButtonStyle(variant: .secondary))

                if !state.history.isEmpty {
                    Button(state.t("btn.prev")) {
                        state.restorePreviousFromHistory()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Restore previous rewrite from local in-memory history")
                }
                Spacer()
                Text(state.t("footer.shortcuts"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    func buildDiffText(_ diffs: [DiffOp]) -> Text {
        var result = Text("")
        for (index, op) in diffs.enumerated() {
            switch op.op {
            case "delete":
                result = result + Text(op.text).strikethrough().foregroundColor(LektorTheme.spelling)
                if index + 1 < diffs.count && diffs[index + 1].op == "insert" {
                    result = result + Text(" ")
                }
            case "insert":
                result = result + Text(op.text).fontWeight(.semibold).foregroundColor(LektorTheme.suggestion)
            default:
                result = result + Text(op.text)
            }
        }
        return result
    }
}

struct MeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
