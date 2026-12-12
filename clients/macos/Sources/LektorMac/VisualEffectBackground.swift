import AppKit
import SwiftUI

/// Native macOS frosted-glass vibrancy surface (Spotlight / Raycast aesthetic).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Sleek animated shimmer bar shown while AI streams tokens (no clunky spinner).
struct ShimmerLoadingBar: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let phase = CGFloat((t.truncatingRemainder(dividingBy: 1.2)) / 1.2)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    LektorTheme.accent.opacity(0.0),
                                    LektorTheme.accent.opacity(0.85),
                                    LektorTheme.accentInk.opacity(0.90),
                                    LektorTheme.accent.opacity(0.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * 0.42)
                        .offset(x: (phase * 1.45 - 0.42) * geo.size.width)
                }
            }
            .frame(height: 3)
            .clipped()
        }
    }
}
