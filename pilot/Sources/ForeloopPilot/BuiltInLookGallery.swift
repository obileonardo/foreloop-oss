import AppKit
import ForeloopCore
import SwiftUI

struct BuiltInLookGallery: View {
    @ObservedObject var model: PilotModel
    let selection: LookPreset
    let style: WorkspaceStyle
    let preview: (LookPreset) -> Void
    let dismiss: () -> Void

    private var candidate: WorkspaceLook { model.builtInLook(selection) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SurfaceTitle("Built-in Looks", style: style, size: 15)
                .padding(.horizontal, 18).frame(height: 42)
            SurfaceRule(style: style)
            GeometryReader { area in
                let roomy = area.size.height >= 320
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(LookPreset.allCases) { preset in
                                swatch(preset, height: roomy ? 60 : 32)
                            }
                        }
                        terminalPreview(height: roomy ? area.size.height - 164 : 72, roomy: roomy)
                        if style.layout != .workstation {
                            Text("\(style.layout.name) keeps its layout colours. This preview shows the built-in palette.")
                                .font(style.surfaceFont(size: 11.5)).foregroundStyle(style.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                }
            }
            SurfaceRule(style: style)
            HStack {
                Button("Back", action: dismiss).accessibilityIdentifier("looks.gallery.back")
                Spacer()
                Button("Apply Look") {
                    model.applyBuiltInLook(selection)
                    dismiss()
                }
                .disabled(candidate == model.look)
                .accessibilityIdentifier("looks.gallery.apply")
            }
            .padding(.horizontal, 18).frame(height: 46)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(style.ink)
    }

    private func swatch(_ preset: LookPreset, height: CGFloat) -> some View {
        let sample = WorkspaceLook(preset)
        let chosen = selection == preset
        return Button { preview(preset) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 3) {
                    Text("Aa").font(.system(size: 16, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(hex: sample.foreground))
                    Rectangle().fill(Color(hex: sample.cursorColor)).frame(width: 5, height: 12)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).frame(height: height)
                .background(Color(hex: sample.background), in: .rect(cornerRadius: style.controlRadius))
                .overlay { RoundedRectangle(cornerRadius: style.controlRadius)
                    .strokeBorder(chosen ? style.focus : style.border, lineWidth: chosen ? 2 : 1) }
                Text(preset.name).font(style.surfaceFont(size: 11.5, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? style.ink : style.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityLabel("Preview \(preset.name)")
        .accessibilityValue(preset == model.look.preset ? "Current preset" : "")
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
        .accessibilityIdentifier("looks.gallery.\(preset.rawValue)")
    }

    private func terminalPreview(height: CGFloat, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(selection.name).font(style.surfaceFont(size: 13, weight: .semibold))
            VStack(alignment: .leading, spacing: 5) {
                if roomy {
                    Text("$ git branch --show-current")
                    Text("main")
                }
                Text("$ git status --short")
                Text(" M  README.md")
                    .foregroundStyle(Color(hex: candidate.selectionForeground))
                    .padding(.horizontal, 3).background(Color(hex: candidate.selectionBackground))
                HStack(spacing: 6) {
                    Text("$")
                    Rectangle().fill(Color(hex: candidate.cursorColor)).frame(width: 7, height: 13)
                }
            }
            .font(NSFont(name: candidate.font, size: candidate.fontSize).map { Font($0) }
                  ?? .system(size: candidate.fontSize, design: .monospaced))
            .foregroundStyle(Color(hex: candidate.foreground))
            .padding(12).frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .background(Color(hex: candidate.background), in: .rect(cornerRadius: style.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Terminal colour preview for \(selection.name)")
        }
    }

}
