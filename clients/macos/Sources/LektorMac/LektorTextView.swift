import AppKit
import SwiftUI

/// Native AppKit NSTextView wrapped for SwiftUI with 0ms continuous red/green
/// spelling & grammar underlines, right-click suggestions, and keyboard-first shortcuts:
/// - ⌘1..⌘3: switch Fix · Rewrite · Translate
/// - ⌘T: toggle Translate (EN ⇄ DE) · ⌘E: toggle Explain · ⌘[/⌘]: cycle modes
/// - Tab: accept next instant hint (when available)
/// - ⇧⌘F: fix all local hints
/// - ⌘↩: trigger AI Rewrite · ⇧⌘↩: apply back to calling app
struct LektorTextView: NSViewRepresentable {
    @Binding var text: String
    var hasAutoFixableHint: Bool
    var onAcceptFirstHint: () -> Void
    var onFixAllLocal: () -> Void
    var onApplyToSource: () -> Void
    var onSubmit: () -> Void
    var onSelectModeIndex: (Int) -> Void = { _ in }
    var onToggleTranslate: () -> Void = {}
    var onToggleExplain: () -> Void = {}
    var onCycleMode: (Int) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = SubmitAwareTextView()
        textView.delegate = context.coordinator
        textView.hasAutoFixableHint = hasAutoFixableHint
        textView.onAcceptFirstHint = onAcceptFirstHint
        textView.onFixAllLocal = onFixAllLocal
        textView.onApplyToSource = onApplyToSource
        textView.onSubmit = onSubmit
        textView.onSelectModeIndex = onSelectModeIndex
        textView.onToggleTranslate = onToggleTranslate
        textView.onToggleExplain = onToggleExplain
        textView.onCycleMode = onCycleMode
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false

        // Enable instant native macOS red spelling underlines + green grammar underlines
        textView.isContinuousSpellCheckingEnabled = true
        textView.isGrammarCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false

        textView.font = NSFont.systemFont(ofSize: 14)
        textView.textColor = NSColor.labelColor
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? SubmitAwareTextView else { return }
        textView.hasAutoFixableHint = hasAutoFixableHint
        textView.onAcceptFirstHint = onAcceptFirstHint
        textView.onFixAllLocal = onFixAllLocal
        textView.onApplyToSource = onApplyToSource
        textView.onSubmit = onSubmit
        textView.onSelectModeIndex = onSelectModeIndex
        textView.onToggleTranslate = onToggleTranslate
        textView.onToggleExplain = onToggleExplain
        textView.onCycleMode = onCycleMode
        if textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            textView.checkTextInDocument(nil)
            if let first = selectedRanges.first?.rangeValue,
               first.location + first.length <= (text as NSString).length {
                textView.selectedRanges = selectedRanges
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LektorTextView

        init(_ parent: LektorTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if parent.text != textView.string {
                parent.text = textView.string
            }
        }
    }
}

final class SubmitAwareTextView: NSTextView {
    var hasAutoFixableHint: Bool = false
    var onAcceptFirstHint: (() -> Void)?
    var onFixAllLocal: (() -> Void)?
    var onApplyToSource: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onSelectModeIndex: ((Int) -> Void)?
    var onToggleTranslate: (() -> Void)?
    var onToggleExplain: (() -> Void)?
    var onCycleMode: ((Int) -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // ⇧⌘↩ -> Apply back to original app
        if flags == [.command, .shift], event.keyCode == 36 {
            onApplyToSource?()
            return
        }

        // ⌘↩ -> AI Rewrite / Translate
        if flags == .command, event.keyCode == 36 {
            onSubmit?()
            return
        }

        // ⌘1..⌘3 -> Switch primary pillar (Fix / Rewrite / Translate)
        if flags == .command, let digit = Int(ch), (1...3).contains(digit) {
            onSelectModeIndex?(digit - 1)
            return
        }

        // ⌘T -> Toggle EN ⇄ DE Translate
        if flags == .command, ch == "t" {
            onToggleTranslate?()
            return
        }

        // ⌘E -> Toggle Explain ('Why')
        if flags == .command, ch == "e" {
            onToggleExplain?()
            return
        }

        // ⌘[ / ⌘] -> Cycle modes left/right
        if flags == .command, ch == "[" {
            onCycleMode?(-1)
            return
        }
        if flags == .command, ch == "]" {
            onCycleMode?(1)
            return
        }

        // ⇧⌘F -> Fix All Local Hints
        if flags == [.command, .shift], ch == "f" {
            if hasAutoFixableHint {
                onFixAllLocal?()
                return
            }
        }

        // Tab -> Accept first instant hint when one is available
        if flags.isEmpty, event.keyCode == 48, hasAutoFixableHint {
            onAcceptFirstHint?()
            return
        }

        super.keyDown(with: event)
    }
}
