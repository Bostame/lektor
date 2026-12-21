import SwiftUI

struct ShortcutGuideView: View {
    var onOpenWelcomeGuide: (() -> Void)? = nil
    var welcomeGuideLabel: String = "Welcome Guide"

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                Text("Keyboard Shortcuts")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                if let onOpenWelcomeGuide {
                    Button(welcomeGuideLabel) {
                        onOpenWelcomeGuide()
                    }
                    .buttonStyle(LektorActionButtonStyle(variant: .secondary, compact: true))
                }
            }

            // Grouped Shortcuts Card (matches Settings card craft)
            VStack(alignment: .leading, spacing: 7) {
                sectionKicker("GLOBAL CAPTURE")
                shortcutRow("⌥⌘L", "Capture selected text & open Fix (press again to close)")
                shortcutRow("⌃⌥R", "Capture & instantly Rewrite (defaults to Rephrase)")
                shortcutRow("⌃⌥T", "Capture & instantly Translate")

                cardDivider

                sectionKicker("MODES & INSTANT HINTS")
                shortcutRow("⌘1–⌘3", "Switch Fix · Rewrite (tap ⌘2 to cycle styles) · Translate")
                shortcutRow("⌘E", "Toggle Explain ('Why' bullets)")
                shortcutRow("Tab", "Accept the next instant local hint (0 ms)")
                shortcutRow("⇧⌘F", "Fix all instant local & Harper grammar hints")

                cardDivider

                sectionKicker("AI & APPLY")
                shortcutRow("⌘↩", "Run AI Fix, Rewrite, or Translate")
                shortcutRow("⇧⌘↩", "Apply result directly back into the calling app")
                shortcutRow("Esc", "Dismiss floating panel (auto-hides on click-away unless pinned)")
            }
            .padding(12)
            .background(Color.primary.opacity(0.038))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text("Right-click menu: Services → Lektor: Fix / Rewrite / Translate in Mail, Notes, Safari, or Pages.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Zero data retention: Local checks never leave your Mac. AI sends text only to your selected engine.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionKicker(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundColor(.secondary)
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(LektorTheme.borderSubtle)
            .frame(height: 0.75)
            .padding(.vertical, 2)
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 10) {
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.primary.opacity(0.92))
                .frame(width: 66, height: 22)
                .background(Color.primary.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(LektorTheme.borderControl, lineWidth: 0.75)
                )
            Text(desc)
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.88))
            Spacer()
        }
    }
}
