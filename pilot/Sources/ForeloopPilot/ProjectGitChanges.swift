import ForeloopCore
import Foundation
import SwiftUI

struct ProjectGitChanges: Sendable {
    let files: [String: String]

    struct Worktree: Identifiable, Sendable {
        let path: String
        let branch: String?
        let commit: String?
        var id: String { path }
    }

    struct PullRequest: Decodable, Identifiable, Sendable {
        let number: Int
        let title: String
        let url: URL
        let headRefName: String
        let isDraft: Bool
        let headRefOid: String?
        var id: Int { number }
    }

    struct Commit: Identifiable, Sendable {
        let id: String
        let date: Date
        let subject: String
    }

    static func load(_ project: RegisteredProject, expandUntracked: Bool = true) -> Self? {
        let path = project.path
        guard FileManager.default.fileExists(atPath: URL(fileURLWithPath: path).appendingPathComponent(".git").path),
              let filters = git(["config", "--no-includes", "--get-regexp", "^(filter|include|includeif)\\."],
                                at: path, exitCodes: [0, 1]),
              filters.isEmpty,
              let output = git(["status", "--porcelain=v1", "-z", "--no-renames",
                                expandUntracked ? "--untracked-files=all" : "--untracked-files=normal",
                                "--ignore-submodules=all"], at: path) else { return nil }
        var files: [String: String] = [:]
        for row in output.split(separator: 0) {
            guard row.count > 3, let path = String(bytes: row.dropFirst(3), encoding: .utf8) else { continue }
            let code = String(decoding: row.prefix(2), as: UTF8.self).trimmingCharacters(in: .whitespaces)
            files[path] = code
        }
        return Self(files: files)
    }

    static func worktrees(_ project: RegisteredProject) -> [Worktree]? {
        guard let output = git(["worktree", "list", "--porcelain", "-z"], at: project.path) else { return nil }
        var items: [Worktree] = []
        var path: String?
        var branch: String?
        var commit: String?
        for record in output.split(separator: 0, omittingEmptySubsequences: false) {
            guard let field = String(bytes: record, encoding: .utf8) else { continue }
            if field.hasPrefix("worktree ") {
                path = String(field.dropFirst(9))
            } else if field.hasPrefix("branch refs/heads/") {
                branch = String(field.dropFirst(18))
            } else if field.hasPrefix("HEAD ") {
                commit = String(field.dropFirst(5))
            } else if field.isEmpty, let current = path {
                if !SafetyGuards.isExcludedPath(current) {
                    items.append(Worktree(path: current, branch: branch, commit: commit))
                }
                path = nil
                branch = nil
                commit = nil
            }
        }
        return items
    }

    static func commits(_ project: RegisteredProject) -> [Commit]? {
        if !FileManager.default.fileExists(atPath: URL(fileURLWithPath: project.path).appendingPathComponent(".git").path) {
            return []
        }
        guard let output = git(["log", "--no-show-signature", "--no-notes", "--max-count=150", "-z",
                                "--format=%H%x00%ct%x00%s", "HEAD", "--"], at: project.path) else {
            if git(["symbolic-ref", "-q", "HEAD"], at: project.path) != nil,
               git(["rev-parse", "--verify", "HEAD"], at: project.path) == nil { return [] }
            return nil
        }
        let fields = output.split(separator: 0, omittingEmptySubsequences: false)
        return stride(from: 0, to: fields.count - 2, by: 3).compactMap { index in
            guard let seconds = Double(String(decoding: fields[index + 1], as: UTF8.self)), seconds.isFinite else { return nil }
            let id = String(decoding: fields[index], as: UTF8.self)
            let subject = String(decoding: fields[index + 2], as: UTF8.self)
            return Commit(id: id, date: Date(timeIntervalSince1970: seconds), subject: SafetyGuards.redactSecrets(in: subject))
        }
    }

