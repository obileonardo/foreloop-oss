import ForeloopCore
import GhosttyTerminal
import SwiftUI

struct TerminalTabsBar: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                            tabButton(tab, position: index + 1).id(tab.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: space.activeTabID, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
            Button(InterfaceLanguage.text("New Tab"), action: model.newTab)
                .quietButton(style)
                .fixedSize()
        }
        .font(style.uiFont(size: 12, weight: .medium))
        .foregroundStyle(style.ink)
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(style.consoleReadout)
        .overlay(alignment: .bottom) { Rectangle().fill(style.border).frame(height: 1) }
    }

    private func tabButton(_ tab: TerminalTab, position: Int) -> some View {
        let selected = tab.id == space.activeTabID
        let folder = space.folderLabel(for: tab.selectedPaneID, among: space.tabs.map(\.selectedPaneID))
        return HStack(spacing: 3) {
            Button { model.selectTab(tab.id) } label: {
                Text(verbatim: tab.name ?? "\(folder) \(position)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 7)
                    .frame(maxWidth: 210)
                    .frame(height: 28)
                    .contentShape(Rectangle())
            }
            .quietButton(style)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .tabPreview(tab, in: space, model: model)
            .draggable(tab.id.uuidString)
            WorkspaceIconButton(icon: .close, label: "Close tab \(position)", style: style, size: 24) {
                model.closeTab(tab.id)
            }
        }
        .padding(.trailing, 3)
        .foregroundStyle(selected ? style.ink : style.secondary)
        .background(selected ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
        .overlay(alignment: .bottom) {
            if selected { Rectangle().fill(style.focus).frame(height: 1).allowsHitTesting(false) }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let token = items.first, let source = UUID(uuidString: token) else { return false }
            return space.moveTab(source, to: tab.id)
        }
    }
}

struct TerminalPaneBar: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        let panes = space.activeTab?.layout.paneIDs ?? []
        HStack(spacing: 8) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(Array(panes.enumerated()), id: \.element) { index, id in
                            PaneButton(space: space, model: model, style: style,
                                       id: id, index: index, panes: panes).id(id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: space.activePane?.id, initial: true) { _, selection in
                    if let selection { reader.scrollTo(selection, anchor: .center) }
                }
            }
            if space.zoomedPaneID == nil {
                Button(space.floatingPane == nil ? "Float Pane" : "Dock Pane", action: model.togglePaneFloat)
                    .quietButton(style).fixedSize()
            }
            if space.floatingPane == nil {
                Button(space.zoomedPaneID == nil ? "Zoom Pane" : "Restore Panes", action: model.togglePaneZoom)
                    .quietButton(style).fixedSize()
            }
        }
        .padding(.horizontal, 8).frame(height: 31)
        .font(style.uiFont(size: 11, weight: .medium))
        .background(style.consoleReadout)
        .overlay(alignment: .bottom) { Rectangle().fill(style.border).frame(height: 1) }
    }
}

private struct PaneButton: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let style: WorkspaceStyle
    let id: UUID
    let index: Int
    let panes: [UUID]
    @State private var started = false
    @GestureState private var dragging = false

    var body: some View {
        let selected = space.activeTab?.selectedPaneID == id
        let folder = space.activeTab?.paneNames?[id] ?? space.folderLabel(for: id, among: panes)
        Button { model.focusPane(id) } label: {
            HStack(spacing: 5) {
                CapsaGlyph(icon: .terminal, style: style.look.icons, size: 13)
                Text(verbatim: "\(index + 1)  \(folder)").lineLimit(1).truncationMode(.middle).frame(maxWidth: 154)
            }
            .padding(.horizontal, 7).frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? style.ink : style.secondary)
        .background(selected ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
        .overlay(alignment: .bottom) {
            if selected { Rectangle().fill(style.focus).frame(height: 1).allowsHitTesting(false) }
        }
        .accessibilityLabel("Pane \(index + 1), \(folder)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(space.floatingPane != nil ? "Select a pane. Dock before rearranging." : space.zoomedPaneID == nil ? "Drag to an edge to move, or the center to swap." : "Select a pane to restore the split.")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { space.paneButtons[id] = $0 }
        .simultaneousGesture(drag)
        .onChange(of: dragging) { _, active in
            if !active { finishDrag() }
        }
        .onDisappear {
            space.paneButtons[id] = nil
            finishDrag()
        }
        .contextMenu {
            if space.zoomedPaneID == nil && space.floatingPane == nil {
                PaneMoveCommands(space: space, model: model, source: id)
            }
        }
    }

    // A local gesture never creates a pasteboard payload or competes with Finder drops.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .updating($dragging) { _, held, _ in held = true }
            .onChanged { value in
                guard space.zoomedPaneID == nil, space.floatingPane == nil, model.activeSpace === space, model.canChangeSpacePair else { return }
                if !started {
                    model.dismissTabPreview()
                    started = true
                    space.draggingPane = id
                }
                // Escape clears the source for the rest of this drag.
                guard space.draggingPane == id else { return }
                let next = space.paneDrop(id, at: value.location)
                if space.paneDropPreview != next { space.paneDropPreview = next }
            }
            .onEnded { value in
                defer { finishDrag() }
                guard space.draggingPane == id, let drop = space.paneDrop(id, at: value.location) else { return }
                model.movePane(drop, in: space)
            }
    }

    private func finishDrag() {
        if space.draggingPane == id { space.cancelPaneDrag() }
        started = false
    }
}

