import ForeloopCore
import Foundation

struct ProjectGitAction: Sendable {
    let title: String
    let binary: String
    let arguments: [String]
    let project: RegisteredProject
    let repository: String
    private var branch: String?
    private var commit: String?
    private var pushesBranch = false
    private var restored: ProjectVersions.Commit?

    var command: String { ([binary] + arguments).map(Self.quote).joined(separator: " ") }

    static func push(project: RegisteredProject, gh: String) -> Self? {
        guard let repository = ProjectGitChanges.githubRepository(for: project),
              let branch = currentBranch(project), let oid = branchTip(branch, project: project),
              isPushDestination(project, repository: repository),
              branch != "main", branch != "master",
              branch != gitText(["symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"], project: project)?
                .replacingOccurrences(of: "^origin/", with: "", options: .regularExpression) else { return nil }
        let helper = "!" + quote(gh) + " auth git-credential"
        let flags = ["-C", project.path, "-c", "core.fsmonitor=false",
                     "-c", "protocol.allow=never", "-c", "protocol.https.allow=always",
                     "-c", "http.sslVerify=true", "-c", "http.followRedirects=false",
                     "-c", "credential.helper=", "-c", "credential.helper=" + helper,
                     "-c", "push.pushOption=", "-c", "push.negotiate=false"]
        let arguments = flags + ["push", "--no-verify", "--no-follow-tags", "--no-signed", "--no-recurse-submodules",
                                 "--", "https://github.com/\(repository).git", "\(oid):refs/heads/\(branch)"]
        return Self(title: InterfaceLanguage.format("Push %@ to GitHub", branch), binary: "/usr/bin/git", arguments: arguments,
                    project: project, repository: repository, branch: branch, commit: oid, pushesBranch: true)
    }

