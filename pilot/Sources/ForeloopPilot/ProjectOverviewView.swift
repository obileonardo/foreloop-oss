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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("Project Overview", style: style)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Project Overview", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    option("Git", selected: selection == nil) { selection = nil }
                    ForEach(documents, id: \.relativePath) { document in
                        option(URL(fileURLWithPath: document.relativePath).lastPathComponent, selected: selection == document.relativePath) {
                            selection = document.relativePath
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10).frame(width: 188)
                Rectangle().fill(style.border).frame(width: 1)
                ScrollView {
                    if let source = documents.first(where: { $0.relativePath == selection }) {
                        Text(verbatim: source.contents)
                            .font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    } else {
                        gitOverview
                    }
                }
                .background(style.terminal)
            }
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 780, height: 500)
        .task { await load() }
        .onExitCommand(perform: close)
    }

    private var gitOverview: some View {
        VStack(alignment: .leading, spacing: 16) {
            if loading {
                ProgressView().controlSize(.small).accessibilityLabel("Reading local project state")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    instrumentLabel("Worktrees", style: style)
                    if let trees, !trees.isEmpty {
                        ForEach(trees) { tree in
                            HStack {
                                if style.layout.hasCustomIcons {
                                    CapsaGlyph(icon: .branch, style: style.look.icons, size: 16)
                                        .foregroundStyle(style.secondary)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tree.branch ?? tree.commit.map { String($0.prefix(9)) } ?? "Detached HEAD")
                                        .font(style.uiFont(size: 12.5, weight: .semibold)).lineLimit(1)
                                    note(tree.path).truncationMode(.middle).lineLimit(1)
                                }
                                Spacer()
                                if tree.path != project.path {
                                    Button("Open") {
                                        close()
                                        model.openProject(URL(fileURLWithPath: tree.path, isDirectory: true))
                                    }
                                }
                            }
                        }
                    } else { note("No Git worktree available.") }
                }
                rule
                VStack(alignment: .leading, spacing: 8) {
                    instrumentLabel("Working tree changes", style: style)
                    if let changes {
                        if changes.files.isEmpty { note("Clean working tree.") }
                        ForEach(changes.files.keys.sorted().prefix(100), id: \.self) { path in
                            HStack {
                                Text(changes.files[path] ?? "").font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(style.focus).frame(width: 26, alignment: .leading)
                                note(path).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        if changes.files.count > 100 { note("\(changes.files.count) changed files in total.") }
                    } else { note("Git status is unavailable.") }
                }
                rule
                HStack {
                    instrumentLabel("Open pull requests", style: style)
                    Spacer()
                    Button("Review Push", action: reviewPush).disabled(preparingAction || trees?.isEmpty != false)
                    Button("New Draft…") { showDraft.toggle() }
                        .disabled(preparingAction || trees?.isEmpty != false)
                    Button(fetching ? "Loading…" : "Fetch from GitHub", action: fetch)
                        .disabled(fetching || trees?.isEmpty != false)
                }
                if showDraft { draftEditor }
                if let requestsError { note(requestsError) }
                if let requests {
                    if requests.isEmpty { note("No open pull requests.") }
                    ForEach(requests) { request in
                        HStack(spacing: 10) {
                            Button {
                                model.openTerminalLink(.browser(request.url))
                            } label: {
                                Text("#\(request.number) · \(SafetyGuards.redactSecrets(in: request.title))")
                                    .lineLimit(1)
                            }
                            .buttonStyle(.link)
                            .help(request.isDraft ? "Draft · \(request.headRefName)" : request.headRefName)
                            Spacer(minLength: 0)
                            if !request.isDraft && request.headRefOid != nil {
                                Button("Review Squash Merge") { review { ProjectGitAction.squash(request, project: $0, gh: $1) } }
                                    .disabled(preparingAction)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var draftEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Base branch", text: $baseBranch).workspaceField(style)
            TextField("Pull request title", text: $draftTitle).workspaceField(style)
            TextEditor(text: $draftBody).font(style.uiFont(size: 12))
                .frame(height: 75).accessibilityLabel("Pull request body")
            HStack {
                note("Use a branch already pushed to GitHub. Include Closes #n in the body.")
                Spacer()
                Button("Review Draft") {
                    let base = baseBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                    let title = draftTitle
                    let body = draftBody
                    review { ProjectGitAction.createPullRequest(project: $0, gh: $1, base: base, title: title, body: body) }
                }.disabled(preparingAction || baseBranch.isEmpty || draftTitle.isEmpty)
            }
        }
        .padding(10).background(style.sidebar, in: .rect(cornerRadius: style.controlRadius))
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

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(style.uiFont(size: 12, weight: selected ? .semibold : .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 7)
                .background(selected ? style.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: style.controlRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func note(_ text: String) -> Text {
        Text(verbatim: text).font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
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

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
