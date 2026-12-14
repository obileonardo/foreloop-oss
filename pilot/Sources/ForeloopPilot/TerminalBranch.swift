import ForeloopCore
import Foundation

enum TerminalBranch {
    static func head(in directory: String, launchedIn launchDirectory: String) -> URL? {
        guard let root = localURL(launchDirectory) else { return nil }
        let candidate = URL(fileURLWithPath: directory).standardizedFileURL.pathComponents
        let launchComponents = URL(fileURLWithPath: launchDirectory).standardizedFileURL.pathComponents
        guard candidate.starts(with: launchComponents) || candidate.starts(with: root.pathComponents),
              let working = localURL(directory),
              working.pathComponents.starts(with: root.pathComponents) else { return nil }

        var folder = working
        let files = FileManager.default
        while true {
            let git = folder.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if files.fileExists(atPath: git.path, isDirectory: &isDirectory) {
                guard let localGit = localURL(git.path) else { return nil }
                if isDirectory.boolValue { return localGit.appendingPathComponent("HEAD") }

                let prefix = "gitdir: "
                guard let pointer = smallText(at: localGit), pointer.hasPrefix(prefix) else { return nil }
                let target = String(pointer.dropFirst(prefix.count))
                guard !target.isEmpty else { return nil }
                let gitDirectory = target.hasPrefix("/") ? URL(fileURLWithPath: target) : folder.appendingPathComponent(target)
                return localURL(gitDirectory.path)?.appendingPathComponent("HEAD")
            }
            let parent = folder.deletingLastPathComponent()
            guard parent.path != folder.path else { return nil }
            folder = parent
        }
    }

    static func read(_ head: URL) -> String? {
        guard let value = smallText(at: head) else { return nil }
        let branchPrefix = "ref: refs/heads/"
        if value.hasPrefix(branchPrefix) {
            let branch = value.dropFirst(branchPrefix.count)
            guard !branch.isEmpty,
                  !branch.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
            return String(branch)
        }
        // Both SHA-1 and SHA-256 repositories can have a detached HEAD.
        guard (value.count == 40 || value.count == 64), value.allSatisfy(\.isHexDigit) else { return nil }
        return "Detached · \(value.prefix(7))"
    }

    private static func localURL(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !SafetyGuards.isExcludedPath(path) else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        return SafetyGuards.isExcludedPath(url.path) ? nil : url
    }

    private static func smallText(at url: URL) -> String? {
        guard let local = localURL(url.path),
              let values = try? local.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, (1...4096).contains(size),
              let handle = try? FileHandle(forReadingFrom: local) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096) else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