struct PaneCommands: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime

    var body: some View {
        Menu("Go to Pane") {
            ForEach(space.paneDestinations) { destination in
                Button(destination.title) {
                    model.selectPreviewPane(destination.id, tab: destination.tab, in: space)
                }
            }
        }
        .disabled(!model.canChangeSpacePair || space.tabs.isEmpty)
        if let tab = space.activeTab, tab.layout.paneIDs.count > 1, model.workspaceMode != .focus {
            Menu("Move Pane") {
                PaneMoveCommands(space: space, model: model, source: tab.selectedPaneID)
            }
            .disabled(!model.canChangeSpacePair || space.zoomedPaneID != nil || space.floatingPane != nil)
            if space.zoomedPaneID == nil {
                Button(space.floatingPane == nil ? "Float Pane" : "Dock Pane", action: model.togglePaneFloat)
                    .disabled(!model.canChangeSpacePair)
            }
            if space.floatingPane == nil {
                Button(space.zoomedPaneID == nil ? "Zoom Pane" : "Restore Panes", action: model.togglePaneZoom)
                    .disabled(!model.canChangeSpacePair)
            }
        }
    }
}

struct PaneMoveCommands: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let source: UUID

    var body: some View {
        ForEach(space.moveTargets(from: source)) { target in
            Menu(target.title) {
                ForEach(target.placements, id: \.self) { placement in
                    Button(placement.rawValue) {
                        if let drop = space.paneDrop(source, to: target.id, placement: placement) {
                            model.movePane(drop, in: space)
                        }
                    }
                }
            }
        }
    }
}

private struct FloatingPaneTitle: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let style: WorkspaceStyle
    let id: UUID
    let size: CGSize
    @State private var origin: FloatingPane?
    @GestureState private var dragging = false

    var body: some View {
        let folder = space.folderLabel(for: id, among: space.activeTab?.layout.paneIDs ?? [])
        HStack(spacing: 8) {
            Text(verbatim: folder)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityLabel("Floating pane, \(folder)")
                .help("Drag to move this pane")
                .onTapGesture { focus() }
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .updating($dragging) { _, held, _ in held = true }
                    .onChanged { value in
                        guard space.floatingPane?.id == id, model.canChangeSpacePair else { return }
                        if origin == nil {
                            focus()
                            origin = space.floatingPane
                        }
                        space.floatingPane = origin?.moved(by: value.translation, in: size)
                    })
                .onChange(of: dragging) { _, active in if !active { origin = nil } }
            Button("Dock") {
                focus()
                if model.activeSpace === space { model.togglePaneFloat() }
            }
            .quietButton(style).fixedSize()
        }
        .font(style.uiFont(size: 11, weight: .medium))
        .foregroundStyle(style.ink)
        .padding(.horizontal, 10)
        .frame(height: FloatingPane.header)
        .background(style.consoleReadout)
        .overlay(alignment: .bottom) { Rectangle().fill(style.border).frame(height: 1).allowsHitTesting(false) }
    }

    private func focus() {
        if model.activeSpace !== space { model.selectSpace(id: space.id) }
        if model.activeSpace === space { model.focusPane(id) }
    }
}

