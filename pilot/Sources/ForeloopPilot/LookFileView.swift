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
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Import or Export Look", style: style)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Look File", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    WorkspaceMenuPicker(label: "File format", selection: $format,
                                        options: LookFile.Format.allCases.map { .init(value: $0, title: $0.rawValue) },
                                        style: style)
                        .fixedSize().disabled(busy)
                    Button("Choose Look File…", action: choose).disabled(busy)
                    Spacer()
                }
                if let preview {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(fileName ?? preview.format.rawValue).lineLimit(1).font(style.uiFont(size: 12, weight: .semibold))
                        Text("Foreloop terminal")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Color(hex: preview.look.foreground))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: preview.look.background), in: .rect(cornerRadius: style.controlRadius))
                        if let palette = preview.look.ansiPalette {
                            HStack(spacing: 3) {
                                ForEach(Array(palette.enumerated()), id: \.offset) { index, shade in
                                    RoundedRectangle(cornerRadius: style.controlRadius).fill(Color(hex: shade)).frame(height: 12)
                                        .accessibilityLabel("ANSI \(index), \(shade)")
                                }
                            }
                        }
                        Text("Text contrast · \(preview.look.contrast.formatted(.number.precision(.fractionLength(2)))):1")
                            .font(style.uiFont(size: 11.5))
                            .foregroundStyle(preview.look.contrast >= 4.5 ? style.secondary : style.alert)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            rule
            HStack {
                if let error { Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(2) }
                Spacer()
                Button("Export Current Look…", action: export).disabled(busy)
                Button("Apply Look") {
                    if let preview { model.look = preview.look; close() }
                }
                .disabled(preview == nil || busy)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 550, height: 302)
        .onChange(of: format) { _, _ in preview = nil; error = nil }
        .onExitCommand(perform: close)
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

    private func close() { if !busy { model.workspaceSheet = nil } }
    private var rule: some View { SurfaceRule(style: style) }
}
