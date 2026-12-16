import ForeloopCore
import SwiftUI

extension AgentProfile.Portrait.Treatment {
    var title: String {
        switch self {
        case .blueprint: "Blueprint"
        case .wireframe: "Wireframe"
        case .vortex: "Vortex"
        case .waveform: "Waveform"
        case .animal: "Animals"
        case .sculpture: "Sculpture"
        case .cartoon: "Cartoon"
        case .pixel: "Pixel"
        case .pixelAnimal: "Pixel animals"
        case .xray: "X-ray"
        case .hologram: "Hologram"
        case .etching: "Etching"
        case .xrayAnimal: "X-ray animals"
        case .cyborg: "Cyborg"
        case .machine: "Machine"
        case .hybrid: "Hybrid animals"
        }
    }
}

/// Share the same renderer between the editor, saved roster and Channel membership.
struct PortraitArtwork: View, Animatable {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    var openness: CGFloat
    var yaw: CGFloat
    var pitch: CGFloat

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(openness, .init(yaw, pitch)) }
        set { (openness, yaw, pitch) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        let portrait = portrait.shown(in: style.layout)
        let treatment = portrait.treatment(for: style.layout)
        let index = AgentProfile.Portrait.Treatment.choices(for: style.layout).firstIndex(of: treatment) ?? 0
        switch style.layout {
        case .workstation:
            WorkstationPortraitArt(portrait: portrait, style: style, variant: index, openness: openness, yaw: yaw, pitch: pitch)
        case .severance:
            SeverancePortraitArt(portrait: portrait, style: style, variant: index, openness: openness, yaw: yaw, pitch: pitch)
        case .roadster:
            RoadsterPortraitArt(portrait: portrait, style: style, variant: index, openness: openness, yaw: yaw, pitch: pitch)
        case .silo:
            switch treatment {
            case .sculpture:
                SiloSculpture(portrait: portrait, style: style, openness: openness, yaw: yaw, pitch: pitch)
            case .pixel, .pixelAnimal:
                PixelHead(portrait: portrait, style: style, closed: openness < 0.5)
            default:
                PortraitHead(portrait: portrait, style: style, openness: openness, glance: yaw * 4)
            }
        }
    }
}

/// A head cut into whole pixels. Every block is the same number of screen pixels and one of the head's own paints,
/// so nothing is blurred, half covered or left as a stray dot.
private struct PixelHead: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let closed: Bool
    @Environment(\.displayScale) private var displayScale
    private static let frames: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 256
        return cache
    }()

    var body: some View {
        GeometryReader { bounds in
            let side = min(bounds.size.width, bounds.size.height), scale = max(1, displayScale)
            let block = max(1, (side * scale / 26).rounded())
            let count = Int(side * scale / block)
            if count > 0, let image = sprite(count) {
                Image(decorative: image, scale: 1).resizable().interpolation(.none)
                    .frame(width: CGFloat(count) * block / scale, height: CGFloat(count) * block / scale)
            }
        }
    }

    private func sprite(_ side: Int) -> CGImage? {
        let paints = PortraitPaints(portrait, style).all.map { $0.resolve(in: EnvironmentValues()) }
        let subject = portrait.person?.rawValue ?? portrait.shape.rawValue
        let key = "\(subject)/\(portrait.eyes.rawValue)/\(closed)/\(side)/\(paints)" as NSString
        if let cached = Self.frames.object(forKey: key) { return cached }
        let source = PortraitHead(portrait: portrait, style: style, openness: closed ? 0 : 1, blocky: true)
        let renderer = ImageRenderer(content: source.frame(width: CGFloat(side * 4), height: CGFloat(side * 4)))
        renderer.scale = 1
        let space = CGColorSpaceCreateDeviceRGB()
        guard let image = renderer.cgImage,
              let bitmap = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                     space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.interpolationQuality = .high
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = bitmap.data?.bindMemory(to: UInt8.self, capacity: side * side * 4) else { return nil }
        let colours = paints.map { SIMD3<Float>($0.red, $0.green, $0.blue) * 255 }
        for index in stride(from: 0, to: side * side * 4, by: 4) {
            let alpha = Float(data[index + 3]) / 255
            guard alpha >= 0.5 else {
                for channel in 0..<4 { data[index + channel] = 0 }
                continue
            }
            let seen = SIMD3<Float>(Float(data[index]), Float(data[index + 1]), Float(data[index + 2])) / alpha
            let nearest = colours.min { first, second in
                let a = first - seen, b = second - seen
                return (a * a).sum() < (b * b).sum()
            } ?? seen
            for channel in 0..<3 { data[index + channel] = UInt8(min(255, max(0, nearest[channel]))) }
            data[index + 3] = 255
        }
        guard let sprite = bitmap.makeImage() else { return nil }
        Self.frames.setObject(sprite, forKey: key)
        return sprite
    }
}
