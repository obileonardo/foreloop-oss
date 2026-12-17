import ForeloopCore
import GhosttyTerminal
import SwiftUI

struct WorkspaceView: View {
    static let minimumWindowSize = NSSize(width: 1024, height: 680)

    @ObservedObject var model: PilotModel
    @AppStorage("sessions.visible", store: BuildVariant.preferences) private var sessionsVisible = false
    @AppStorage("sessions.width", store: BuildVariant.preferences) private var sessionWidth = 242.0
    @State private var windowMetrics = WindowDragRegion.Metrics()

    /// Under the scale's small-window width the page grid takes its compact steps.
    @State private var narrow = false
    private var style: WorkspaceStyle {
        var style = model.workspaceStyle
        style.compact = narrow
        return style
    }
    private var showsInstruments: Bool {
        model.workspaceLayout == .severance ? model.showInlineMeters : model.showSidebar
    }

    /// A Foreloop modal is over the window: what lies behind takes no clicks and no keyboard focus.
    private var modalOpen: Bool { model.workspaceSheet != nil || model.confirmation.map { !$0.quick } == true }

    /// SwiftUI plays a transition only on the outermost view that comes or goes, so a layout that keeps its dialogs in a
    /// container puts this on the container too. The palette is opened from the keyboard all day and never fades.
    private var modalTransition: AnyTransition { model.workspaceSheet == .commandPalette ? .identity : .surface }

    private var browsing: Bool { model.page != nil }

    /// The header and the title bar stay live over a page. Only a dialog covers them.
    private var dialogOpen: Bool { model.workspaceSheet.map { !$0.isPage } == true || model.confirmation.map { !$0.quick } == true }

    var body: some View {
        ZStack {
            windowContent
            if !style.onCRT || browsing { modalPages(topInset: titleBarHeight) }
        }
        .padding(.top, windowMetrics.topInset)
        .onGeometryChange(for: Bool.self) { DesignScale.isCompact(width: $0.size.width) } action: { narrow = $0 }
        .foregroundStyle(style.ink)
        .background(WindowBackdrop(style: style))
        .overlayPreferenceValue(TabAnchorKey.self) { anchors in
            if let preview = model.tabPreview, let anchor = anchors[preview.tab],
               let space = model.spaces.first(where: { $0.id == preview.space }),
               !modalOpen, model.canChangeSpacePair, model.terminalIsFree {
                GeometryReader { geometry in
                    if preview.keyboard {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { model.dismissTabPreview() }
                            .accessibilityHidden(true)
                    }
                    TabPanePreview(space: space, model: model, preview: preview, style: style,
                                   anchor: geometry[anchor], size: geometry.size)
                        .id(preview.tab)
                }
            }
        }
        .onChange(of: model.tabPreview) { previous, next in
            if previous?.keyboard == true && next == nil {
                DispatchQueue.main.async { model.restorePaneFocus() }
            }
        }
        .onChange(of: modalOpen) { _, open in
            if open { model.dismissTabPreview(); model.activeSpace.cancelPaneDrag() }
        }
        .onChange(of: model.activeSpaceID) { _, _ in model.dismissTabPreview() }
        .onChange(of: model.workspaceLayout) { _, _ in model.dismissTabPreview() }
        .overlayPreferenceValue(SiloLayoutAnchorKey.self) { anchor in
            if style.chrome == .siloRegister, let popover = model.siloPopover, !modalOpen {
                GeometryReader { geometry in
                    let x = anchor.map { geometry[$0].minX }
                    SiloPopoverHost(model: model, popover: popover, theme: style.siloTheme, topInset: titleBarHeight,
                                    anchorX: x)
                }
                .transition(.surface)
            }
        }
        .overlayPreferenceValue(LayoutAnchorKey.self) { anchor in
            if model.showLayoutPopover && !modalOpen, let anchor {
                GeometryReader { geometry in
                    LayoutPopoverHost(model: model, style: style, anchor: geometry[anchor],
                                      size: geometry.size, titleHeight: titleBarHeight)
                }
                .transition(.surface)
            }
        }
        .onChange(of: model.showLayoutPopover || model.siloPopover != nil) { _, open in
            if open { model.defocusTerminal() }
            else if !modalOpen, model.terminalIsFree { model.restoreAfterSheet() }
        }
        .environment(\.workspaceLayout, model.workspaceLayout)
        .environment(\.workspaceIconStyle, model.look.icons)
        .environment(\.workspaceStyle, style)
        .overlay(alignment: .top) {
            SessionSummaryStatus(flow: model.sessionSummaries, style: style, modalOpen: modalOpen)
                .padding(.top, windowMetrics.topInset + titleBarHeight + Gap.close)
        }
        .overlay {
            if let picker = model.workspaceSheet, picker.dismissesOnOutsideClick,
               model.confirmation == nil, model.pendingPastePrompt == nil {
                PickerBackdrop {
                    guard model.workspaceSheet == picker, model.confirmation == nil else { return }
                    InterfaceSounds.shared.play(.dismissPicker)
                    model.closeSheet()
                }
                .accessibilityHidden(true)
            }
        }
        .onChange(of: sessionsVisible) { _, shown in
            InterfaceSounds.shared.play(shown ? .sessions : .closeSessions)
        }
        .onChange(of: model.workspaceSheet) { old, new in
            if new != nil {
                model.showLayoutPopover = false
                model.siloPopover = nil
            }
            if old != nil, new == nil { model.restoreAfterSheet() }
        }
        .onChange(of: model.confirmation?.id) { old, new in
            if new != nil {
                model.showLayoutPopover = false
                model.siloPopover = nil
            }
            if old != nil, new == nil, model.workspaceSheet == nil { model.restoreAfterSheet() }
        }
    }

