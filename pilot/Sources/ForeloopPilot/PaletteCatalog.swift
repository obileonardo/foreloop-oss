import Foundation
import ForeloopCore

/// A command palette row and what choosing it does (#66).
struct PaletteEntry {
    let item: PaletteItem
    var icon: WorkspaceIcon? = nil
    /// The menu a command sits in.
    var menu = ""
    let run: @MainActor () -> Void
}

/// Every row the command palette offers (#66, D-052): the bar's Spaces, the layouts and Silo themes, the Looks, the
/// registered Projects and the menu bar's commands, each with the shortcut its menu item shows. A command whose menu
/// item is disabled now (Remove from Bar on the Shell, Refresh Usage with nothing to refresh) is left out.
/// `--probe-command-palette` fails if an enabled menu item has no row here, so the two can't drift apart.
@MainActor
enum PaletteCatalog {
    static func entries(for model: PilotModel) -> [PaletteEntry] {
        spaces(model) + layouts(model) + looks(model) + projects(model)
            + commands(model)
    }

    static let spacePrefix = "space."

    /// The Space a Space row stands for.
    static func spaceID(of item: PaletteItem) -> String? {
        item.kind == .space ? String(item.id.dropFirst(spacePrefix.count)) : nil
    }

    private static func spaces(_ model: PilotModel) -> [PaletteEntry] {
        model.barSpaces.map { space in
            let id = space.id
            let item = PaletteItem(id: spacePrefix + id, kind: .space, title: space.definition.name,
                                   detail: InterfaceLanguage.text(space.terminalStatus.label), keywords: ["space"],
                                   shortcut: model.spaceShortcut(for: id)?.label ?? "", isCurrent: id == model.activeSpaceID)
            return PaletteEntry(item: item) { model.selectSpace(id: id) }
        }
    }

    private static func layouts(_ model: PilotModel) -> [PaletteEntry] {
        WorkspaceLayout.allCases.map { layout in
            let item = PaletteItem(id: "layout." + layout.rawValue, kind: .layout, title: layout.name, detail: InterfaceLanguage.text("Layout"),
                                   keywords: ["layout"], isCurrent: model.workspaceLayout == layout)
            return PaletteEntry(item: item) { model.selectLayout(layout) }
        }
    }

    private static func looks(_ model: PilotModel) -> [PaletteEntry] {
        LookPreset.allCases.map { preset in
            let words: [String] = switch preset {
            case .midnightGlass: ["dark"]
            case .paperStudio: ["light"]
            case .monoGrid: ["dark", "mono", "oled"]
            }
            let item = PaletteItem(id: "look." + preset.rawValue, kind: .look, title: preset.name, detail: InterfaceLanguage.text("Look"),
                                   keywords: ["look", "theme", "appearance"] + words,
                                   isCurrent: model.look.preset == preset)
            return PaletteEntry(item: item) { model.selectLook(preset) }
        }
    }

    /// Pinned first, then the most recently opened.
    private static func projects(_ model: PilotModel) -> [PaletteEntry] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return model.projects.entries
            .sorted { a, b in
                if a.pinned != b.pinned { return a.pinned }
                let (first, second) = (a.lastOpened ?? .distantPast, b.lastOpened ?? .distantPast)
                if first != second { return first > second }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            .map { project in
                let folder = URL(fileURLWithPath: project.path).deletingLastPathComponent().path
                let shown = folder.hasPrefix(home) ? "~" + String(folder.dropFirst(home.count)) : folder
                let item = PaletteItem(id: "project." + project.path, kind: .project, title: project.name, detail: shown,
                                       keywords: ["project"], isCurrent: project.path == model.activeProjectPath)
                return PaletteEntry(item: item) { model.openProject(URL(fileURLWithPath: project.path)) }
            }
    }

