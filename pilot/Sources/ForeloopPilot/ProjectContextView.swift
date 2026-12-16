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
        SheetFrame("Project Context", icon: .file, detail: project.name, height: SheetHeight.medium, onClose: { model.closeSheet() }) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: Gap.close) {
                    SectionTitle("Handoff files")
                    SheetNote("One project-relative path per line, in reading order.")
                    WorkspaceEditor("Ordered handoff files", text: $paths, code: true)
                }
                .padding(style.gaps.group).frame(width: 280)
                WorkspaceRule(.frame, vertical: true)
                VStack(alignment: .leading, spacing: Gap.inside) {
                    WorkspaceSegmentedPicker(label: "Project context detail", selection: $showsCost,
                                             options: [.init(value: false, title: InterfaceLanguage.text("Agent instructions")),
                                                       .init(value: true, title: InterfaceLanguage.text("Context cost"))])
                    if showsCost {
                        ProjectContextCostView(model: model, project: project, paths: pathList, style: style)
                            .id(project.id)
                    } else {
                        instructions
                    }
                }
                .padding(style.gaps.group).frame(maxWidth: .infinity, alignment: .leading)
            }
        } foot: {
            SheetStatus(status.isEmpty ? (showsCost ? "Estimate uses the current file list." : "Codex reads AGENTS.md directly.") : status, alert: failed)
            WorkspaceButton("Save File List", role: .primary) {
                failed = !model.saveProjectContextPaths(pathList, for: project)
                status = failed ? "Couldn’t save the file list." : "Saved handoff file list."
            }
            .disabled(pathList == savedPaths)
        }
        .task { refresh() }
    }

    @ViewBuilder private var instructions: some View {
        SheetNote(plan?.sourceAvailable == true ? "Shared source · AGENTS.md" : "Place a regular AGENTS.md file in the project root.")
        WorkspaceSegmentedPicker(label: "Instruction file", selection: $selected, options: AgentContextSync.Dialect.allCases.map {
            .init(value: $0, title: $0.filename)
        })
        WorkspaceScroll {
            if canCreate {
                SheetText(text: selected.contents, inset: true)
            } else if plan?.entries.first(where: { $0.dialect == selected })?.status == .present {
                SheetNote(InterfaceLanguage.format("Existing %@ stays in place.", selected.filename))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        WorkspaceButton(InterfaceLanguage.format("Create %@", selected.filename), action: create).disabled(!canCreate || writing)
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
                status = InterfaceLanguage.format(created ? "Created %@." : "Existing %@ was preserved.", dialect.filename)
                failed = false
            } catch {
                status = InterfaceLanguage.format("Couldn’t create %@.", dialect.filename)
                failed = true
            }
            refresh()
        }
    }
}