    /// Pages share the same input and accessibility path in every layout, including a question over an editor.
    @ViewBuilder private func modalPages(topInset: CGFloat = 0) -> some View {
        let question = model.confirmation.flatMap { $0.quick ? nil : $0 }
        if let sheet = model.workspaceSheet, !sheet.isPage {
            WorkspaceModal(style: style, topInset: topInset, severanceChrome: sheetChrome(for: sheet), moves: sheet != .commandPalette) {
                sheetContent(sheet).surfaceChrome(style)
            }
            .behindWorkspaceModal(question != nil)
            .opacity(style.onCRT && question != nil ? 0 : 1)
            .transition(modalTransition)
            .zIndex(1)
        }
        if let question {
            let confirmChrome = SeveranceModalChrome(
                title: "Confirm",
                icon: question.returnCancels ? .approval : .shield,
                closeLabel: "Close",
                onClose: { model.answerConfirmation(question.id, allow: false) }
            )
            WorkspaceModal(style: style, topInset: topInset, severanceChrome: confirmChrome, centered: true) {
                ModelConfirmation(model: model, question: question, style: style)
            }
            .transition(.surface)
            .zIndex(2)
        }
    }

    private func sheetChrome(for sheet: WorkspaceSheet) -> SeveranceModalChrome {
        // The same names the dialogs carry in the other layouts, where they have a header of their own.
        let (title, icon): (String, WorkspaceIcon) = switch sheet {
        case .commandPalette: ("Enter system command", .command)
        case .spacePairPicker: ("Open Space Beside", .columns)
        case .history: ("Shell History", .history)
        case .search: ("Search", .search)
        case .handoff: ("Move Project", .workflow)
        case .projectContext: ("Project Context", .file)
        case .projectMemory: ("Project Memory", .memory)
        case .filePreview: ("Quick Look", .file)
        case .skillLibrary: ("Skills Library", .skill)
        case .customSpace: ("Add Custom Space", .terminal)
        case .usageHistory: ("Usage History", .activity)
        case .commandCardDelivery: ("Send Command Card", .terminal)
        case .sessionSummary: ("Session Summary", .memory)
        case .commandActivity: ("Command Activity", .activity)
        case .projectOverview: ("Project Overview", .folder)
        case .projectTimeline: ("Project Timeline", .history)
        case .projectTranscripts: ("Project Transcripts", .file)
        case .newProject: ("New Work Method Project", .folder)
        case .globalRules: ("Global Rules", .shield)
        case .platformAccounts: ("Platform Accounts", .bot)
        case .mcpInventory: ("MCP Servers", .mcp)
        case .lookFile: ("Import or Export Look", .looks)
        case .workspaceExport: ("Export Workspace", .externalLink)
        case .diagnostics: ("Foreloop Diagnostics", .activity)
        case .projectWork: ("Work", .layers)
        case .agentActivity: ("Activity", .agentActivity)
        case .agents: ("Agents", .bot)
        case .channels: ("Channels", .channel)
        case .setup: ("Set Up Foreloop", .settings)
        case .installCLI: ("Install", .terminal)
        case .remoteHosts: ("Remote Hosts", .terminal)
        }
        return SeveranceModalChrome(
            title: title,
            icon: icon,
            closeLabel: InterfaceLanguage.format("Close %@", InterfaceLanguage.text(title)),
            onClose: {
                if sheet == .commandCardDelivery { model.closeCommandCardReview() }
                else if sheet == .sessionSummary { model.finishCurrentSummary(cancel: model.sessionSummaries.canCancel) }
                else { model.closeSheet() }
            }
        )
    }

