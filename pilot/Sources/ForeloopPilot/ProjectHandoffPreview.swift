import ForeloopCore
import Foundation

extension ProjectHandoff {
    /// The network lookup only runs when the person explicitly requests it in Move Project.
    @concurrent
    static func preview(project: RegisteredProject, from: String, to: String, paths: [String],
                        notes: String, rules: String, includePullRequest: Bool) async throws -> Self {
        let facts = ProjectDetails.load(project, includeChanges: true)
        var status = facts.gitStatus
        if let changes = facts.changes, !changes.files.isEmpty {
            let names = changes.files.keys.filter { path in
                ProjectHandoff.isAllowed(URL(fileURLWithPath: project.path).appendingPathComponent(path))
            }.sorted()
            let lines = names.prefix(40).map { path in
                let name = path.split(whereSeparator: \.isNewline).joined(separator: " ")
                return "    \(changes.files[path] ?? "") \(name.prefix(240))"
            }
            status = (["\(changes.files.count) changed"] + lines).joined(separator: "\n")
            if changes.files.count > lines.count { status?.append("\n    … \(changes.files.count - lines.count) more") }
        }

        var requests = ""
        if includePullRequest {
            guard let branch = facts.branch, !branch.hasPrefix("Detached · "),
                  let binary = CLIResolver.resolve(candidates: ["gh"]).binaryPath,
                  let items = ProjectGitChanges.pullRequests(project, binary: binary, branch: branch) else {
                throw PreviewError.unavailable
            }
            let matches = items.filter { $0.headRefName == branch }
            requests = matches.isEmpty ? "No open pull request for this branch." : matches.map {
                let title = $0.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return "#\($0.number) \($0.isDraft ? "(draft) " : "")\(title.prefix(256))\n\($0.url.absoluteString)"
            }.joined(separator: "\n")
        }
        return try prepare(project: project, from: from, to: to, paths: paths, branch: facts.branch,
                           workingTree: status, notes: notes, globalRules: rules, pullRequests: requests)
    }

    enum PreviewError: Error { case unavailable }
}
