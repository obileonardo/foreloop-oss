import AppKit
import ForeloopCore
import Metal
import QuartzCore

struct AgentHighlightColors: Equatable {
    let agent: AgentSurface
    let silo: Bool
    let tones: AgentSurfaceTones
    let grounds: [String]
    let ground: String

    init?(agent: AgentSurface, layout: WorkspaceLayout, look: WorkspaceLook, grounds: [String]) {
        guard let tones = AgentSurfaceTones(layout: layout, look: look) else { return nil }
        self.agent = agent
        silo = layout == .silo
        self.tones = tones
        ground = AgentSurfaceTones.ground(layout: layout, look: look)
        // Only Codex derives its surfaces from earlier terminal background reports.
        self.grounds = agent == .codex ? Array(Set(grounds)).sorted() : []
    }
}

/// Ghostty presents a Display P3 IOSurface. Inspect the background of each filled cell
/// in one GPU pass so the same RGB used for ink in a neighboring cell stays intact.
@MainActor
final class AgentHighlightFilter {
    private struct Role {
        let source, target, ink: SIMD4<Float>
    }

    private struct Renderer {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let pipeline: MTLComputePipelineState

        init?() {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let url = Bundle.module.url(forResource: "AgentHighlights", withExtension: "metal"),
                  let source = try? String(contentsOf: url, encoding: .utf8),
                  let library = try? device.makeLibrary(source: source, options: nil),
                  let function = library.makeFunction(name: "agentHighlights"),
                  let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
            self.device = device
            self.queue = queue
            self.pipeline = pipeline
        }
    }

    private static let renderer = Renderer()
    private weak var host: CALayer?
    private let overlay = CAMetalLayer()
    private var observation: NSKeyValueObservation?
    private var roles = [Role]()
    private var inks = [SIMD4<Float>]()
    private var scheduled = false
    private var inFlight = false
    private var pending = false
    private let grid: () -> SIMD4<Int32>?
    private var colors: AgentHighlightColors

