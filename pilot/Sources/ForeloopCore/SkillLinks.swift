import Darwin
import Foundation

public enum SkillLinks {
    public enum Target: String, CaseIterable, Identifiable, Sendable {
        case shared = ".agents"
        case claude = ".claude"
        case gemini = ".gemini"

        public var id: Self { self }
        public var title: String {
            switch self {
            case .shared: "Shared Agent Skills"
            case .claude: "Claude Code"
            case .gemini: "Gemini CLI"
            }
        }
    }

    public enum LinkStatus: Sendable, Equatable { case unlinked, existing, managed, occupied }

    private static let marker = "com.foreloop.SkillLink"
    private static let marked = Data("1".utf8)

    public static func destination(for skill: SkillLibrary.Skill, target: Target) -> String {
        target.rawValue + "/skills/" + skill.folder.lastPathComponent
    }

    public static func status(_ skill: SkillLibrary.Skill, target: Target, project: RegisteredProject) throws -> LinkStatus {
        try withDestination(skill, target: target, project: project, create: false) { directory, name, source in
            status(of: name, in: directory, source: source)
        } ?? .unlinked
    }

    public static func link(_ skill: SkillLibrary.Skill, target: Target, project: RegisteredProject) throws {
        _ = try SkillLibrary.markdown(for: skill)
        _ = try withDestination(skill, target: target, project: project, create: true) { directory, name, source in
            let state = status(of: name, in: directory, source: source)
            if state == .managed || state == .existing { return }
            guard state == .unlinked else { throw CocoaError(.fileWriteFileExists) }
            let staging = ".foreloop-link-\(UUID().uuidString)"
            guard symlinkat(source, directory, staging) == 0 else { throw failure() }
            defer { _ = unlinkat(directory, staging, 0) }
            let descriptor = openat(directory, staging, O_RDONLY | O_SYMLINK | O_CLOEXEC)
            guard descriptor >= 0 else { throw failure() }
            defer { close(descriptor) }
            let written = marked.withUnsafeBytes { fsetxattr(descriptor, marker, $0.baseAddress, $0.count, 0, 0) }
            guard written == 0, renameatx_np(directory, staging, directory, name, UInt32(RENAME_EXCL)) == 0 else {
                throw failure()
            }
        }
    }

    public static func unlink(_ skill: SkillLibrary.Skill, target: Target, project: RegisteredProject) throws {
        _ = try withDestination(skill, target: target, project: project, create: false) { directory, name, source in
            guard status(of: name, in: directory, source: source) == .managed else { return }
            guard unlinkat(directory, name, 0) == 0 else { throw failure() }
        }
    }

    private static func withDestination<T>(_ skill: SkillLibrary.Skill, target: Target, project: RegisteredProject,
                                           create: Bool, _ work: (Int32, String, String) throws -> T) throws -> T? {
        let name = skill.folder.lastPathComponent
        guard !name.hasPrefix("."), name.lowercased() != "synced",
              !name.lowercased().hasPrefix("anthropic-skills"),
              name.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}$"#, options: .regularExpression) != nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return try ProjectFileAccess.withRoot(URL(fileURLWithPath: project.path, isDirectory: true)) { root in
            let result = try ProjectFileAccess.withDirectory(target.rawValue, in: root, create: create) { scope in
                try ProjectFileAccess.withDirectory("skills", in: scope, create: create) { folder in
                    let prefix = project.path + "/"
                    let path = skill.folder.path
                    let source = path.hasPrefix(prefix) ? "../../" + String(path.dropFirst(prefix.count)) : path
                    return try work(folder, name, source)
                }
            }
            return result ?? nil
        }
    }

    private static func status(of name: String, in folder: Int32, source: String) -> LinkStatus {
        guard let metadata = ProjectFileAccess.metadata(name, in: folder) else { return .unlinked }
        guard (metadata.st_mode & mode_t(S_IFMT)) == mode_t(S_IFLNK) else { return .occupied }
        let capacity = Int(PATH_MAX)
        var path = [UInt8](repeating: 0, count: capacity)
        let count = readlinkat(folder, name, &path, capacity)
        guard count > 0, String(bytes: path.prefix(count), encoding: .utf8) == source else { return .occupied }
        let descriptor = openat(folder, name, O_RDONLY | O_SYMLINK | O_CLOEXEC)
        guard descriptor >= 0 else { return .existing }
        defer { close(descriptor) }
        var value: UInt8 = 0
        let size = fgetxattr(descriptor, marker, &value, 1, 0, 0)
        return size == 1 && value == marked.first ? .managed : .existing
    }

    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
