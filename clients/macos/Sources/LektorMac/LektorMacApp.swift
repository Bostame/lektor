import AppKit
import SwiftUI

@main
enum LektorMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = AppState()
    private var statusItem: NSStatusItem?
    private var hotkeyManager: GlobalHotkeyManager?
    private var selectionQuickButton: SelectionQuickButtonController?
    private var floatingWindow: LektorFloatingPanel?
    private var outsideClickMonitor: Any?
    private var isDismissing: Bool = false
    private var lastExternalApp: NSRunningApplication?
    private var workspaceObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.applyThemeAppearance()
        state.evaluatePostUpdateAccessibilityStatus()
        setupEditMenu()
        setupStatusItem()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        // Track the last active external app so Right-Click -> Services knows which app
        // to paste back into even though macOS activates Lektor before invoking the service.
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastExternalApp = front
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.lastExternalApp = app
            }
        }

        let manager = GlobalHotkeyManager { [weak self] action in
            Task { @MainActor in
                await self?.handleGlobalHotkey(action)
            }
        }
        manager.register()
        self.hotkeyManager = manager

        let quickBtn = SelectionQuickButtonController(
            isEnabled: { [weak self] in self?.state.selectionQuickButtonEnabled ?? false },
            isMainHUDVisible: { [weak self] in self?.floatingWindow?.isVisible ?? false },
            uiLanguage: { [weak self] in self?.state.uiLanguage ?? .auto },
            onActivate: { [weak self] action, preCapturedText, sourceApp in
                Task { @MainActor in
                    await self?.handleSelectionQuickButtonActivate(
                        action: action,
                        preCapturedText: preCapturedText,
                        sourceApp: sourceApp
                    )
                }
            }
        )
        quickBtn.start()
        self.selectionQuickButton = quickBtn

        // For first-time users, show the unified floating panel immediately.
        if state.showOnboarding {
            showFloatingPanel()
        }

        // Throttled (once per 24h), zero-telemetry update check against GitHub Releases.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            self?.state.checkForUpdatesIfDue()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !state.isEditingSettings {
            state.flushSecretsNow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showFloatingPanel()
        return true
    }

    func applicationDidResignActive(_ notification: Notification) {
        autoHideIfUnpinned()
    }

    func windowDidResignKey(_ notification: Notification) {
        autoHideIfUnpinned()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        guard let panel = floatingWindow else { return }
        state.adaptLayout(for: panel.screen)
    }

    private func autoHideIfUnpinned() {
        guard !state.isPinned, !state.isLoading, !state.showOnboarding else { return }
        dismissFloatingPanel()
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.floatingWindow, panel.isVisible else { return }
                let clickPt = NSEvent.mouseLocation
                // Ignore clicks inside our own panel or on our status-bar button
                if panel.frame.contains(clickPt) { return }
                if let btnFrame = self.statusItem?.button?.window?.frame, btnFrame.contains(clickPt) {
                    return
                }
                self.autoHideIfUnpinned()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func setupEditMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Quit Lektor", action: #selector(menuQuit), keyEquivalent: "q")
        for item in appMenu.items { item.target = self }
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            if let img = Self.loadMenuBarIcon() {
                button.image = img
            } else {
                button.image = NSImage(systemSymbolName: "pencil.and.outline", accessibilityDescription: "Lektor")
            }
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Lektor (⌥⌘L) — Click to toggle, Right-click for menu"
        }
        self.statusItem = item
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleFloatingPanel()
            return
        }
        if event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Show Lektor (⌥⌘L)", action: #selector(menuShowLektor), keyEquivalent: "")
            menu.addItem(withTitle: "Rewrite Selection (⌃⌥R)", action: #selector(menuQuickRewrite), keyEquivalent: "")
            menu.addItem(withTitle: "Translate Selection (⌃⌥T)", action: #selector(menuQuickTranslate), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Lektor", action: #selector(menuQuit), keyEquivalent: "q")
            for item in menu.items {
                item.target = self
            }
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            toggleFloatingPanel()
        }
    }

    @objc private func menuShowLektor() {
        showFloatingPanel()
    }

    @objc private func menuQuickRewrite() {
        Task { @MainActor in
            await handleGlobalHotkey(.rewrite)
        }
    }

    @objc private func menuQuickTranslate() {
        Task { @MainActor in
            await handleGlobalHotkey(.translate)
        }
    }

    // MARK: - Native macOS Right-Click Services (Mail, Notes, Safari, Slack, Pages)

    @objc func lektorFixService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, action: .openOrFix)
    }

    @objc func lektorRewriteService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, action: .rewrite)
    }

    @objc func lektorTranslateService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, action: .translate)
    }

    private func handleService(pboard: NSPasteboard, action: HotkeyAction) {
        let text = pboard.string(forType: .string) ?? ""
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            state.sourceApp = front
        } else if let prev = lastExternalApp {
            state.sourceApp = prev
        }
        state.applyAppProfileIfAvailable(for: state.sourceApp)
        applyCapturedAction(action, text: text)
    }

    @objc private func menuOpenSettings() {
        state.beginEditingSettings()
        showFloatingPanel()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func toggleFloatingPanel() {
        if let panel = floatingWindow, panel.isVisible {
            dismissFloatingPanel()
        } else {
            if let front = NSWorkspace.shared.frontmostApplication,
               front.bundleIdentifier != Bundle.main.bundleIdentifier {
                state.sourceApp = front
                state.applyAppProfileIfAvailable(for: front)
            }
            showFloatingPanel()
        }
    }

    private func handleSelectionQuickButtonActivate(
        action: HotkeyAction,
        preCapturedText: String?,
        sourceApp: NSRunningApplication?
    ) async {
        let captured: String?
        let resolvedApp: NSRunningApplication?
        if let preCapturedText, !preCapturedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            captured = preCapturedText
            resolvedApp = sourceApp ?? lastExternalApp
        } else {
            let (fallbackText, frontApp) = await GlobalHotkeyManager.captureSelectionFromFrontmostApp(
                allowClipboardFallback: false
            )
            captured = fallbackText
            resolvedApp = sourceApp ?? frontApp ?? lastExternalApp
        }
        if let resolvedApp, resolvedApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            state.sourceApp = resolvedApp
            state.applyAppProfileIfAvailable(for: resolvedApp)
        }
        applyCapturedAction(action, text: captured)
    }

    private func handleGlobalHotkey(_ action: HotkeyAction) async {
        // Pressing ⌥⌘L while Lektor is already the active front window dismisses it cleanly (Spotlight style)
        if action == .openOrFix,
           let panel = floatingWindow,
           panel.isVisible,
           NSApp.isActive {
            dismissFloatingPanel()
            return
        }

        let (captured, sourceApp) = await GlobalHotkeyManager.captureSelectionFromFrontmostApp(
            preserveClipboardImage: state.clipboardOCREnabled
        )
        if let sourceApp, sourceApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            state.sourceApp = sourceApp
            state.applyAppProfileIfAvailable(for: sourceApp)
        }
        applyCapturedAction(action, text: captured)
    }

    private func applyCapturedAction(_ action: HotkeyAction, text captured: String?) {
        if state.isEditingSettings {
            state.cancelSettings()
        } else {
            state.showSettings = false
        }
        state.showShortcutGuide = false

        // Suppress SwiftUI .onChange observers while applying hotkey capture atomically
        // so Rewrite (⌃⌥R) / Translate (⌃⌥T) never suffer race-cancelled first requests.
        state.isApplyingHotkeyCapture = true
        switch action {
        case .openOrFix:
            state.selectedMode = .fixGrammar
            // Always clear any stale Suggested Changes card on ⌥⌘L so Instant Hints (Local) appear immediately.
            state.archiveAndClearLastResult()
        case .rewrite:
            state.selectedMode = state.lastRewriteStyle
        case .translate:
            state.selectedMode = .translate
        }

        if let captured, !captured.isEmpty, !state.isStoredSecret(captured) {
            if captured != state.inputText {
                state.archiveAndClearLastResult()
            }
            state.inputText = captured
        }

        state.handleInputChanged()
        showFloatingPanel()

        // Direct Rewrite (⌃⌥R) & Translate (⌃⌥T) shortcuts immediately invoke AI for 1-step speed.
        if action == .rewrite || action == .translate {
            let trimmed = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                state.triggerImmediateAI()
            }
        }
        DispatchQueue.main.async { [weak self] in
            self?.state.isApplyingHotkeyCapture = false
        }
    }

    private func dismissFloatingPanel(immediate: Bool = false) {
        removeOutsideClickMonitor()
        guard let panel = floatingWindow, panel.isVisible else { return }
        if immediate {
            isDismissing = false
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        guard !isDismissing else { return }
        isDismissing = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.isDismissing else { return }
                self.isDismissing = false
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        state.refreshClipboardImageState()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        state.refreshClipboardImageState()
    }

    private func activeDisplayScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let hit = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return hit
        }
        return statusItem?.button?.window?.screen ?? NSScreen.main
    }

    private func showFloatingPanel() {
        selectionQuickButton?.hide()
        isDismissing = false
        let targetScreen = activeDisplayScreen()
        state.adaptLayout(for: targetScreen)
        state.refreshClipboardImageState()
        state.evaluatePostUpdateAccessibilityStatus()
        state.checkForUpdatesIfDue()

        if let existing = floatingWindow {
            existing.alphaValue = 0
            positionPanelForCurrentMode(existing, preferredScreen: targetScreen)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            installOutsideClickMonitor()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                existing.animator().alphaValue = 1
            }
            return
        }

        let panel = LektorFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: state.panelWidth, height: 340),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating

        let immediateDismissAction: () -> Void = { [weak self] in
            self?.dismissFloatingPanel(immediate: true)
        }
        let repositionAction: () -> Void = { [weak self] in
            guard let self, let panel = self.floatingWindow else { return }
            self.positionPanelForCurrentMode(panel, preferredScreen: self.activeDisplayScreen())
        }
        panel.onEscape = { [weak self] in
            guard let self else { return }
            if self.state.showSettings {
                self.state.cancelSettings()
            } else if self.state.showShortcutGuide {
                self.state.showShortcutGuide = false
            } else if !self.state.showOnboarding {
                self.dismissFloatingPanel(immediate: false)
            }
        }

        let hostingView = NSHostingView(
            rootView: PopoverContentView(
                state: state,
                onDismissPanel: immediateDismissAction,
                onRepositionPanel: repositionAction
            )
                .frame(maxHeight: .infinity, alignment: .top)
                .background(LektorWindowSurface())
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
        )
        panel.contentView = hostingView
        let initialSize = hostingView.fittingSize
        panel.setContentSize(NSSize(width: state.panelWidth, height: max(initialSize.height, 320)))
        positionPanelForCurrentMode(panel, preferredScreen: targetScreen)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installOutsideClickMonitor()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        panel.onCommandKey = { [weak self] event in
            guard let self else { return false }
            guard !self.state.showSettings && !self.state.showOnboarding && !self.state.showShortcutGuide else {
                return false
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if flags == .command {
                if ch == "1" {
                    self.state.selectPrimaryTab(.fix)
                    return true
                }
                if ch == "2" {
                    if self.state.activePrimaryTab == .rewrite {
                        let styles = RewriteMode.rewriteStyles
                        let cur = styles.firstIndex(of: self.state.selectedMode) ?? 0
                        self.state.selectedMode = styles[(cur + 1) % styles.count]
                    } else {
                        self.state.selectPrimaryTab(.rewrite)
                    }
                    return true
                }
                if ch == "3" {
                    self.state.selectPrimaryTab(.translate)
                    return true
                }
                if ch == "t" {
                    self.state.selectPrimaryTab(self.state.activePrimaryTab == .translate ? .fix : .translate)
                    return true
                }
                if ch == "e" {
                    self.state.toggleExplainChanges()
                    return true
                }
                if ch == "[" || ch == "]" {
                    let all = RewriteMode.allCases
                    let cur = all.firstIndex(of: self.state.selectedMode) ?? 0
                    let delta = ch == "[" ? -1 : 1
                    self.state.selectedMode = all[(cur + delta + all.count) % all.count]
                    return true
                }
            }
            return false
        }
        self.floatingWindow = panel
    }

    /// Centers the panel cleanly on the active display during First-Launch Onboarding
    /// (at `.normal` window level so macOS permission dialogs & System Settings always
    /// appear cleanly in front of Lektor), and anchors underneath the menu-bar icon at
    /// `.floating` level for everyday HUD usage.
    private func positionPanelForCurrentMode(_ panel: NSPanel, preferredScreen: NSScreen? = nil) {
        if state.showOnboarding {
            panel.level = .normal
            let screen = preferredScreen ?? NSScreen.main ?? statusItem?.button?.window?.screen
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let panelWidth = state.panelWidth
            let panelHeight = max(panel.frame.size.height, 410)
            let x = visible.midX - (panelWidth / 2)
            let y = visible.minY + (visible.height - panelHeight) * 0.56
            let clampedX = min(max(x, visible.minX + 16), visible.maxX - panelWidth - 16)
            let clampedY = min(max(y, visible.minY + 16), visible.maxY - panelHeight - 16)
            panel.setFrameOrigin(NSPoint(x: round(clampedX), y: round(clampedY)))
            return
        }
        panel.level = .floating
        positionBelowStatusItem(panel, preferredScreen: preferredScreen)
    }

    /// Anchors the unified HUD cleanly underneath the menu-bar icon (matching macOS popover ergonomics)
    /// on the active screen while staying clamped inside the visible screen frame.
    private func positionBelowStatusItem(_ panel: NSPanel, preferredScreen: NSScreen? = nil) {
        let screen = preferredScreen ?? statusItem?.button?.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let panelWidth = state.panelWidth
        let panelHeight = panel.frame.size.height

        if let btnWindow = statusItem?.button?.window, btnWindow.screen == screen {
            let anchor = btnWindow.frame
            let idealX = anchor.midX - (panelWidth / 2)
            let clampedX = min(max(idealX, visible.minX + 10), visible.maxX - panelWidth - 10)
            let topY = min(anchor.minY - 6, visible.maxY - 6)
            let originY = max(visible.minY + 12, topY - panelHeight)
            panel.setFrameOrigin(NSPoint(x: round(clampedX), y: round(originY)))
        } else {
            let x = visible.maxX - panelWidth - 16
            let y = visible.maxY - panelHeight - 12
            panel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
        }
    }

    private static var cachedMenuBarIcon: NSImage?

    static func loadMenuBarIcon() -> NSImage? {
        if let cached = cachedMenuBarIcon {
            return cached
        }
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = true
        cachedMenuBarIcon = img
        return img
    }
}

final class LektorFloatingPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onCommandKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let handler = onCommandKey, handler(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
