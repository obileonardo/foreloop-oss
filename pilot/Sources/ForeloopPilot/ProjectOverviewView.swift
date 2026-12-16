import ForeloopCore
import SwiftUI

struct ProjectOverviewView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var changes: ProjectGitChanges?
    @State private var trees: [ProjectGitChanges.Worktree]?
    @State private var requests: [ProjectGitChanges.PullRequest]?
    @State private var documents: [ProjectHandoff.Source] = []
    @State private var selection: String?
    @State private var loading = true
    @State private var fetching = false
    @State private var requestsError: String?
    @State private var preparingAction = false
    @State private var showDraft = false
    @State private var baseBranch = ""
    @State private var draftTitle = ""
    @State private var draftBody = ""

    var body: some View {
        SheetFrame("Project Overview", icon: .folder, detail: project.name, onClose: close) {
            EmptyView()
        } side: {
            SheetList {
                SheetRow(title: "Git", icon: .branch, selected: selection == nil) { selection = nil }
                ForEach(documents, id: \.relativePath) { document in
                    SheetRow(title: URL(fileURLWithPath: document.relativePath).lastPathComponent, icon: .file,
                             selected: selection == document.relativePath) { selection = document.relativePath }
                }
            }
        } content: {
            if let source = documents.first(where: { $0.relativePath == selection }) {
                SheetText(text: source.contents)
            } else if loading {
                WorkspaceProgress(label: "Reading local project state")
            } else {
                SheetPage { gitOverview }
            }
        }
        .task { await load() }
    }

    @ViewBuilder private var gitOverview: some View {
        SheetSection("Worktrees") {
            if let trees, !trees.isEmpty {
                ForEach(trees) { tree in
                    HStack(spacing: Gap.close) {
                        CapsaGlyph(icon: .branch, size: style.glyphs.control).foregroundStyle(style.secondary)
                        VStack(alignment: .leading, spacing: Gap.hair) {
                            Text(verbatim: tree.branch ?? tree.commit.map { String($0.prefix(9)) } ?? InterfaceLanguage.text("Detached HEAD"))
                                .font(style.uiFont(.text, weight: .medium)).lineLimit(1)
                            path(tree.path)
                        }
                        Spacer(minLength: Gap.close)
                        if tree.path != project.path {
                            WorkspaceButton("Open", size: .small) {
                                close()
                                model.openProject(URL(fileURLWithPath: tree.path, isDirectory: true))
                            }
                            .controls(about: tree.branch ?? tree.path)
                        }
                    }
                    .frame(minHeight: Height.row)
                }
            } else { SheetNote("No Git worktree available.") }
        }
        WorkspaceRule()
        SheetSection("Working tree changes") {
            if let changes {
                if changes.files.isEmpty { SheetNote("Clean working tree.") }
                ForEach(changes.files.keys.sorted().prefix(100), id: \.self) { name in
                    HStack(spacing: Gap.close) {
                        path(name)
                        Spacer(minLength: Gap.hair)
                        GitStateLabel(code: changes.files[name] ?? "")
                    }
                }
                if changes.files.count > 100 { SheetNote(InterfaceLanguage.format("%@ changed files in total.", changes.files.count.formatted())) }
            } else { SheetNote("Git status is unavailable.") }
        }
        WorkspaceRule()
        VStack(alignment: .leading, spacing: Gap.close) {
            SectionTitle("Open pull requests")
            HStack(spacing: Gap.close) {
                WorkspaceButton(fetching ? "Loading…" : "Fetch from GitHub", action: fetch)
                    .disabled(fetching || trees?.isEmpty != false)
                WorkspaceButton("New Draft…", selected: showDraft) { showDraft.toggle() }
                    .disabled(preparingAction || trees?.isEmpty != false)
                WorkspaceButton("Review Push", action: reviewPush).disabled(preparingAction || trees?.isEmpty != false)
            }
            if showDraft { draftEditor }
            if let requestsError { SheetNote(requestsError, alert: true) }
            if let requests {
                if requests.isEmpty { SheetNote("No open pull requests.") }
                ForEach(requests) { request in
                    HStack(spacing: Gap.inside) {
                        Button {
                            InterfaceSounds.shared.press { model.openTerminalLink(.browser(request.url)) }
                        } label: {
                            HStack(spacing: Gap.tight) {
                                Text(verbatim: "#\(request.number) · \(SafetyGuards.redactSecrets(in: request.title))").lineLimit(1)
                                CapsaGlyph(icon: .externalLink, size: style.glyphs.inline).foregroundStyle(style.secondary)
                            }
                            .frame(minHeight: Height.small)
                        }
                        .buttonStyle(WorkspaceBareStyle())
                        .help(request.isDraft ? "Draft · \(request.headRefName)" : request.headRefName)
                        Spacer(minLength: 0)
                        if !request.isDraft && request.headRefOid != nil {
                            WorkspaceButton("Review Squash Merge", size: .small) { review { ProjectGitAction.squash(request, project: $0, gh: $1) } }
                                .disabled(preparingAction)
                                .controls(about: "#\(request.number)")
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func path(_ text: String) -> some View {
        Text(verbatim: text).font(style.monoFont(.label)).foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle).help(text)
    }

    private var draftEditor: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            HStack(spacing: Gap.close) {
                WorkspaceField("Base branch", text: $baseBranch).frame(width: 140)
                WorkspaceField("Pull request title", text: $draftTitle)
            }
            WorkspaceEditor("Pull request body", prompt: "Pull request body", text: $draftBody).frame(height: 96)
            HStack(spacing: Gap.inside) {
                SheetNote("Use a branch already pushed to GitHub. Include Closes #n in the body.")
                Spacer(minLength: 0)
                WorkspaceButton("Review Draft", role: .primary) {
                    let base = baseBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                    let title = draftTitle
                    let body = draftBody
                    review { ProjectGitAction.createPullRequest(project: $0, gh: $1, base: base, title: title, body: body) }
                }.disabled(preparingAction || baseBranch.isEmpty || draftTitle.isEmpty)
            }
        }
        .padding(Gap.inside).background { CardFace() }
    }

    private func reviewPush() {
        review { ProjectGitAction.push(project: $0, gh: $1) }
    }

    private func review(_ make: @escaping @Sendable (RegisteredProject, String) -> ProjectGitAction?) {
        guard let binary = CLIResolver.resolve(candidates: ["gh"]).binaryPath else {
            requestsError = "GitHub CLI is unavailable."
            return
        }
        let project = project
        preparingAction = true
        requestsError = nil
        Task {
            defer { preparingAction = false }
            let plan = await Task.detached { make(project, binary) }.value
            guard model.workspaceSheet == .projectOverview, model.inspectedProject == project else { return }
            if let plan { model.queueProjectGitApproval(plan) }
            else { requestsError = "Couldn’t prepare this action. Check the GitHub origin, current branch, and the request details." }
        }
    }

    private func load() async {
        let project = project
        let result = await Task.detached {
            let documents = try? ProjectHandoff.prepare(project: project, from: "", to: "",
                paths: ["PROJECT.md", "docs/NOW.md", "docs/DECISIONS.md", "docs/questions.md", "questions.md"],
                branch: nil, workingTree: nil, notes: "")
            return (ProjectGitChanges.load(project), ProjectGitChanges.worktrees(project), documents?.sources ?? [])
        }.value
        changes = result.0
        trees = result.1
        documents = result.2
        loading = false
    }

    private func fetch() {
        guard let binary = CLIResolver.resolve(candidates: ["gh"]).binaryPath else {
            requestsError = "GitHub CLI is unavailable."
            return
        }
        let project = project
        fetching = true
        requestsError = nil
        Task {
            defer { fetching = false }
            requests = await Task.detached { ProjectGitChanges.pullRequests(project, binary: binary) }.value
            if requests == nil { requestsError = "GitHub pull requests are unavailable for this project." }
        }
    }

    private func close() { model.closeSheet() }
}
