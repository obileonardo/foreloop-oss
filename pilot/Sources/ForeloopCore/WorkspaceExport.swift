import Foundation

public struct WorkspaceExport: Sendable {
    public let projects: ProjectRegistry
    public let settings: TerminalSettings
    public let look: WorkspaceLook

    public init(projects: ProjectRegistry, settings: TerminalSettings, look: WorkspaceLook) {
        self.projects = projects
        self.settings = settings
        self.look = look
    }

    public func write(in parent: URL, includeMemory: Bool, date: Date = .now) throws -> URL {
        let day = String(date.ISO8601Format().prefix(10))
        let name = "Foreloop Export " + day + " " + UUID().uuidString.prefix(6)
        return try ProjectFileAccess.publishFolder(named: name, in: parent) { folder in
            try projects.write(to: folder.appendingPathComponent("Projects.json"))
            try sanitizedSettings.write(to: folder.appendingPathComponent("Terminal.json"))
            try LookFile.export(look, to: folder.appendingPathComponent("Look.json"))
            if includeMemory { try writeMemory(to: folder) }
        }
    }

    private var sanitizedSettings: TerminalSettings {
        var copy = settings
        // An automatic write or plan turn was authorized on this Mac only.
        if copy.sessionSummaryMode != .off { copy.sessionSummaryMode = nil }
        copy.darkLook?.backgroundImagePath = nil
        copy.lightLook?.backgroundImagePath = nil
        copy.globalRulesOverride = copy.globalRulesOverride.map { SafetyGuards.redactSecrets(in: $0) }
        copy.profiles = copy.profiles.map { profile in
            var profile = profile
            profile.environment = profile.environment.filter { key, value in
                let assignment = "\(key)=\(value)"
                return SafetyGuards.redactSecrets(in: assignment) == assignment
            }
            profile.startupCommand = SafetyGuards.redactSecrets(in: profile.startupCommand)
            return profile
        }
        return copy
    }

    private func writeMemory(to folder: URL) throws {
        let memory = folder.appendingPathComponent("Memory", isDirectory: true)
        var mapping: [String: String] = [:]
        for (index, project) in projects.entries.enumerated() {
            guard let local = ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path)) else { continue }
            let notes = try ProjectMemory.notes(in: local)
            guard !notes.isEmpty else { continue }
            let key = "Project \(index + 1)"
            let destination = memory.appendingPathComponent(key, isDirectory: true)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            mapping[key] = project.path
            for note in notes {
                try Data(note.markdown.utf8).write(to: destination.appendingPathComponent(note.filename),
                                                  options: .withoutOverwriting)
            }
        }
        if !mapping.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(mapping).write(to: memory.appendingPathComponent("Project Paths.json"))
        }
    }
}
