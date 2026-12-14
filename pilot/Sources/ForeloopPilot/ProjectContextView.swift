import ForeloopCore
import SwiftUI

struct ProjectContextView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @State private var paths: String
    @State private var plan: AgentContextSync.Preview?
    @State private var selected: AgentContextSync.Dialect = .claude
    @State private var status = ""
    @State private var failed = false
    @State private var writing = false
    @State private var showsCost = false

    init(model: PilotModel, project: RegisteredProject, style: WorkspaceStyle) {
        self.model = model
        self.project = project
        self.style = style
        _paths = State(initialValue: (project.contextFiles ?? ProjectHandoff.defaultContext).joined(separator: "\n"))
    }

    private var folder: URL { URL(fileURLWithPath: project.path, isDirectory: true) }
    private var pathList: [String] { ProjectHandoff.contextPaths(from: paths) }
    private var savedPaths: [String] { model.projects.entry(at: project.path)?.contextFiles ?? ProjectHandoff.defaultContext }
    private var canCreate: Bool {
        plan?.sourceAvailable == true && plan?.entries.first { $0.dialect == selected }?.status == .missing
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Project Context", style: style)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Project Context", style: style, size: 27) {
                    model.workspaceSheet = nil
                }
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 9) {
                    instrumentLabel("Handoff files", style: style)
                    Text("One project-relative path per line, in reading order.")
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    TextEditor(text: $paths)
                        .font(.system(size: 11.5, design: .monospaced))
                        .scrollContentBackground(.hidden).padding(5)
                        .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                        .accessibilityLabel("Ordered handoff files")
                    Button("Save File List") {
                        failed = !model.saveProjectContextPaths(pathList, for: project)
                        status = failed ? "Couldn’t save the file list." : "Saved handoff file list."
                    }
                    .disabled(pathList == savedPaths)
                }
                .padding(16).frame(width: 256)
                Rectangle().fill(style.border).frame(width: 1)
                VStack(alignment: .leading, spacing: 12) {
                    WorkspaceSegmentedPicker(label: "Project context detail", selection: $showsCost,
                                             options: [.init(value: false, title: "Agent instructions"),
                                                       .init(value: true, title: "Context cost")], style: style)
                    if showsCost {
                        ProjectContextCostView(model: model, project: project, paths: pathList, style: style)
                            .id(project.id)
                    } else {
                        instructions
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            rule
            Text(status.isEmpty ? (showsCost ? "Estimate uses the current file list." : "Codex reads AGENTS.md directly.") : status)
                .font(style.uiFont(size: 11.5)).foregroundStyle(failed ? style.alert : style.secondary)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
        }
        .foregroundStyle(style.ink)
        .background(style.sidebar)
        .frame(width: min(740, programSize?.width ?? 740), height: min(400, programSize?.height ?? 400))
        .task { refresh() }
        .onExitCommand { model.workspaceSheet = nil }
    }

    @ViewBuilder private var instructions: some View {
        Text(plan?.sourceAvailable == true ? "Shared source · AGENTS.md" : "Place a regular AGENTS.md file in the project root.")
            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
        WorkspaceSegmentedPicker(label: "Instruction file", selection: $selected,
                                 options: AgentContextSync.Dialect.allCases.map {
                                     .init(value: $0, title: $0.filename)
                                 }, style: style)
        ScrollView {
            if canCreate {
                Text(verbatim: selected.contents)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if plan?.entries.first(where: { $0.dialect == selected })?.status == .present {
                Text("Existing \(selected.filename) stays in place.")
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
        Button("Create \(selected.filename)", action: create).disabled(!canCreate || writing)
    }

    private func refresh() {
        do { plan = try AgentContextSync.preview(in: folder) }
        catch {
            plan = nil
            status = "Couldn’t inspect the project folder."
            failed = true
        }
    }

    private func create() {
        let dialect = selected
        let folder = folder
        writing = true
        Task {
            defer { writing = false }
            do {
                let created = try await Task.detached { try AgentContextSync.create(dialect, in: folder) }.value
                status = created ? "Created \(dialect.filename)." : "Existing \(dialect.filename) was preserved."
                failed = false
            } catch {
                status = "Couldn’t create \(dialect.filename)."
                failed = true
            }
            refresh()
        }
    }

    private var rule: some View { SurfaceRule(style: style) }
}
