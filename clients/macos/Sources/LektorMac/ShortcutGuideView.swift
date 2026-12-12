import SwiftUI

struct ShortcutGuideView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keyboard Shortcuts & Right-Click Menu").font(.headline)
            shortcutRow("⌥⌘L", "Capture highlighted text & open Fix (press again to close)")
            shortcutRow("⌃⌥R", "Capture & instantly Rewrite (defaults to Rephrase)")
            shortcutRow("⌃⌥T", "Capture & instantly Translate (EN ⇄ DE)")
            shortcutRow("⌘1–⌘3", "Switch Fix · Rewrite (tap ⌘2 to cycle styles) · Translate")
            shortcutRow("⌘E", "Toggle Explain ('Why' bullets)")
            shortcutRow("Tab", "Accept the next instant local hint (0 ms)")
            shortcutRow("⇧⌘F", "Fix all instant local & Harper grammar hints")
            shortcutRow("⌘↩", "Run AI Fix, Rewrite, or Translate")
            shortcutRow("⇧⌘↩", "Apply result directly back into the calling app")
            shortcutRow("Esc", "Dismiss floating panel (also auto-hides on click-away unless pinned)")
            Divider()
            Text("Tip: Right-click selected text in Mail, Notes, Safari, or Pages → Services → Lektor: Fix / Rewrite / Translate.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Zero Data Retention: Local checks never leave your Mac. AI sends text only to the engine you select.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(.caption, design: .monospaced).bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.18))
                .cornerRadius(5)
                .frame(width: 68, alignment: .center)
            Text(desc)
                .font(.callout)
            Spacer()
        }
    }
}
