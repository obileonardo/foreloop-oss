import AppKit
import Carbon.HIToolbox
import ForeloopCore

enum WorkspaceCommand: String, CaseIterable, Identifiable {
    case find, findNext, findPrevious
    /// Saved under the Space picker's old name, so a Command-K binding someone changed still applies (#66).
    case commandPalette = "spacePicker"
    case spaceOverview, spaceBeside, previousSpace, nextSpace
    case shell, codex, antigravity, claude, gemini, mistral, grok, openClaw
    case newTab, splitRight, splitBelow, closePane, history, search, projects, openFolder, instruments, settings, looks, quickTerminal

    case previousTab, nextTab
    /// The pages in the header, in the order their keys stand.
    case agents, channels, work, activity

    var id: Self { self }
    static let spaceCommands: [Self] = [.shell, .codex, .antigravity, .claude, .gemini, .mistral, .grok, .openClaw]

    static func space(_ slot: Int) -> Self? { spaceCommands.indices.contains(slot - 1) ? spaceCommands[slot - 1] : nil }

    func resolvedShortcut(overrides: [String: TerminalShortcut]) -> TerminalShortcut {
        if let saved = overrides[rawValue], saved.isValid { return saved }
        let fallback = defaultShortcut
        // Preserve saved bindings from versions before tab cycling and before the pages had keys.
        if self == .previousTab || self == .nextTab || place != nil,
           overrides.values.contains(where: { $0.isValid && $0.usesSameKeys(as: fallback) }) {
            return TerminalShortcut(keyCode: .max, key: "", modifiers: [])
        }
        return fallback
    }

    var title: String { InterfaceLanguage.text(englishTitle) }

    private var englishTitle: String {
        switch self {
        case .find: "Find in Terminal"
        case .findNext: "Find Next"
        case .findPrevious: "Find Previous"
        case .commandPalette: "Command Palette"
        case .spaceOverview: "Space Overview"
        case .spaceBeside: "Open Space Beside"
        case .previousSpace: "Previous Space"
        case .nextSpace: "Next Space"
        // The eight Space keys follow the bar's order; the raw values stay as saved shortcut keys.
        case .shell: "Switch to Space 1"
        case .codex: "Switch to Space 2"
        case .antigravity: "Switch to Space 3"
        case .claude: "Switch to Space 4"
        case .gemini: "Switch to Space 5"
        case .mistral: "Switch to Space 6"
        case .grok: "Switch to Space 7"
        case .openClaw: "Switch to Space 8"
        case .previousTab: "Previous Tab"
        case .nextTab: "Next Tab"
        case .newTab: "New Tab"
        case .splitRight: "Split Right"
        case .splitBelow: "Split Below"
        case .closePane: "Close Pane"
        case .history: "Command History"
        case .search: "Search Workspace"
        case .projects: "Find Project"
        case .openFolder: "Open Project"
        case .instruments: "Toggle Instruments"
        case .settings: "Settings"
        case .looks: "Looks"
        case .quickTerminal: "Quick Terminal"
        case .agents: "Agents"
        case .channels: "Channels"
        case .work: "Work"
        case .activity: "Activity"
        }
    }

    var defaultShortcut: TerminalShortcut {
        func key(_ code: Int, _ key: String, _ modifiers: [TerminalShortcut.Modifier] = [.command]) -> TerminalShortcut {
            TerminalShortcut(keyCode: UInt16(code), key: key, modifiers: modifiers)
        }
        switch self {
        case .find: return key(kVK_ANSI_F, "f")
        case .findNext: return key(kVK_ANSI_G, "g")
        case .findPrevious: return key(kVK_ANSI_G, "g", [.shift, .command])
        case .commandPalette: return key(kVK_ANSI_K, "k")
        case .spaceOverview: return key(kVK_ANSI_K, "k", [.shift, .command])
        case .spaceBeside: return key(kVK_ANSI_2, "2", [.control, .command])
        case .previousSpace: return key(kVK_LeftArrow, "\u{F702}", [.control])
        case .nextSpace: return key(kVK_RightArrow, "\u{F703}", [.control])
        case .shell: return key(kVK_ANSI_1, "1", [.control])
        case .codex: return key(kVK_ANSI_2, "2", [.control])
        case .antigravity: return key(kVK_ANSI_3, "3", [.control])
        case .claude: return key(kVK_ANSI_4, "4", [.control])
        case .gemini: return key(kVK_ANSI_5, "5", [.control])
        case .mistral: return key(kVK_ANSI_6, "6", [.control])
        case .grok: return key(kVK_ANSI_7, "7", [.control])
        case .openClaw: return key(kVK_ANSI_8, "8", [.control])
        case .previousTab: return key(kVK_ANSI_LeftBracket, "[", [.shift, .command])
        case .nextTab: return key(kVK_ANSI_RightBracket, "]", [.shift, .command])
        case .newTab: return key(kVK_ANSI_T, "t")
        case .splitRight: return key(kVK_ANSI_D, "d")
        case .splitBelow: return key(kVK_ANSI_D, "d", [.shift, .command])
        case .closePane: return key(kVK_ANSI_W, "w", [.option, .command])
        case .history: return key(kVK_ANSI_M, "m", [.shift, .command])
        case .search: return key(kVK_ANSI_F, "f", [.shift, .command])
        case .projects: return key(kVK_ANSI_P, "p")
        case .openFolder: return key(kVK_ANSI_O, "o", [.shift, .command])
        case .instruments: return key(kVK_ANSI_Backslash, "\\")
        case .settings: return key(kVK_ANSI_Comma, ",")
        case .looks: return key(kVK_ANSI_Comma, ",", [.shift, .command])
        case .quickTerminal: return key(kVK_ANSI_Grave, "`", [.control, .option])
        case .agents: return key(kVK_ANSI_1, "1", [.option, .command])
        case .channels: return key(kVK_ANSI_2, "2", [.option, .command])
        case .work: return key(kVK_ANSI_3, "3", [.option, .command])
        case .activity: return key(kVK_ANSI_4, "4", [.option, .command])
        }
    }

