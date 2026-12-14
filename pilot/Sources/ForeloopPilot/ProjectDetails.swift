import ForeloopCore
import Foundation

struct ProjectDetails: Sendable {
    let available: Bool
    let branch: String?
    let gitStatus: String?
    let owner: String?
    let workMethod: String?
    let changes: ProjectGitChanges?

    static func load(_ project: RegisteredProject, includeChanges: Bool = false) -> Self {
        guard let root = ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path)) else {
            return Self(available: false, branch: nil, gitStatus: nil, owner: nil, workMethod: nil, changes: nil)
        }
        let branch = TerminalBranch.head(in: root.path, launchedIn: root.path).flatMap(TerminalBranch.read)
        let metadata = localData(".foreloop/project.json", under: root)
        let owner = metadata.flatMap { try? JSONDecoder().decode(Metadata.self, from: $0).ownerAgent }
        let progress = ["docs/NOW.md", "NOW.md"].lazy.compactMap { localData($0, under: root) }.first
        let status = branch.flatMap { _ in ProjectGitChanges.load(project, expandUntracked: false) }
        return Self(available: true, branch: branch,
                    gitStatus: status.map { $0.files.isEmpty ? "Clean" : "Changes" }, owner: owner,
                    workMethod: progress.flatMap(workMethodState), changes: includeChanges ? status : nil)
    }

    private struct Metadata: Decodable { let ownerAgent: String? }

    private static func localData(_ path: String, under root: URL) -> Data? {
        let file = root.appendingPathComponent(path).resolvingSymlinksInPath()
        let limit = 65_536
        guard file.pathComponents.starts(with: root.pathComponents), !SafetyGuards.isExcludedPath(file.path),
              let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0,
              size <= limit || file.lastPathComponent == "NOW.md",
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }

    private static func workMethodState(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        let status = text.components(separatedBy: "\n## Status\n").dropFirst().first?
            .components(separatedBy: "\n## ").first
        let states = ["waiting on you", "built, not pushed", "pushed, not live", "asked, not built", "done (live, checked)"]
        let rows = status?.split(separator: "\n").filter { $0.hasPrefix("|") } ?? []
        let values = rows.compactMap { row -> String? in
            let columns = row.split(separator: "|")
            guard columns.count > 1 else { return nil }
            let value = columns[1].trimmingCharacters(in: .whitespaces).lowercased()
            return value.hasPrefix("built locally") ? "built, not pushed" : value
        }
        return states.first { state in values.contains { $0.hasPrefix(state) } } ?? "NOW.md available"
    }

}