    init?(host: CALayer, colors: AgentHighlightColors, grid: @escaping () -> SIMD4<Int32>?) {
        guard let renderer = Self.renderer else { return nil }
        self.host = host
        self.colors = colors
        self.grid = grid
        roles = Self.roles(for: colors)
        inks = Self.inks(for: colors)
        overlay.device = renderer.device
        overlay.pixelFormat = .bgra8Unorm
        overlay.framebufferOnly = false
        overlay.isOpaque = false
        overlay.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        overlay.actions = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull(), "contents": NSNull()]
        host.addSublayer(overlay)
        observation = host.observe(\.contents) { [weak self] _, _ in
            Task { @MainActor in self?.schedule() }
        }
        schedule()
    }

    func isAttached(to host: CALayer) -> Bool { self.host === host }

    func detach() {
        observation?.invalidate()
        observation = nil
        host = nil
        overlay.removeFromSuperlayer()
    }

    func update(_ newColors: AgentHighlightColors) {
        guard colors != newColors else { return }
        colors = newColors
        roles = Self.roles(for: colors)
        inks = Self.inks(for: colors)
        schedule()
    }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            self.draw()
        }
    }

    private func draw() {
        guard let renderer = Self.renderer, let host, let raw = host.contents as? IOSurface,
              raw.pixelFormat == 0x42475241, let cell = grid(), cell.x > 0, cell.y > 0,
              !roles.isEmpty else {
            overlay.isHidden = true
            return
        }
        guard !inFlight else {
            pending = true
            return
        }
        overlay.isHidden = false
        overlay.frame = host.bounds
        overlay.contentsScale = host.contentsScale
        let size = CGSize(width: raw.width, height: raw.height)
        if overlay.drawableSize != size { overlay.drawableSize = size }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: raw.width, height: raw.height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let input = renderer.device.makeTexture(descriptor: descriptor, iosurface: raw, plane: 0),
              let drawable = overlay.nextDrawable(), let command = renderer.queue.makeCommandBuffer(),
              let encoder = command.makeComputeCommandEncoder() else {
            overlay.isHidden = true
            return
        }
        // One workgroup per terminal cell. Include the padding on all four sides in the transparent output.
        let cellWidth = Int(cell.x), cellHeight = Int(cell.y)
        let startX = Int(cell.z) % cellWidth - cellWidth
        let startY = Int(cell.w) % cellHeight - cellHeight
        var geometry = SIMD4<Int32>(cell.x, cell.y, Int32(startX), Int32(startY))
        var counts = SIMD2<UInt32>(UInt32(roles.count), UInt32(inks.count))
        encoder.setComputePipelineState(renderer.pipeline)
        encoder.setTexture(input, index: 0)
        encoder.setTexture(drawable.texture, index: 1)
        encoder.setBytes(&geometry, length: MemoryLayout.size(ofValue: geometry), index: 0)
        encoder.setBytes(roles, length: MemoryLayout<Role>.stride * roles.count, index: 1)
        encoder.setBytes(inks, length: MemoryLayout<SIMD4<Float>>.stride * inks.count, index: 2)
        encoder.setBytes(&counts, length: MemoryLayout.size(ofValue: counts), index: 3)
        encoder.dispatchThreadgroups(MTLSize(width: (raw.width - startX + cellWidth - 1) / cellWidth,
            height: (raw.height - startY + cellHeight - 1) / cellHeight, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        command.present(drawable)
        inFlight = true
        raw.incrementUseCount()
        command.addCompletedHandler { [weak self] completed in
            raw.decrementUseCount()
            let failed = completed.status == .error
            Task { @MainActor in
                guard let self else { return }
                self.inFlight = false
                if failed { self.overlay.isHidden = true }
                if self.pending {
                    self.pending = false
                    self.schedule()
                }
            }
        }
        command.commit()
    }

    private static func inks(for theme: AgentHighlightColors) -> [SIMD4<Float>] {
        let colors = [theme.tones.normalInk, theme.tones.selectionInk, SeverancePalette.ink, SiloPalette.ink, PilotTones.roadster.ink,
                      "#FFFFFF", "#EEEEEE", "#000000", "#080808", "#00002E"]
            + LookPreset.allCases.map { WorkspaceLook($0).foreground }
        return Set(colors).sorted().compactMap(RGB.init(hex:)).map(\.displayP3)
    }

    private static func roles(for colors: AgentHighlightColors) -> [Role] {
        let tones = colors.tones
        guard let approval = RGB(hex: tones.approval), let prompt = RGB(hex: tones.prompt),
              let selection = RGB(hex: tones.selection), let ink = RGB(hex: tones.normalInk),
              let selectionInk = RGB(hex: tones.selectionInk), let panel = RGB(hex: tones.panel) else { return [] }
        var fills = [RGB: RGB]()
        // Ghostty resolves 256-colour cells through Silo's own palette before Metal sees them.
        func indexed(_ index: Int, standard: RGB) -> RGB {
            guard colors.silo else { return standard }
            return RGB(hex: SiloPalette.terminal256Palette[index]) ?? standard
        }
        switch colors.agent {
        case .grok:
            // The full-screen picker uses #141414 or xterm grey 233.
            fills[RGB(20, 20, 20)] = panel
            fills[indexed(233, standard: RGB(18, 18, 18))] = panel
        case .claude:
            // Submitted turn, true colour and indexed grey 237.
            fills[RGB(55, 55, 55)] = prompt
            fills[indexed(237, standard: RGB(58, 58, 58))] = prompt
        case .codex:
            for ground in colors.grounds {
                guard let base = RGB(hex: ground) else { continue }
                let light = 0.299 * Double(base.r) + 0.587 * Double(base.g) + 0.114 * Double(base.b) > 128
                let first = base.tinted(toward: light ? 0 : 255, by: light ? 0.04 : 0.12)
                let second = base.tinted(toward: light ? 0 : 255, by: light ? 0.02 : 0.16)
                fills[first] = approval
                fills[second] = prompt
                let firstIndex = first.nearestIndexed(silo: colors.silo), secondIndex = second.nearestIndexed(silo: colors.silo)
                fills[firstIndex] = approval
                if firstIndex != secondIndex { fills[secondIndex] = prompt }
            }
            for blue in [RGB(99, 168, 248), RGB(164, 205, 251)] {
                fills[blue] = selection
                fills[blue.nearestIndexed(silo: colors.silo)] = selection
            }
        }
        // The shader tolerates a one-byte round trip through Display P3. Exclude any
        // candidate inside that tolerance so a custom theme cannot mask every cell.
        if let ground = RGB(hex: colors.ground) {
            fills = fills.filter { source, _ in
                let d = source.displayP3 - ground.displayP3
                return max(abs(d.x), abs(d.y), abs(d.z)) > 2.0 / 255
            }
        }
        return fills.map { source, target in
            let preferred = target == selection ? selectionInk : ink
            let text: RGB
            if preferred.contrast(with: target) >= 4.5 { text = preferred } else {
                let dark = RGB(0, 0, 0), light = RGB(255, 255, 255)
                text = dark.contrast(with: target) >= light.contrast(with: target) ? dark : light
            }
            var key = source.displayP3
            key.w = colors.agent == .grok ? 1 : 0
            return Role(source: key, target: target.displayP3, ink: text.displayP3)
        }
    }

    private struct RGB: Hashable {
        let r: Int
        let g: Int
        let b: Int

        init(_ r: Int, _ g: Int, _ b: Int) {
            self.r = r
            self.g = g
            self.b = b
        }

        init?(hex: String) {
            guard let c = ContrastChecker.rgbComponents(from: hex) else { return nil }
            self.init(Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
        }

        func tinted(toward ink: Int, by factor: Double) -> RGB {
            // Codex casts its f32 blend to u8, discarding the fractional part.
            func blend(_ value: Int) -> Int { Int(Float(ink) * Float(factor) + Float(value) * (1 - Float(factor))) }
            return RGB(blend(r), blend(g), blend(b))
        }

        var displayP3: SIMD4<Float> {
            let color = NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1).usingColorSpace(.displayP3)!
            return SIMD4(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), 1)
        }

        private var hex: String { String(format: "#%02X%02X%02X", r, g, b) }

        func contrast(with other: RGB) -> Double {
            ContrastChecker.contrastRatio(foregroundHex: hex, backgroundHex: other.hex) ?? 0
        }

        private var lab: SIMD3<Double> {
            func linear(_ byte: Int) -> Double {
                let c = Double(byte) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            func f(_ x: Double) -> Double { x > 0.008856 ? cbrt(x) : 7.787 * x + 16.0 / 116 }
            let (r, g, b) = (linear(r), linear(g), linear(b))
            let x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
            let y = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
            let z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
            return SIMD3(116 * y - 16, 500 * (x - y), 200 * (y - z))
        }

        /// Codex 0.175 quantizes to xterm's fixed entries 16...255 by CIE76 distance.
        private static let indexed: [(RGB, SIMD3<Double>)] = {
            let levels = [0, 95, 135, 175, 215, 255]
            var values = levels.flatMap { r in levels.flatMap { g in levels.map { RGB(r, g, $0) } } }
            values += (0..<24).map {
                let value = 8 + 10 * $0
                return RGB(value, value, value)
            }
            return values.map { ($0, $0.lab) }
        }()

        func nearestIndexed(silo: Bool) -> RGB {
            let target = lab
            func distance(_ x: SIMD3<Double>) -> Double {
                let d = x - target
                return d.x * d.x + d.y * d.y + d.z * d.z
            }
            let index = Self.indexed.indices.min { distance(Self.indexed[$0].1) < distance(Self.indexed[$1].1) }!
            if silo, let color = RGB(hex: SiloPalette.terminal256Palette[index + 16]) { return color }
            return Self.indexed[index].0
        }
    }
}
