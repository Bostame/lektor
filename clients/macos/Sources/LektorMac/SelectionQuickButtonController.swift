import AppKit
import LektorCore
import SwiftUI

private final class QuickButtonUIState: ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var hoveredAction: String? = nil
    @Published var fixLabel: String = "Fix"
    @Published var rewriteLabel: String = "Rewrite"
    @Published var translateLabel: String = "Translate"
}

/// Non-activating floating 1-click Lektor pen button beside highlighted text in any macOS app.
/// Expands on hover into `[ Fix · Rewrite · Translate ]` with zero focus theft and zero keylogging.
@MainActor
final class SelectionQuickButtonController {
    private var panel: NSPanel?
    private var mouseDownMonitor: Any?
    private var mouseUpMonitor: Any?
    private var dismissMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?
    private var dismissTask: Task<Void, Never>?
    private var evaluateTask: Task<Void, Never>?

    private var dragStartPoint: CGPoint?
    private var collapsedOrigin: CGPoint = .zero
    private var activeVisibleFrame: CGRect = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private var pendingText: String?
    private var pendingApp: NSRunningApplication?
    private var isHovered: Bool = false

    private let uiState = QuickButtonUIState()
    private let collapsedSize = CGSize(width: 28, height: 28)

    private let isEnabledProvider: @MainActor () -> Bool
    private let isMainHUDVisibleProvider: @MainActor () -> Bool
    private let uiLanguageProvider: @MainActor () -> UILanguage
    private let onActivate: @MainActor (_ action: HotkeyAction, _ preCapturedText: String?, _ sourceApp: NSRunningApplication?) -> Void

    init(
        isEnabled: @escaping @MainActor () -> Bool,
        isMainHUDVisible: @escaping @MainActor () -> Bool,
        uiLanguage: @escaping @MainActor () -> UILanguage,
        onActivate: @escaping @MainActor (_ action: HotkeyAction, _ preCapturedText: String?, _ sourceApp: NSRunningApplication?) -> Void
    ) {
        self.isEnabledProvider = isEnabled
        self.isMainHUDVisibleProvider = isMainHUDVisible
        self.uiLanguageProvider = uiLanguage
        self.onActivate = onActivate
    }

    func start() {
        stop()

        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let pt = NSEvent.mouseLocation
                // Clicking inside our own quick button is handled locally by the SwiftUI buttons.
                if let frame = self.panel?.frame, self.panel?.isVisible == true, frame.contains(pt) {
                    return
                }
                self.dragStartPoint = pt
                self.hide()
            }
        }

        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            let clickCount = event.clickCount
            let isCommandClick = event.modifierFlags.contains(.command)
            Task { @MainActor in
                guard !isCommandClick else {
                    self?.dragStartPoint = nil
                    return
                }
                self?.handleGlobalMouseUp(clickCount: clickCount)
            }
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.hide()
            }
        }
    }

    func stop() {
        evaluateTask?.cancel()
        evaluateTask = nil
        dismissTask?.cancel()
        dismissTask = nil
        if let m = mouseDownMonitor { NSEvent.removeMonitor(m); mouseDownMonitor = nil }
        if let m = mouseUpMonitor { NSEvent.removeMonitor(m); mouseUpMonitor = nil }
        if let m = dismissMonitor { NSEvent.removeMonitor(m); dismissMonitor = nil }
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        hide()
    }

    func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        evaluateTask?.cancel()
        evaluateTask = nil
        if let m = dismissMonitor {
            NSEvent.removeMonitor(m)
            dismissMonitor = nil
        }
        pendingText = nil
        pendingApp = nil
        isHovered = false
        uiState.isExpanded = false
        uiState.hoveredAction = nil
        panel?.orderOut(nil)
    }

    private func handleGlobalMouseUp(clickCount: Int) {
        guard isEnabledProvider(), !isMainHUDVisibleProvider() else {
            dragStartPoint = nil
            return
        }
        guard GlobalHotkeyManager.hasAccessibilityPermission(prompt: false) else {
            dragStartPoint = nil
            return
        }

        let endPt = NSEvent.mouseLocation
        let startPt = dragStartPoint
        dragStartPoint = nil

        // Ignore clicks on our own quick button.
        if let frame = panel?.frame, panel?.isVisible == true, frame.contains(endPt) {
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let ownBundleID = Bundle.main.bundleIdentifier
        if SelectionQuickButtonPolicy.isIgnoredApp(bundleID: frontApp?.bundleIdentifier, ownBundleID: ownBundleID) {
            return
        }

        let dx = startPt.map { abs(endPt.x - $0.x) } ?? 0
        let dy = startPt.map { abs(endPt.y - $0.y) } ?? 0
        let dragDistance = hypot(dx, dy)
        let isDoubleOrTripleClick = clickCount >= 2
        let isTextDrag = dragDistance >= 8
        let isStrongFallbackGesture = isDoubleOrTripleClick || dragDistance >= 10

        guard isDoubleOrTripleClick || isTextDrag else {
            return
        }

        evaluateTask?.cancel()
        evaluateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard let self, !Task.isCancelled else { return }
            guard self.isEnabledProvider(), !self.isMainHUDVisibleProvider() else { return }

            let snap = GlobalHotkeyManager.inspectAXSelection(at: endPt, dragStart: startPt)
            let shouldShow = SelectionQuickButtonPolicy.shouldShow(
                bundleID: frontApp?.bundleIdentifier,
                ownBundleID: ownBundleID,
                selectedText: snap.text,
                selectedRangeLength: snap.rangeLength,
                didExposeAXSelection: snap.didExposeSelection,
                axRole: snap.role,
                isSecureField: snap.isSecureField,
                isGestureSelection: isStrongFallbackGesture
            )
            guard shouldShow else { return }

            self.pendingText = snap.text
            self.pendingApp = frontApp
            self.showButton(near: endPt)
        }
    }

    private func syncLabels() {
        let locale = uiLanguageProvider()
        uiState.fixLabel = L10n.t("tab.fix", locale: locale)
        uiState.rewriteLabel = L10n.t("tab.rewrite", locale: locale)
        uiState.translateLabel = L10n.t("tab.translate", locale: locale)
    }

    private var expandedSize: CGSize {
        let locale = uiLanguageProvider().resolvedCode
        let width: CGFloat = (locale == "de") ? 274 : 226
        return CGSize(width: width, height: 28)
    }

    private func showButton(near cursor: CGPoint) {
        syncLabels()
        uiState.isExpanded = false
        uiState.hoveredAction = nil
        isHovered = false

        let screen = NSScreen.screens.first(where: { NSMouseInRect(cursor, $0.frame, false) }) ?? NSScreen.main
        activeVisibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        collapsedOrigin = SelectionQuickButtonPolicy.computeButtonOrigin(
            cursor: cursor,
            buttonSize: collapsedSize,
            visibleFrame: activeVisibleFrame,
            offset: 10
        )

        let targetPanel = ensurePanel()
        targetPanel.setFrame(NSRect(origin: collapsedOrigin, size: collapsedSize), display: true)
        targetPanel.alphaValue = 0
        targetPanel.orderFrontRegardless()

        if dismissMonitor == nil {
            dismissMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown, .scrollWheel]) { [weak self] _ in
                Task { @MainActor in
                    self?.hide()
                }
            }
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.08
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            targetPanel.animator().alphaValue = 1
        }
        scheduleAutoDismiss()
    }

    private func setExpanded(_ expanded: Bool) {
        guard let targetPanel = panel, targetPanel.isVisible else { return }
        guard uiState.isExpanded != expanded else { return }
        uiState.isExpanded = expanded
        if expanded {
            let expandedRect = SelectionQuickButtonPolicy.computeExpandedFrame(
                collapsedOrigin: collapsedOrigin,
                expandedSize: expandedSize,
                visibleFrame: activeVisibleFrame
            )
            targetPanel.setFrame(expandedRect, display: true)
        } else {
            uiState.hoveredAction = nil
            targetPanel.setFrame(NSRect(origin: collapsedOrigin, size: collapsedSize), display: true)
        }
    }

    private func scheduleAutoDismiss(delayNanoseconds: UInt64 = 4_000_000_000) {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard let self, !Task.isCancelled else { return }
            if !self.isHovered {
                self.hide()
            }
        }
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: collapsedSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let rootView = SelectionQuickButtonView(
            uiState: uiState,
            onHoverChange: { [weak self] hovering in
                guard let self else { return }
                self.isHovered = hovering
                if hovering {
                    self.dismissTask?.cancel()
                    self.setExpanded(true)
                } else {
                    self.scheduleAutoDismiss(delayNanoseconds: 700_000_000)
                }
            },
            onSelectAction: { [weak self] action in
                guard let self else { return }
                let captured = self.pendingText
                let app = self.pendingApp
                self.hide()
                self.onActivate(action, captured, app)
            }
        )
        p.contentView = NSHostingView(rootView: rootView)
        self.panel = p
        return p
    }
}

