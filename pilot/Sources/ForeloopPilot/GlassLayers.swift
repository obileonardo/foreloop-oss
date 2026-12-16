import ForeloopCore
import SwiftUI

// A Canvas, a drawingGroup or a gradient stroke keeps a picture of its whole frame. On a large display one that fills
// the window takes 50 to 100 MB, however little is drawn on it. These three draw the same marks without that picture.

/// Fine lines across a screen, drawn once as a small tile and repeated.
struct ScanLines: View {
    let pitch: CGFloat
    let opacity: Double
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let scale = max(1, displayScale)
        if let tile = Self.tile(pitch: pitch, scale: scale) {
            Image(decorative: tile, scale: scale)
                .resizable(resizingMode: .tile)
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct Key: Hashable { let pitch, scale: CGFloat }
    @MainActor private static var tiles: [Key: CGImage] = [:]

    /// Two lines to a tile, so a pitch of one and a half points still ends on a whole pixel at 1x.
    @MainActor private static func tile(pitch: CGFloat, scale: CGFloat) -> CGImage? {
        let key = Key(pitch: pitch, scale: scale)
        if let tile = tiles[key] { return tile }
        let width = 16, height = Int((2 * pitch * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The context counts up from the bottom; the lines count down from the top.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.setFillColor(.black)
        for line in 0..<2 { context.fill(CGRect(x: 0, y: CGFloat(line) * pitch, width: CGFloat(width), height: LineWeight.fine)) }
        let tile = context.makeImage()
        tiles[key] = tile
        return tile
    }
}

/// A Canvas that covers only a strip along each edge given, for marks that stay near the rim of a large screen.
/// It draws in the coordinates of the whole frame.
struct EdgeCanvas: View {
    /// How deep each strip is in a frame of this size. Zero leaves that edge out.
    let depth: (CGSize) -> EdgeInsets
    let draw: (inout GraphicsContext, CGSize) -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ForEach(Self.strips(size, depth(size)), id: \.edge) { strip in
                Canvas { context, _ in
                    context.translateBy(x: -strip.rect.minX, y: -strip.rect.minY)
                    draw(&context, size)
                }
                .frame(width: strip.rect.width, height: strip.rect.height)
                .offset(x: strip.rect.minX, y: strip.rect.minY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The strips meet without overlapping: top and bottom run the full width, the sides fill what is left between them.
    static func strips(_ size: CGSize, _ depth: EdgeInsets) -> [(edge: Edge, rect: CGRect)] {
        guard size.width > 0, size.height > 0 else { return [] }
        let top = min(depth.top.rounded(.up), size.height)
        let bottom = depth.bottom > 0 ? max(top, (size.height - depth.bottom).rounded(.down)) : size.height
        let left = min(depth.leading.rounded(.up), size.width)
        let right = depth.trailing > 0 ? max(left, (size.width - depth.trailing).rounded(.down)) : size.width
        return [(edge: Edge.top, rect: CGRect(x: 0, y: 0, width: size.width, height: top)),
                (edge: .bottom, rect: CGRect(x: 0, y: bottom, width: size.width, height: size.height - bottom)),
                (edge: .leading, rect: CGRect(x: 0, y: top, width: left, height: bottom - top)),
                (edge: .trailing, rect: CGRect(x: right, y: top, width: size.width - right, height: bottom - top))]
            .filter { $0.rect.width > 0 && $0.rect.height > 0 }
    }
}

/// An outline that changes colour along its length. The gradient is drawn as itself and the line only masks it.
struct GradientOutline<Outline: Shape>: View {
    let shape: Outline
    let gradient: LinearGradient
    let lineWidth: CGFloat

    var body: some View {
        // The line stands half its width outside the frame.
        gradient.padding(-lineWidth).mask { shape.stroke(lineWidth: lineWidth) }
    }
}
