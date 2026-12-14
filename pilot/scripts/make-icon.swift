// Builds scripts/AppIcon.icns from the face identity Elvis picked on logo round two (D-059, #101, 7 Dec 2026): the
// white machine with `o_o` on its grid screen. 16 and 32 px are drawn on the pixel grid (face-16.svg, face-32.svg);
// 64 px and up scale face-mac-icon.png, the Blender render placed on the 1024 icon grid (see face-render/).
// The Fold (D-033) and Flight (D-023) icons stay in scripts/icon for reference.
// Usage, from pilot/: swift scripts/make-icon.swift
import AppKit

let folder = URL(fileURLWithPath: "scripts/icon", isDirectory: true)
guard let full = NSImage(contentsOf: folder.appendingPathComponent("face-mac-icon.png")),
      let small16 = NSImage(contentsOf: folder.appendingPathComponent("face-16.svg")),
      let small32 = NSImage(contentsOf: folder.appendingPathComponent("face-32.svg")) else {
    print("Run from pilot/: the icon sources are in scripts/icon.")
    exit(2)
}

func png(_ image: NSImage, pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    NSColor.clear.set()
    NSRect(x: 0, y: 0, width: pixels, height: pixels).fill()
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let source = pixels == 16 ? small16 : pixels == 32 ? small32 : full
        try png(source, pixels: pixels).write(to: iconset.appendingPathComponent(name))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "scripts/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
