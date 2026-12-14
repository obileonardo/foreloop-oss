import Foundation

public enum LookFile {
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        case foreloop = "Foreloop"
        case ghostty = "Ghostty"
        case iterm = "iTerm2"
        case alacritty = "Alacritty"
        case vscode = "VS Code"
        case base16 = "Base16"

        public var id: Self { self }
    }

    public struct Preview: Sendable {
        public let format: Format
        public let look: WorkspaceLook
    }

    private struct Colors {
        var foreground: String?
        var background: String?
        var cursor: String?
        var selectionForeground: String?
        var selectionBackground: String?
        var ansi: [Int: String] = [:]
        var font: String?
        var size: Double?

        var hasValues: Bool {
            foreground != nil || background != nil || cursor != nil || selectionForeground != nil
                || selectionBackground != nil || !ansi.isEmpty
        }
    }

    public static func read(_ url: URL, format: Format, current: WorkspaceLook) throws -> Preview {
        guard url.isFileURL, ProjectHandoff.isAllowed(url) else { throw CocoaError(.fileReadNoPermission) }
        let file = url.resolvingSymlinksInPath()
        guard ProjectHandoff.isAllowed(file),
              let data = try ProjectFileAccess.withRoot(file.deletingLastPathComponent(), { folder in
                  try ProjectFileAccess.read(file.lastPathComponent, in: folder, maxBytes: 1_048_576)
              }) else { throw CocoaError(.fileReadNoPermission) }
        return try decode(data, format: format, current: current)
    }

    public static func decode(_ data: Data, format: Format, current: WorkspaceLook) throws -> Preview {
        guard data.count <= 1_048_576 else { throw CocoaError(.fileReadTooLarge) }
        if format == .foreloop {
            var look = try JSONDecoder().decode(WorkspaceLook.self, from: data)
            look.backgroundImagePath = current.backgroundImagePath
            look.layout = current.layout
            guard look.isValid else { throw CocoaError(.fileReadCorruptFile) }
            return Preview(format: format, look: look)
        }
        let colors: Colors
        if format == .iterm {
            colors = try iterm(data)
        } else if format == .vscode {
            colors = try vscode(data)
        } else {
            guard let text = String(data: data, encoding: .utf8), !text.contains("\0") else {
                throw CocoaError(.fileReadCorruptFile)
            }
            switch format {
            case .ghostty: colors = ghostty(text)
            case .alacritty: colors = alacritty(text)
            case .base16: colors = base16(text)
            default: throw CocoaError(.fileReadCorruptFile)
            }
        }
        guard colors.hasValues else { throw CocoaError(.fileReadCorruptFile) }
        var look = current
        if let next = colors.foreground { look.foreground = next }
        if let next = colors.background { look.background = next }
        if let next = colors.cursor { look.cursorColor = next }
        if let next = colors.selectionForeground { look.selectionForeground = next }
        if let next = colors.selectionBackground { look.selectionBackground = next }
        if let font = colors.font, !font.isEmpty, !font.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            look.font = font
            look.fontStyle = nil
        }
        if let size = colors.size, (10...22).contains(size) { look.fontSize = size }
        if !colors.ansi.isEmpty {
            let defaults = look.preset.isDark ? NeutralThemePreset.defaultDark : NeutralThemePreset.defaultLight
            var palette = look.ansiPalette ?? defaults.ansiPalette
            if palette.count != 16 { palette = defaults.ansiPalette }
            for (index, color) in colors.ansi { palette[index] = color }
            look.ansiPalette = palette
        }
        guard look.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return Preview(format: format, look: look)
    }

    public static func export(_ look: WorkspaceLook, to url: URL) throws {
        var portable = look
        portable.backgroundImagePath = nil
        guard portable.isValid else { throw CocoaError(.fileWriteUnknown) }
        try portable.write(to: url)
    }

    private static func ghostty(_ text: String) -> Colors {
        var colors = Colors()
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (key, value) = assignment(line, separator: "=") else { continue }
            switch key {
            case "foreground": colors.foreground = hex(value)
            case "background": colors.background = hex(value)
            case "cursor-color": colors.cursor = hex(value)
            case "selection-foreground": colors.selectionForeground = hex(value)
            case "selection-background": colors.selectionBackground = hex(value)
            case "font-family": colors.font = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            case "font-size": colors.size = Double(value)
            case "palette":
                guard let (index, color) = assignment(Substring(value), separator: "="),
                      let index = Int(index), (0..<16).contains(index), let color = hex(color) else { continue }
                colors.ansi[index] = color
            default: break
            }
        }
        return colors
    }

    private static func iterm(_ data: Data) throws -> Colors {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let theme = object as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        func read(_ key: String) -> String? {
            guard let channels = theme[key] as? [String: Any] else { return nil }
            let values = ["Red", "Green", "Blue"].compactMap { channels["\($0) Component"] as? Double }
            guard values.count == 3, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
            return "#" + values.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        }
        var result = Colors(foreground: read("Foreground Color"), background: read("Background Color"),
                            cursor: read("Cursor Color"), selectionForeground: read("Selected Text Color"),
                            selectionBackground: read("Selection Color"))
        for index in 0..<16 { result.ansi[index] = read("Ansi \(index) Color") }
        return result
    }

    private static func vscode(_ data: Data) throws -> Colors {
        guard let theme = try ConfigurationJSON.object(data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let fields = (theme["colors"] ?? theme["workbench.colorCustomizations"] ?? theme) as? [String: Any] ?? [:]
        func read(_ key: String) -> String? { (fields[key] as? String).flatMap(hex) }
        var result = Colors(foreground: read("terminal.foreground"), background: read("terminal.background"),
                            cursor: read("terminalCursor.foreground"), selectionForeground: read("terminal.selectionForeground"),
                            selectionBackground: read("terminal.selectionBackground"))
        let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]
        for (index, name) in names.enumerated() {
            result.ansi[index] = read("terminal.ansi" + name)
            result.ansi[index + 8] = read("terminal.ansiBright" + name)
        }
        return result
    }

    private static func alacritty(_ text: String) -> Colors {
        var values: [String: String] = [:]
        var table = ""
        var yamlGroups: [(indent: Int, name: String)] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let content = line.trimmingCharacters(in: .whitespaces)
            if content.hasPrefix("["), content.hasSuffix("]") {
                table = String(content.dropFirst().dropLast())
            } else if let (key, value) = assignment(line, separator: "="), table.hasPrefix("colors.") {
                values[table + "." + key] = hex(value)
            } else if let separator = content.firstIndex(of: ":"), !content.hasPrefix("#") {
                let key = content[..<separator].trimmingCharacters(in: .whitespaces)
                let value = content[content.index(after: separator)...].trimmingCharacters(in: .whitespaces)
                let indent = line.prefix(while: \.isWhitespace).count
                while let group = yamlGroups.last, group.indent >= indent { yamlGroups.removeLast() }
                if value.isEmpty { yamlGroups.append((indent, key)) }
                else if yamlGroups.first?.name == "colors" {
                    values[(yamlGroups.map(\.name) + [key]).joined(separator: ".")] = hex(value)
                }
            }
        }
        var result = Colors(foreground: values["colors.primary.foreground"], background: values["colors.primary.background"],
                            cursor: values["colors.cursor.cursor"], selectionForeground: values["colors.selection.text"],
                            selectionBackground: values["colors.selection.background"])
        let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        for (index, name) in names.enumerated() {
            result.ansi[index] = values["colors.normal." + name]
            result.ansi[index + 8] = values["colors.bright." + name]
        }
        return result
    }

    private static func base16(_ text: String) -> Colors {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (key, value) = assignment(line, separator: ":"), key.hasPrefix("base") else { continue }
            values[key.lowercased()] = hex(value)
        }
        var result = Colors(foreground: values["base05"], background: values["base00"],
                            cursor: values["base05"], selectionForeground: values["base05"],
                            selectionBackground: values["base02"])
        let indices = [0, 8, 11, 10, 13, 14, 12, 5, 3, 8, 11, 10, 13, 14, 12, 7]
        for (index, value) in indices.enumerated() { result.ansi[index] = values[String(format: "base%02x", value)] }
        return result
    }

    private static func assignment(_ line: Substring, separator: Character) -> (String, String)? {
        let fields = line.split(separator: separator, maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 2, !fields[0].hasPrefix("#") else { return nil }
        return (fields[0], fields[1])
    }

    private static func hex(_ value: String) -> String? {
        guard let range = value.range(of: #"^\s*["']?(?:#|0x)?([0-9A-Fa-f]{6})(?:[0-9A-Fa-f]{2})?["']?(?=\s|$)"#,
                                      options: .regularExpression) else { return nil }
        let token = value[range].trimmingCharacters(in: CharacterSet(charactersIn: "\"'").union(.whitespaces))
        let digits = token.hasPrefix("0x") ? String(token.dropFirst(2)) : token
        return WorkspaceLook.normalizedHex(String(digits.prefix(digits.hasPrefix("#") ? 7 : 6)))
    }
}
