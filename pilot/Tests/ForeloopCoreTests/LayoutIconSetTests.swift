import Foundation
import CoreGraphics
import ImageIO
import ForeloopCore
import Testing

/// Every authored variant is bundled under the same Capsa names.
@Test func layoutIconSetsCoverEveryCapsaGlyph() throws {
    let testFile = URL(fileURLWithPath: #filePath)
    let pilotRoot = testFile
        .deletingLastPathComponent() // ForeloopCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // pilot
    let glyphsRoot = pilotRoot.appendingPathComponent("Sources/ForeloopPilot/Resources/Glyphs", isDirectory: true)
    let capsaSolid = glyphsRoot.appendingPathComponent("solid", isDirectory: true)
    let capsaLine = glyphsRoot.appendingPathComponent("line", isDirectory: true)

    let solidNames = Set(try FileManager.default.contentsOfDirectory(atPath: capsaSolid.path).filter { $0.hasSuffix(".png") })
    let lineNames = Set(try FileManager.default.contentsOfDirectory(atPath: capsaLine.path).filter { $0.hasSuffix(".png") })
    #expect(solidNames.count == 56)
    #expect(solidNames.isSuperset(of: ["agents.png", "channels.png", "agent-activity.png", "local-call.png"]))
    #expect(solidNames == lineNames)

    let manifestURL = pilotRoot.appendingPathComponent("scripts/icon/layout-glyphs/manifest.json")
    let raw = try Data(contentsOf: manifestURL)
    let json = try #require(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
    let listed = try #require(json["icons"] as? [String])
    #expect(Set(listed.map { "\($0).png" }) == solidNames)
    #expect(Set(try #require(json["variants"] as? [String])) == ["solid", "line", "duotone", "framed"])

    let pngMagic = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    for layout in ["severance", "silo", "roadster"] {
        let styles = layout == "roadster" ? ["solid", "line"] : ["solid", "line", "duotone", "framed"]
        for style in styles {
            let dir = glyphsRoot.appendingPathComponent("\(layout)/\(style)", isDirectory: true)
            let actual = Set(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".png") })
            #expect(actual == solidNames, "\(layout)/\(style) missing: \(solidNames.subtracting(actual).sorted())")
            for name in solidNames {
                let data = try Data(contentsOf: dir.appendingPathComponent(name))
                #expect(data.count > 100 && data.prefix(8) == pngMagic, "\(layout)/\(style)/\(name) is not a valid PNG")
            }
        }
    }
}

/// Compare the alpha masks the app tints. Distinct PNG metadata alone cannot distinguish two glyphs.
@Test func navigationGlyphsKeepTheirSilhouetteInsideEveryTreatment() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/ForeloopPilot/Resources/Glyphs")
    var masks = Set<[UInt8]>()
    for pack in ["", "workstation", "roadster", "severance", "silo"] {
        let styles = ["severance", "silo"].contains(pack) ? ["solid", "line", "duotone", "framed"] : ["solid", "line"]
        for style in styles {
            for name in ["agents", "channels", "agent-activity", "local-call"] {
                let file = root.appendingPathComponent(pack).appendingPathComponent("\(style)/\(name).png")
                let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
                let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
                let side = image.width
                try #require(side == image.height && side >= 80)
                let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                    bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
                let rect = CGRect(x: 0, y: 0, width: side, height: side)
                context.clear(rect)
                context.draw(image, in: rect)
                let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
                let alpha = (0..<(side * side)).map { bytes[$0 * 4 + 3] }
                #expect(alpha.contains(255), "\(file.lastPathComponent) lost its ink in \(pack)/\(style)")
                let distinct = masks.insert(alpha).inserted
                #expect(distinct, "Duplicate \(name) in \(pack)/\(style)")
                // The outer tips of Silo's brackets antialias into the last pixel.
                let edgeLimit: UInt8 = pack == "silo" && style == "framed" ? 128 : 0
                let inside = (0..<side).allSatisfy { index in
                    [alpha[index], alpha[alpha.count - 1 - index], alpha[index * side], alpha[(index + 1) * side - 1]]
                        .allSatisfy { $0 <= edgeLimit }
                }
                #expect(inside, "Clipped \(name) in \(pack)/\(style)")
            }
        }
    }
}

@Test func iconDefaultsFollowLayoutAndSavedChoicesRoundTrip() throws {
    var look = WorkspaceLook()
    #expect(look.icons.resolved(for: .severance) == .duotone)
    #expect(look.icons.resolved(for: .silo) == .duotone)
    #expect(look.icons.resolved(for: .workstation) == .solid)
    #expect(look.icons.resolved(for: .roadster) == .solid)
    for layout in WorkspaceLayout.allCases { #expect(layout.hasCustomIcons) }
    #expect(!WorkspaceLayout.workstation.usesDuotoneIcons)
    #expect(!WorkspaceLayout.roadster.usesDuotoneIcons)

    for choice in [WorkspaceLook.IconStyle.solid, .line, .duotone] {
        look.icons = choice
        let restored = try JSONDecoder().decode(WorkspaceLook.self, from: JSONEncoder().encode(look))
        #expect(restored.icons.resolved(for: .silo) == choice)
        #expect(restored.icons.resolved(for: .workstation) == (choice == .duotone ? .solid : choice))
    }
}

@Test func workstationHardwareSymbolsHaveMatchingDistinctSolidAndLineMasters() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let glyphs = root.appendingPathComponent("Sources/ForeloopPilot/Resources/Glyphs")
    let masters = root.appendingPathComponent("scripts/icon/layout-glyphs/workstation")
    let fm = FileManager.default
    let inventory = Set(try fm.contentsOfDirectory(atPath: glyphs.appendingPathComponent("solid").path)
        .filter { $0.hasSuffix(".png") }.map { String($0.dropLast(4)) })
    #expect(inventory.count == 56)
    var solid = [String: Data]()
    for treatment in ["solid", "line"] {
        let bundled = glyphs.appendingPathComponent("workstation/\(treatment)")
        let sources = masters.appendingPathComponent(treatment)
        #expect(Set(try fm.contentsOfDirectory(atPath: bundled.path).filter { $0.hasSuffix(".png") }) == Set(inventory.map { $0 + ".png" }))
        #expect(Set(try fm.contentsOfDirectory(atPath: sources.path).filter { $0.hasSuffix(".svg") }) == Set(inventory.map { $0 + ".svg" }))
        var unique = Set<Data>()
        for name in inventory {
            let raster = try Data(contentsOf: bundled.appendingPathComponent(name + ".png"))
            let master = try String(contentsOf: sources.appendingPathComponent(name + ".svg"), encoding: .utf8)
            #expect(master.contains(#"viewBox="0 0 20 20""#) && master.contains("currentColor"))
            #expect(raster.prefix(8) == Data([137, 80, 78, 71, 13, 10, 26, 10]))
            #expect(unique.insert(raster).inserted)
            if treatment == "solid" { solid[name] = raster }
            else { #expect(solid[name] != raster, "\(name) lost its line treatment") }
        }
    }
}
