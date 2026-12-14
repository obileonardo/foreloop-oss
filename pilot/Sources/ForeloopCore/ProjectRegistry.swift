import Foundation

public struct RegisteredProject: Codable, Equatable, Identifiable, Sendable {
    public let path: String
    public var pinned = false
    public var lastOpened: Date?
    public var contextFiles: [String]?

    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

public struct ProjectRegistry: Codable, Equatable, Sendable {
    public private(set) var entries: [RegisteredProject] = []

    public init() {}

    public var mostRecent: RegisteredProject? {
        entries.filter { $0.lastOpened != nil }.max { ($0.lastOpened ?? .distantPast) < ($1.lastOpened ?? .distantPast) }
    }

    public func entry(at path: String) -> RegisteredProject? { entries.first { $0.path == path } }

    /// Terminal-reported directories cannot redirect an unattended write to a different project.
    /// Foreloop registers the home folder at startup even when no project has been opened.
    public func summaryProject(launch: URL, current: URL) -> URL? {
        func deepestProject(_ directory: URL) -> URL? {
            entries.compactMap { entry -> URL? in
                guard entry.path != "/", entry.path != NSHomeDirectory() else { return nil }
                let root = URL(fileURLWithPath: entry.path, isDirectory: true)
                return directory.pathComponents.starts(with: root.pathComponents) ? root : nil
            }.max { $0.pathComponents.count < $1.pathComponents.count }
        }
        guard let project = deepestProject(launch), deepestProject(current) == project else { return nil }
        return project
    }

    @discardableResult
    public mutating func register(_ folder: URL) -> RegisteredProject? {
        guard let folder = Self.existingFolder(folder) else { return nil }
        if let known = entry(at: folder.path) { return known }
        let project = RegisteredProject(path: folder.path)
        entries.append(project)
        return project
    }

    @discardableResult
    public mutating func open(_ folder: URL, at date: Date = .now) -> RegisteredProject? {
        guard let project = register(folder), let index = entries.firstIndex(of: project) else { return nil }
        entries[index].lastOpened = date
        return entries[index]
    }

    public mutating func togglePin(_ id: String) {
        if let index = entries.firstIndex(where: { $0.id == id }) { entries[index].pinned.toggle() }
    }

    public mutating func setContextFiles(_ paths: [String], for id: String) {
        if let index = entries.firstIndex(where: { $0.id == id }) { entries[index].contextFiles = paths }
    }

    public static func existingFolder(_ candidate: URL) -> URL? {
        guard candidate.isFileURL, !SafetyGuards.isExcludedPath(candidate.path) else { return nil }
        let folder = candidate.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard !SafetyGuards.isExcludedPath(folder.path),
              FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        return folder
    }

    public static func discover(in parent: URL) throws -> [URL] {
        guard let parent = existingFolder(parent) else { throw CocoaError(.fileReadNoPermission) }
        let children = try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil,
                                                                    options: [.skipsHiddenFiles])
        let allowed = children.compactMap { child -> URL? in
            guard let folder = existingFolder(child), folder.deletingLastPathComponent().path == parent.path else { return nil }
            return folder
        }
        return Array(Set(allowed)).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    public static func read(from url: URL) throws -> Self {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
