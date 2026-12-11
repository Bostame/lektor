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
            state.inputText = captured
            state.handleInputChanged()
        }
        showFloatingPanel(state: state)
    }

    private func showFloatingPanel(state: AppState) {
        if let existing = floatingWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Lektor (⌥⌘L)"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.center()
        panel.contentView = NSHostingView(
            rootView: PopoverContentView(state: state, onDismissPanel: { [weak panel] in
                panel?.close()
            })
        )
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
