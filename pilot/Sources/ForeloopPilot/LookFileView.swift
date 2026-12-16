import ForeloopCore
import SwiftUI
import UniformTypeIdentifiers

struct LookFileView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var format: LookFile.Format = .foreloop
    @State private var preview: LookFile.Preview?
    @State private var fileName: String?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        SheetFrame("Import or Export Look", icon: .looks, width: \.form, height: 340, onClose: close) {
            VStack(alignment: .leading, spacing: style.gaps.group) {
                HStack(spacing: Gap.close) {
                    WorkspacePicker(label: "File format", selection: $format, options: LookFile.Format.allCases.map { .init(value: $0, title: $0.rawValue) }, showsLabel: true)
                    Spacer(minLength: 0)
                    WorkspaceButton("Choose Look File…", action: choose)
                }
                .disabled(busy)
                if let preview {
                    VStack(alignment: .leading, spacing: Gap.close) {
                        Text(verbatim: fileName ?? preview.format.rawValue).lineLimit(1).truncationMode(.middle).font(style.uiFont(.text, weight: .medium))
                        Text(verbatim: InterfaceLanguage.text("Foreloop terminal"))
                            .font(style.monoFont(.text))
                            .foregroundStyle(Color(hex: preview.look.foreground))
                            .padding(Gap.inside)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: preview.look.background), in: style.controlOutline)
                        if let palette = preview.look.ansiPalette {
                            HStack(spacing: Gap.hair) {
                                ForEach(Array(palette.enumerated()), id: \.offset) { index, shade in
                                    style.controlOutline.fill(Color(hex: shade)).frame(height: Gap.inside)
                                        .accessibilityLabel("ANSI \(index), \(shade)")
                                }
                            }
                        }
                        SheetNote(InterfaceLanguage.format("Text contrast · %@", preview.look.contrast.formatted(.number.precision(.fractionLength(2))) + ":1"),
                                  alert: preview.look.contrast < 4.5)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(style.gaps.group)
        } foot: {
            SheetStatus(error, alert: true)
            WorkspaceButton("Export Current Look…", action: export).disabled(busy)
            WorkspaceButton("Apply Look", role: .primary) {
                if let preview { model.look = preview.look; close() }
            }
            .disabled(preview == nil || busy)
        }
        .onChange(of: format) { _, _ in preview = nil; error = nil }
    }

    private func choose() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Preview"
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let file = panel.url { load(file) }
        }
    }

    private func load(_ file: URL) {
        let current = model.look
        let format = format
        busy = true
        error = nil
        preview = nil
        Task {
            defer { busy = false }
            do {
                preview = try await Task.detached { try LookFile.read(file, format: format, current: current) }.value
                fileName = file.lastPathComponent
            } catch {
                self.error = "Couldn’t read this Look file in the selected format."
            }
        }
    }

    private func export() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Foreloop Look.json"
        panel.allowedContentTypes = [.json]
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try LookFile.export(model.look, to: url)
                error = nil
            } catch {
                self.error = "Couldn’t export the current Look."
            }
        }
    }

    private func close() { if !busy { model.closeSheet() } }
}
