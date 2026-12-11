import AppKit
import Carbon.HIToolbox
import Foundation

/// Registers the global macOS shortcut ⌥⌘L (Option + Command + L) using Carbon
/// RegisterEventHotKey (zero external dependencies) and coordinates clipboard-safe
/// selection capture & direct in-place paste back into the calling app.
@MainActor
final class GlobalHotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onTrigger: @MainActor () -> Void

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
    }

    func register() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData else { return noErr }
                let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    mgr.onTrigger()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x4C4B5452), id: 1) // 'LKTR'
        let modifiers = UInt32(cmdKey | optionKey)
        let keyCodeL: UInt32 = 37 // kVK_ANSI_L
        RegisterEventHotKey(keyCodeL, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        if let handler = handlerRef { RemoveEventHandler(handler) }
    }

    private static var hasPromptedAccessibilityThisSession = false

    static func hasAccessibilityPermission(prompt: Bool = false) -> Bool {
        if prompt {
            hasPromptedAccessibilityThisSession = true
        }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let opts = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func checkAccessibilityPromptingOnce() -> Bool {
        let shouldPrompt = !hasPromptedAccessibilityThisSession
        return hasAccessibilityPermission(prompt: shouldPrompt)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func sendKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Captures the currently selected text in the frontmost app while preserving clipboard.
    static func captureSelectionFromFrontmostApp() async -> (text: String?, sourceApp: NSRunningApplication?) {
        let sourceApp = NSWorkspace.shared.frontmostApplication
        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)
        let initialChangeCount = pb.changeCount

        if checkAccessibilityPromptingOnce() {
            sendKeyCombo(keyCode: 8, flags: .maskCommand) // ⌘C
            try? await Task.sleep(nanoseconds: 140_000_000)
            if pb.changeCount != initialChangeCount,
               let captured = pb.string(forType: .string),
               !captured.isEmpty {
                // Restore original clipboard so user doesn't lose what they had copied
                if let savedString {
                    pb.clearContents()
                    pb.setString(savedString, forType: .string)
                }
                return (captured, sourceApp)
            }
        }
        return (savedString, sourceApp)
    }

    /// Pastes text directly back into the calling app and restores the original clipboard.
    /// Returns true if Accessibility auto-paste was dispatched, false if only copied to clipboard.
    @discardableResult
    static func pasteInto(app: NSRunningApplication?, text: String) -> Bool {
        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)

        pb.clearContents()
        pb.setString(text, forType: .string)

        guard checkAccessibilityPromptingOnce() else {
            // Keep rewritten text on clipboard so user can immediately ⌘V
            app?.activate(options: [.activateIgnoringOtherApps])
            return false
        }

        app?.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            sendKeyCombo(keyCode: 9, flags: .maskCommand) // ⌘V
            if let savedString {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                    pb.clearContents()
                    pb.setString(savedString, forType: .string)
                }
            }
        }
        return true
    }
}