    private var windowContent: some View {
        VStack(spacing: 0) {
            if model.workspaceMode == .studio {
                titleBar.behindWorkspaceModal(dialogOpen)
            } else {
                Color.clear.frame(height: WindowLights.bandHeight(compact: compactTitleBar))
                    .background(WindowDragRegion(compact: compactTitleBar) { windowMetrics = $0 })
                    .overlay {
                        HeaderRow {
                            HStack(spacing: Gap.close) {
                                if browsing { TerminalKey(model: model) } else {
                                    ThemeLogoMark(layout: style.layout, color: style.ink, secondary: style.secondary, size: style.glyphs.control)
                                }
                            }
                            HeaderKeys(model: model)
                            SoundControl()
                        }
                        .titleBarPlacement(style, metrics: windowMetrics, trailing: Gap.inside)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .behindWorkspaceModal(dialogOpen)
                    }
            }
            GeometryReader { _ in
                ZStack {
                    WorkspaceLayouts(model: model, style: style)
                        .behindWorkspaceModal(dialogOpen)
                        .overlayPreferenceValue(TerminalSlotKey.self) { anchor in
                            GeometryReader { geometry in
                                // The native surfaces stay mounted while chrome changes around the viewport.
                                let frame = anchor.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
                                ZStack {
                                    sessionArea(width: frame.width)
                                        .opacity(anchor != nil && !browsing ? 1 : 0)
                                        .allowsHitTesting(anchor != nil && !modalOpen)
                                        .behindWorkspaceModal(modalOpen)
                                    // In Severance, draggable overlapping windows live strictly inside the CRT screen.
                                    if style.onCRT, !browsing, !model.openWindows.isEmpty {
                                        FloatingWindowsOverlay(model: model, windows: model.openWindows, style: style)
                                            .modifier(SeveranceProgramSurface(model: model, needsGlass: false))
                                            .behindWorkspaceModal(modalOpen)
                                            .transition(.surface)
                                            // SwiftUI lets a view that is leaving slip behind the live terminal.
                                            .zIndex(1)
                                    }
                                }
                                .frame(width: frame.width, height: frame.height)
                                .clipped()
                                .position(x: frame.midX, y: frame.midY)
                            }
                        }
                        // Light, even tint across the entire Severance CRT glass (header, terminal and Space bar
                        // together) whenever a confirmation or system sheet is open.
                        .overlayPreferenceValue(SeveranceTubeKey.self) { anchor in
                            if style.onCRT, modalOpen, !browsing {
                                GeometryReader { geometry in
                                    if let anchor {
                                        let tubeFrame = geometry[anchor]
                                        CRTTube()
                                            .fill(Color(hex: "#010A14").opacity(Light.mid))
                                            .contentShape(CRTTube())
                                            .onTapGesture {}
                                            .frame(width: tubeFrame.width, height: tubeFrame.height)
                                            .position(x: tubeFrame.midX, y: tubeFrame.midY)
                                            .accessibilityHidden(true)
                                    } else {
                                        Rectangle()
                                            .fill(Color(hex: "#010A14").opacity(Light.mid))
                                            .contentShape(Rectangle())
                                            .onTapGesture {}
                                            .frame(width: geometry.size.width, height: geometry.size.height)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .transition(modalTransition)
                            }
                        }
                        // Keep Severance modals centered in the terminal aperture above the whole-CRT tint (#121).
                        .overlayPreferenceValue(TerminalSlotKey.self) { anchor in
                            if style.onCRT, modalOpen, !browsing {
                                GeometryReader { geometry in
                                    let frame = anchor.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
                                    modalPages()
                                        .modifier(SeveranceProgramSurface(model: model,
                                            needsGlass: model.workspaceMode != .studio))
                                        .frame(width: frame.width, height: frame.height)
                                        .clipped()
                                        .position(x: frame.midX, y: frame.midY)
                                }
                                .transition(modalTransition)
                            }
                        }
                        // A page stands under the header, where the session was.
                        .overlayPreferenceValue(PageSlotKey.self) { anchor in
                            if let page = model.page {
                                GeometryReader { geometry in
                                    let frame = anchor.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
                                    WorkspacePages(model: model, page: page, style: style)
                                        .surfaceChrome(style)
                                        .frame(width: frame.width, height: frame.height)
                                        .position(x: frame.midX, y: frame.midY)
                                        .behindWorkspaceModal(model.confirmation?.quick == false || model.pageBehind != nil)
                                }
                            }
                        }
                        .gridEdges()
                        .overlayPreferenceValue(DrawingAnchors.self) { anchors in
                            if style.chrome == .controlPanel, !browsing, !model.showSpaceOverview, let terminal = model.activeSpace.terminalState {
                                DrawingDimensions(terminal: terminal, anchors: anchors, style: style)
                                    .accessibilityHidden(model.showSidebar)
                            }
                        }
                        // Silo's phosphor CRT glass lies over its terminal too: vignette, sheen and recessed corners, never a click.
                        .overlayPreferenceValue(SiloGlassKey.self) { anchor in
                            GeometryReader { geometry in
                                if let anchor {
                                    let frame = geometry[anchor]
                                    let radius = CGFloat(SiloGrid.glassCornerRadius(compact: SiloGrid.isCompact(width: geometry.size.width)))
                                    SiloGlassOverlay(theme: style.siloTheme, cornerRadius: radius)
                                        .frame(width: frame.width, height: frame.height)
                                        .position(x: frame.midX, y: frame.midY)
                                }
                            }
                            .allowsHitTesting(false)
                        }
                    // In One Silo, Workstation and Roadster, floating draggable windows live over the workspace canvas
                    // without ever displacing or squeezing the layout sideways.
                    if !style.onCRT, !browsing, !model.openWindows.isEmpty {
                        FloatingWindowsOverlay(model: model, windows: model.openWindows, style: style)
                            .padding(.horizontal, style.gaps.group)
                            .padding(.vertical, Gap.inside)
                            .behindWorkspaceModal(modalOpen)
                            .transition(.surface)
                            .zIndex(1)
                    }
                }
            }
        }
    }

    /// Where a side panel sits in the layout's window (D-034). On the control panel it is one more panel on the
    /// backdrop; in Severance it is set into the housing on the same bezel as the glass, and the glass's own bezel
    /// separates them; Silo and Roadster set their own.
    private func panelInsets(_ edge: Edge, height: CGFloat) -> EdgeInsets {
        guard model.workspaceMode == .studio else { return EdgeInsets() }
        switch style.chrome {
        case .controlPanel:
            return EdgeInsets(top: ControlPanelInsets.top, leading: edge == .leading ? ControlPanelInsets.sides : 0,
                              bottom: ControlPanelInsets.bottom, trailing: edge == .trailing ? ControlPanelInsets.sides : 0)
        case .siloRegister: return SiloMetrics.panelInsets(edge, height: height)
        case .severanceHousing:
            let bezel = WindowChrome.severanceBezel(roomy: WindowChrome.severanceRoomy(height: height))
            return EdgeInsets(top: bezel.top, leading: edge == .leading ? bezel.sides : 0,
                              bottom: bezel.bottom, trailing: edge == .trailing ? bezel.sides : 0)
        case .pilotHUD: return PilotMetrics.panelInsets(edge, height: height)
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: WorkspaceSheet) -> some View {
        switch sheet {
            case .history: ShellHistoryView(model: model, style: style)
            case .search: WorkspaceSearchView(model: model, style: style)
            case .commandPalette: CommandPaletteView(model: model, style: style)
            case .spacePairPicker: SpacePairPicker(model: model, style: style)
            case .handoff:
                if let project = model.handoffProject { ProjectHandoffView(model: model, project: project, style: style) }
            case .projectContext:
                if let project = model.inspectedProject { ProjectContextView(model: model, project: project, style: style) }
            case .projectMemory:
                if let project = model.inspectedProject { ProjectMemoryView(model: model, project: project, style: style) }
            case .filePreview:
                if let file = model.projectFilePreview { ProjectFilePreview(file: file, style: style) { model.closeSheet() } }
            case .skillLibrary:
                SkillLibraryView(model: model, style: style)
            case .customSpace:
                CustomSpaceView(model: model, style: style)
            case .usageHistory:
                DailyUsageView(model: model, style: style)
            case .commandCardDelivery:
                if let delivery = model.commandCardReview { CommandCardReview(model: model, delivery: delivery, style: style) }
            case .sessionSummary: SessionSummaryPage(model: model, flow: model.sessionSummaries, style: style)
            case .commandActivity:
                if let terminal = model.activeSpace.terminalState {
                    CommandActivityView(model: model, terminal: terminal, style: style) { model.closeSheet() }
                }
            case .projectOverview:
                if let project = model.inspectedProject { ProjectOverviewView(model: model, project: project, style: style) }
            case .projectTimeline:
                if let project = model.inspectedProject { ProjectTimelineView(model: model, project: project, style: style) }
            case .projectTranscripts:
                if let project = model.inspectedProject { ProjectTranscriptsView(model: model, project: project, style: style) }
            case .newProject:
                NewProjectView(model: model, style: style)
            case .globalRules:
                GlobalRulesView(model: model, style: style)
            case .platformAccounts:
                PlatformAccountsView(model: model, style: style)
            case .mcpInventory:
                MCPInventoryView(model: model, style: style)
            case .lookFile:
                LookFileView(model: model, style: style)
            case .workspaceExport:
                WorkspaceExportView(model: model, style: style)
            case .diagnostics:
                DiagnosticsView(model: model, style: style)
            case .agents, .channels, .agentActivity, .projectWork: EmptyView()
            case .setup:
                ForeloopSetupView(model: model, style: style)
            case .remoteHosts:
                RemoteHostsView(model: model, style: style)
            case .installCLI:
                if let plan = model.pendingInstall {
                    InstallConfirmationView(model: model, plan: plan, style: style)
                }
        }
    }

    /// The title bar: the layout's own top edge (D-034), over the window's drag region.
    private var titleBar: some View {
        Group {
            if style.chrome == .siloRegister {
                SiloTitleBar(model: model, style: style, metrics: windowMetrics, showsInstruments: showsInstruments)
            } else {
                TitleBar(model: model, showsInstruments: showsInstruments, metrics: windowMetrics)
            }
        }
        .frame(height: titleBarHeight, alignment: .top)
        .background(WindowDragRegion(compact: compactTitleBar) { metrics in
            if metrics != windowMetrics { windowMetrics = metrics }
        })
        .background { if style.chrome == .controlPanel { style.drawingSurface } }
    }

    @State private var previewTerminalShare = 0.42

    // Size the drawer against the actual terminal aperture, after instruments and glass margins.
    // Keeping it inside this slot leaves the monitor, meters, and keyboard shortcuts stationary.
    private func sessionArea(width: CGFloat) -> some View {
        let reserve: CGFloat = model.projectPreview != nil || model.spacePair != nil ? 840 : 420
        let docked = width >= reserve + 200
        let maximum = docked ? min(400, width - reserve) : min(340, max(0, width - 18))
        let drawer = min(max(200, sessionWidth), maximum)
        let occupied = sessionsVisible && docked ? drawer : 0
        return previewSplit(width: max(0, width - occupied))
            .padding(.leading, occupied)
            .overlay(alignment: .leading) {
                if sessionsVisible && (docked || (!modalOpen && model.terminalIsFree)) {
                    SessionsSidebar(model: model, style: style, width: drawer, maximum: maximum,
                                    preferred: $sessionWidth, overlaysTerminal: !docked) {
                        // The list says it closed by itself, a moment later.
                        InterfaceSounds.shared.soundsLater()
                        sessionsVisible = false
                        model.restoreAfterSheet()
                    }
                    .surfaceChrome(style)
                    .clipped()
                }
            }
            .accessibilityElement(children: .contain)
    }

    private func previewSplit(width: CGFloat) -> some View {
        let preview = model.showSpaceOverview ? nil : model.projectPreview
        let usable = max(0, width - 2)
        let terminalWidth = preview == nil ? width : min(usable * previewTerminalShare, max(0, usable - 300))
        return HStack(spacing: 0) {
            terminalSurfaces.frame(width: terminalWidth).clipped()
            if let preview {
                Rectangle().fill(style.spacePairRule).frame(width: 2)
                ProjectPreviewPane(preview: preview, style: style, model: model) { model.closeProjectPreview() }
                    .frame(width: usable - terminalWidth).clipped()
            }
        }
        .overlay(alignment: .leading) {
            if preview != nil {
                SpacePairDivider(style: style, fraction: previewTerminalShare, usableWidth: usable,
                                 preview: { if let value = $0 { previewTerminalShare = min(0.65, max(0.35, value)) } },
                                 save: { previewTerminalShare = min(0.65, max(0.35, $0)) },
                                 label: InterfaceLanguage.text("Terminal width"), hint: InterfaceLanguage.text("Resize terminal and preview"))
                    .frame(width: 12)
                    .offset(x: terminalWidth - 5)
            }
        }
    }

    private var terminalSurfaces: some View {
        VStack(spacing: 0) {
            // Silo draws its tabs as the register's pane headers, around the terminal (#33).
            if model.workspaceMode != .focus && model.activeSpace.tabs.count > 1 && style.chrome != .siloRegister {
                TerminalTabStrip(model: model, space: model.activeSpace)
            }
            if model.workspaceMode != .focus, (model.activeSpace.activeTab?.layout.paneIDs.count ?? 0) > 1 {
                TerminalPaneBar(space: model.activeSpace, model: model, style: style)
            }
            if let delivery = model.activeCommandCardDraft {
                CommandCardDraftBar(model: model, delivery: delivery, style: style)
            }
            if let draft = model.activeChannelDraft {
                ChannelDraftBar(draft: draft, space: model.activeSpace, style: style,
                                insert: { model.insertChannelDraft(draft.id) }, dismiss: { model.dismissChannelDraft(draft.id) })
                    .id(draft.id)
            }
            if model.workspaceMode != .focus, let handoff = model.activeHandoff {
                HStack(spacing: Gap.close) {
                    CapsaGlyph(icon: style.layout.hasCustomIcons ? .workflow : .folder, size: style.glyphs.control)
                    Text(verbatim: InterfaceLanguage.format("Handoff from %@", handoff.from)).font(style.uiFont(.label, weight: .medium)).lineLimit(1)
                    Spacer(minLength: Gap.tight)
                    WorkspaceButton("Insert Context", role: .quiet, action: model.insertHandoff)
                        .disabled(model.activeSpace.terminalStatus != .open)
                        .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text("Insert Context"), about: handoff.target))
                    WorkspaceIconButton(icon: .close, label: "Dismiss Handoff", action: model.dismissHandoff)
                }
                .padding(.leading, Gap.inside).padding(.trailing, Gap.close)
                .frame(height: Height.row)
                .background { TabStripGround() }
                .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
            }
            if let find = model.find {
                TerminalFindBar(find: find, style: style) {
                    model.closeFind()
                }
            }
            SpaceViewport(model: model, style: style) { space in
                if space.resolution.isInstalled {
                    let antigravity = space.id == "antigravity"
                    let enabled = antigravity ? model.useAntigravityMeters : model.useClaudeContext
                    let failed = antigravity ? model.antigravityMetersError : model.claudeContextError
                    if style.chrome == .pilotHUD {
                        PilotStartCards(model: model, space: space, style: style,
                                        meterError: (antigravity || space.id == "claude") && enabled && failed)
                    } else {
                        TerminalPlaceholder(space: space, style: style, metersEnabled: enabled, metersError: failed, start: {
                            model.selectSpace(id: space.id)
                            model.startActiveSpace()
                        }, place: SessionPlace(space: space, projectPath: model.activeProjectPath).displayedPath)
                    }
                } else {
                    MissingCLICard(model: model, space: space, style: style)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var compactTitleBar: Bool { style.look.compactTitleBar == true }

    /// Tall enough to hold the traffic lights with as much room below them as above (`WindowLights`).
    private var titleBarHeight: CGFloat {
        switch style.chrome {
        case .controlPanel, .severanceHousing, .pilotHUD: return WindowLights.bandHeight(compact: compactTitleBar)
        case .siloRegister: return SiloMetrics.titleBarHeight(compact: compactTitleBar, theme: style.siloTheme)
        }
    }
}

extension View {
    /// A title bar row's place in the bar: in the bar's type, after the traffic lights, centred on them.
    func titleBarPlacement(_ style: WorkspaceStyle, metrics: WindowDragRegion.Metrics, trailing: CGFloat) -> some View {
        font(style.uiFont(.label, weight: .medium))
            .padding(.leading, metrics.leadingInset)
            .padding(.trailing, trailing)
            .frame(height: 28)
            .offset(y: metrics.controlCenter - 14)
    }
}

/// Severance draws the wordmark and controls in the housing's ink, beside the native traffic lights.
private struct ChannelDraftBar: View {
    let draft: ChannelCommandPlan
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let insert: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Gap.close) {
            CapsaGlyph(icon: .channel, style: style.look.icons, size: 14)
            Text(draft.channel.name + " · " + draft.command.text).lineLimit(1).help(draft.draftText)
            Spacer()
            Button(draft.draftText.contains(where: \.isNewline) ? "Copy Draft" : "Insert Draft", action: insert)
                .buttonStyle(WorkspaceButtonStyle(role: .quiet)).disabled(space.terminalStatus != .open)
                .accessibilityIdentifier("channel.draft.insert." + draft.id.uuidString)
            WorkspaceIconButton(icon: .close, label: "Dismiss Channel Draft", action: dismiss)
        }
        .font(style.uiFont(.label, weight: .medium)).padding(.horizontal, Gap.inside).frame(height: 36)
        .background(style.consoleReadout)
    }
}

/// Where a native menu opens: the AppKit view behind a SwiftUI control.
@MainActor
final class MenuAnchor {
    weak var view: NSView?

    func show(_ items: [NSMenuItem], style: WorkspaceStyle) {
        guard let view else { return }
        let menu = NSMenu()
        items.forEach(menu.addItem)
        dressMenu(menu, for: style)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4), in: view)
    }
}

struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

private struct TerminalPlaceholder: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    /// Status-line meters are enabled by default (D-044, D-065) and configurable in Settings; only surface
    /// an error line here if a session's status-line relay failed to start.
    let metersEnabled: Bool
    let metersError: Bool
    let start: () -> Void

