import AppKit
import Carbon.HIToolbox
import Foundation

enum HotkeyAction: UInt32 {
    case openOrFix = 1   // ⌥⌘L
    case rewrite = 2     // ⌃⌥R (defaults to Rephrase)
    case translate = 3   // ⌃⌥T (EN ⇄ DE)
}

/// Registers Lektor's global macOS shortcuts using Carbon RegisterEventHotKey
/// (zero external dependencies) and coordinates Accessibility + clipboard-safe
/// selection capture & direct in-place paste back into the calling app.
@MainActor
final class GlobalHotkeyManager {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private let onTrigger: @MainActor (HotkeyAction) -> Void

    init(onTrigger: @escaping @MainActor (HotkeyAction) -> Void) {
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
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let action = HotkeyAction(rawValue: hotKeyID.id) else {
                    return noErr
                }
                let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    mgr.onTrigger(action)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        let signature = OSType(0x4C4B5452) // 'LKTR'
        let specs: [(HotkeyAction, UInt32, UInt32)] = [
            (.openOrFix, UInt32(kVK_ANSI_L), UInt32(cmdKey | optionKey)),       // ⌥⌘L
            (.rewrite, UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey)),     // ⌃⌥R
            (.translate, UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey)),   // ⌃⌥T
        ]

        for (action, keyCode, modifiers) in specs {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: signature, id: action.rawValue)
            let res = RegisterEventHotKey(
                keyCode,
                modifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if res == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    deinit {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let handler = handlerRef {
            RemoveEventHandler(handler)
        }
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

    /// Uses `.privateState` so physically held hotkey modifiers (⌃ / ⌥) are NEVER
    /// merged into synthetic ⌘C / ⌘V keystrokes.
    static func sendKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Layer 1 (0-2 ms): Reads highlighted text directly from the focused UI element via macOS Accessibility.
    /// Zero modifier conflict and zero clipboard mutation when the target app supports AXSelectedText.
    private static func readAXSelectedText() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success, let focusedElement = focusedRef else {
            return nil
        }
        var selectedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focusedElement as! AXUIElement,
            kAXSelectedTextAttribute as CFString,
            &selectedRef
        ) == .success, let text = selectedRef as? String else {
            return nil
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// Captures the currently selected text in the frontmost app while preserving clipboard.
    /// 1) Instant AXSelectedText read (0-2ms, immune to held ⌃/⌥ modifiers)
    /// 2) Isolated `.privateState` ⌘C fallback with adaptive polling up to 285ms (for Electron apps like eM Client)
    static func captureSelectionFromFrontmostApp() async -> (text: String?, sourceApp: NSRunningApplication?) {
        let sourceApp = NSWorkspace.shared.frontmostApplication
        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)

        guard checkAccessibilityPromptingOnce() else {
            return (savedString, sourceApp)
        }

        // Layer 1: Direct Accessibility selection read (instant & 100% modifier-safe)
        if let axText = readAXSelectedText() {
            return (axText, sourceApp)
        }

        // Layer 2: Wait briefly for physical ⌃/⌥ release (max 120ms) so Electron apps don't see ⌃⌥⌘C
        for _ in 0..<8 {
            let physicalFlags = NSEvent.modifierFlags.intersection([.control, .option])
            if physicalFlags.isEmpty { break }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }

        let initialChangeCount = pb.changeCount
        sendKeyCombo(keyCode: 8, flags: .maskCommand) // isolated ⌘C

        // Adaptive polling every 15ms up to 285ms (~30ms on native apps, reliable on Electron/eM Client)
        for _ in 0..<19 {
            try? await Task.sleep(nanoseconds: 15_000_000)
            if pb.changeCount != initialChangeCount {
                break
            }
        }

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

        return (savedString, sourceApp)
    }

    /// Pastes text directly back into the calling app and restores the original clipboard.
    /// Uses adaptive activation polling (~60-90ms typical) instead of a fixed 220ms sleep.
    @discardableResult
    static func pasteInto(app: NSRunningApplication?, text: String) -> Bool {
        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)

        pb.clearContents()
        pb.setString(text, forType: .string)

        guard checkAccessibilityPromptingOnce() else {
            app?.activate(options: [.activateIgnoringOtherApps])
            return false
        }

        app?.activate(options: [.activateIgnoringOtherApps])

        Task { @MainActor in
            for _ in 0..<12 {
                if app?.isActive == true { break }
                try? await Task.sleep(nanoseconds: 15_000_000)
            }
            // Brief settle after target app activates so rich editors like Apple Notes restore text focus.
            try? await Task.sleep(nanoseconds: 90_000_000)
            sendKeyCombo(keyCode: 9, flags: .maskCommand) // isolated ⌘V
            if let savedString {
                try? await Task.sleep(nanoseconds: 260_000_000)
                pb.clearContents()
                pb.setString(savedString, forType: .string)
            }
        }
        return true
    }
}