    /// The menu bar's commands in its own order: the Foreloop menu's, Edit's Find, then Spaces, Layout, Terminal,
    /// Workspace and Help. Titles are the menu items' own, without the ellipsis.
    private static func commands(_ model: PilotModel) -> [PaletteEntry] {
        func command(_ title: String, _ keywords: [String] = [], key: WorkspaceCommand? = nil, detail: String = "",
                     current: Bool = false, icon: WorkspaceIcon? = nil, id: String? = nil,
                     _ run: @escaping @MainActor () -> Void) -> PaletteEntry {
            PaletteEntry(item: PaletteItem(id: "command." + (id ?? title), kind: .command, title: InterfaceLanguage.text(title), detail: detail,
                                           keywords: keywords + [title], shortcut: key.map { model.shortcut($0).label } ?? "",
                                           isCurrent: current), icon: icon, run: run)
        }
        func toggle(_ on: Bool) -> String { on ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off") }

        // Each command's second line names the menu it sits in, after its state where it has one, so finding a command
        // here also shows where it lives (Elvis's pick, 7 Dec 2026).
        func inMenu(_ menu: String, _ entries: [PaletteEntry]) -> [PaletteEntry] {
            entries.map { entry in
                var item = entry.item
                let location = InterfaceLanguage.format("%@ menu", InterfaceLanguage.text(menu))
                item.detail = item.detail.isEmpty ? location : "\(item.detail) \u{00B7} \(location)"
                return PaletteEntry(item: item, icon: entry.icon, menu: menu, run: entry.run)
            }
        }

        var list = inMenu("Foreloop", [
            command("Settings", ["preferences", "profiles", "shortcuts"], key: .settings, icon: .settings) {
                model.openSettings()
            },
            command("Looks", ["theme", "appearance", "colours", "fonts", "cursor"], key: .looks, icon: .looks) {
                model.showThemeInspector.toggle()
            },
        ])
        list += inMenu("Edit", [
            command("Find in Terminal", ["search", "scrollback"], key: .find, icon: .search, model.openFind),
            command("Find Next", key: .findNext) { model.navigateFind(.next) },
            command("Find Previous", key: .findPrevious) { model.navigateFind(.previous) },
        ])
        var spaces = [
            command("Space Overview", ["mission control", "all spaces"], key: .spaceOverview, icon: .presets, model.toggleSpaceOverview),
            command("Explore Agents", ["install", "add", "cli"], icon: .bot, model.showExploreAgents),
        ]
        if model.activeSpaceID != SpaceBar.permanentID {
            let id = model.activeSpaceID
            spaces.append(command("Remove \(model.activeSpace.definition.name) from Bar", ["space", "hide"]) {
                model.removeSpace(id: id)
            })
        }
        spaces += [
            command("Add Custom Space", ["cli", "aider", "ollama"], icon: .plus, model.showCustomSpaceEditor),
            command("Platform Accounts", ["login", "versions", "installed"], icon: .plug, model.showPlatformAccounts),
            command("Previous Space", key: .previousSpace) { model.stepSpace(delta: -1) },
            command("Next Space", key: .nextSpace) { model.stepSpace(delta: 1) },
        ]
        list += inMenu("Spaces", spaces)
        list += inMenu("Layout", [
            command("Import or Export Look", ["theme", "file", "iterm", "ghostty"], icon: .upload, model.showLookFileEditor),
        ] + WorkspaceMode.allCases.map { mode in
            command(mode.name, ["mode", "workspace"], detail: InterfaceLanguage.text("Workspace mode"), current: model.workspaceMode == mode,
                    icon: .maximize) {
                model.setWorkspaceMode(mode)
            }
        })
        let preferences = BuildVariant.preferences
        let sessions = preferences.bool(forKey: "sessions.visible")
        list += inMenu("Terminal", [
            command("Sessions Sidebar", ["sessions", "sidebar"], detail: toggle(sessions), current: sessions, icon: .columns) {
                preferences.set(!preferences.bool(forKey: "sessions.visible"), forKey: "sessions.visible")
            },
            command("New Tab", key: .newTab, icon: .plus, model.newTab),
            command("Split Right", ["pane"], key: .splitRight, icon: .columns) { model.splitPane(.right) },
            command("Split Below", ["pane"], key: .splitBelow, icon: .rows) { model.splitPane(.below) },
            command("Close Pane", ["tab"], key: .closePane, icon: .close, model.closeActivePane),
            command("Command History", ["history"], key: .history, icon: .history, model.openHistory),
            command("Command Activity", ["exit code", "duration"], icon: .activity, model.openCommandActivity),
            command("Quick Terminal", ["drop down", "hotkey"], key: .quickTerminal, icon: .terminal, model.toggleQuickTerminal),
            command("Previous Shell Prompt", ["jump"]) { model.jumpToShellPrompt(-1) },
            command("Next Shell Prompt", ["jump"]) { model.jumpToShellPrompt(1) },
        ])
        if model.canChangeSpacePair {
            list += inMenu("Terminal", [
                command("Remote Hosts", ["ssh", "remote"], icon: .terminal, model.showRemoteHosts),
            ])
        }
        if model.activeSpace.tabs.count > 1, model.terminalIsFree {
            list += inMenu("Terminal", [
                command("Previous Tab", key: .previousTab) { model.stepTab(forward: false) },
                command("Next Tab", key: .nextTab) { model.stepTab(forward: true) },
            ])
        }
        let space = model.activeSpace
        var panes = [PaletteEntry]()
        for destination in space.paneDestinations {
            var item = PaletteItem(id: "command.pane.\(destination.id)", kind: .command,
                                   title: destination.title, keywords: ["go to pane"])
            item.paneLocation = destination.location
            panes.append(PaletteEntry(item: item) {
                model.selectPreviewPane(destination.id, tab: destination.tab, in: space)
            })
        }
        if let tab = space.activeTab, tab.layout.paneIDs.count > 1, model.workspaceMode != .focus {
            if space.zoomedPaneID == nil {
                panes.append(command(space.floatingPane == nil ? "Float Pane" : "Dock Pane", [], model.togglePaneFloat))
            }
            if space.floatingPane == nil {
                panes.append(command(space.zoomedPaneID == nil ? "Zoom Pane" : "Restore Panes", [], model.togglePaneZoom))
            }
            let source = tab.selectedPaneID
            for target in space.moveTargets(from: source) {
                for placement in target.placements {
                    panes.append(command(placement.rawValue, ["move pane", target.title], detail: target.title,
                                         id: "move.\(source).\(target.id).\(placement.rawValue)") {
                        guard model.activeSpace === space, space.activePane?.id == source,
                              let drop = space.paneDrop(source, to: target.id, placement: placement) else { return }
                        model.movePane(drop, in: space)
                    })
                }
            }
        }
        list += inMenu("Terminal", panes)
        var workspace = [
            command("Usage History", ["daily", "quota", "agent", "tokens"], icon: .activity, model.openUsageHistory),
            command("Set Up Foreloop", ["setup", "first run"], model.showSetup),
            command("Search Workspace", ["history", "transcripts", "memory", "files"], key: .search,
                    icon: .search, model.openWorkspaceSearch),
            command("Find Project", ["projects"], key: .projects, icon: .search, model.openProjects),
            command("Open Project", ["folder"], key: .openFolder, icon: .folder, model.chooseProjectFolder),
            command("New Work Method Project", ["create"], model.showNewProject),
            command("Project Files", ["file tree", "browse"], icon: .file) { model.browseProjectFiles() },
            command("Toggle Project Preview", ["localhost", "site", "live", "browser"], detail: toggle(model.projectPreview != nil),
                    icon: .columns, model.toggleProjectPreview),
            command("Project Overview", icon: .gitFolder) { model.inspectProject(.projectOverview) },
            command("Project Timeline", ["history"], icon: .history) { model.inspectProject(.projectTimeline) },
            command("Project Context", ["context"], icon: .layers) { model.inspectProject(.projectContext) },
            command("Global Rules", ["rules", "profile"], model.showGlobalRules),
            command("Project Memory", ["memory"], icon: .memory) { model.inspectProject(.projectMemory) },
            command("Project Transcripts", ["transcripts", "sessions"], icon: .file) { model.inspectProject(.projectTranscripts) },
            command("Move Project", ["handoff", "hand off", "agent"], icon: .workflow) { model.showProjectHandoff() },
            command("Skills Library", ["skills"], icon: .skill, model.openSkillLibrary),
            command("Agents", ["roster", "roles"], key: .agents, icon: .agents, model.showAgents),
            command("Channels", ["project", "channel", "tasks"], key: .channels, icon: .channels) { model.showWorkspacePage(.channels) },
            command("Work", ["project", "tasks", "checkpoints", "versions", "restore"], key: .work, icon: .layers) { model.showWorkspacePage(.projectWork) },
            command("Activity", ["agents", "subagents", "workers", "all spaces"], key: .activity, icon: .agentActivity) { model.showWorkspacePage(.agentActivity) },
            command("Approvals", ["inbox", "approve", "pending"], icon: .approval, model.showApprovals),
            command("MCP Servers", ["mcp", "sign in"], icon: .mcp, model.showMCPInventory),
            command("Export Workspace", ["export", "backup"], icon: .upload, model.showWorkspaceExport),
            command("Toggle Instruments", ["meters", "usage"], key: .instruments) { model.toggleInstruments() },
            command("Meter Details", ["meters", "usage"], detail: toggle(model.showInlineMeters)) {
                model.showInlineMeters.toggle()
            },
        ]
        workspace.append(command("Open Space Beside", ["split", "side by side"], key: .spaceBeside, model.chooseSpaceBeside))
        if model.spacePair != nil {
            workspace.append(command("Swap Spaces", ["split", "sides"], model.swapSpaceSides))
            workspace.append(command("Exit Split", ["split", "close"], model.closeSpacePair))
        }
        if model.canRefreshUsage {
            workspace.append(command("Refresh Usage", ["meters", "quota", "limits"], model.refreshUsage))
        }
        workspace.append(command("Secure Keyboard Entry", ["password", "keyboard"],
                                 detail: toggle(model.secureKeyboardEntry), icon: .lock) {
            model.secureKeyboardEntry.toggle()
        })
        if !BuildVariant.isDaily {
            workspace.append(command("Local Call", ["audio", "share", "cast"], icon: .localCall) { model.calls.show(model) })
            workspace.append(command("Join Local Call", ["audio", "guest"], icon: .localCall) { model.calls.show(model, guest: true) })
        }
        list += inMenu("Workspace", workspace)
        list += inMenu("Help", [command("Foreloop Diagnostics", ["logs", "debug"], model.showDiagnostics)])
        return list
    }
}
