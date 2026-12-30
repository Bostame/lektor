import AppKit
import SwiftUI

/// measured SwiftUI content height (top-anchored so header & footer never clip).
struct AutoSizingWindowBridge: NSViewRepresentable {
    let targetWidth: CGFloat
    let targetHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            resize(window: view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window {
            resize(window: window)
        } else {
            DispatchQueue.main.async { [weak nsView] in
                resize(window: nsView?.window)
            }
        }
    }

    private func resize(window: NSWindow?) {
        guard let window, targetHeight > 120 else { return }
        let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let clampedWidth = max(420, min(ceil(targetWidth), visibleFrame.width - 32))
        let clampedContentHeight = min(ceil(targetHeight) + 6, visibleFrame.height - 60)
        let neededFrame = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: clampedWidth, height: clampedContentHeight)
        )
        guard abs(window.frame.height - neededFrame.height) > 1.5 || abs(window.frame.width - neededFrame.width) > 1.5 else {
            return
        }
        var frame = window.frame
        let topY = min(frame.maxY, visibleFrame.maxY - 6)
        frame.size = neededFrame.size
        frame.origin.x = min(max(frame.origin.x, visibleFrame.minX + 10), visibleFrame.maxX - neededFrame.width - 10)
        frame.origin.y = max(visibleFrame.minY + 12, topY - neededFrame.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.setFrame(frame, display: true, animate: false)
        window.layoutIfNeeded()
        CATransaction.commit()
    }
}

/// Transparent adaptive Lektor fountain-pen mark (matches Browser HUD, Extension Popup, /app PWA, and Website).
/// Uses `.primary` ink + knockout slit so it stays crisp over frosted glass in both Light and Dark Mode.
struct LektorBrandMark: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 32.0
            let h = geo.size.height / 32.0
            ZStack {
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 16 * w, y: 3.5 * h))
                        p.addLine(to: CGPoint(x: 23 * w, y: 15.2 * h))
                        p.addLine(to: CGPoint(x: 19.4 * w, y: 23.8 * h))
                        p.addLine(to: CGPoint(x: 12.6 * w, y: 23.8 * h))
                        p.addLine(to: CGPoint(x: 9 * w, y: 15.2 * h))
                        p.closeSubpath()
                    }
                    .fill(Color.primary)

                    Path { p in
                        p.move(to: CGPoint(x: 16 * w, y: 3.5 * h))
                        p.addLine(to: CGPoint(x: 16 * w, y: 14.2 * h))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1.7 * w, lineCap: .round))
                    .blendMode(.destinationOut)

                    Circle()
                        .frame(width: 3.6 * w, height: 3.6 * h)
                        .position(x: 16 * w, y: 15.2 * h)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()

                RoundedRectangle(cornerRadius: 1.2 * h, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [LektorTheme.format, LektorTheme.suggestion],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 17 * w, height: 2.4 * h)
                    .position(x: 16 * w, y: 27.5 * h)
            }
        }
    }
}

/// Pixel-identical diagonal pencil icon for the Rewrite tab (matches Browser Extension, /app PWA, and Website).
struct RewritePencilIcon: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 16.0
            let h = geo.size.height / 16.0
            Path { p in
                // Pencil body: M11.2 2.4 L13.6 4.8 L6.2 12.2 L3.2 12.8 L3.8 9.8 Z
                p.move(to: CGPoint(x: 11.2 * w, y: 2.4 * h))
                p.addLine(to: CGPoint(x: 13.6 * w, y: 4.8 * h))
                p.addLine(to: CGPoint(x: 6.2 * w, y: 12.2 * h))
                p.addLine(to: CGPoint(x: 3.2 * w, y: 12.8 * h))
                p.addLine(to: CGPoint(x: 3.8 * w, y: 9.8 * h))
                p.closeSubpath()
                // Collar line: M9.6 4 L12 6.4
                p.move(to: CGPoint(x: 9.6 * w, y: 4.0 * h))
                p.addLine(to: CGPoint(x: 12.0 * w, y: 6.4 * h))
            }
            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}

final class ChipHoverBox: ObservableObject {
    @Published var isHovered = false
}

struct PillChipSurface: ViewModifier {
    var isActive: Bool = false
    var showChevron: Bool = false
    @StateObject private var hover = ChipHoverBox()

    func body(content: Content) -> some View {
        let bg: Color = {
            if isActive {
                return LektorTheme.accent.opacity(hover.isHovered ? 0.24 : 0.16)
            }
            return hover.isHovered ? Color.primary.opacity(0.095) : LektorTheme.surfaceQuiet
        }()
        let border: Color = {
            if isActive {
                return LektorTheme.accent.opacity(hover.isHovered ? 0.52 : 0.38)
            }
            return hover.isHovered ? Color.primary.opacity(0.18) : LektorTheme.borderSubtle
        }()
        HStack(spacing: 4) {
            content
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(hover.isHovered ? .primary.opacity(0.85) : .secondary.opacity(0.75))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8.5)
        .frame(height: 24)
        .background(bg)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(
                border,
                lineWidth: 0.75
            )
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hover.isHovered = hovering
            }
        }
    }
}

/// Native AppKit drag handle placed behind the panel header so users can smoothly
/// drag both the Onboarding card and the floating HUD anywhere on screen.
struct WindowDragHandle: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
