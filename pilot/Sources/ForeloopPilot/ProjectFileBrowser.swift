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
            HStack(spacing: Gap.close) {
                CapsaGlyph(icon: git == nil ? .folder : .gitFolder, size: style.glyphs.control).foregroundStyle(style.secondary)
                Text(verbatim: project.name).font(embedded ? style.uiFont(.text, weight: .medium) : style.titleFont(.title))
                    .lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader).help(project.path)
                Spacer(minLength: Gap.tight)
                WorkspaceIconButton(icon: .refresh, label: "Refresh Project Files") { Task { await reload() } }
                if !embedded { WorkspaceIconButton(icon: .close, label: "Close Project Files", action: model.closeProjectFiles) }
            }
            .padding(.leading, style.gaps.group).padding(.trailing, Gap.close).frame(height: Height.bar)
            rule
            WorkspaceScroll {
                LazyVStack(spacing: 0) {
                    ForEach(rows(in: "")) { row in fileRow(row) }
                }
                .padding(.vertical, Gap.close)
            }
            if isLoading || error != nil {
                SheetNote(error ?? "Reading files…", alert: error != nil)
                    .padding(.horizontal, style.gaps.group).padding(.bottom, Gap.close).frame(maxWidth: .infinity, alignment: .leading)
            } else if folders[""]?.isEmpty == true {
                LayoutEmptyState(category: .files, message: "No files", style: style)
            }
            rule
            HStack(spacing: Gap.close) {
                Spacer(minLength: 0)
                WorkspaceButton("Quick Look") { if let selected { showPreview(selected) } }.disabled(selected?.isDirectory != false)
                WorkspaceButton("Insert Path", role: .primary) { if let selected { model.insertProjectFile(selected, from: project) } }
                    .disabled(selected == nil || model.activeSpace.terminalState == nil)
            }
            .padding(.leading, style.gaps.group)
            // The window's own grip sits in this corner.
            .padding(.trailing, style.gaps.section)
            .frame(height: Height.header)
        }
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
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
        let open = expanded.contains(file.id)
        return Button { select(file) } label: {
            HStack(spacing: Gap.close) {
                // A file's name starts where a folder's does.
                CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundStyle(style.secondary).opacity(file.isDirectory ? 1 : 0)
                CapsaGlyph(icon: icon(for: file), size: style.glyphs.inline).foregroundStyle(style.secondary)
                Text(verbatim: file.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: Gap.hair)
                if let code = git?.files[file.relativePath] {
                    GitStateLabel(code: code)
                }
            }
            .padding(.leading, CGFloat(min(row.indent, 8)) * Gap.inside)
        }
        .buttonStyle(WorkspaceRowStyle(selected: selected == file))
        .accessibilityAddTraits(selected == file ? .isSelected : [])
        .accessibilityValue(file.isDirectory ? InterfaceLanguage.text(open ? "Expanded" : "Collapsed") : "")
        .help(file.relativePath)
        .onDrag { NSItemProvider(object: file.url as NSURL) }
        .contextMenu {
            if !file.isDirectory { Button(InterfaceLanguage.text("Quick Look")) { showPreview(file) } }
            Button(InterfaceLanguage.text("Insert Path")) { model.insertProjectFile(file, from: project) }
                .disabled(model.activeSpace.terminalState == nil)
            if !file.isDirectory {
                Button(InterfaceLanguage.text("Include in Handoff")) { include(file) }
                Divider()
                Button(InterfaceLanguage.text("Move to Trash…"), role: .destructive) { model.queueTrashApproval(file, project: project) }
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

    private var rule: some View { WorkspaceRule(.frame) }
}

struct ProjectFilePreview: View {
    let file: ProjectFiles.Entry
    let style: WorkspaceStyle
    let close: () -> Void

    var body: some View {
        SheetFrame(file.name, icon: .file, onClose: close) { ProjectQuickLook(url: file.url) }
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