    static func pullRequests(_ project: RegisteredProject, binary: String, branch: String? = nil) -> [PullRequest]? {
        guard let repository = githubRepository(for: project) else { return nil }
        var arguments = ["pr", "list", "--repo", repository, "--state", "open", "--limit", "30",
                         "--json", "number,title,url,headRefName,isDraft,headRefOid"]
        if let branch { arguments += ["--head", branch] }
        guard let output = CLIQuery.run(binary, arguments: arguments,
                                        environment: gitHubEnvironment, limit: 2_000_000, deadline: 15), output.code == 0 else { return nil }
        let response = try? JSONDecoder().decode([PullRequest].self, from: output.bytes)
        return response?.filter {
            $0.url.scheme == "https" && $0.url.host?.lowercased() == "github.com"
                && $0.url.user == nil && $0.url.password == nil
        }
    }

    static var gitHubEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["GH_HOST"] = "github.com"
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["GH_NO_UPDATE_NOTIFIER"] = "1"
        environment.removeValue(forKey: "GH_REPO")
        environment.removeValue(forKey: "GH_DEBUG")
        environment["PATH"] = CLIResolver.defaultSearchPaths(environment: environment).joined(separator: ":")
        return environment
    }

    static func githubRepository(for project: RegisteredProject) -> String? {
        guard let checkout = git(["rev-parse", "--show-toplevel"], at: project.path),
              let top = String(data: checkout, encoding: .utf8),
              URL(fileURLWithPath: top.trimmingCharacters(in: .newlines)).resolvingSymlinksInPath().path == project.path,
              let origin = originURLs("remote.origin.url", for: project), origin.count == 1 else { return nil }
        return githubRepository(origin[0])
    }

    static func originURLs(_ key: String, for project: RegisteredProject) -> [String]? {
        guard let raw = git(["config", "--no-includes", "--null", "--get-all", key],
                            at: project.path, exitCodes: [0, 1]) else { return nil }
        if raw.isEmpty { return [] }
        let values = raw.dropLast().split(separator: 0, omittingEmptySubsequences: false)
        let decoded = values.compactMap { String(bytes: $0, encoding: .utf8) }
        return raw.last == 0 && values.count == decoded.count ? decoded : nil
    }

    private static func githubRepository(_ origin: String) -> String? {
        let path: String
        if origin.hasPrefix("git@github.com:") {
            path = String(origin.dropFirst("git@github.com:".count))
        } else if let url = URL(string: origin), url.host?.lowercased() == "github.com", url.port == nil,
                  url.query == nil, url.fragment == nil, url.password == nil,
                  (url.scheme == "https" && url.user == nil) || (url.scheme == "ssh" && url.user == "git") {
            path = String(url.path.dropFirst())
        } else { return nil }
        let name = path.hasSuffix(".git") ? String(path.dropLast(4)) : path
        guard name.range(of: #"^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil else { return nil }
        return name
    }

    static func git(_ arguments: [String], at path: String, exitCodes: Set<Int32> = [0], deadline: TimeInterval = 8) -> Data? {
        let environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                           "GIT_TERMINAL_PROMPT": "0"]
        let flags = ["--no-optional-locks", "-C", path, "-c", "core.fsmonitor=false"]
        guard let result = CLIQuery.run("/usr/bin/git", arguments: flags + arguments,
                                        environment: environment, limit: 2_000_000, deadline: deadline),
              exitCodes.contains(result.code) else { return nil }
        return result.bytes
    }
}

/// One file's Git state as a word, at the end of its row.
struct GitStateLabel: View {
    @Environment(\.workspaceStyle) private var style
    let code: String

    var body: some View {
        let state = GitFileState(code: code)
        Text(verbatim: InterfaceLanguage.text(state.rawValue))
            .font(style.uiFont(.label)).lineLimit(1).fixedSize()
            .foregroundStyle(state.needsCare ? style.alert : style.secondary)
            .help(InterfaceLanguage.format("Git status %@", code))
    }
}
