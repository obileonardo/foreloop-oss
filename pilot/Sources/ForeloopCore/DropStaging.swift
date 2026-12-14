import Foundation

/// What a file dropped on the terminal pastes as. A file in the system's per-user temporary folders (a screenshot
/// or screen recording thumbnail, an attachment dragged out of an app) can be gone, or unreadable to the shell,
/// by the time an agent opens it, so it is copied into Foreloop's staging folder first and pastes as the copy's
/// path. Any other file pastes as its own path.
public enum DropStaging {
    /// Whether `path` lies in the system's per-user temporary folders and outside `stagingDirectory`.
    public static func needsStaging(_ path: String, stagingDirectory: String) -> Bool {
        let file = canonical(path)
        guard file.hasPrefix("/var/folders/") else { return false }
        let staging = canonical(stagingDirectory)
        return file != staging && !file.hasPrefix(staging + "/")
    }

    /// A new, empty folder for one drop, inside `stagingDirectory`.
    public static func makeDropFolder(in stagingDirectory: URL) throws -> URL {
        let folder = stagingDirectory.appendingPathComponent("drop-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Copies `files` into a new drop folder under their own names, numbered when two share one, and dates each
    /// copy now so the staging folder's sweep of old files keeps it for its full day. Returns the copies in order;
    /// on any failure nothing is left behind.
    public static func stage(_ files: [URL], in stagingDirectory: URL) throws -> [URL] {
        let manager = FileManager.default
        let folder = try makeDropFolder(in: stagingDirectory)
        do {
            var copies: [URL] = []
            for file in files {
                let destination = uniqueURL(for: file.lastPathComponent, in: folder) { manager.fileExists(atPath: $0.path) }
                try manager.copyItem(at: file, to: destination)
                try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
                copies.append(destination)
            }
            return copies
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }

    /// Writes `data`, such as a pasted picture that has no file of its own, as `name` in a new drop folder, so it can
    /// paste as a path (#86). On failure nothing is left behind.
    public static func stage(_ data: Data, named name: String, in stagingDirectory: URL) throws -> URL {
        let folder = try makeDropFolder(in: stagingDirectory)
        let file = folder.appendingPathComponent(name)
        do {
            try data.write(to: file, options: .withoutOverwriting)
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// The text a drop of `files` pastes: each path shell-escaped, the form a path takes when typed at a prompt,
    /// joined by spaces. The same text the terminal engine pastes for a file it drops itself.
    public static func pasteText(for files: [URL]) -> String {
        files.map { shellEscaped($0.path) }.joined(separator: " ")
    }

    /// Backslash-escapes every character a POSIX shell would otherwise interpret in a word, scalar by scalar, as the
    /// terminal engine does.
    public static func shellEscaped(_ path: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in path.unicodeScalars {
            if escapedCharacters.contains(scalar) { result.append("\\") }
            result.append(scalar)
        }
        return String(result)
    }

    static func uniqueURL(for name: String, in folder: URL, exists: (URL) -> Bool) -> URL {
        let first = folder.appendingPathComponent(name)
        guard exists(first) else { return first }
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var number = 2
        while true {
            let numbered = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
            let candidate = folder.appendingPathComponent(numbered)
            if !exists(candidate) { return candidate }
            number += 1
        }
    }

    private static let escapedCharacters: Set<Unicode.Scalar> = [
        "\\", " ", "(", ")", "[", "]", "{", "}", "<", ">", "\"", "'", "`",
        "!", "#", "$", "&", ";", "|", "*", "?", "\t",
    ]

    /// `/private/var/folders/...` and `/var/folders/...` name the same place; compare without the prefix.
    private static func canonical(_ path: String) -> String {
        let standard = URL(fileURLWithPath: path).standardized.path
        return standard.hasPrefix("/private/var/") ? String(standard.dropFirst("/private".count)) : standard
    }
}
