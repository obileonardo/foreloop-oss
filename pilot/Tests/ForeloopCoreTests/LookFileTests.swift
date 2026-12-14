import ForeloopCore
import Foundation
import Testing

@Test func importsTerminalColorsFromEachSupportedLookFormat() throws {
    let current = WorkspaceLook(.paperStudio)
    let examples: [(LookFile.Format, String)] = [
        (.ghostty, "background = #141517\nforeground = #FAFAFA\npalette = 4=#2244CC\n"),
        (.alacritty, "[colors.primary]\nbackground = \"#141517\"\nforeground = \"#FAFAFA\"\n[colors.normal]\nblue = \"#2244CC\"\n"),
        (.alacritty, "colors:\n  primary:\n    background: '#141517'\n    foreground: '#FAFAFA'\n  normal:\n    blue: '0x2244CC'\n"),
        (.vscode, "{\n // comment\n \"colors\": { \"terminal.background\": \"#141517\", \"terminal.foreground\": \"#FAFAFA\", \"terminal.ansiBlue\": \"#2244CC\", },\n }"),
        (.base16, "palette:\n  base00: \"141517\"\n  base05: \"FAFAFA\"\n  base0D: \"2244CC\"\n")
    ]
    for (format, sample) in examples {
        let preview = try LookFile.decode(Data(sample.utf8), format: format, current: current)
        #expect(preview.look.foreground == "#FAFAFA")
        #expect(preview.look.background == "#141517")
        #expect(preview.look.ansiPalette?[4] == "#2244CC")
    }
    let plist: [String: [String: Double]] = [
        "Foreground Color": ["Red Component": 1, "Green Component": 1, "Blue Component": 1],
        "Background Color": ["Red Component": 0, "Green Component": 0, "Blue Component": 0],
        "Ansi 4 Color": ["Red Component": 0, "Green Component": 0, "Blue Component": 1]
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    let iterm = try LookFile.decode(data, format: .iterm, current: current)
    #expect(iterm.look.foreground == "#FFFFFF" && iterm.look.background == "#000000")
    #expect(iterm.look.ansiPalette?[4] == "#0000FF")
    #expect(throws: CocoaError.self) { try LookFile.decode(Data("model = unknown".utf8), format: .ghostty, current: current) }
}

@Test func exportedForeloopLooksOmitLocalImagePathsAndKeepTheActiveLayoutDuringImport() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-look-file-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var look = WorkspaceLook(.midnightGlass)
    look.layout = .silo
    look.backgroundImagePath = "/tmp/foreloop-fixture-image.png"
    let url = folder.appendingPathComponent("Foreloop Look.json")
    try LookFile.export(look, to: url)
    let persisted = try WorkspaceLook.read(from: url)
    #expect(persisted.backgroundImagePath == nil)
    #expect(persisted.layout == .silo)
    var current = WorkspaceLook(.paperStudio)
    current.layout = .roadster
    let imported = try LookFile.read(url, format: .foreloop, current: current)
    #expect(imported.look.layout == .roadster)
    #expect(imported.look.background == look.background)
}

@Test func resetsTypeIndependentlyOrRestoresTheActiveLook() throws {
    for preset in LookPreset.allCases {
        for layout in WorkspaceLayout.allCases {
            var baseline = WorkspaceLook(preset)
            baseline.layout = layout
            var appearance = baseline
            appearance.spaceAccents = ["shell": "#2A44C0"]
            appearance.backgroundImagePath = "/tmp/sample.png"
            appearance.cursor = .bar
            appearance.icons = .line
            appearance.padding = 6
            appearance.ansiPalette = Array(repeating: "#050507", count: 16)
            var edited = appearance
            edited.font = "Monaco"
            edited.fontStyle = "Regular"
            edited.fontSize = 17
            edited.lineSpacing = 4
            edited.letterSpacing = 1
            edited.ligatures = false
            edited.interfaceFont = "Georgia"
            #expect(edited.resetting(.typography) == appearance)
            #expect(edited.resetting(.appearance) == baseline)
            #expect(baseline.resetting(.typography) == baseline)
            #expect(baseline.resetting(.appearance) == baseline)
            #expect(baseline.font == "JetBrains Mono" && baseline.fontSize == 13)
        }
    }
}
