import Foundation
import Testing

/// Reads the view code and fails on a number or a control that did not come from the design system. Drawings
/// (portraits, dials, gauges, logos) have their own geometry and are listed by name; everything else is a surface.
struct StrayValueTests {
    /// Files that draw a picture rather than lay out a surface.
    private static let drawings = [
        "PortraitArt", "PortraitHead", "PortraitArtwork", "AgentPortrait", "AgentFacePresenter", "SiloSculpture", "ThemeLogos",
        "WorkspaceArt", "SeveranceRolodex", "SeveranceProgramPage", "PilotRulers", "PilotTapes", "PilotSpaceWheel", "PilotPlate",
        "WorkstationDrawing", "WorkstationGauge", "SpaceMark", "SpaceAttentionMark", "TrafficLights", "RoadsterIconSpecimen",
    ]
    /// The components themselves, and probes.
    private static let components = ["ControlFaces", "WorkspaceComponents", "ComponentSheet", "Probe", "ForeloopPilotApp"]

    private struct Rule { let name: String, pattern: String, budget: Int }

    private static let number = #"(?<![\w.#])(?!0(?![\w.])|1(?![\w.]))\d+(?:\.\d+)?(?![\w.])"#

    /// `budget` only ever goes down. At nought the rule is closed.
    private static let rules = [
        Rule(name: "padding", pattern: #"\.padding\([^)]*?"# + number, budget: 23),
        Rule(name: "stack spacing", pattern: #"\b(?:spacing|minLength|horizontalSpacing|verticalSpacing): "# + number, budget: 0),
        Rule(name: "line width", pattern: #"\blineWidth: [^,)]*?"# + number, budget: 1),
        Rule(name: "opacity", pattern: #"\.opacity\([^)]*?"# + number, budget: 26),
        Rule(name: "letter spacing", pattern: #"\.tracking\([^)]*?"# + number, budget: 1),
        Rule(name: "type size", pattern: #"(?:uiFont|monoFont|\.system|SiloType\.\w+|PilotType\.\w+|SeveranceFace\.font)\((?:size: )?"# + number, budget: 6),
        Rule(name: "system control", pattern: #"\bDivider\(\)|\.pickerStyle\(|\.textFieldStyle\((?:\.roundedBorder|\.squareBorder)|\.buttonStyle\(\.(?:bordered|link|borderless)"#, budget: 2),
        Rule(name: "plain button", pattern: #"\.buttonStyle\(\.plain\)"#, budget: 10),
        // What is left is light: a lit needle, the tube's bloom, a key's halo. Anything that stands off a surface is `castShadow`.
        Rule(name: "shadow", pattern: #"\.shadow\("#, budget: 8),
        // Times and curves come from `WorkspaceMotion`.
        Rule(name: "animation curve", pattern: #"\.(?:easeIn|easeOut|easeInOut|linear|timingCurve|spring|interactiveSpring|snappy|smooth|bouncy)\((?!\))"#, budget: 0),
        // What is left marks something chosen, or is part of a drawing. A line between two things is `WorkspaceRule`.
        Rule(name: "divider", pattern: #"Rectangle\(\)\.fill\([^\n]*\)\.frame\((?:width|height): (?:1|LineWeight\.\w+)\)"#, budget: 7),
        // The search line of the palette is the one field that draws its own frame: the palette itself.
        Rule(name: "macOS field", pattern: #"\b(?:TextField|TextEditor|SecureField|ProgressView|DatePicker|Stepper|GroupBox|Form|List)(?:\(| \{)"#, budget: 1),
        Rule(name: "macOS picker", pattern: #"(?<![.\w])Picker\("#, budget: 0),
    ]

    @Test func `views take their numbers and controls from the design system`() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ForeloopPilot")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { file in
                let name = file.deletingPathExtension().lastPathComponent
                return file.pathExtension == "swift" && !(Self.drawings + Self.components).contains { name.contains($0) }
            }
        #expect(files.count > 80)
        let sources = try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8).components(separatedBy: "\n")) }
        for rule in Self.rules {
            let expression = try NSRegularExpression(pattern: rule.pattern)
            var found: [String] = []
            for (name, lines) in sources {
                for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    let hits = expression.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
                    if hits > 0 { found += Array(repeating: "\(name):\(index + 1)", count: hits) }
                }
            }
            #expect(found.count <= rule.budget, "\(found.count) stray \(rule.name): \(found.suffix(40).joined(separator: " "))")
        }
    }
}
