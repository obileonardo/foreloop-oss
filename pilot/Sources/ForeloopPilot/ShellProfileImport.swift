import AppKit
import Darwin
import ForeloopCore

struct ImportedShellProfile: Identifiable, Sendable {
    let profile: ShellProfile
    let font: FontChoice?

    struct FontChoice: Equatable, Sendable {
        let family: String
        let size: Double
    }

    var id: UUID { profile.id }

    static func read(_ url: URL) throws -> [Self] {
        let target = url.resolvingSymlinksInPath()
        guard url.isFileURL, !SafetyGuards.isExcludedPath(url.path), !SafetyGuards.isExcludedPath(target.path),
              ["terminal", "json", "plist"].contains(target.pathExtension.lowercased()) else {
            throw CocoaError(.fileReadNoPermission)
        }
        let descriptor = open(target.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        let size = 2_097_152
        guard fstat(descriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              (1...size).contains(Int(info.st_size)), let data = try file.read(upToCount: size + 1),
              data.count <= size else { throw CocoaError(.fileReadTooLarge) }

        let root: Any?
        if target.pathExtension.lowercased() == "json" { root = try JSONSerialization.jsonObject(with: data) }
        else { root = try PropertyListSerialization.propertyList(from: data, format: nil) }
        guard let dictionary = root as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        let profiles: [Self]
        if target.pathExtension.lowercased() == "terminal" {
            guard dictionary["type"] as? String == "Window Settings" else { throw CocoaError(.fileReadCorruptFile) }
            let fallback = target.deletingPathExtension().lastPathComponent
            profiles = [terminal(dictionary, fallback: fallback)].compactMap { $0 }
        } else if let entries = dictionary["Profiles"] as? [[String: Any]] {
            profiles = entries.prefix(100).compactMap(iTerm)
        } else if let entries = dictionary["New Bookmarks"] as? [[String: Any]] {
            profiles = entries.prefix(100).compactMap(iTerm)
        } else {
            profiles = [iTerm(dictionary)].compactMap { $0 }
        }
        guard !profiles.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return profiles
    }

    private static func terminal(_ settings: [String: Any], fallback: String) -> Self? {
        guard let profile = shellProfile(named: settings["name"] as? String ?? fallback) else { return nil }
        let font = (settings["Font"] as? Data).flatMap { archive -> FontChoice? in
            guard archive.count <= 16_384, let font = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSFont.self, from: archive),
                  let family = font.familyName else { return nil }
            return choice(family: family, size: font.pointSize)
        }
        return Self(profile: profile, font: font)
    }

    private static func iTerm(_ settings: [String: Any]) -> Self? {
        guard settings["Guid"] is String, let name = settings["Name"] as? String,
              var profile = shellProfile(named: name) else { return nil }
        if settings["Custom Directory"] as? String == "Yes",
           let value = settings["Working Directory"] as? String, value.hasPrefix("/"),
           let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: value, isDirectory: true)) {
            profile.workingDirectory = folder.path
        }
        var font: FontChoice?
        if let value = settings["Normal Font"] as? String, let space = value.lastIndex(of: " "),
           let size = Double(value[value.index(after: space)...]),
           let imported = NSFont(name: String(value[..<space]), size: 13), let family = imported.familyName {
            font = choice(family: family, size: size)
        }
        return Self(profile: profile, font: font)
    }

    private static func shellProfile(named text: String) -> ShellProfile? {
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, name.utf8.count <= 128, SafetyGuards.redactSecrets(in: name) == name,
              !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        var profile = ShellProfile()
        profile.name = name
        return profile
    }

    private static func choice(family: String, size: Double) -> FontChoice? {
        guard size.isFinite, size > 0, !family.isEmpty,
              !family.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return FontChoice(family: family, size: min(22, max(10, size)))
    }
}
