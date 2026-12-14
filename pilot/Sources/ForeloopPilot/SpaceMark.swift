import AppKit
import ForeloopCore
import SwiftUI

/// A Space's mark: its maker's logo as a one-colour template, or a Capsa glyph for Shell and custom Spaces.
/// The caller tints it with `foregroundStyle`, so marks always take the Look's ink, never a brand colour.
/// Sources and licences for every mark are in `Resources/Marks/SOURCES.md`.
struct SpaceMark: View {
    let spaceID: String
    var size: CGFloat = 16
    var iconStyle: WorkspaceLook.IconStyle? = nil
    var framed: Bool = false

    var body: some View {
        Group {
            if let image = Self.marks[spaceID] {
                Image(nsImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * Self.scale(spaceID), height: size * Self.scale(spaceID))
            } else {
                CapsaGlyph(icon: spaceID == SpaceBar.permanentID ? .terminal : .bot,
                           style: iconStyle, size: size, framed: framed)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Optical sizing: marks that fill their whole square draw a little smaller, so every mark reads at one weight.
    private static func scale(_ id: String) -> CGFloat {
        switch id {
        case "mistral", "openclaw", "openai", "claude": 0.92
        default: 1
        }
    }

    static let markIDs = ["codex", "antigravity", "claude", "gemini", "mistral", "grok", "openclaw"]

    private static let marks: [String: NSImage] = {
        let files = ["codex": "openai", "antigravity": "antigravity", "claude": "claude", "gemini": "gemini",
                     "mistral": "mistral", "grok": "grok", "openclaw": "openclaw"]
        var images: [String: NSImage] = [:]
        for (id, file) in files {
            guard let url = Bundle.module.url(forResource: file, withExtension: "svg", subdirectory: "Marks"),
                  let image = NSImage(contentsOf: url) else { continue }
            image.isTemplate = true
            images[id] = image
        }
        return images
    }()
}