struct SpaceTerminals: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let visible: Bool
    let focused: Bool
    let style: WorkspaceStyle
    let mode: WorkspaceMode

    var body: some View {
        GeometryReader { geometry in
            let frames = paneFrames(in: geometry.size)
            let activeIDs = space.visiblePaneIDs(in: mode)
            ZStack {
                // Ghostty draws over the layout's own glass. Paint only the
                // one-point gaps, never the backdrop behind transparent panes.
                if visible && activeIDs.count > 1 {
                    Path { dividers in
                        for id in activeIDs {
                            guard id != space.floatingPane?.id, let frame = frames[id] else { continue }
                            if frame.minX > 0 {
                                dividers.addRect(CGRect(x: frame.minX - 1, y: frame.minY, width: 1, height: frame.height))
                            }
                            if frame.minY > 0 {
                                dividers.addRect(CGRect(x: frame.minX, y: frame.minY - 1, width: frame.width, height: 1))
                            }
                        }
                    }
                    .fill(style.border).allowsHitTesting(false)
                }
                ForEach(space.panes) { pane in
                    let frame = frames[pane.id] ?? CGRect(origin: .zero, size: geometry.size)
                    let paneVisible = visible && activeIDs.contains(pane.id)
                    let floated = space.floatingPane?.id == pane.id
                    VStack(spacing: 0) {
                        TerminalSurfaceView(context: pane.state)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .anchorPreference(key: DrawingAnchors.self, value: .bounds) { bounds in
                                style.chrome == .controlPanel && focused && paneVisible && pane.id == space.activePane?.id
                                    ? [.activePane: bounds] : [:]
                            }
                    }
                        .frame(width: frame.width, height: max(0, frame.height - (floated ? FloatingPane.header : 0)))
                        .overlay(alignment: .bottom) {
                            if paneVisible && focused && pane.id == space.activePane?.id && !model.showSpaceOverview {
                                SelectionReplyBar(selection: pane.selection, pane: pane,
                                                  name: space.definition.name, style: style)
                            }
                        }
                        .clipped()
                        .padding(.top, floated ? FloatingPane.header : 0)
                        .background {
                            if floated { style.terminal }
                        }
                        .overlay(alignment: .top) {
                            if floated {
                                FloatingPaneTitle(space: space, model: model, style: style, id: pane.id, size: geometry.size)
                            }
                        }
                        .overlay {
                            if paneVisible && activeIDs.count > 1 && pane.id == space.activePane?.id {
                                Rectangle().strokeBorder(style.focus.opacity(0.75), lineWidth: 1)
                                    .allowsHitTesting(false)
                            } else if floated {
                                Rectangle().strokeBorder(style.border).allowsHitTesting(false)
                            }
                        }
                        .position(x: frame.midX, y: frame.midY)
                        .zIndex(floated ? 1 : 0)
                        .opacity(paneVisible ? 1 : 0)
                        .allowsHitTesting(paneVisible)
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(!paneVisible)
                }
                if focused && visible, let drop = space.paneDropPreview {
                    Rectangle()
                        .fill(style.focus.opacity(0.16))
                        .overlay(Rectangle().strokeBorder(style.focus, lineWidth: 2))
                        .overlay {
                            Text(drop.placement.rawValue)
                                .font(style.uiFont(size: 12, weight: .semibold))
                                .foregroundStyle(style.ink)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
                        }
                        .frame(width: drop.frame.width, height: drop.frame.height)
                        .position(x: drop.frame.midX, y: drop.frame.midY)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { space.terminalBounds = $0 }
        }
    }

    private func paneFrames(in size: CGSize) -> [UUID: CGRect] {
        let bounds = CGRect(origin: .zero, size: size)
        var frames: [UUID: CGRect] = [:]
        for tab in space.tabs {
            if tab.id == space.activeTabID, let pane = space.floatingPane, let others = tab.layout.removing(pane.id) {
                others.place(in: bounds, frames: &frames)
                frames[pane.id] = pane.frame(in: size)
            } else {
                tab.layout.place(in: bounds, frames: &frames)
            }
        }
        if mode == .focus || space.zoomedPaneID != nil, let pane = space.activePane {
            frames[pane.id] = bounds
        }
        return frames
    }
}

extension SpaceRuntime {
    func visiblePaneIDs(in mode: WorkspaceMode) -> Set<UUID> {
        if mode == .focus || zoomedPaneID != nil { return activePane.map { [$0.id] } ?? [] }
        return Set(activeTab?.layout.paneIDs ?? [])
    }
}
