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
            // Level with the tab strip beside it, so one line runs across both.
            HStack(spacing: Gap.close) {
                Text(verbatim: InterfaceLanguage.text("Sessions")).font(style.titleFont(.title)).textCase(style.capitalKeys ? .uppercase : nil)
                    .lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                WorkspaceIconButton(icon: .close, label: "Hide Sessions", size: .small, action: close)
            }
            .padding(.leading, Gap.inside).padding(.trailing, Gap.close).frame(height: Height.row)
            .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
            ScrollView {
                VStack(alignment: .leading, spacing: style.gaps.group) {
                    ForEach(model.spaces) { space in
                        SessionGroup(space: space, model: model, style: style) {
                            if overlaysTerminal { close() }
                        }
                    }
                }
                .padding(.vertical, Gap.inside)
            }
            WorkspaceRule(.quiet)
            Text(InterfaceLanguage.text("Double-click a name to change it."))
                .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(Gap.inside)
        }
        .frame(width: width)
        .background {
            if style.onCRT { CRTGlass(strength: 0).opacity(overlaysTerminal ? 1 : Light.half) }
            else { style.sidebar }
        }
        .overlay {
            if style.layout == .workstation { DrawingFrame(style: style) }
            if style.layout == .silo { SiloCornerTicks(color: style.ink, length: 9).padding(LineWeight.rule) }
        }
        .accessibilityIdentifier("sessions.drawer")
        .overlay(alignment: .trailing) {
            WorkspaceRule(.frame, vertical: true).padding(.leading, Gap.close)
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
    @State private var renaming: UUID?

    private func resumeOption(_ id: UUID, _ choice: QuitRecovery.ResumeChoice, _ label: String) -> some View {
        Toggle(InterfaceLanguage.text(label), isOn: Binding(
            get: { (model.paneResumeChoices[id] ?? .automatic) == choice },
            set: { selected in
                guard selected else { return }
                model.paneResumeChoices[id] = choice
                model.refreshAgentCheckpoint()
            }
        ))
    }

    var body: some View {
        if !space.tabs.isEmpty {
            VStack(alignment: .leading, spacing: Gap.hair) {
                HStack(spacing: Gap.close) {
                    SpaceMark(spaceID: space.id, size: style.glyphs.control, iconStyle: style.look.icons)
                    Text(space.definition.name).font(style.uiFont(.label, weight: .semibold)).lineLimit(1)
                }
                    .foregroundStyle(style.secondary).padding(.horizontal, Gap.inside).padding(.bottom, Gap.tight)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                    row(space.title(of: tab), position: index + 1, tab: tab, pane: nil)
                    // A tab with one pane is that pane: it is listed once.
                    ForEach(Array((tab.layout.paneIDs.count > 1 ? tab.layout.paneIDs : []).enumerated()), id: \.element) { number, id in
                        row(tab.paneNames?[id] ?? InterfaceLanguage.format("Pane %@", String(number + 1)), tab: tab, pane: id)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ title: String, position: Int? = nil, tab: TerminalTab, pane: UUID?) -> some View {
        let selected = model.activeSpaceID == space.id && space.activeTabID == tab.id && (pane == nil || tab.selectedPaneID == pane)
        let rename = InterfaceLanguage.text(pane == nil ? "Rename Tab…" : "Rename Pane…")
        if renaming == (pane ?? tab.id) {
            SessionNameField(name: pane.map { tab.paneNames?[$0] ?? "" } ?? tab.name ?? "") { name in
                if let name { space.renameSession(name, tab: tab.id, pane: pane) }
                renaming = nil
                model.restoreAfterSheet()
            }
            .frame(minHeight: Height.row)
            .padding(.leading, pane == nil ? 0 : style.gaps.group)
        } else {
            Button {
                if model.showSpaceOverview { model.closeSpaceOverview() }
                guard model.canChangeSpacePair else { return }
                if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
                model.selectPreviewPane(pane ?? tab.selectedPaneID, tab: tab.id, in: space)
                selectedSession()
            } label: {
                HStack(spacing: Gap.close) {
                    if let position {
                        Text(verbatim: "\(position)").font(style.monoFont(.label)).foregroundStyle(style.secondary)
                    } else {
                        CapsaGlyph(icon: .terminal, size: style.glyphs.inline).foregroundStyle(style.secondary)
                    }
                    Text(verbatim: title).lineLimit(1).truncationMode(.middle)
                }
            }
            .buttonStyle(WorkspaceRowStyle(selected: selected && pane == nil || selected && tab.layout.paneIDs.count > 1))
            .accessibilityIdentifier("sessions.row." + (pane ?? tab.id).uuidString)
            .simultaneousGesture(TapGesture(count: 2).onEnded { renaming = pane ?? tab.id })
            .contextMenu {
                Button(rename) { renaming = pane ?? tab.id }
                if let id = pane ?? (tab.layout.paneIDs.count == 1 ? tab.selectedPaneID : nil),
                   space.panes.contains(where: { $0.id == id && $0.runsAgent }) {
                    Menu(InterfaceLanguage.text("When reopening")) {
                        resumeOption(id, .automatic, "Automatic")
                        resumeOption(id, .exact, "Exact conversation or fresh")
                        resumeOption(id, .fresh, "Always start fresh")
                    }
                }
            }
            .accessibilityLabel(InterfaceLanguage.format(pane == nil ? "Tab %@" : "Pane %@", title))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction(named: Text(rename)) { renaming = pane ?? tab.id }
            .padding(.leading, pane == nil ? 0 : style.gaps.group)
        }
    }
}