private struct SelectionQuickButtonView: View {
    @ObservedObject var uiState: QuickButtonUIState
    let onHoverChange: (Bool) -> Void
    let onSelectAction: (HotkeyAction) -> Void

    var body: some View {
        HStack(spacing: 0) {
            // Leading Lektor nib button (always visible; clicking opens Fix)
            Button {
                onSelectAction(.openOrFix)
            } label: {
                ZStack {
                    if let nib = AppDelegate.loadMenuBarIcon() {
                        Image(nsImage: nib)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(width: 13.5, height: 13.5)
                            .foregroundColor(uiState.isExpanded ? LektorTheme.accentInk : .primary)
                    } else {
                        Image(systemName: "pencil.and.outline")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(uiState.isExpanded ? LektorTheme.accentInk : .primary)
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open in Lektor")

            if uiState.isExpanded {
                Rectangle()
                    .fill(LektorTheme.borderSubtle)
                    .frame(width: 0.75, height: 14)

                actionButton(id: "fix", title: uiState.fixLabel, icon: "checkmark.circle", action: .openOrFix)
                actionButton(id: "rewrite", title: uiState.rewriteLabel, icon: "pencil", action: .rewrite)
                actionButton(id: "translate", title: uiState.translateLabel, icon: "arrow.left.arrow.right", action: .translate)
            }
        }
        .padding(.trailing, uiState.isExpanded ? 4 : 0)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(uiState.isExpanded ? 0.97 : 0.92))
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    uiState.isExpanded ? LektorTheme.accent.opacity(0.55) : LektorTheme.borderControl,
                    lineWidth: uiState.isExpanded ? 1.0 : 0.75
                )
        )
        .onHover { hovering in
            onHoverChange(hovering)
        }
    }

    private func actionButton(id: String, title: String, icon: String, action: HotkeyAction) -> some View {
        let hovered = uiState.hoveredAction == id
        return Button {
            onSelectAction(action)
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(hovered ? LektorTheme.accentInk : .secondary)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(hovered ? .primary : .primary.opacity(0.88))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hovered ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isOver in
            if isOver {
                uiState.hoveredAction = id
            } else if uiState.hoveredAction == id {
                uiState.hoveredAction = nil
            }
        }
    }
}
