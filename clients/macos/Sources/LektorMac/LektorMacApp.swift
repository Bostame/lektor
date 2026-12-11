import AppKit
import SwiftUI

@main
struct LektorMacApp: App {
    @StateObject private var state: AppState
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        let appState = AppState()
        _state = StateObject(wrappedValue: appState)
        AppDelegate.sharedState = appState
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverContentView(state: state)
        } label: {
            if let img = Self.loadMenuBarIcon() {
                Image(nsImage: img)
            } else {
                Image(systemName: "pencil.and.outline")
            }
        }
        .menuBarExtraStyle(.window)
    }

    private static func loadMenuBarIcon() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = true
        return img
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var sharedState: AppState?
    private var hotkeyManager: GlobalHotkeyManager?
    private var floatingWindow: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let manager = GlobalHotkeyManager { [weak self] in
            Task { @MainActor in
                await self?.handleGlobalHotkey()
            }
        }
        manager.register()
        self.hotkeyManager = manager

        // For first-time users (or when launched cleanly from /Applications), show the
        // floating panel smoothly so the user immediately sees Lektor is running.
        if let state = AppDelegate.sharedState, state.showOnboarding {
            showFloatingPanel(state: state)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let state = AppDelegate.sharedState {
            showFloatingPanel(state: state)
        }
        return true
    }

    private func handleGlobalHotkey() async {
        guard let state = AppDelegate.sharedState else { return }
        let (captured, sourceApp) = await GlobalHotkeyManager.captureSelectionFromFrontmostApp()
        state.sourceApp = sourceApp
        if let captured, !captured.isEmpty,
           captured.trimmingCharacters(in: .whitespacesAndNewlines) != state.apiKey {
            if captured != state.inputText {
                state.archiveAndClearLastResult()
            }
            state.inputText = captured
            state.handleInputChanged()
        }
        showFloatingPanel(state: state)
    }

    private func showFloatingPanel(state: AppState) {
        if let existing = floatingWindow {
            existing.alphaValue = 0
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                existing.animator().alphaValue = 1
            }
            return
        }

        let panel = LektorFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 572, height: 420),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = ""
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.center()

        let dismissAction: () -> Void = { [weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                panel.alphaValue = 1
            })
        }
        panel.onEscape = dismissAction
        let resizePanel: (CGFloat) -> Void = { [weak panel] measuredHeight in
            guard let panel else { return }
            let screenHeight = panel.screen?.visibleFrame.height ?? 800
            let targetHeight = min(max(ceil(measuredHeight), 280), screenHeight - 60)
            guard abs(panel.frame.height - targetHeight) > 1.5 else { return }
            var frame = panel.frame
            let topY = frame.maxY
            frame.size.height = targetHeight
            frame.origin.y = max(
                (panel.screen?.visibleFrame.minY ?? 20) + 12,
                topY - targetHeight
            )
            panel.setFrame(frame, display: true, animate: false)
        }

        let hostingView = NSHostingView(
            rootView: PopoverContentView(
                state: state,
                isFloatingPanel: true,
                onDismissPanel: dismissAction,
                onMeasuredHeight: resizePanel
            )
            .ignoresSafeArea(.all, edges: .top)
            .background(VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow))
        )
        panel.contentView = hostingView
        let initialSize = hostingView.fittingSize
        panel.setContentSize(NSSize(width: 572, height: max(initialSize.height, 340)))
        panel.center()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        self.floatingWindow = panel
    }
}

final class LektorFloatingPanel: NSPanel {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
