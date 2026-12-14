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

    nonisolated var animatableData: CGFloat {
        get { openness }
        set { openness = newValue }
    }

    var body: some View {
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
                PortraitHead(portrait: portrait, style: style, openness: openness)
            }
        }
    }
}

/// A fixed pixel grid keeps the silhouette and expression identical at each display scale.
private struct PixelHead: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let closed: Bool
    private static let frames: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 256
        return cache
    }()

    var body: some View {
        if let image = sprite() {
            Image(decorative: image, scale: 1).resizable().interpolation(.none)
        } else {
            source
        }
    }

    private var source: some View {
        PortraitHead(portrait: portrait, style: style, openness: closed ? 0 : 1)
    }

    private func sprite() -> CGImage? {
        let tint = portrait.tint.map(Color.init(hex:)) ?? style.collaborationFill
        let colours = [tint, style.ink, style.collaborationInk].map { $0.resolve(in: EnvironmentValues()) }
        let subject = portrait.person?.rawValue ?? portrait.shape.rawValue
        let key = "\(subject)/\(portrait.eyes.rawValue)/\(closed)/\(colours)" as NSString
        if let cached = Self.frames.object(forKey: key) { return cached }
        let side = 28
        let renderer = ImageRenderer(content: source.frame(width: 84, height: 84))
        renderer.scale = 1
        guard let image = renderer.cgImage,
              let bitmap = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        bitmap.interpolationQuality = .none
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let sprite = bitmap.makeImage() else { return nil }
        Self.frames.setObject(sprite, forKey: key)
        return sprite
    }
}
