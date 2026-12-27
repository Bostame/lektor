import SwiftUI

struct ShortcutGuideView: View {
    var isGerman: Bool = false
    var onOpenWelcomeGuide: (() -> Void)? = nil
    var welcomeGuideLabel: String = "Welcome Guide"

    private func tr(_ en: String, _ de: String) -> String {
        isGerman ? de : en
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                Text(tr("Keyboard Shortcuts", "Tastenkürzel"))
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
                sectionKicker(tr("GLOBAL CAPTURE", "GLOBALE ERFASSUNG"))
                shortcutRow("⌥⌘L", tr("Capture selected text & open Fix (press again to close)", "Markierten Text erfassen & Prüfen öffnen (erneut zum Schließen)"))
                shortcutRow("⌃⌥R", tr("Capture & instantly Rewrite (defaults to Rephrase)", "Erfassen & sofort Umformulieren"))
                shortcutRow("⌃⌥T", tr("Capture & instantly Translate", "Erfassen & sofort Übersetzen"))

                cardDivider

                sectionKicker(tr("MODES & INSTANT HINTS", "MODI & SOFORT-HINWEISE"))
                shortcutRow("⌘1–⌘3", tr("Switch Fix · Rewrite (tap ⌘2 to cycle styles) · Translate", "Prüfen · Umformulieren (⌘2 wechselt Stile) · Übersetzen"))
                shortcutRow("⌘E", tr("Toggle Explain ('Why' bullets)", "Erklärungen ('Warum'-Punkte) umschalten"))
                shortcutRow("Tab", tr("Accept the next instant local hint (0 ms)", "Nächsten lokalen Sofort-Hinweis übernehmen (0 ms)"))
                shortcutRow("⇧⌘F", tr("Fix all instant local & Harper grammar hints", "Alle lokalen & Harper-Hinweise korrigieren"))

                cardDivider

                sectionKicker(tr("AI & APPLY", "KI & ANWENDEN"))
                shortcutRow("⌘↩", tr("Run AI Fix, Rewrite, or Translate", "KI-Prüfung, Umformulierung oder Übersetzung starten"))
                shortcutRow("⇧⌘↩", tr("Apply result directly back into the calling app", "Ergebnis direkt in die aktive App einfügen"))
                shortcutRow("Esc", tr("Dismiss floating panel (auto-hides on click-away unless pinned)", "Fenster schließen (blendet beim Wegklicken aus, falls nicht angepinnt)"))
            }
            .padding(12)
            .background(Color.primary.opacity(0.038))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(LektorTheme.borderSubtle, lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(tr(
                    "Right-click menu: Services → Lektor: Fix / Rewrite / Translate in Mail, Notes, Safari, or Pages.",
                    "Rechtsklick-Menü: Dienste → Lektor: Fix / Rewrite / Translate in Mail, Notizen, Safari oder Pages."
                ))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tr(
                    "Zero data retention: Local checks never leave your Mac. AI sends text only to your selected engine.",
                    "Keine Datenspeicherung: Lokale Prüfungen verlassen nie deinen Mac. KI sendet nur an die gewählte Engine."
                ))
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
