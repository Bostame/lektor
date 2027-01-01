import AppKit
import Carbon.HIToolbox
import Foundation
import LektorCore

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

    static let manualTCCResetCommand = "tccutil reset Accessibility dev.lektor.mac"

    static func resetAccessibilityPromptState() {
        hasPromptedAccessibilityThisSession = false
    }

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

    /// Best-effort async reset of stale ad-hoc Accessibility TCC entry after a manual update.
    /// Returns the `/usr/bin/tccutil` termination status (`0` on success, non-zero on standard/MDM accounts).
    nonisolated static func resetAccessibilityTCC(
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "dev.lektor.mac"
    ) async -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        proc.arguments = ["reset", "Accessibility", bundleIdentifier]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { continuation in
            proc.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try proc.run()
            } catch {
                proc.terminationHandler = nil
                continuation.resume(returning: -1)
            }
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

    struct AXSelectionSnapshot {
        let text: String?
        let rangeLength: Int
        let didExposeSelection: Bool
        let role: String?
        let isSecureField: Bool
    }

    private static func readAXSnapshot(from axEl: AXUIElement) -> AXSelectionSnapshot {
        var roleRef: CFTypeRef?
        let role: String? = (AXUIElementCopyAttributeValue(axEl, kAXRoleAttribute as CFString, &roleRef) == .success)
            ? (roleRef as? String)
            : nil

        var subroleRef: CFTypeRef?
        let subrole: String? = (AXUIElementCopyAttributeValue(axEl, kAXSubroleAttribute as CFString, &subroleRef) == .success)
            ? (subroleRef as? String)
            : nil

        let isSecure = (subrole == (kAXSecureTextFieldSubrole as String)) || (role == "AXSecureTextField")
        if isSecure {
            return AXSelectionSnapshot(text: nil, rangeLength: 0, didExposeSelection: true, role: role, isSecureField: true)
        }

        var selectedRef: CFTypeRef?
        let textStatus = AXUIElementCopyAttributeValue(axEl, kAXSelectedTextAttribute as CFString, &selectedRef)
        let rawText: String? = (textStatus == .success) ? (selectedRef as? String) : nil

        var rangeLength = 0
        var rangeRef: CFTypeRef?
        let rangeStatus = AXUIElementCopyAttributeValue(axEl, kAXSelectedTextRangeAttribute as CFString, &rangeRef)
        let didExposeRange: Bool
        if rangeStatus == .success,
           let axVal = rangeRef,
           CFGetTypeID(axVal) == AXValueGetTypeID() {
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(axVal as! AXValue, .cfRange, &cfRange) {
                rangeLength = max(0, cfRange.length)
                didExposeRange = true
            } else {
                didExposeRange = false
            }
        } else {
            didExposeRange = false
        }

        let didExpose = (textStatus == .success) || didExposeRange
        let cleanText = rawText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : rawText
        // If rawText was explicitly returned as whitespace/newline (e.g. double-clicking an empty line),
        // zero out rangeLength so newline-only selections don't pass `rangeLength >= 2`.
        let effectiveRangeLength = (textStatus == .success && cleanText == nil) ? 0 : rangeLength
        return AXSelectionSnapshot(
            text: cleanText,
            rangeLength: effectiveRangeLength,
            didExposeSelection: didExpose,
            role: role,
            isSecureField: false
        )
    }

    private static func probeAXChain(startingAt element: AXUIElement, maxDepth: Int = 6) -> AXSelectionSnapshot {
        var current: AXUIElement? = element
        var bestRole: String? = nil
        var anyExposedSelection = false

        for _ in 0..<maxDepth {
            guard let el = current else { break }
            let snap = readAXSnapshot(from: el)
            if snap.isSecureField {
                return snap
            }
            if snap.text != nil || snap.rangeLength >= 2 {
                return snap
            }
            if snap.didExposeSelection {
                anyExposedSelection = true
            }
            if let role = snap.role {
                if role == "AXTextArea" || role == "AXTextField" || role == "AXWebArea" || role == "AXStaticText" {
                    bestRole = role
                } else if bestRole == nil {
                    bestRole = role
                }
            }
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentRef) == .success,
               let parent = parentRef {
                current = (parent as! AXUIElement)
            } else {
                break
            }
        }
        return AXSelectionSnapshot(
            text: nil,
            rangeLength: 0,
            didExposeSelection: anyExposedSelection,
            role: bestRole,
            isSecureField: false
        )
    }

    private static func hitTestAX(at appKitPoint: CGPoint, systemWide: AXUIElement) -> AXSelectionSnapshot? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let quartzX = Float(appKitPoint.x)
        let quartzY = Float(primaryHeight - appKitPoint.y)
        var hitEl: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, quartzX, quartzY, &hitEl) == .success,
              let el = hitEl else {
            return nil
        }
        return probeAXChain(startingAt: el, maxDepth: 6)
    }

    /// Non-invasive Accessibility snapshot of the focused element plus cursor hit-test
    /// fallback (checking both mouse-up and drag-start points, walking up to 6 ancestors
    /// for nested HTML/Electron mail viewers like eM Client). Zero clipboard mutation, zero keystrokes.
    static func inspectAXSelection(at endPoint: CGPoint? = nil, dragStart: CGPoint? = nil) -> AXSelectionSnapshot {
        let systemWide = AXUIElementCreateSystemWide()
        var bestSnap = AXSelectionSnapshot(text: nil, rangeLength: 0, didExposeSelection: false, role: nil, isSecureField: false)

        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success, let focusedElement = focusedRef {
            let focusedSnap = probeAXChain(startingAt: focusedElement as! AXUIElement, maxDepth: 4)
            if focusedSnap.isSecureField || focusedSnap.text != nil || focusedSnap.rangeLength >= 2 {
                return focusedSnap
            }
            bestSnap = focusedSnap
        }

        // Hit-test under mouse-up cursor first, then drag-start point (handles drags ending in empty margin).
        let points = [endPoint, dragStart].compactMap { $0 }
        for pt in points {
            if let hitSnap = hitTestAX(at: pt, systemWide: systemWide) {
                if hitSnap.isSecureField || hitSnap.text != nil || hitSnap.rangeLength >= 2 {
                    return hitSnap
                }
                if let r = hitSnap.role,
                   (r == "AXTextArea" || r == "AXTextField" || r == "AXWebArea" || r == "AXStaticText") {
                    bestSnap = hitSnap
                } else if bestSnap.role == nil, hitSnap.role != nil {
                    bestSnap = hitSnap
                }
            }
        }

        return bestSnap
    }

    /// Layer 1 (0-2 ms): Reads highlighted text directly from the focused UI element via macOS Accessibility.
    /// Zero modifier conflict and zero clipboard mutation when the target app supports AXSelectedText.
    private static func readAXSelectedText() -> String? {
        let snap = inspectAXSelection()
        return snap.isSecureField ? nil : snap.text
    }

    /// Tracks the last `NSPasteboard.general.changeCount` written or observed by Lektor itself
    /// (including Apply `pasteInto` and its async clipboard restore) so Electron/non-AX apps never
    /// mistake Lektor's own clipboard mutations for a fresh user `⌘C`.
    @MainActor
    static var lastLektorPasteboardChangeCount: Int = NSPasteboard.general.changeCount

    @MainActor
    static func markOwnPasteboardWrite() {
        lastLektorPasteboardChangeCount = NSPasteboard.general.changeCount
    }

    /// Captures the currently selected text in the frontmost app while preserving clipboard.
    /// 1) Instant AXSelectedText read (0-2ms, immune to held ⌃/⌥ modifiers)
    /// 2) Fresh user-copied clipboard text (when user explicitly ran ⌘C since last summon, preventing
    ///    synthetic ⌘C from copying an empty/current line in editors like VS Code / Antigravity)
    /// 3) Isolated `.privateState` ⌘C fallback with adaptive polling up to 285ms (for Electron apps like eM Client)
    static func captureSelectionFromFrontmostApp(
        lastClipboardChangeCount: Int? = nil,
        allowClipboardFallback: Bool = true,
        preserveClipboardImage: Bool = true
    ) async -> (text: String?, sourceApp: NSRunningApplication?) {
        let sourceApp = NSWorkspace.shared.frontmostApplication
        let pb = NSPasteboard.general
        let initialChangeCount = pb.changeCount
        let effectiveLastCount: Int
        if let explicit = lastClipboardChangeCount {
            effectiveLastCount = explicit
        } else {
            effectiveLastCount = await MainActor.run { lastLektorPasteboardChangeCount }
        }
        let savedString = pb.string(forType: .string)
        let usableSavedString = savedString.flatMap {
            PromptGuardrails.isFileURIClipboard($0) ? nil : $0
        }

        guard checkAccessibilityPromptingOnce() else {
            await MainActor.run { markOwnPasteboardWrite() }
            return (usableSavedString, sourceApp)
        }

        // Layer 1: Direct Accessibility selection read (instant & 100% modifier-safe)
        if let axText = readAXSelectedText() {
            await MainActor.run { markOwnPasteboardWrite() }
            return (axText, sourceApp)
        }

        // Layer 2: If the user just copied fresh text or a screenshot/image to the clipboard
        // and has no active selection, preserve it instead of sending synthetic ⌘C (which copies
        // the current line in IDEs and wipes clipboard images).
        // Disabled for Selection Quick Button clicks where the user explicitly highlighted text in a non-AX app.
        if allowClipboardFallback, initialChangeCount != effectiveLastCount {
            if let usableSavedString,
               !usableSavedString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                await MainActor.run { markOwnPasteboardWrite() }
                return (usableSavedString, sourceApp)
            }
            if preserveClipboardImage, ClipboardOCRService.hasClipboardImage(pb) {
                await MainActor.run { markOwnPasteboardWrite() }
                return (nil, sourceApp)
            }
        }

        // Layer 3: Wait briefly for physical ⌃/⌥ release (max 120ms) so Electron apps don't see ⌃⌥⌘C
        for _ in 0..<8 {
            let physicalFlags = NSEvent.modifierFlags.intersection([.control, .option])
            if physicalFlags.isEmpty { break }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }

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
            await MainActor.run { markOwnPasteboardWrite() }
            if PromptGuardrails.isFileURIClipboard(captured) {
                return (nil, sourceApp)
            }
            return (captured, sourceApp)
        }

        await MainActor.run { markOwnPasteboardWrite() }
        return (allowClipboardFallback ? usableSavedString : nil, sourceApp)
    }

    /// Pastes text directly back into the calling app and restores the original clipboard.
    /// Uses adaptive activation polling (~60-90ms typical) instead of a fixed 220ms sleep.
    @MainActor
    @discardableResult
    static func pasteInto(app: NSRunningApplication?, text: String) -> Bool {
        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)

        pb.clearContents()
        pb.setString(text, forType: .string)
        let writtenChangeCount = pb.changeCount
        markOwnPasteboardWrite()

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
                // Only restore if the user has not copied something newer in the meantime.
                if pb.changeCount == writtenChangeCount {
                    pb.clearContents()
                    pb.setString(savedString, forType: .string)
                    markOwnPasteboardWrite()
                }
            }
        }
        return true
    }
}
