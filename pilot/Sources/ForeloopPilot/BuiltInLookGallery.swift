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
            GeometryReader { area in
                let roomy = area.size.height >= 320
                WorkspaceScroll {
                    VStack(alignment: .leading, spacing: style.gaps.group) {
                        HStack(alignment: .top, spacing: Gap.inside) {
                            ForEach(LookPreset.allCases) { preset in
                                swatch(preset, height: roomy ? 64 : Height.control)
                            }
                        }
                        terminalPreview(height: roomy ? area.size.height - 168 : 72, roomy: roomy)
                        if style.layout != .workstation {
                            SheetNote(InterfaceLanguage.format("%@ keeps its layout colours. This preview shows the built-in palette.", style.layout.name))
                        }
                    }
                    .padding(style.gaps.group)
                }
            }
            WorkspaceRule(.frame)
            HStack(spacing: Gap.close) {
                Spacer(minLength: 0)
                WorkspaceButton("Cancel", action: dismiss).accessibilityIdentifier("looks.gallery.back")
                WorkspaceButton("Apply Look", role: .primary) {
                    model.applyBuiltInLook(selection)
                    dismiss()
                }
                .disabled(candidate == model.look)
                .accessibilityIdentifier("looks.gallery.apply")
            }
            .padding(.horizontal, style.gaps.group).frame(height: Height.header)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
    }

    private func swatch(_ preset: LookPreset, height: CGFloat) -> some View {
        let sample = WorkspaceLook(preset)
        let chosen = selection == preset
        return Button { preview(preset) } label: {
            VStack(alignment: .leading, spacing: Gap.tight) {
                HStack(spacing: Gap.hair) {
                    Text("Aa").font(style.monoFont(.title, weight: .medium))
                        .foregroundStyle(Color(hex: sample.foreground))
                    Rectangle().fill(Color(hex: sample.cursorColor)).frame(width: 5, height: 12)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Gap.close).frame(height: height)
                .background(Color(hex: sample.background), in: style.controlOutline)
                .overlay { style.controlOutline
                    .strokeBorder(chosen ? style.focus : style.border, lineWidth: chosen ? LineWeight.strong : LineWeight.rule) }
                Text(preset.name).font(style.uiFont(.label, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? style.ink : style.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceBareStyle())
        .accessibilityLabel(InterfaceLanguage.format("Preview %@", preset.name))
        .accessibilityValue(preset == model.look.preset ? InterfaceLanguage.text("Current preset") : "")
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
        .accessibilityIdentifier("looks.gallery.\(preset.rawValue)")
    }

    private func terminalPreview(height: CGFloat, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            Text(selection.name).font(style.uiFont(.text, weight: .semibold))
            VStack(alignment: .leading, spacing: Gap.tight) {
                if roomy {
                    Text("$ git branch --show-current")
                    Text("main")
                }
                Text("$ git status --short")
                Text(" M  README.md")
                    .foregroundStyle(Color(hex: candidate.selectionForeground))
                    .padding(.horizontal, Gap.hair).background(Color(hex: candidate.selectionBackground))
                HStack(spacing: Gap.close) {
                    Text("$")
                    Rectangle().fill(Color(hex: candidate.cursorColor)).frame(width: 7, height: 13)
                }
            }
            .font(NSFont(name: candidate.font, size: candidate.fontSize).map { Font($0) }
                  ?? .system(size: candidate.fontSize, design: .monospaced))
            .foregroundStyle(Color(hex: candidate.foreground))
            .padding(Gap.inside).frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .background(Color(hex: candidate.background), in: style.controlOutline)
            .overlay { style.controlOutline.strokeBorder(style.border, lineWidth: LineWeight.rule) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.format("Terminal colour preview for %@", selection.name))
        }
    }

}
