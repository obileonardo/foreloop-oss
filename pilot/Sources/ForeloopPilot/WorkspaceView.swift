import ForeloopCore
import GhosttyTerminal
import SwiftUI

struct WorkspaceView: View {
    static let minimumWindowSize = NSSize(width: 1024, height: 680)

    @ObservedObject var model: PilotModel
    @AppStorage("sessions.visible", store: BuildVariant.preferences) private var sessionsVisible = false
    @AppStorage("sessions.width", store: BuildVariant.preferences) private var sessionWidth = 242.0
    @State private var windowMetrics = WindowDragRegion.Metrics()

    private var style: WorkspaceStyle { model.workspaceStyle }
    private var showsInstruments: Bool {
        model.workspaceLayout == .severance ? model.showInlineMeters : model.showSidebar
    }

    /// A Foreloop modal is over the window: what lies behind takes no clicks and no keyboard focus.
    private var modalOpen: Bool { model.workspaceSheet != nil || model.confirmation.map { !$0.quick } == true }

    private var browsing: Bool { model.workspaceSheet?.isPage == true }

    var body: some View {
        ZStack {
            windowContent
            if !style.onCRT || browsing { modalPages(topInset: titleBarHeight) }
        }
        .padding(.top, windowMetrics.topInset)
        .foregroundStyle(style.ink)
        .background(WindowBackdrop(style: style))
        .overlayPreferenceValue(TabAnchorKey.self) { anchors in
            if let preview = model.tabPreview, let anchor = anchors[preview.tab],
               let space = model.spaces.first(where: { $0.id == preview.space }),
               !modalOpen, model.canChangeSpacePair, model.openWindows.isEmpty {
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
            }
        }
        .overlayPreferenceValue(LayoutAnchorKey.self) { anchor in
            if model.showLayoutPopover && !modalOpen, let anchor {
                GeometryReader { geometry in
                    LayoutPopoverHost(model: model, style: style, anchor: geometry[anchor],
                                      size: geometry.size, titleHeight: titleBarHeight)
                }
            }
        }
        .onChange(of: model.showLayoutPopover || model.siloPopover != nil) { _, open in
            if open { model.defocusTerminal() }
            else if !modalOpen, model.openWindows.isEmpty { model.restoreAfterSheet() }
        }
        .environment(\.workspaceLayout, model.workspaceLayout)
        .environment(\.workspaceIconStyle, model.look.icons)
        .overlay(alignment: .top) {
            SessionSummaryStatus(flow: model.sessionSummaries, style: style, modalOpen: modalOpen)
                .padding(.top, windowMetrics.topInset + titleBarHeight + 8)
        }
        .overlay {
            if let picker = model.workspaceSheet, picker.dismissesOnOutsideClick,
               model.confirmation == nil, model.pendingPastePrompt == nil {
                PickerBackdrop {
                    guard model.workspaceSheet == picker, model.confirmation == nil else { return }
                    InterfaceSounds.shared.play(.dismissPicker)
                    model.workspaceSheet = nil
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
            WorkspaceModal(style: style, topInset: topInset, severanceChrome: sheetChrome(for: sheet)) {
                sheetContent(sheet).surfaceChrome(style)
            }
            .behindWorkspaceModal(question != nil)
            .opacity(style.onCRT && question != nil ? 0 : 1)
            .zIndex(1)
        }
        if let question {
            let confirmChrome = SeveranceModalChrome(
                path: "FORELOOP // CONFIRM",
                code: "A-02",
                icon: question.returnCancels ? .approval : .shield,
                iconStyle: style.look.icons,
                closeLabel: question.cancelTitle,
                onClose: { model.answerConfirmation(question.id, allow: false) }
            )
            WorkspaceModal(style: style, topInset: topInset, severanceChrome: confirmChrome) {
                ModelConfirmation(model: model, question: question, style: style)
            }
            .zIndex(2)
        }
    }

    private func sheetChrome(for sheet: WorkspaceSheet) -> SeveranceModalChrome {
        let (path, code, icon, closeLabel): (String, String, WorkspaceIcon, String) = switch sheet {
        case .commandPalette: ("FORELOOP // COMMAND", "FL-CMD / 01", .search, "Close Command Palette")
        case .spacePairPicker: ("FORELOOP // SPLIT SPACE", "FL-SPL / 01", .columns, "Close Split Space")
        case .history: ("FORELOOP // HISTORY", "FL-HIS / 01", .history, "Close History")
        case .search: ("FORELOOP // SEARCH", "FL-SRC / 01", .search, "Close Search")
        case .handoff: ("FORELOOP // HANDOFF", "FL-HND / 01", .workflow, "Close Handoff")
        case .projectContext: ("FORELOOP // CONTEXT", "FL-CTX / 01", .file, "Close Context")
        case .projectMemory: ("FORELOOP // MEMORY", "FL-MEM / 01", .memory, "Close Memory")
        case .filePreview: ("FORELOOP // PREVIEW", "FL-PRV / 01", .file, "Close Preview")
        case .skillLibrary: ("FORELOOP // SKILLS", "FL-SKL / 01", .skill, "Close Skills Library")
        case .customSpace: ("FORELOOP // CUSTOM SPACE", "FL-SPC / 01", .terminal, "Close Custom Space")
        case .usageHistory: ("FORELOOP // USAGE HISTORY", "FL-USE / 01", .activity, "Close Usage History")
        case .commandCardDelivery: ("FORELOOP // CARD", "FL-ACT / 02", .terminal, "Close Card Review")
        case .sessionSummary: ("FORELOOP // SUMMARY", "FL-MEM / 02", .memory, "Dismiss Summary")
        case .commandActivity: ("FORELOOP // ACTIVITY", "FL-ACT / 01", .activity, "Close Activity")
        case .projectOverview: ("FORELOOP // OVERVIEW", "FL-OVR / 01", .folder, "Close Overview")
        case .projectTimeline: ("FORELOOP // TIMELINE", "FL-TML / 01", .activity, "Close Timeline")
        case .projectTranscripts: ("FORELOOP // TRANSCRIPTS", "FL-TRN / 01", .file, "Close Transcripts")
        case .newProject: ("FORELOOP // NEW PROJECT", "FL-NEW / 01", .folder, "Close New Project")
        case .globalRules: ("FORELOOP // GLOBAL RULES", "FL-RUL / 01", .shield, "Close Global Rules")
        case .platformAccounts: ("FORELOOP // ACCOUNTS", "FL-ACC / 01", .bot, "Close Accounts")
        case .mcpInventory: ("FORELOOP // MCP HUB", "FL-MCP / 01", .mcp, "Close MCP Hub")
        case .lookFile: ("FORELOOP // LOOK FILE", "FL-LKF / 01", .looks, "Close Look File")
        case .workspaceExport: ("FORELOOP // EXPORT", "FL-EXP / 01", .externalLink, "Close Export")
        case .diagnostics: ("FORELOOP // DIAGNOSTICS", "FL-DGN / 01", .activity, "Close Diagnostics")
        case .projectWork: ("FORELOOP // WORK", "FL-PRJ / 04", .layers, "Close Work")
        case .agentActivity: ("FORELOOP // ACTIVITY", "FL-AGT / 02", .agentActivity, "Close Activity")
        case .agents: ("FORELOOP // AGENTS", "FL-AGT / 01", .bot, "Close Agents")
        case .channels: ("FORELOOP // CHANNELS", "FL-CHN / 01", .channel, "Close Channels")
        case .approvals: ("FORELOOP // APPROVALS", "FL-APR / 05", .approval, "Close Approvals")
        case .setup: ("FORELOOP // SETUP", "FL-STP / 01", .settings, "Close Setup")
        case .exploreAgents: ("FORELOOP // EXPLORE AGENTS", "FL-AGT / 03", .bot, "Close Explore Agents")
        case .installCLI: ("FORELOOP // INSTALL CLI", "FL-INS / 01", .terminal, "Close Install")
        }
        return SeveranceModalChrome(
            path: path,
            code: code,
            icon: icon,
            iconStyle: style.look.icons,
            closeLabel: closeLabel,
            onClose: {
                if sheet == .commandCardDelivery { model.closeCommandCardReview() }
                else if sheet == .sessionSummary { model.finishCurrentSummary(cancel: model.sessionSummaries.canCancel) }
                else { model.workspaceSheet = nil }
            }
        )
    }

    private var windowContent: some View {
        VStack(spacing: 0) {
            if browsing {
                HStack(spacing: 16) {
                    ThemeLogoMark(layout: style.layout, color: style.ink, secondary: style.secondary, size: 17)
                    Text(verbatim: (model.workspaceSheet == .channels || model.workspaceSheet == .projectWork) ? model.inspectedProject?.name ?? model.activeProjectName : model.activeProjectName)
                        .lineLimit(1).truncationMode(.middle).font(style.uiFont(size: 13, weight: .semibold))
                    Spacer()
                    WorkspaceActions(model: model, style: style, browsing: true).layoutPriority(1)
                    Spacer()
                    if !BuildVariant.isDaily { TestBuildBadge(style: style) }
                    SoundControl(style: style)
                }
                .titleBarPlacement(style, metrics: windowMetrics, trailing: 20)
                .frame(height: titleBarHeight, alignment: .top)
                .background(WindowDragRegion(compact: compactTitleBar) { windowMetrics = $0 })
                .behindWorkspaceModal(model.confirmation?.quick == false)
            } else if model.workspaceMode == .studio {
                titleBar.behindWorkspaceModal(modalOpen)
            } else {
                Color.clear.frame(height: WindowLights.bandHeight(compact: compactTitleBar))
                    .background(WindowDragRegion(compact: compactTitleBar) { windowMetrics = $0 })
                    .overlay {
                        HStack {
                            Spacer()
                            WorkspaceActions(model: model, style: style)
                            Spacer()
                            SoundControl(style: style)
                        }
                        .titleBarPlacement(style, metrics: windowMetrics, trailing: 12)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .behindWorkspaceModal(modalOpen)
                    }
            }
            GeometryReader { _ in
                ZStack {
                    WorkspaceLayouts(model: model, style: style)
                        .behindWorkspaceModal(modalOpen)
                        .overlayPreferenceValue(TerminalSlotKey.self) { anchor in
                            GeometryReader { geometry in
                                // The native surfaces stay mounted while chrome changes around the viewport.
                                let frame = anchor.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
                                ZStack {
                                    sessionArea(width: frame.width)
                                        .opacity(anchor != nil ? 1 : 0)
                                        .allowsHitTesting(anchor != nil && !modalOpen)
                                        .behindWorkspaceModal(modalOpen)
                                    // In Severance, draggable overlapping windows live strictly inside the CRT screen.
                                    if style.onCRT, !model.openWindows.isEmpty {
                                        FloatingWindowsOverlay(model: model, style: style)
                                            .modifier(SeveranceProgramSurface(model: model, needsGlass: false))
                                            .behindWorkspaceModal(modalOpen)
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
                                            .fill(Color(hex: "#010A14").opacity(0.32))
                                            .contentShape(CRTTube())
                                            .onTapGesture {}
                                            .frame(width: tubeFrame.width, height: tubeFrame.height)
                                            .position(x: tubeFrame.midX, y: tubeFrame.midY)
                                            .accessibilityHidden(true)
                                    } else {
                                        Rectangle()
                                            .fill(Color(hex: "#010A14").opacity(0.32))
                                            .contentShape(Rectangle())
                                            .onTapGesture {}
                                            .frame(width: geometry.size.width, height: geometry.size.height)
                                            .accessibilityHidden(true)
                                    }
                                }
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
                            }
                        }
                        .overlayPreferenceValue(DrawingAnchors.self) { anchors in
                            if style.chrome == .controlPanel, !model.showSpaceOverview, let terminal = model.activeSpace.terminalState {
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
                    if !style.onCRT, !model.openWindows.isEmpty {
                        FloatingWindowsOverlay(model: model, style: style)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .behindWorkspaceModal(modalOpen)
                    }
                }
                // Keep every native terminal at its current size and retain its PTY during navigation.
                .opacity(browsing ? 0 : 1)
                .allowsHitTesting(!browsing)
                .accessibilityHidden(browsing)
                .overlay {
                    if let page = model.workspaceSheet, page.isPage {
                        WorkspacePages(model: model, page: page, style: style)
                            .surfaceChrome(style)
                            .behindWorkspaceModal(model.confirmation?.quick == false)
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
                if let file = model.projectFilePreview { ProjectFilePreview(file: file, style: style) { model.workspaceSheet = nil } }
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
                    CommandActivityView(model: model, terminal: terminal, style: style) { model.workspaceSheet = nil }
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
            case .approvals:
                ApprovalsView(model: model, style: style)
            case .setup:
                ForeloopSetupView(model: model, style: style)
            case .exploreAgents:
                ExploreAgentsView(model: model, style: style)
            case .installCLI:
                if let plan = model.pendingInstall {
                    InstallConfirmationView(model: model, plan: plan, style: style).frame(width: 620)
                }
        }
    }

    /// The title bar: the layout's own top edge (D-034), over the window's drag region. Severance's is the housing's
    /// top bezel in the palette's ink and type; the control panel's is a row of key-and-value chips after a tracked
    /// wordmark (D-035); Silo and Roadster draw their own.
    private var titleBar: some View {
        titleBarContent
            .frame(height: titleBarHeight, alignment: .top)
            .background(WindowDragRegion(compact: compactTitleBar) { metrics in
                if metrics != windowMetrics { windowMetrics = metrics }
            })
            .background {
                if style.chrome == .controlPanel { style.drawingSurface }
            }
    }

    @ViewBuilder private var titleBarContent: some View {
        switch style.chrome {
        case .controlPanel:
            // Shorten the wordmark and the Test badge before squeezing the project out of its control.
            ViewThatFits(in: .horizontal) {
                TitleBarRow(model: model, style: style, showsInstruments: showsInstruments, pills: true, keys: true)
                TitleBarRow(model: model, style: style, showsInstruments: showsInstruments, pills: true, keys: false)
                TitleBarRow(model: model, style: style, showsInstruments: showsInstruments, pills: true, keys: false, compact: true)
            }
            .titleBarPlacement(style, metrics: windowMetrics, trailing: ControlPanelInsets.sides)
            .frame(height: titleBarHeight, alignment: .top)
            .overlay(alignment: .bottom) { Rectangle().fill(style.bracket).frame(height: 1) }
        case .siloRegister:
            SiloTitleBar(model: model, style: style, metrics: windowMetrics, showsInstruments: showsInstruments)
        case .severanceHousing:
            // The navy housing's top edge carries the title bar (D-034, D-060).
            StandardTitleBar(model: model, style: style, metrics: windowMetrics, showsInstruments: showsInstruments)
        case .pilotHUD:
            PilotTitleBar(model: model, style: style, metrics: windowMetrics, showsInstruments: showsInstruments)
        }
    }

    @State private var previewTerminalShare = 0.42

    // Size the drawer against the actual terminal aperture, after instruments and glass margins.
    // Keeping it inside this slot leaves the monitor, meters, and keyboard shortcuts stationary.
    private func sessionArea(width: CGFloat) -> some View {
        let reserve: CGFloat = model.projectPreview != nil || model.spacePair != nil ? 840 : 590
        let docked = width >= reserve + 200
        let maximum = docked ? min(400, width - reserve) : min(340, max(0, width - 18))
        let drawer = min(max(200, sessionWidth), maximum)
        let occupied = sessionsVisible && docked ? drawer : 0
        return previewSplit(width: max(0, width - occupied))
            .padding(.leading, occupied)
            .overlay(alignment: .leading) {
                if sessionsVisible && (docked || (!modalOpen && model.openWindows.isEmpty)) {
                    SessionsSidebar(model: model, style: style, width: drawer, maximum: maximum,
                                    preferred: $sessionWidth, overlaysTerminal: !docked) {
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
                ProjectPreviewPane(preview: preview, style: style) { model.closeProjectPreview() }
                    .frame(width: usable - terminalWidth).clipped()
            }
        }
        .overlay(alignment: .leading) {
            if preview != nil {
                SpacePairDivider(style: style, fraction: previewTerminalShare, usableWidth: usable,
                                 preview: { if let value = $0 { previewTerminalShare = min(0.65, max(0.35, value)) } },
                                 save: { previewTerminalShare = min(0.65, max(0.35, $0)) },
                                 label: "Terminal width", hint: "Resize terminal and preview")
                    .frame(width: 12)
                    .offset(x: terminalWidth - 5)
            }
        }
    }

    private var terminalSurfaces: some View {
        VStack(spacing: 0) {
            // Silo draws its tabs as the register's pane headers, around the terminal (#33).
            if model.workspaceMode != .focus && model.activeSpace.tabs.count > 1 && style.chrome != .siloRegister {
                TerminalTabsBar(space: model.activeSpace, model: model, style: style)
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
                HStack(spacing: 8) {
                    CapsaGlyph(icon: style.layout.hasCustomIcons ? .workflow : .folder, style: style.look.icons, size: 14)
                    Text("Handoff from \(handoff.from)").lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Insert Context", action: model.insertHandoff).quietButton(style)
                        .disabled(model.activeSpace.terminalStatus != .open)
                        .accessibilityLabel("Insert context into \(handoff.target)")
                    WorkspaceIconButton(icon: .close, label: "Dismiss Handoff", style: style, size: 26,
                                        action: model.dismissHandoff)
                }
                .font(style.uiFont(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(style.consoleReadout)
                .overlay(alignment: .bottom) { Rectangle().fill(style.border).frame(height: 1) }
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
                        TerminalPlaceholder(space: space, style: style, metersEnabled: enabled, metersError: failed) {
                            model.selectSpace(id: space.id)
                            model.startActiveSpace()
                        }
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
        font(style.uiFont(size: 12, weight: .medium))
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
        HStack(spacing: 8) {
            CapsaGlyph(icon: .channel, style: style.look.icons, size: 14)
            Text(draft.channel.name + " · " + draft.command.text).lineLimit(1).help(draft.draftText)
            Spacer()
            Button(draft.draftText.contains(where: \.isNewline) ? "Copy Draft" : "Insert Draft", action: insert)
                .quietButton(style).disabled(space.terminalStatus != .open)
                .accessibilityIdentifier("channel.draft.insert." + draft.id.uuidString)
            WorkspaceIconButton(icon: .close, label: "Dismiss Channel Draft", style: style, size: 26, action: dismiss)
        }
        .font(style.uiFont(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 36)
        .background(style.consoleReadout)
    }
}

struct StandardTitleBar: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let metrics: WindowDragRegion.Metrics
    let showsInstruments: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            TitleBarRow(model: model, style: style, showsInstruments: showsInstruments, pills: false, keys: false)
            TitleBarRow(model: model, style: style, showsInstruments: showsInstruments, pills: false, keys: false, compact: true)
        }
        .titleBarPlacement(style, metrics: metrics, trailing: 24)
    }
}

/// The title bar's controls in a row. On the control panel they are key-and-value chips (D-035).
struct TitleBarRow: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let showsInstruments: Bool
    let pills: Bool
    let keys: Bool
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 7 : pills ? 10 : 12) {
            HStack(spacing: 7) {
                ThemeLogoMark(layout: style.layout, color: style.ink, secondary: style.secondary, size: style.onCRT ? 17 : 16)
                if !compact {
                    Text(style.onCRT ? "FORELOOP" : "Foreloop")
                        .font(style.onCRT ? SeveranceFace.font(14) : style.uiFont(size: 14, weight: .semibold))
                        .tracking(style.onCRT ? 1.2 : (pills ? 0.8 : -0.2))
                        .textCase(pills ? .uppercase : nil)
                        .fixedSize()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Foreloop")
            .accessibilityAddTraits(.isHeader)
            if !BuildVariant.isDaily && !style.onCRT { TestBuildBadge(style: style, compact: compact) }
            if !pills && !compact { Rectangle().fill(style.border).frame(width: 1, height: 14).padding(.horizontal, 2) }
            HStack(spacing: pills ? 1 : 2) {
                TitleBarButton(icon: .folder, key: keys ? InterfaceLanguage.text("Project") : nil, title: model.activeProjectName,
                               showsChevron: true, selected: model.showProjects, style: style) { model.toggleProjects() }
                    .frame(minWidth: keys ? 124 : 90)
                    .accessibilityLabel("Project: \(model.activeProjectName)")
                    .help("\(model.activeProjectName) · \(InterfaceLanguage.text("Find Project")) (\(model.shortcut(.projects).label))")
                LayoutMenuButton(model: model, style: style, showsKey: keys)
            }
            // Offered its width before the spacer takes a share, so a short project name never truncates while the
            // bar has room; a long one still truncates here rather than pushing the controls on the right out.
            .layoutPriority(1)
            WorkspaceActions(model: model, style: style)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
                .overlay {
                    if style.layout == .workstation {
                        GeometryReader { box in
                            if box.size.width > 126 {
                                HStack(spacing: 10) {
                                    Rectangle().fill(style.border).frame(height: 1)
                                    TimelineView(.everyMinute) { tick in
                                        Text(tick.date, style: .time)
                                            .font(style.monoFont(size: 12, weight: .medium))
                                            .foregroundStyle(style.mist)
                                            .fixedSize()
                                    }
                                    Rectangle().fill(style.border).frame(height: 1)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: box.size.height)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
            HStack(spacing: pills ? 1 : compact ? 4 : 8) {
                SoundControl(style: style)
                TitleBarButton(icon: .shield, title: compact ? model.channelPolicy.indicator : InterfaceLanguage.text("Approvals"),
                               detail: compact ? nil : model.channelPolicy.indicator, showsChevron: pills && !compact,
                               statusDot: !compact, selected: model.openWindows.contains(.approvals), style: style, action: model.showApprovals)
                    .accessibilityLabel("Approvals: \(model.channelPolicy.displayName)")
                    .help(model.channelPolicy.explanation)
                TitleBarButton(icon: .sidebar, title: InterfaceLanguage.text("Instruments"), detail: pills ? (showsInstruments ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off")) : nil,
                               selected: showsInstruments, style: style) {
                    model.toggleInstruments()
                }
                .accessibilityLabel(InterfaceLanguage.text("Instruments"))
                .accessibilityValue(showsInstruments ? InterfaceLanguage.text("Shown") : InterfaceLanguage.text("Hidden"))
                .help(Text(verbatim: "Toggle Instruments (\(model.shortcut(.instruments).label))"))
                TitleBarButton(icon: .looks, key: keys ? InterfaceLanguage.text("Look") : nil, title: style.look.preset.name, showsChevron: pills,
                               selected: model.showThemeInspector, style: style) { model.showThemeInspector.toggle() }
                    .accessibilityLabel("Look: \(style.look.preset.name)")
                    .help("Toggle Looks (\(model.shortcut(.looks).label))")
            }
            .fixedSize()
        }
    }
}

/// Marks the separate test build in the title bar, so it is never mistaken for the daily app.
struct TestBuildBadge: View {
    let style: WorkspaceStyle
    var compact = false

    var body: some View {
        let controlPanel = style.chrome == .controlPanel
        let onCRT = style.onCRT
        Text(compact ? "TEST" : InterfaceLanguage.text("Test build"))
            .textCase(controlPanel || onCRT ? .uppercase : nil)
            .font(onCRT ? SeveranceFace.font(10.5) : style.uiFont(size: controlPanel ? 10 : 11, weight: controlPanel ? .semibold : .medium))
            .tracking(onCRT ? 0.85 : (controlPanel ? 0.75 : 0))
            .foregroundStyle(controlPanel ? style.mist : style.secondary)
            .padding(.horizontal, controlPanel || onCRT ? 7 : 6)
            .frame(height: controlPanel || onCRT ? 20 : 18)
            .background(controlPanel ? style.mist.opacity(style.isDark ? 0.08 : 0.06) : .clear,
                        in: .rect(cornerRadius: style.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .strokeBorder(controlPanel ? style.bracket.opacity(0.65) : style.border, lineWidth: 1)
            }
            .fixedSize()
            .accessibilityLabel(InterfaceLanguage.text("Test build"))
            .help("Separate test build with its own data. Your daily Foreloop is unaffected.")
    }
}

/// The title band keeps its named button while the in-window picker owns focus.
struct LayoutMenuButton: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    var showsKey = true

    var body: some View {
        TitleBarButton(icon: .presets, key: showsKey ? InterfaceLanguage.text("Layout") : nil, title: model.workspaceLayout.name, showsChevron: true,
                       selected: model.showLayoutPopover, style: style) {
            InterfaceSounds.shared.play(model.showLayoutPopover ? .dismissPicker : .layoutPicker)
            model.showLayoutPopover.toggle()
        }
        .fixedSize()
        .anchorPreference(key: LayoutAnchorKey.self, value: .bounds) { $0 }
        .accessibilityValue(model.showLayoutPopover ? "Expanded" : "Collapsed")
        .accessibilityLabel("Layout: \(model.workspaceLayout.name)")
        .accessibilityHint("Shows the four layouts")
        .help("Choose the terminal layout")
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

/// A title bar control: a Capsa glyph, a label and, for menus, a chevron, all on the same metrics.
/// It lights on hover and stays lit while what it opens is showing. On the CRT it draws like the screen's bins: an
/// outline on hover, a lit frame while selected, an inverted plate while pressed, and the palette's focus ring.
struct TitleBarButton: View {
    let icon: WorkspaceIcon
    /// The quiet name before the value on a control panel chip, such as "Project" before the project's name.
    var key: String? = nil
    let title: String
    var detail: String? = nil
    var showsChevron = false
    /// On a control panel chip, a status dot in the focus colour stands in for the glyph.
    var statusDot = false
    var selected = false
    let style: WorkspaceStyle
    let action: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        if style.onCRT || style.chrome == .controlPanel {
            Button(action: action) {
                EmptyView()
            }
            .buttonStyle(TitleBarButtonStyle(icon: icon, key: key, title: title, detail: detail,
                                             showsChevron: showsChevron, statusDot: statusDot, selected: selected,
                                             focused: focused, style: style))
            .focused($focused)
            .focusEffectDisabled()
        } else {
            Button(action: action) {
                TitleBarItem(icon: icon, title: title, detail: detail, showsChevron: showsChevron, selected: selected,
                             pressed: false, focused: false, style: style)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct TitleBarButtonStyle: ButtonStyle {
    let icon: WorkspaceIcon
    let key: String?
    let title: String
    let detail: String?
    let showsChevron: Bool
    let statusDot: Bool
    let selected: Bool
    let focused: Bool
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        if style.chrome == .controlPanel {
            ControlTitlePill(icon: icon, key: key ?? (detail == nil ? nil : title), value: detail ?? title,
                             showsChevron: showsChevron, statusDot: statusDot, selected: selected,
                             pressed: configuration.isPressed, focused: focused, style: style)
        } else {
            TitleBarItem(icon: icon, title: title, detail: detail, showsChevron: showsChevron, selected: selected,
                         pressed: configuration.isPressed, focused: focused, style: style)
        }
    }
}

private struct TitleBarItem: View {
    let icon: WorkspaceIcon
    let title: String
    let detail: String?
    let showsChevron: Bool
    let selected: Bool
    let pressed: Bool
    let focused: Bool
    let style: WorkspaceStyle

    @State private var hovered = false

    private var lit: Bool { selected || hovered }
    /// On the CRT a press inverts the control, as the selected bin is inverted.
    private var inverted: Bool { style.onCRT && pressed }

    var body: some View {
        HStack(spacing: 6) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: style.onCRT ? 16 : 14)
                .foregroundStyle(inverted ? style.accentInk : lit ? style.ink : style.secondary)
            Text(style.onCRT ? title.uppercased() : title).lineLimit(1).truncationMode(.middle)
                .font(style.onCRT ? SeveranceFace.font(12) : style.uiFont(size: 12, weight: .medium))
                .tracking(style.onCRT ? 0.6 : 0)
                .foregroundStyle(inverted ? style.accentInk : lit ? style.ink : style.ink.opacity(0.82))
            if let detail {
                Text(style.onCRT ? detail.uppercased() : detail).lineLimit(1)
                    .font(style.onCRT ? SeveranceFace.font(11.5) : style.uiFont(size: 12, weight: .medium))
                    .foregroundStyle(inverted ? style.accentInk : style.secondary)
            }
            if showsChevron {
                CapsaGlyph(icon: .chevron, style: style.look.icons, size: style.onCRT ? 12 : 11)
                    .foregroundStyle(inverted ? style.accentInk : style.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(background, in: .rect(cornerRadius: radius))
        .overlay {
            if style.onCRT {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(inverted || selected ? style.ink : hovered ? style.ink.opacity(0.7) : style.border.opacity(0.65), lineWidth: 1)
                if focused {
                    RoundedRectangle(cornerRadius: style.ringRadius()).inset(by: -3).strokeBorder(style.focus, lineWidth: 1.5)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    private var radius: CGFloat { style.controlRadius }

    private var background: Color {
        guard style.onCRT else { return lit ? style.elevated : .clear }
        return inverted ? style.ink : selected ? style.ink.opacity(0.1) : .clear
    }
}

private struct TerminalPlaceholder: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    /// Status-line meters are enabled by default (D-044, D-065) and configurable in Settings; only surface
    /// an error line here if a session's status-line relay failed to start.
    let metersEnabled: Bool
    let metersError: Bool
    let start: () -> Void

    @FocusState private var startFocused: Bool

    var body: some View {
        let onCRT = style.onCRT
        let ink = Color(hex: SeverancePalette.ink)
        let dialog = Color(hex: SeverancePalette.dialog)
        let line = Color(hex: SeverancePalette.line)
        let halo = Color(hex: SeverancePalette.halo)

        VStack(alignment: .leading, spacing: 0) {
            if onCRT {
                HStack(spacing: 8) {
                    Text(InterfaceLanguage.text("Terminal").uppercased())
                        .font(SeveranceFace.font(10.5))
                        .tracking(1.0)
                    Spacer(minLength: 8)
                    Text(InterfaceLanguage.text("Standby").uppercased())
                        .font(SeveranceFace.font(10.5))
                        .tracking(0.9)
                }
                .foregroundStyle(dialog)
                .padding(.horizontal, 9)
                .frame(height: 19)
                .background(ink)
                .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 12) {
                if space.resolution.isInstalled {
                    if onCRT {
                        HStack(spacing: 8) {
                            SpaceMark(spaceID: space.id, size: 15, iconStyle: style.look.icons)
                            Text(space.definition.name.uppercased())
                                .font(SeveranceFace.font(15))
                                .tracking(1.0)
                            Spacer(minLength: 8)
                            Text(InterfaceLanguage.text("Ready").uppercased())
                                .font(SeveranceFace.font(10.5))
                                .tracking(0.85)
                                .foregroundStyle(style.secondary)
                        }
                        .foregroundStyle(ink)
                        Rectangle()
                            .fill(line.opacity(0.55))
                            .frame(height: 1)
                    }
                    Button(action: start) {
                        HStack(spacing: 9) {
                            CapsaGlyph(icon: .terminal, style: style.look.icons, size: onCRT ? 16 : 17)
                            Text(onCRT ? InterfaceLanguage.format("Start %@", space.definition.name).uppercased() : InterfaceLanguage.format("Start %@", space.definition.name))
                                .tracking(onCRT ? 0.95 : 0)
                        }
                        .font(onCRT ? SeveranceFace.font(13.5) : style.uiFont(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .foregroundStyle(style.accentInk)
                        .background(style.accent, in: .rect(cornerRadius: style.controlRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: style.ringRadius())
                                .strokeBorder(startFocused ? style.ink : .clear, lineWidth: 1.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .focused($startFocused)
                    .focusEffectDisabled()
                    if (space.id == "claude" || space.id == "antigravity"), metersError, metersEnabled {
                        Text("Couldn’t start the status-line meters.")
                            .font(style.uiFont(size: 11.5))
                            .foregroundStyle(style.alert)
                    }
                } else {
                    Label {
                        Text(InterfaceLanguage.text("CLI not installed")).font(style.uiFont(size: 13, weight: .semibold))
                    } icon: {
                        CapsaGlyph(icon: .terminal, style: style.look.icons, size: 16)
                    }
                    Text(space.definition.installHint)
                        .font(style.uiFont(size: 12))
                        .foregroundStyle(style.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(onCRT ? 16 : 14)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(onCRT ? dialog : style.consoleReadout)
        .padding(onCRT ? 2 : 0)
        .background(onCRT ? dialog : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: onCRT ? 1 : style.modalRadius))
        .overlay {
            if onCRT {
                ZStack {
                    Rectangle().strokeBorder(ink.opacity(0.9), lineWidth: 1.2)
                    Rectangle().inset(by: 2).strokeBorder(line.opacity(0.5), lineWidth: 0.75)
                }
                .allowsHitTesting(false)
            } else {
                RoundedRectangle(cornerRadius: style.modalRadius)
                    .strokeBorder(style.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .shadow(color: onCRT ? Color(hex: "#00060D").opacity(0.75) : .clear, radius: 18, x: 0, y: 8)
        .shadow(color: onCRT ? halo.opacity(0.32) : .clear, radius: 8, x: 0, y: 0)
        .padding(12)
        .frame(minWidth: 268, maxWidth: 344)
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