    static func createPullRequest(project: RegisteredProject, gh: String, base: String, title: String, body: String) -> Self? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let repository = ProjectGitChanges.githubRepository(for: project),
              let head = currentBranch(project), let oid = branchTip(head, project: project),
              isBranch(base), base != head, !title.isEmpty, title.utf8.count <= 256, body.utf8.count <= 8_000,
              !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !body.unicodeScalars.contains(where: { $0 != "\n" && $0 != "\t" && CharacterSet.controlCharacters.contains($0) }),
              SafetyGuards.redactSecrets(in: title) == title, SafetyGuards.redactSecrets(in: body) == body else { return nil }
        return Self(title: InterfaceLanguage.text("Create draft pull request"), binary: gh,
                    arguments: ["pr", "create", "--repo", repository, "--base", base, "--head", head,
                                "--title", title, "--body", body, "--draft"], project: project,
                    repository: repository, branch: head, commit: oid)
    }

    static func squash(_ pullRequest: ProjectGitChanges.PullRequest, project: RegisteredProject, gh: String) -> Self? {
        guard let repository = ProjectGitChanges.githubRepository(for: project),
              !pullRequest.isDraft, pullRequest.number > 0,
              pullRequest.url == URL(string: "https://github.com/\(repository)/pull/\(pullRequest.number)"),
              let oid = pullRequest.headRefOid, isOID(oid) else { return nil }
        return Self(title: InterfaceLanguage.format("Request squash merge for %@", "#\(pullRequest.number)"), binary: gh,
                    arguments: ["pr", "merge", String(pullRequest.number), "--repo", repository,
                                "--match-head-commit", oid, "--squash"], project: project, repository: repository)
    }

    func execute() -> WorkspaceApproval.State {
        if let restored {
            guard let environment = Self.commitEnvironment(project),
                  case let .ready(checked) = Self.commitRestore(restored, environment: environment),
                  checked.arguments == arguments else { return .failed }
            guard let result = CLIQuery.run(binary, arguments: arguments, environment: environment,
                                            limit: 96_000, deadline: 45) else { return .unconfirmed }
            return result.code == 0 ? .approved : .failed
        }
        guard FileManager.default.isExecutableFile(atPath: binary),
              ProjectGitChanges.githubRepository(for: project) == repository else { return .failed }
        if let branch, let commit,
           Self.currentBranch(project) != branch || Self.branchTip(branch, project: project) != commit { return .failed }
        var environment = ProjectGitChanges.gitHubEnvironment.filter { !$0.key.hasPrefix("GIT_") }
        if pushesBranch {
            guard Self.isPushDestination(project, repository: repository) else { return .failed }
            environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
            environment["GIT_CONFIG_NOSYSTEM"] = "1"
            environment["GIT_TERMINAL_PROMPT"] = "0"
        }
        guard let result = CLIQuery.run(binary, arguments: arguments, environment: environment,
                                        limit: 96_000, deadline: 45) else { return .unconfirmed }
        return result.code == 0 ? .approved : .failed
    }

    enum RestorePlan: Sendable {
        case ready(ProjectGitAction), unchanged, unavailable
    }

    /// A local commit of precisely the paths that the user reviewed. Never include another
    /// staged change or replace a staged version of a restored path.
    static func commitRestore(_ restore: ProjectVersions.Commit) -> RestorePlan {
        commitRestore(restore, environment: commitEnvironment(restore.project))
    }

    private static func commitRestore(_ restore: ProjectVersions.Commit, environment: [String: String]?) -> RestorePlan {
        let project = restore.project
        let paths = restore.paths
        guard !paths.isEmpty, paths.reduce(0, { $0 + $1.utf8.count + 1 }) < 96_000,
              isBranch(restore.branch), isOID(restore.revision) else { return .unavailable }
        let flags = ["--literal-pathspecs", "-C", project.path, "-c", "core.fsmonitor=false",
                     "-c", "core.hooksPath=/dev/null", "-c", "protocol.allow=never",
                     "-c", "maintenance.auto=false", "-c", "gc.auto=0"]
        func run(_ command: [String]) -> CLIQuery.Result? {
            CLIQuery.run("/usr/bin/git", arguments: flags + command, environment: environment ?? localGit, limit: 100_000)
        }
        guard let config = run(["config", "--no-includes", "--name-only", "--get-regexp",
                                #"^(filter|include|includeif|submodule)\.|^core\.worktree$"#]),
              config.code == 1, config.bytes.isEmpty,
              let tracked = run(["ls-files", "-z", "--error-unmatch", "--"] + paths), tracked.code == 0 else { return .unavailable }
        let matched = tracked.bytes.split(separator: 0).map { Data($0) }
        guard matched.count == paths.count, Set(matched) == Set(paths.map { Data($0.utf8) }) else { return .unavailable }
        let diff = ["diff", "--quiet", "--no-ext-diff", "--no-textconv"]
        let listed = [restore.revision, "--"] + paths
        guard run(diff + ["--cached"] + listed)?.code == 0, let difference = run(diff + listed)?.code,
              restore.isCurrent() else { return .unavailable }
        if difference == 0 { return .unchanged }
        guard difference == 1, environment != nil else { return .unavailable }
        let arguments = flags + ["commit", "--only", "--no-verify", "--no-gpg-sign",
                                 "-m", "Restore local Foreloop checkpoint", "--"] + paths
        return .ready(Self(title: InterfaceLanguage.format("Commit restored files on %@", restore.branch), binary: "/usr/bin/git", arguments: arguments,
                           project: project, repository: "", restored: restore))
    }

    static func pushRestore(_ restore: ProjectVersions.Commit, gh: String) -> Self? {
        guard let plan = push(project: restore.project, gh: gh), plan.branch == restore.branch,
              let tip = plan.commit,
              gitText(["rev-parse", "--verify", tip + "^"], project: restore.project) == restore.revision,
              gitText(["show", "--no-patch", "--format=%s", tip], project: restore.project)
                == "Restore local Foreloop checkpoint" else { return nil }
        return plan
    }

    private static let localGit = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                           "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_NO_REPLACE_OBJECTS": "1"]

    // Load only the configured author. Global filters, Git aliases and helpers never run during a restore.
    private static func commitEnvironment(_ project: RegisteredProject) -> [String: String]? {
        var environment = localGit
        for field in ["name", "email"] {
            let query = ["config", "--no-includes", "--get", "user." + field]
            let local = CLIQuery.run("/usr/bin/git", arguments: ["-C", project.path] + query, environment: environment)
            let global = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "HOME": NSHomeDirectory()]
            let result = local?.code == 1
                ? CLIQuery.run("/usr/bin/git", arguments: ["config", "--global"] + query.dropFirst(), environment: global)
                : local
            guard let result, result.code == 0, let text = String(data: result.bytes, encoding: .utf8) else { return nil }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.utf8.count <= 512,
                  !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
            environment["GIT_AUTHOR_" + field.uppercased()] = value
            environment["GIT_COMMITTER_" + field.uppercased()] = value
        }
        return environment
    }

    private static func isPushDestination(_ project: RegisteredProject, repository: String) -> Bool {
        guard let urls = ProjectGitChanges.originURLs("remote.origin.pushurl", for: project),
              urls.isEmpty || urls == ["https://github.com/\(repository).git"],
              let unsafe = ProjectGitChanges.git(["config", "--no-includes", "--name-only", "--get-regexp",
                                                  "^(url|http|https|include|includeif)\\."], at: project.path, exitCodes: [0, 1])
        else { return false }
        return unsafe.isEmpty
    }

    private static func currentBranch(_ project: RegisteredProject) -> String? {
        guard let branch = gitText(["symbolic-ref", "--quiet", "--short", "HEAD"], project: project), isBranch(branch) else { return nil }
        return branch
    }

    private static func branchTip(_ branch: String, project: RegisteredProject) -> String? {
        guard let commit = gitText(["rev-parse", "--verify", "refs/heads/\(branch)^{commit}"], project: project), isOID(commit) else { return nil }
        return commit
    }

    private static func gitText(_ arguments: [String], project: RegisteredProject) -> String? {
        ProjectGitChanges.git(arguments, at: project.path).flatMap { String(data: $0, encoding: .utf8) }?
            .trimmingCharacters(in: .newlines)
    }

    private static func isBranch(_ branch: String) -> Bool {
        !branch.hasPrefix("-") && !branch.contains("..") &&
            branch.range(of: #"^[A-Za-z0-9_.][A-Za-z0-9_./-]{0,180}$"#, options: .regularExpression) != nil
    }

    private static func isOID(_ oid: String) -> Bool {
        oid.range(of: #"^[0-9a-f]{40}([0-9a-f]{24})?$"#, options: .regularExpression) != nil
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