    /// The folder its first session opens in.
    let place: String

    var body: some View {
        VStack(spacing: style.gaps.group) {
            SpaceMark(spaceID: space.id, size: style.glyphs.feature, iconStyle: style.look.icons)
                .frame(width: Height.header + Gap.inside, height: Height.header + Gap.inside)
                .background { CardFace() }
                .accessibilityHidden(true)
            VStack(spacing: Gap.tight) {
                Text(verbatim: space.definition.name)
                    .font(style.titleFont(.heading)).textCase(style.capitalKeys ? .uppercase : nil)
                    .accessibilityAddTraits(.isHeader)
                if space.resolution.isInstalled {
                    Text(verbatim: place).font(style.monoFont(.label)).foregroundStyle(style.secondary)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    Text(InterfaceLanguage.text("CLI not installed")).font(style.uiFont(.text)).foregroundStyle(style.secondary)
                }
            }
            if space.resolution.isInstalled {
                WorkspaceButton(InterfaceLanguage.format("Start %@", space.definition.name), icon: .terminal, role: .primary, size: .large, fills: true, action: start)
                if (space.id == "claude" || space.id == "antigravity"), metersError, metersEnabled {
                    Text(InterfaceLanguage.text("Couldn’t start the status-line meters."))
                        .font(style.uiFont(.label)).foregroundStyle(style.alert)
                }
            } else {
                Text(space.definition.installHint)
                    .font(style.monoFont(.label)).foregroundStyle(style.secondary)
                    .multilineTextAlignment(.center).textSelection(.enabled)
            }
        }
        .foregroundStyle(style.ink)
        .padding(style.gaps.section)
        .frame(minWidth: 280, maxWidth: 360)
    }
}

