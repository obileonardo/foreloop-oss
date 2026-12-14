import ForeloopCore
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

struct ProjectFileBrowser: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var folders: [String: [ProjectFiles.Entry]] = [:]
    @State private var expanded: Set<String> = []
    @State private var selected: ProjectFiles.Entry?
    @State private var git: ProjectGitChanges?
    @State private var error: String?
    @State private var isLoading = false
    @Environment(\.embeddedInFloatingWindow) private var embedded

    var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                HStack(spacing: 8) {
                    CapsaGlyph(icon: style.layout.hasCustomIcons && git != nil ? .gitFolder : .folder,
                               style: style.look.icons, size: 15)
                        .foregroundStyle(style.secondary)
                    Text(project.name).font(style.uiFont(size: 14, weight: .semibold))
                        .lineLimit(1).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    WorkspaceIconButton(icon: .refresh, label: "Refresh Project Files", style: style, size: 26) {
                        Task { await reload() }
                    }
                    WorkspaceIconButton(icon: .close, label: "Close Project Files", style: style, size: 26,
                                        action: model.closeProjectFiles)
                }
                .padding(.horizontal, 10).frame(height: 44)
                rule
            }
            if embedded && style.chrome == .controlPanel {
                HStack(spacing: 8) {
                    CapsaGlyph(icon: git == nil ? .folder : .gitFolder, style: style.look.icons, size: 15)
                        .foregroundStyle(style.mist)
                    Text(project.name).font(style.uiFont(size: 12.5, weight: .semibold))
                        .lineLimit(2).truncationMode(.middle)
                        .help(project.path)
                    Spacer(minLength: 4)
                    WorkspaceIconButton(icon: .refresh, label: "Refresh Project Files", style: style, size: 26) {
                        Task { await reload() }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                rule
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(rows(in: "")) { row in fileRow(row) }
                }
                .padding(12)
            }
            if isLoading || error != nil {
                Text(error ?? "Reading files…")
                    .font(style.uiFont(size: 11.5)).foregroundStyle(error == nil ? style.secondary : style.alert)
                    .padding(.horizontal, 12).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading)
            } else if folders[""]?.isEmpty == true {
                LayoutEmptyState(category: .files, message: "No files", style: style)
            }
            rule
            HStack(spacing: 12) {
                Button("Quick Look") { if let selected { showPreview(selected) } }.disabled(selected?.isDirectory != false)
                Spacer(minLength: 0)
                Button("Insert Path") { if let selected { model.insertProjectFile(selected, from: project) } }
                    .disabled(selected == nil || model.activeSpace.terminalState == nil)
            }
            .quietButton(style)
            .padding(.leading, 16)
            .padding(.trailing, 28)
            .frame(height: 48)
        }
        .foregroundStyle(style.ink)
        .background(style.chrome == .controlPanel ? style.drawingSurface : style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .task { await reload() }
        .onChange(of: model.projectFilesRefreshRequest) { _, _ in
            if let selected, (try? ProjectFiles(project: project).entry(at: selected.relativePath)) != selected {
                self.selected = nil
            }
            Task { await reload() }
        }
    }

    private struct Row: Identifiable {
        let entry: ProjectFiles.Entry
        let indent: Int
        var id: String { entry.id }
    }

    private func rows(in folder: String, indent: Int = 0) -> [Row] {
        (folders[folder] ?? []).flatMap { entry in
            let row = Row(entry: entry, indent: indent)
            return expanded.contains(entry.id) ? [row] + rows(in: entry.id, indent: indent + 1) : [row]
        }
    }

    private func fileRow(_ row: Row) -> some View {
        let file = row.entry
        return Button { select(file) } label: {
            HStack(spacing: 6) {
                if file.isDirectory {
                    let open = expanded.contains(file.id)
                    CapsaGlyph(icon: style.layout.hasCustomIcons && !open ? .chevronRight : .chevron,
                               style: style.look.icons, size: 10)
                        .rotationEffect(.degrees(open || style.layout.hasCustomIcons ? 0 : -90))
                        .foregroundStyle(style.secondary)
                }
                if file.isDirectory || style.layout.hasCustomIcons {
                    CapsaGlyph(icon: icon(for: file), style: style.look.icons, size: 13)
                        .foregroundStyle(style.secondary)
                }
                Text(file.name).font(style.uiFont(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 3)
                if let code = git?.files[file.relativePath] {
                    Text(code).font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(code.contains("U") || code.contains("D") ? style.alert : style.focus)
                        .accessibilityLabel(code == "??" ? "Untracked" : "Git status \(code)")
                }
            }
            .padding(.leading, 10 + CGFloat(min(row.indent, 8)) * 10 + (file.isDirectory ? 0 : 16))
            .padding(.trailing, 10).frame(height: 30)
            .background(selected == file && style.chrome != .controlPanel ? style.accent.opacity(0.16) : .clear,
                        in: .rect(cornerRadius: style.controlRadius))
            .workstationRegister(style, selected: selected == file)
            .modifier(PilotRowSignal(selected: selected == file, style: style))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selected == file ? .isSelected : [])
        .help(file.relativePath)
        .onDrag { NSItemProvider(object: file.url as NSURL) }
        .contextMenu {
            if !file.isDirectory { Button("Quick Look") { showPreview(file) } }
            Button("Insert Path") { model.insertProjectFile(file, from: project) }
                .disabled(model.activeSpace.terminalState == nil)
            if !file.isDirectory {
                Button("Include in Handoff") { include(file) }
                Divider()
                Button("Move to Trash…", role: .destructive) { model.queueTrashApproval(file, project: project) }
            }
        }
    }

    private func icon(for file: ProjectFiles.Entry) -> WorkspaceIcon {
        if file.isDirectory { return .folder }
        let suffix = file.url.pathExtension
        guard !suffix.isEmpty else { return .file }
        return UTType(filenameExtension: suffix)?.conforms(to: .sourceCode) == true ? .sourceFile : .file
    }

    private func select(_ file: ProjectFiles.Entry) {
        selected = file
        guard file.isDirectory else { return }
        if expanded.remove(file.id) == nil {
            expanded.insert(file.id)
            Task { await load(folder: file.id) }
        }
    }

    private func load(folder: String) async {
        let project = project
        do {
            folders[folder] = try await Task.detached { try ProjectFiles(project: project).children(in: folder) }.value
        } catch {
            self.error = "Couldn’t read the folder."
        }
    }

    private func reload() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        await load(folder: "")
        let project = project
        let open = expanded
        git = await Task.detached { ProjectGitChanges.load(project) }.value
        for folder in open { await load(folder: folder) }
    }

    private func showPreview(_ file: ProjectFiles.Entry) {
        if !model.previewProjectFile(file, from: project) {
            error = "The file changed. Refresh the browser."
        }
    }

    private func include(_ file: ProjectFiles.Entry) {
        guard (try? ProjectFiles(project: project).entry(at: file.relativePath)) == file else { return }
        let paths = model.projects.entry(at: project.path)?.contextFiles ?? ProjectHandoff.defaultContext
        guard !paths.contains(file.relativePath) else { return }
        guard paths.count < 40, model.saveProjectContextPaths(paths + [file.relativePath], for: project) else {
            error = "Couldn’t add the file to the handoff list."
            return
        }
    }

    private var rule: some View { SurfaceRule(style: style) }
}

struct ProjectFilePreview: View {
    let file: ProjectFiles.Entry
    let style: WorkspaceStyle
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(file.name).lineLimit(1).font(style.uiFont(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Quick Look", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 44)
            SurfaceRule(style: style)
            ProjectQuickLook(url: file.url)
        }
        .foregroundStyle(style.ink)
        .background(style.sidebar)
        .frame(width: 740, height: 490)
        .onExitCommand(perform: close)
    }
}

private struct ProjectQuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        QLPreviewView(frame: .zero, style: .normal)
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        view.previewItem = url as NSURL
    }
}
