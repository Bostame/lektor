import CoreGraphics
import Foundation

/// Pure domain policy for the macOS floating Selection Quick Button.
/// Zero AppKit / I/O dependencies so it can be deterministically unit-tested in `LektorCoreTests`.
public enum SelectionQuickButtonPolicy {
    /// Apps where the macOS Selection Quick Button is suppressed by default:
    /// - Browsers that already run Lektor's MV3 Browser Extension (prevents duplicate floating pen icons)
    /// - Terminals, password managers, and macOS security dialogs
    public static let defaultIgnoredBundleIDs: Set<String> = [
        // Chromium & Firefox browsers (handled natively by Lektor Browser Extension)
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.google.Chrome.beta",
        "org.chromium.Chromium",
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "company.thebrowser.Browser", // Arc
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "app.zen-browser.zen",
        // Terminals
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        // Password managers & macOS security sheets
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "org.keepassxc.keepassxc",
        "com.bitwarden.desktop",
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.apple.SecurityAgent",
        "com.apple.loginwindow",
        "com.apple.finder",
    ]

    /// Text-capable Accessibility roles where drag/double-click fallback is allowed
    /// for cross-platform editors & mail readers (e.g. eM Client / Electron) that omit `AXSelectedText`.
    public static let fallbackTextRoles: Set<String> = [
        "AXTextArea",
        "AXTextField",
        "AXWebArea",
        "AXStaticText",
    ]

    public static func isIgnoredApp(bundleID: String?, ownBundleID: String?) -> Bool {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        if let own = ownBundleID, raw == own {
            return true
        }
        return defaultIgnoredBundleIDs.contains(raw)
    }

    public static func shouldShow(
        bundleID: String?,
        ownBundleID: String?,
        selectedText: String?,
        selectedRangeLength: Int,
        didExposeAXSelection: Bool,
        axRole: String?,
        isSecureField: Bool,
        isGestureSelection: Bool
    ) -> Bool {
        if isSecureField { return false }
        if isIgnoredApp(bundleID: bundleID, ownBundleID: ownBundleID) { return false }

        if let text = selectedText {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count >= 2 && trimmed.count <= 20_000
        }

        if selectedRangeLength >= 2 && selectedRangeLength <= 20_000 {
            return true
        }

        // If the app explicitly exposed AXSelectedText / AXSelectedTextRange and reported
        // an empty or whitespace-only selection (e.g. double-clicking an empty line), trust it!
        if didExposeAXSelection {
            return false
        }

        if isGestureSelection, let role = axRole, fallbackTextRoles.contains(role) {
            return true
        }

        return false
    }

    /// Computes a screen-clamped origin (AppKit bottom-left coordinates) just above-right of the cursor.
    public static func computeButtonOrigin(
        cursor: CGPoint,
        buttonSize: CGSize,
        visibleFrame: CGRect,
        offset: CGFloat = 12,
        margin: CGFloat = 8
    ) -> CGPoint {
        var x = cursor.x + offset
        var y = cursor.y + offset

        let maxX = visibleFrame.maxX - buttonSize.width - margin
        let minX = visibleFrame.minX + margin
        let maxY = visibleFrame.maxY - buttonSize.height - margin
        let minY = visibleFrame.minY + margin

        if x > maxX {
            x = cursor.x - buttonSize.width - offset
        }
        if y > maxY {
            y = cursor.y - buttonSize.height - offset
        }

        x = min(max(x, minX), max(minX, maxX))
        y = min(max(y, minY), max(minY, maxY))
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// Computes a screen-clamped expanded frame when the 28x28 quick button expands on hover
    /// into `[Nib | Fix | Rewrite | Translate]`, shifting left automatically near the right edge.
    public static func computeExpandedFrame(
        collapsedOrigin: CGPoint,
        expandedSize: CGSize,
        visibleFrame: CGRect,
        margin: CGFloat = 8
    ) -> CGRect {
        let minX = visibleFrame.minX + margin
        let maxX = visibleFrame.maxX - expandedSize.width - margin
        let minY = visibleFrame.minY + margin
        let maxY = visibleFrame.maxY - expandedSize.height - margin

        let x = min(max(collapsedOrigin.x, minX), max(minX, maxX))
        let y = min(max(collapsedOrigin.y, minY), max(minY, maxY))
        return CGRect(x: x.rounded(), y: y.rounded(), width: expandedSize.width, height: expandedSize.height)
    }
}
