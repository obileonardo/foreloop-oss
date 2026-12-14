import ForeloopCore
import SwiftUI

struct SessionsSidebar: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let width: CGFloat
    let maximum: CGFloat
    @Binding var preferred: Double
    let overlaysTerminal: Bool
    let close: () -> Void
    @State private var initialWidth: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if style.layout == .silo {
                    HStack(spacing: 7) {
                        CapsaGlyph(icon: .sidebar, style: style.look.icons, size: 16)
                        Text(InterfaceLanguage.text("Sessions").uppercased())
                            .font(SiloType.display(13, .bold)).tracking(1.2)
                            .lineLimit(1).minimumScaleFactor(0.85).accessibilityAddTraits(.isHeader)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .background { SiloHeaderBandFill(theme: style.siloTheme) }
                } else {
                    SurfaceTitle(InterfaceLanguage.text("Sessions"), style: style, size: 15, icon: .sidebar)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                WorkspaceIconButton(icon: .close, label: InterfaceLanguage.text("Hide Sessions"), style: style, size: 25, action: close)
            }
            .padding(.horizontal, 12).frame(height: 43)
            SurfaceRule(style: style)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.spaces) { space in
                        SessionGroup(space: space, model: model, style: style) {
                            if overlaysTerminal { close() }
                        }
                    }
                }
                .padding(.vertical, 12).padding(.horizontal, 9)
            }
            SurfaceRule(style: style)
            Text(InterfaceLanguage.text("Right-click a tab or pane to rename it."))
                .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
        .frame(width: width)
        .background {
            if style.onCRT { CRTGlass(strength: 0).opacity(overlaysTerminal ? 1 : 0.48) }
            else { style.sidebar }
        }
        .overlay {
            if style.layout == .workstation { DrawingFrame(style: style) }
            if style.layout == .silo { SiloCornerTicks(color: style.ink, length: 9).padding(1) }
        }
        .accessibilityIdentifier("sessions.drawer")
        .overlay(alignment: .trailing) {
            Rectangle().fill(style.rim).frame(width: 1).padding(.leading, 8)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        if initialWidth == nil { initialWidth = width }
                        resize((initialWidth ?? width) + drag.translation.width)
                    }
                    .onEnded { _ in initialWidth = nil })
                .accessibilityElement()
                .accessibilityLabel(InterfaceLanguage.text("Sessions sidebar width"))
                .accessibilityValue(InterfaceLanguage.format("%@ points", String(Int(width))))
                .accessibilityAdjustableAction { resize(width + ($0 == .increment ? 16 : -16)) }
        }
        .foregroundStyle(style.ink)
    }

    private func resize(_ next: CGFloat) {
        preferred = min(max(200, next), maximum)
    }
}

private struct SessionGroup: View {
    @ObservedObject var space: SpaceRuntime
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let selectedSession: () -> Void
    @State private var editing = false
    @State private var targetTab: UUID?
    @State private var targetPane: UUID?
    @State private var name = ""

    var body: some View {
        if !space.tabs.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    SpaceMark(spaceID: space.id, size: 15, iconStyle: style.look.icons)
                    Text(space.definition.name).font(style.uiFont(size: 12, weight: .semibold)).lineLimit(1)
                }
                    .foregroundStyle(style.secondary).padding(.horizontal, 6).padding(.bottom, 3)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                    let folder = space.folderLabel(for: tab.selectedPaneID, among: space.tabs.map(\.selectedPaneID))
                    row(tab.name ?? "\(index + 1)  \(folder)", tab: tab, pane: nil)
                    ForEach(Array(tab.layout.paneIDs.enumerated()), id: \.element) { number, id in
                        row(tab.paneNames?[id] ?? InterfaceLanguage.format("Pane %@", String(number + 1)), tab: tab, pane: id)
                    }
                }
            }
            .alert(targetPane == nil ? InterfaceLanguage.text("Rename Tab") : InterfaceLanguage.text("Rename Pane"), isPresented: $editing) {
                TextField(InterfaceLanguage.text("Name"), text: $name)
                Button(InterfaceLanguage.text("Cancel"), role: .cancel) {}
                Button(InterfaceLanguage.text("Save")) {
                    if let targetTab { space.renameSession(name, tab: targetTab, pane: targetPane) }
                }.disabled(!TerminalTab.validName(name))
            } message: {
                Text(InterfaceLanguage.text("Use up to 64 characters. Clear the name to restore the default. Names are saved with your local layout."))
            }
            .onChange(of: editing) { _, isEditing in
                if !isEditing { model.restoreAfterSheet() }
            }
        }
    }

    private func row(_ title: String, tab: TerminalTab, pane: UUID?) -> some View {
        let selected = model.activeSpaceID == space.id && space.activeTabID == tab.id && tab.selectedPaneID == pane
        let rename = pane == nil ? InterfaceLanguage.text("Rename Tab…") : InterfaceLanguage.text("Rename Pane…")
        let action = {
            targetTab = tab.id
            targetPane = pane
            name = pane.map { tab.paneNames?[$0] ?? "" } ?? tab.name ?? ""
            editing = true
        }
        return Button {
            if model.showSpaceOverview { model.closeSpaceOverview() }
            guard model.canChangeSpacePair else { return }
            if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
            model.selectPreviewPane(pane ?? tab.selectedPaneID, tab: tab.id, in: space)
            selectedSession()
        } label: {
            HStack(spacing: 7) {
                CapsaGlyph(icon: pane == nil ? .folder : .terminal, style: style.look.icons, size: 13)
                Text(verbatim: title).font(style.uiFont(size: 12, weight: pane == nil ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .foregroundStyle(selected ? style.ink : pane == nil ? style.ink : style.secondary)
            .background(selected ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(style.focus).frame(width: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .surfaceFocusRing(style)
        .accessibilityIdentifier("sessions.row." + (pane ?? tab.id).uuidString)
        .contextMenu { Button(rename, action: action) }
        .accessibilityLabel(InterfaceLanguage.format(pane == nil ? "Tab %@" : "Pane %@", title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: Text(rename), action)
        .padding(.leading, pane == nil ? 0 : 15)
    }
}
