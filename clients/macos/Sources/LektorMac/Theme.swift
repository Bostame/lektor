import AppKit
import SwiftUI

/// Shared Lektor "Editorial Ink & Teal" design tokens.
/// Derived directly from the Lektor fountain-pen icon (#38BDF8 → #34D399 editorial underline)
/// and mirrored 1:1 across Lektor.app, Browser Extension, /app Mobile PWA, and Website.
enum LektorTheme {
    /// Primary Brand Accent (#0D9488) — calm, executive Editorial Teal for Primary CTAs.
    static let accent = Color(red: 0.051, green: 0.580, blue: 0.533)
    /// Pressed / subtle dark shift (#0F766E).
    static let accentPressed = Color(red: 0.059, green: 0.463, blue: 0.431)
    /// Adaptive Editorial Teal ink (#2DD4BF dark / #0F766E light) for active tab icons & focus accents.
    static let accentInk = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1.0)
            : NSColor(red: 0.059, green: 0.463, blue: 0.431, alpha: 1.0)
    })
    /// Adaptive Editorial Emerald (#34D399 dark / #047857 light) for suggestions, insertions & connected status.
    static let suggestion = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 1.0)
            : NSColor(red: 0.016, green: 0.471, blue: 0.341, alpha: 1.0)
    })
    /// Adaptive Editorial Coral/Crimson (#F87171 dark / #B91C1C light) for spelling hints & diff deletions.
    static let spelling = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(red: 0.973, green: 0.443, blue: 0.443, alpha: 1.0)
            : NSColor(red: 0.725, green: 0.110, blue: 0.110, alpha: 1.0)
    })
    /// Adaptive Editorial Ochre (#FBBF24 dark / #B45309 light) for grammar hints & fallback indicators.
    static let grammar = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1.0)
            : NSColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 1.0)
    })
    /// Adaptive Editorial Sky (#38BDF8 dark / #0369A1 light) for whitespace/formatting hints.
    static let format = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(red: 0.220, green: 0.741, blue: 0.973, alpha: 1.0)
            : NSColor(red: 0.012, green: 0.412, blue: 0.631, alpha: 1.0)
    })

    /// Natural hairline borders (quiet containers vs tactile interactive elements).
    static let borderSubtle = Color.primary.opacity(0.08)
    static let borderControl = Color.primary.opacity(0.12)
    static let surfaceQuiet = Color.primary.opacity(0.045)
    static let surfaceElevated = Color.primary.opacity(0.125)

    /// Unified Typography scale (mirrored 1:1 in Browser Extension & /app PWA).
    enum TypeScale {
        static let brandTitle: CGFloat = 15.5
        static let sectionTitle: CGFloat = 14.5
        static let control: CGFloat = 12.5
        static let body: CGFloat = 12.0
        static let label: CGFloat = 11.0
        static let caption: CGFloat = 10.5
        static let kicker: CGFloat = 10.0
    }

    /// Unified Corner Radius tokens (continuous squircles across macOS & Browser).
    enum Radius {
        static let panel: CGFloat = 14
        static let card: CGFloat = 10
        static let control: CGFloat = 8
        static let compact: CGFloat = 7
        static let chip: CGFloat = 6
    }

    /// Unified Motion rules: animate micro-interaction fills/tints only (120–150 ms ease-out);
    /// NEVER animate vertical layout/height changes inside top-anchored NSPanel views.
    enum Motion {
        static let hover: Double = 0.12
        static let controlFill: Double = 0.14
        static let feedback: Double = 0.16
    }
}

/// Unified action button style matching Browser Extension, /app PWA, and Website
/// (8 pt continuous radius, single-line, Lektor Editorial Teal Primary / Neutral Glass Secondary
/// with subtle tactile pointer hover feedback).
struct LektorActionButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary }
    var variant: Variant = .secondary
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        LektorActionButtonBody(
            configuration: configuration,
            variant: variant,
            compact: compact
        )
    }
}

private final class HoverStateBox: ObservableObject {
    @Published var isHovered = false
}

private struct LektorActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: LektorActionButtonStyle.Variant
    let compact: Bool
    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hover = HoverStateBox()

    var body: some View {
        let isPrimary = variant == .primary
        let bg: Color = {
            if configuration.isPressed { return Color.primary.opacity(isPrimary ? 0.16 : 0.15) }
            if isPrimary {
                return Color.primary.opacity(hover.isHovered ? 0.14 : 0.10)
            }
            return Color.primary.opacity(hover.isHovered ? 0.12 : 0.08)
        }()
        let fg: Color = isPrimary ? .primary : .primary.opacity(0.92)
        let stroke: Color = isPrimary
            ? Color.primary.opacity(hover.isHovered ? 0.24 : 0.16)
            : Color.primary.opacity(hover.isHovered ? 0.18 : 0.12)
        let radius: CGFloat = compact ? 7 : 8

        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: isPrimary ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 9 : 12)
            .frame(height: compact ? 24 : 28)
            .foregroundColor(fg)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(stroke, lineWidth: 0.75)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    hover.isHovered = hovering
                }
            }
    }
}

/// Tactile 26×26 pt top-bar icon button with calm neutral pointer hover,
/// active Editorial Teal highlight, destructive Crimson Red hover for Quit,
/// and emerald/coral flash reserved strictly for Save/Done outcomes.
struct LektorToolbarIconButton: View {
    let systemName: String
    var isActive: Bool = false
    var isDestructive: Bool = false
    var feedbackTint: Color? = nil
    let helpText: String
    let action: () -> Void
    @StateObject private var hover = HoverStateBox()

    var body: some View {
        let iconColor: Color = {
            if let tint = feedbackTint { return tint }
            if isActive { return LektorTheme.accentInk }
            if isDestructive && hover.isHovered { return LektorTheme.spelling }
            return hover.isHovered ? .primary : .secondary
        }()
        let bgColor: Color = {
            if let tint = feedbackTint { return tint.opacity(0.15) }
            if isActive { return LektorTheme.accent.opacity(0.18) }
            if isDestructive && hover.isHovered { return LektorTheme.spelling.opacity(0.13) }
            return hover.isHovered ? Color.primary.opacity(0.085) : .clear
        }()
        let borderColor: Color = {
            if let tint = feedbackTint { return tint.opacity(0.36) }
            if isActive { return LektorTheme.accent.opacity(0.34) }
            if isDestructive && hover.isHovered { return LektorTheme.spelling.opacity(0.28) }
            return Color.clear
        }()

        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(iconColor)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(bgColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(borderColor, lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hover.isHovered = hovering
            }
        }
    }
}