    @MainActor
    func perform(in model: PilotModel) {
        if let index = Self.spaceCommands.firstIndex(of: self) { model.selectSlot(index + 1); return }
        switch self {
        case .find: model.openFind()
        case .findNext: model.navigateFind(.next)
        case .findPrevious: model.navigateFind(.previous)
        case .commandPalette: model.openCommandPalette()
        case .spaceOverview: model.toggleSpaceOverview()
        case .spaceBeside: model.chooseSpaceBeside()
        case .previousSpace: model.stepSpace(delta: -1)
        case .nextSpace: model.stepSpace(delta: 1)
        case .previousTab: model.stepTab(forward: false)
        case .nextTab: model.stepTab(forward: true)
        case .newTab: model.newTab()
        case .splitRight: model.splitPane(.right)
        case .splitBelow: model.splitPane(.below)
        case .closePane: model.closeActivePane()
        case .history: model.openHistory()
        case .search: model.openWorkspaceSearch()
        case .projects: model.openProjects()
        case .openFolder: model.chooseProjectFolder()
        case .instruments: model.toggleInstruments()
        case .settings: model.toggleSettings()
        case .looks: model.showThemeInspector.toggle()
        case .quickTerminal: model.toggleQuickTerminal()
        case .agents, .channels, .work, .activity:
            // The same key goes there and comes back.
            guard let page = place?.page else { return }
            if model.workspaceSheet == page { model.workspaceSheet = nil } else { model.showWorkspacePage(page) }
        case .shell, .codex, .antigravity, .claude, .gemini, .mistral, .grok, .openClaw: break
        }
    }

    /// The page this command opens. These work over a page too, so the keyboard moves between them as the header does.
    var place: WorkspacePlace? { WorkspacePlace.allCases.first { $0.command == self } }

    var switchesSpace: Bool {
        self == .previousSpace || self == .nextSpace || Self.spaceCommands.contains(self)
    }

    var permitsRepeat: Bool { self == .findNext || self == .findPrevious || self == .nextSpace || self == .previousSpace }
}

extension TerminalShortcut.Modifier {
    var eventFlag: NSEvent.ModifierFlags {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }

    var symbol: String {
        switch self {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        }
    }
}

extension TerminalShortcut {
    init?(event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers, key.count == 1 else { return nil }
        let flags = Modifier.allCases.filter { event.modifierFlags.contains($0.eventFlag) }
        self.init(keyCode: event.keyCode, key: key.lowercased(), modifiers: flags)
    }

    var eventFlags: NSEvent.ModifierFlags { modifiers.reduce(into: NSEvent.ModifierFlags()) { $0.insert($1.eventFlag) } }

    /// The shortcut in words, for VoiceOver hints: "Control-2".
    var spokenLabel: String {
        let names: [Modifier: String] = [.control: "Control", .option: "Option", .shift: "Shift", .command: "Command"]
        let key = switch keyCode {
        case UInt16(kVK_LeftArrow): "Left Arrow"
        case UInt16(kVK_RightArrow): "Right Arrow"
        case UInt16(kVK_UpArrow): "Up Arrow"
        case UInt16(kVK_DownArrow): "Down Arrow"
        case UInt16(kVK_Return): "Return"
        case UInt16(kVK_Tab): "Tab"
        case UInt16(kVK_Space): "Space"
        default: key.uppercased()
        }
        return (Modifier.allCases.filter(modifiers.contains).compactMap { names[$0] } + [key]).joined(separator: "-")
    }

    var label: String {
        let symbol = switch keyCode {
        case UInt16(kVK_LeftArrow): "←"
        case UInt16(kVK_RightArrow): "→"
        case UInt16(kVK_UpArrow): "↑"
        case UInt16(kVK_DownArrow): "↓"
        case UInt16(kVK_Return): "↩"
        case UInt16(kVK_Tab): "⇥"
        case UInt16(kVK_Space): "Space"
        default: key.uppercased()
        }
        return Modifier.allCases.filter(modifiers.contains).map(\.symbol).joined() + symbol
    }
}
