// From pilot/ run swift scripts/icon/render-specimens.swift to review the actual bundled templates.
import AppKit

struct Specimen {
    let pack: String
    let title: String
    let ground: NSColor
    let ink: NSColor
    let secondary: NSColor
    var pixel: Bool { pack == "severance" }
    var variants: [String] { pixel || pack == "silo" ? ["duotone", "solid", "line", "framed"] : ["solid", "line"] }

    init(_ pack: String, _ title: String, _ ground: Int, _ ink: Int, _ secondary: Int) {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        self.pack = pack
        self.title = title
        self.ground = color(ground)
        self.ink = color(ink)
        self.secondary = color(secondary)
    }

    func draw(_ names: [String], output: URL) throws {
        let root = URL(fileURLWithPath: "Sources/ForeloopPilot/Resources/Glyphs", isDirectory: true)
        let folder = pack == "capsa" ? root : root.appendingPathComponent(pack)
        let navigation = ["agents", "channels", "agent-activity", "local-call"]
        let columns = 2
        let rows = (names.count + columns - 1) / columns
        let w = 1056
        let h = 308 + rows * 38
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2*w, pixelsHigh: 2*h, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
        let canvas = NSGraphicsContext.current!.cgContext
        canvas.scaleBy(x: 2, y: 2)
        func bounds(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> CGRect {
            CGRect(x: x, y: h-y-height, width: width, height: height)
        }
        func fill(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ color: NSColor) {
            color.setFill()
            bounds(x, y, width, height).fill()
        }
        func label(_ string: String, _ x: Int, _ y: Int, _ size: CGFloat, _ color: NSColor, centered: Bool = false) {
            let font = size > 18 ? NSFont.systemFont(ofSize: size, weight: .semibold)
                                 : NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
            let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
            text.draw(at: NSPoint(x: CGFloat(x) - (centered ? text.size().width * 0.5 : 0),
                                  y: CGFloat(h - y) - text.size().height * 0.5))
        }
        func glyph(_ name: String, _ style: String, _ x: Int, _ y: Int, _ size: Int, inverse: Bool = false) throws {
            let file = folder.appendingPathComponent(style + "/" + name + ".png")
            let bitmap = try NSBitmapImageRep(data: Data(contentsOf: file))
            guard let image = bitmap?.cgImage, image.width == image.height else { throw CocoaError(.fileReadCorruptFile) }
            let area = bounds(x - size/2, y - size/2, size, size)
            canvas.saveGState()
            canvas.interpolationQuality = pixel ? .none : .high
            canvas.clip(to: area, mask: image)
            (inverse ? ground : ink).setFill()
            canvas.fill(area)
            canvas.restoreGState()
        }
        let rule = secondary.withAlphaComponent(0.3)
        fill(0, 0, w, h, ground)
        label("FORELOOP   /   ICONS", 40, 38, 13, secondary)
        label(title, 40, 80, 31, ink)
        label("\(names.count) GLYPHS   /   \(variants.count) TREATMENTS", 778, 38, 13, secondary)
        label("DEFAULT   /   14   16   20   INVERSE", 706, 83, 13, secondary)
        fill(40, 114, w - 80, 1, secondary)
        for (i, name) in navigation.enumerated() {
            let x = 40 + i*248
            label(name, x, 144, 14, secondary)
            try glyph(name, variants[0], x+26, 192, 48)
            for (k, size) in [14, 16, 20].enumerated() {
                try glyph(name, variants[0], x+83+k*34, 192, size)
            }
            fill(x+180, 174, 36, 36, ink)
            try glyph(name, variants[0], x+198, 192, 18, inverse: true)
        }
        fill(40, 234, w - 80, 1, secondary)
        for column in 0..<columns {
            let x = 40 + column * 504
            label("TEMPLATE", x, 258, 12, secondary)
            for (index, variant) in variants.enumerated() {
                let cx = x + 175 + (2*index+1)*294/(2*variants.count)
                label(variant.uppercased(), cx, 258, 12, secondary, centered: true)
            }
            for row in 0..<rows {
                let offset = column * rows + row
                guard offset < names.count else { break }
                let y = 296 + 38*row
                fill(x, y - 19, 472, 1, rule)
                label(names[offset], x, y, 14, ink)
                for (index, variant) in variants.enumerated() {
                    let cx = x + 175 + (2*index+1)*294/(2*variants.count)
                    try glyph(names[offset], variant, cx, y, variant == "framed" ? 28 : 22)
                }
            }
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output.appendingPathComponent(pack + ".png"))
        print("\(title)   \(names.count) × \(variants.count)")
    }
}

let path = URL(fileURLWithPath: "scripts/icon/layout-glyphs/manifest.json")
let directory = URL(fileURLWithPath: "../docs/design-system/icons", isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
struct Inventory: Decodable { let icons: [String] }
let inventory = try JSONDecoder().decode(Inventory.self, from: Data(contentsOf: path))
for item in [
    Specimen("workstation", "Workstation", 0x0D0F18, 0x6FA6CE, 0xF2F5FA),
    Specimen("severance", "Severance", 0x001935, 0xABEFF2, 0x7CC3D4),
    Specimen("silo", "One Silo", 0x041410, 0xA7F4DF, 0x87A98A),
    Specimen("roadster", "Roadster", 0x050505, 0xF1F1F1, 0xB1B1B1),
    Specimen("capsa", "Capsa fallback", 0xFFFFFF, 0x14161A, 0x555B68)
] {
    try item.draw(inventory.icons.sorted(), output: directory)
}
