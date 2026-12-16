import ForeloopCore
import SwiftUI

/// The layout's grid drawn over the running window, to check that things stand on it. Only in Foreloop Test, with
/// `--grid-overlay`: the frame's two edges down the whole window, and on a page its side list, content column,
/// margins, header and foot.
enum GridOverlay {
    static let shown = !BuildVariant.isDaily && ProcessInfo.processInfo.arguments.contains("--grid-overlay")
}

extension View {
    /// The edges the header, the tabs, the content, the Space bar and the footer should share.
    @ViewBuilder func gridEdges() -> some View {
        if GridOverlay.shown {
            overlayPreferenceValue(PageSlotKey.self) { anchor in
                GeometryReader { window in
                    if let anchor {
                        let frame = window[anchor]
                        ForEach([frame.minX, frame.maxX], id: \.self) { GridLine(x: $0) }
                    }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        } else {
            self
        }
    }

    /// Tints this view's own area, so its width and margins can be read off a capture.
    @ViewBuilder func gridBand() -> some View {
        if GridOverlay.shown { overlay { GridBand() } } else { self }
    }
}

private struct GridLine: View {
    let x: CGFloat
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        GeometryReader { area in
            Path { path in
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: area.size.height))
            }
            .stroke(style.alert, style: StrokeStyle(lineWidth: LineWeight.rule, dash: [4, 4]))
        }
    }
}

private struct GridBand: View {
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Rectangle().fill(style.alert.opacity(Light.faint))
            .overlay { Rectangle().strokeBorder(style.alert.opacity(Light.half), lineWidth: LineWeight.rule) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