struct WindowDragRegion: NSViewRepresentable {
    /// Where the traffic lights are, as `WindowLights` places them, until the window is measured.
    struct Metrics: Equatable {
        var topInset: CGFloat = 0
        var controlCenter: CGFloat = WindowLights.centre(compact: false)
        var leadingInset: CGFloat = WindowLights.inset(compact: false).left + 3 * WindowLights.buttonSize + 2 * 9 + 16
    }

    /// Whether the lights take macOS's compact toolbar place, for the compact title bar.
    var compact = false
    let onMeasure: (Metrics) -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ nsView: DragView, context: Context) {
        nsView.onMeasure = onMeasure
        nsView.compact = compact
        nsView.measureControls()
    }

    final class DragView: NSView {
        var onMeasure: ((Metrics) -> Void)?
        var compact = false
        private(set) var measured: Metrics?
        private(set) var fullScreenButtons: [NSButton] = []

        nonisolated override var isFlipped: Bool { true }
        nonisolated override var mouseDownCanMoveWindow: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let names = [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
                         NSWindow.didChangeScreenNotification]
            let center = NotificationCenter.default
            for name in names { center.removeObserver(self, name: name, object: nil) }
            minimizeOnExit = false
            guard let window else { return }
            window.minSize = WorkspaceView.minimumWindowSize
            for name in names {
                center.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: window)
            }
            measureControls()
        }

        override func layout() {
            super.layout()
            measureControls()
        }

        // In a native full-screen Space the window's own buttons travel with the auto-hiding menu.
        // Use AppKit controls in the strip without reparenting or resizing the system's title bar.
        private func placeFullScreenButtons() -> CGFloat {
            if fullScreenButtons.isEmpty {
                let actions: [(NSWindow.ButtonType, Selector, String)] = [
                    (.closeButton, #selector(closeWorkspace), "Close"),
                    (.miniaturizeButton, #selector(minimizeWorkspace), "Minimize"),
                    (.zoomButton, #selector(exitFullScreen), "Exit Full Screen"),
                ]
                for (kind, action, label) in actions {
                    guard let button = NSWindow.standardWindowButton(kind, for: [.titled, .closable, .miniaturizable, .resizable]) else { continue }
                    button.target = self
                    button.action = action
                    button.setAccessibilityLabel(label)
                    button.toolTip = label
                    fullScreenButtons.append(button)
                    addSubview(button)
                }
            }
            var left = WindowLights.inset(compact: compact).left
            for button in fullScreenButtons {
                button.setFrameOrigin(NSPoint(x: left, y: bounds.midY - button.frame.height / 2))
                left = button.frame.maxX + 6
            }
            return fullScreenButtons.last?.frame.maxX ?? 0
        }

        @objc private func closeWorkspace() { window?.performClose(nil) }
        @objc private func exitFullScreen() { window?.toggleFullScreen(nil) }
        @objc private func minimizeWorkspace() {
            guard let window, window.styleMask.contains(.fullScreen) else { return }
            minimizeOnExit = true
            window.toggleFullScreen(nil)
        }

        private var minimizeOnExit = false

        @objc private func windowChanged(_ notification: Notification) {
            measureControls()
            if notification.name == NSWindow.didExitFullScreenNotification && minimizeOnExit {
                minimizeOnExit = false
                window?.performMiniaturize(nil)
            }
        }

        func measureControls() {
            guard let window, bounds.height > 0, onMeasure != nil else { return }
            TrafficLights.place(in: window, compact: compact)
            let metrics: Metrics
            let fullScreen = window.styleMask.contains(.fullScreen)
            if !fullScreen && !fullScreenButtons.isEmpty {
                fullScreenButtons.forEach { $0.removeFromSuperview() }
                fullScreenButtons = []
            }
            if fullScreen {
                let trailing = placeFullScreenButtons()
                var top: CGFloat = 0
                if let screen = window.screen {
                    top = WindowLights.fullScreenInset(windowTop: window.frame.maxY, screenTop: screen.frame.maxY,
                                                       safeTop: screen.safeAreaInsets.top)
                }
                metrics = Metrics(topInset: top, controlCenter: bounds.midY, leadingInset: trailing + 16)
            } else if let close = window.standardWindowButton(.closeButton),
               let zoom = window.standardWindowButton(.zoomButton), !close.isHiddenOrHasHiddenAncestor {
                let center = convert(close.bounds, from: close).midY
                let trailing = convert(zoom.bounds, from: zoom).maxX
                guard (8...40).contains(center), trailing > 0 else { return }
                metrics = Metrics(controlCenter: center, leadingInset: trailing + 16)
            } else {
                metrics = Metrics(controlCenter: 16, leadingInset: 18)
            }
            guard measured != metrics else { return }
            measured = metrics
            Task { @MainActor [weak self] in
                guard let self, measured == metrics else { return }
                onMeasure?(metrics)
            }
        }
    }
}

struct TerminalGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let glass = NSVisualEffectView()
        glass.material = .hudWindow
        glass.blendingMode = .withinWindow
        glass.state = .active
        return glass
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
