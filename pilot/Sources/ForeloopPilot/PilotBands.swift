import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

// Two aligned status bands. Keep the controls centred on the window lights in both window modes.

/// The title bar as a status band: the wordmark, Project and Layout, then Approvals, Instruments and Look, each a
/// key above its value. The controls are borderless until hovered, lit while what they open is
/// showing, and ringed in the focus colour from the keyboard. When the row would truncate, the keys and dots drop and
/// the glyphs say what each control is.
struct PilotTitleBar: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let metrics: WindowDragRegion.Metrics
    let showsInstruments: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(keys: true)
            row(keys: false)
            row(keys: false, compact: true)
        }
        .titleBarPlacement(style, metrics: metrics, trailing: 24)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            Rectangle().fill(style.rim).frame(height: 1).accessibilityHidden(true)
        }
    }

    private func row(keys: Bool, compact: Bool = false) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                ThemeLogoMark(layout: .roadster, color: style.ink, secondary: style.focus, size: 17)
                if !compact {
                    Text(verbatim: "FORELOOP")
                        .font(PilotType.title(12.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(style.ink)
                        .fixedSize()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Foreloop")
            .accessibilityAddTraits(.isHeader)
            .padding(.trailing, keys ? 18 : 10)
            if !BuildVariant.isDaily { TestBuildBadge(style: style, compact: compact).padding(.trailing, 8) }
            HStack(spacing: 0) {
                PilotBandControl(icon: .folder, key: keys ? InterfaceLanguage.text("Project") : nil, value: model.activeProjectName,
                                 showsChevron: true, selected: model.showProjects, style: style) { model.toggleProjects() }
                    .frame(minWidth: 94)
                    .accessibilityLabel("Project: \(model.activeProjectName)")
                    .help("\(model.activeProjectName) · \(InterfaceLanguage.text("Find Project")) (\(model.shortcut(.projects).label))")
                if keys { PilotDot(style: style, spacing: 3) }
                PilotLayoutControl(model: model, style: style, showsKey: keys)
            }
            .layoutPriority(1)
            WorkspaceActions(model: model, style: style).frame(maxWidth: .infinity)
            HStack(spacing: 0) {
                SoundControl(style: style)
                PilotBandControl(icon: .shield, key: keys ? InterfaceLanguage.text("Approvals") : nil, value: model.channelPolicy.indicator, showsChevron: true,
                                 selected: model.openWindows.contains(.approvals), style: style, action: model.showApprovals)
                    .accessibilityLabel("Approvals: \(model.channelPolicy.displayName)")
                    .help(model.channelPolicy.explanation)
                if keys { PilotDot(style: style, spacing: 3) }
                PilotBandControl(icon: .sidebar, key: keys ? InterfaceLanguage.text("Instruments") : nil, value: showsInstruments ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off"),
                                 lamp: showsInstruments, selected: false, style: style) { model.toggleInstruments() }
                    .accessibilityLabel(InterfaceLanguage.text("Instruments"))
                    .accessibilityValue(showsInstruments ? InterfaceLanguage.text("Shown") : InterfaceLanguage.text("Hidden"))
                    .help(Text(verbatim: "Toggle Instruments (\(model.shortcut(.instruments).label))"))
                if keys { PilotDot(style: style, spacing: 3) }
                PilotBandControl(icon: .looks, key: keys ? InterfaceLanguage.text("Look") : nil, value: style.look.preset.name, showsChevron: true,
                                 selected: model.showThemeInspector, style: style) { model.showThemeInspector.toggle() }
                    .accessibilityLabel("Look: \(style.look.preset.name)")
                    .help("Toggle Looks (\(model.shortcut(.looks).label))")
            }
            .fixedSize()
        }
    }
}

/// The Layout control: the band's key and value, toggling Roadster's drawn square Layout popover (`roadster-B-layout-popover`).
private struct PilotLayoutControl: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let showsKey: Bool

    var body: some View {
        PilotBandControl(icon: .presets, key: showsKey ? InterfaceLanguage.text("Layout") : nil, value: model.workspaceLayout.name,
                         showsChevron: true, selected: model.showLayoutPopover, style: style) {
            InterfaceSounds.shared.play(model.showLayoutPopover ? .dismissPicker : .layoutPicker)
            model.showLayoutPopover.toggle()
        }
        .fixedSize()
        .anchorPreference(key: LayoutAnchorKey.self, value: .bounds) { $0 }
        .accessibilityLabel("Layout: \(model.workspaceLayout.name)")
        .accessibilityValue(model.showLayoutPopover ? "Expanded" : "Collapsed")
        .accessibilityHint("Shows the four layouts")
        .help("Choose the terminal layout")
    }
}

/// Roadster's drawn Layout popover (study B, Tesla frame 04 SELECT / ACTIVE tiles): pure 0 pt square frame in the
/// Look's panel tone, full keyboard arrow/Return/Escape navigation, VoiceOver labels, and background-only shadow so
/// all tile typography stays crisp vector CoreText.
struct PilotLayoutPopover: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    @FocusState private var focusedLayout: WorkspaceLayout?

    var body: some View {
        let layouts = WorkspaceLayout.allCases
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: InterfaceLanguage.text("Layout"))
                    .font(PilotType.reading(11.5))
                    .foregroundStyle(style.ink)
                Spacer(minLength: 0)
                PilotLabel(text: "\(layouts.count) modes", size: 10.5, style: style)
            }
            .padding(.bottom, 2)
            .overlay(alignment: .bottom) {
                Rectangle().fill(style.rim).frame(height: 1)
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                ForEach(Array(layouts.enumerated()), id: \.element.id) { index, layout in
                    PilotLayoutTile(
                        layout: layout,
                        code: String(format: "%02d", index + 1),
                        active: layout == model.workspaceLayout,
                        focused: focusedLayout == layout,
                        style: style
                    ) {
                        model.selectLayout(layout)
                    }
                    .focusable()
                    .focused($focusedLayout, equals: layout)
                }
            }
        }
        .padding(10)
        .frame(width: 224, alignment: .leading)
        .background {
            Rectangle()
                .fill(Color(hex: style.pilot.panel))
                .shadow(color: .black.opacity(style.isDark ? 0.48 : 0.18), radius: 24, y: 16)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(style.rim).frame(height: 1).allowsHitTesting(false)
        }
        .overlay {
            Rectangle().strokeBorder(style.bracket, lineWidth: 1).allowsHitTesting(false)
        }
        .onAppear {
            focusedLayout = model.workspaceLayout
        }
        .onMoveCommand { direction in
            let current = focusedLayout ?? model.workspaceLayout
            guard let index = layouts.firstIndex(of: current) else { return }
            switch direction {
            case .up:
                focusedLayout = layouts[(index - 1 + layouts.count) % layouts.count]
            case .down:
                focusedLayout = layouts[(index + 1) % layouts.count]
            default:
                break
            }
        }
        .onKeyPress(.return) { model.selectLayout(focusedLayout ?? model.workspaceLayout); return .handled }
        .onExitCommand { model.showLayoutPopover = false }
        .background {
            Button("Close Layout Menu") { model.showLayoutPopover = false }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .focusable(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layout picker")
    }
}

/// Layout tiles retain the SELECT and ACTIVE hierarchy with a solid neutral surface under the active name.
/// The signal marks the active diamond and the outside keyboard focus ring.
private struct PilotLayoutTile: View {
    let layout: WorkspaceLayout
    let code: String
    let active: Bool
    let focused: Bool
    let style: WorkspaceStyle
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var increased: Bool { contrast == .increased }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    PilotKey(text: active ? InterfaceLanguage.text("Active") : InterfaceLanguage.text("Select"), color: active ? style.ink : style.secondary,
                             size: 10)
                    Text(verbatim: layout.name)
                        .font(PilotType.tab(13, weight: active ? .semibold : .medium))
                        .foregroundStyle(active || hovered ? style.ink : style.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Text(verbatim: code)
                        .font(PilotType.value(10, weight: .regular))
                        .foregroundStyle(style.secondary)
                    if active {
                        PilotDiamondMark()
                            .fill(style.focus)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.bottom, 2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tileBackground)
            .overlay(alignment: .top) {
                if !active {
                    Rectangle().fill(hovered ? style.mist : style.bracket).frame(height: 1)
                }
            }
            .overlay {
                if active {
                    Rectangle().strokeBorder(style.ink, lineWidth: increased ? 2 : 1.5)
                } else if increased {
                    Rectangle().strokeBorder(style.bracket, lineWidth: 1)
                }
            }
            .shadow(color: active && style.isDark && !increased ? .black.opacity(0.32) : .clear, radius: 8)
            .overlay {
                if focused {
                    Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityIdentifier("layout.option." + layout.rawValue)
        .accessibilityLabel("\(layout.name) layout")
        .accessibilityValue(active ? InterfaceLanguage.text("Active") : InterfaceLanguage.text("Select"))
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    /// Solid, so the pairs measured in `PilotTonesTests` are the pairs drawn.
    private var tileBackground: Color {
        if active { return Color(hex: increased ? style.pilot.sheet : style.pilot.activeTile) }
        return hovered ? style.elevated : Color(hex: style.pilot.sheet)
    }
}

/// One control in a status band: a Capsa glyph, a key in mist, the value, and a chevron for menus. Instruments
/// shows a square annunciator lamp (filled in the signal while on, hollow bracket outline while off).
struct PilotBandControl: View {
    let icon: WorkspaceIcon
    var key: String?
    let value: String
    var showsChevron = false
    var lamp: Bool? = nil
    var selected = false
    let style: WorkspaceStyle
    let action: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(PilotBandControlStyle(icon: icon, key: key, value: value, showsChevron: showsChevron, lamp: lamp,
                                               selected: selected, focused: focused, style: style))
            .focused($focused)
            .focusEffectDisabled()
    }
}

private struct PilotBandControlStyle: ButtonStyle {
    let icon: WorkspaceIcon
    let key: String?
    let value: String
    let showsChevron: Bool
    let lamp: Bool?
    let selected: Bool
    let focused: Bool
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        PilotBandControlFace(icon: icon, key: key, value: value, showsChevron: showsChevron, lamp: lamp,
                             lit: selected || configuration.isPressed, focused: focused, style: style)
    }
}

private struct PilotBandControlFace: View {
    let icon: WorkspaceIcon
    let key: String?
    let value: String
    let showsChevron: Bool
    let lamp: Bool?
    let lit: Bool
    let focused: Bool
    let style: WorkspaceStyle
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 7) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: 13, layout: .roadster)
                .foregroundStyle(lit || hovered ? style.ink : style.secondary)
            VStack(alignment: .leading, spacing: 0) {
                if let key { PilotKey(text: key, color: style.mist) }
                HStack(spacing: 5) {
                    if let lamp {
                        Group {
                            if lamp {
                                Rectangle().fill(style.focus)
                            } else {
                                Rectangle().strokeBorder(style.bracket, lineWidth: 1)
                            }
                        }
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    }
                    Text(verbatim: value)
                        .font(PilotType.reading(12))
                        .foregroundStyle(style.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if showsChevron {
                CapsaGlyph(icon: .chevron, style: style.look.icons, size: 11)
                    .foregroundStyle(style.secondary)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: key == nil ? 26 : 32)
        .background(lit ? style.elevated : .clear, in: Rectangle())
        .overlay {
            Rectangle().strokeBorder(lit ? style.focus : hovered ? style.bracket : .clear, lineWidth: 1)
        }
        .overlay {
            if focused { Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: 2) }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

/// A central Space identifier sits on the same axis as the two instrument banks.
/// The wings carry the current location and terminal telemetry, with the path dropping first.
struct PilotSessionBand: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let roomy: Bool
    let bow: CGFloat

    @State private var branch: String?
    @State private var branchPlace: BranchPlace?

    private struct BranchPlace: Equatable {
        let current: String
        let launch: String
    }

    var body: some View {
        let current = branchPlace == place ? branch : nil
        GeometryReader { geometry in
            let width = min(390, geometry.size.width * 0.38)
            let wing = max(0, (geometry.size.width - width) / 2 - 24)
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    readings(branch: current, path: true)
                    readings(branch: current, path: false)
                    reading(InterfaceLanguage.text("Project"), projectName, word: true)
                    Text(verbatim: projectName)
                        .font(PilotType.reading(12)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(style.ink).help(projectName)
                }
                .frame(width: wing, alignment: .leading)
                .rotationEffect(.radians(2.75 * bow / max(1, geometry.size.width)), anchor: .leading)
                .offset(y: -bow * 0.88)
                HStack(spacing: 9) {
                    SpaceMark(spaceID: space.id, size: 15, iconStyle: style.look.icons)
                    Text(verbatim: space.definition.name)
                        .font(PilotType.title(13, weight: .bold)).tracking(0.45)
                        .minimumScaleFactor(0.76).lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(style.ink)
                .padding(.horizontal, 6)
                .frame(width: width, height: PilotMetrics.sessionBandHeight)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(style.focus).frame(width: 42, height: 2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(space.definition.name)
                .accessibilityAddTraits(.isHeader)
                .help(space.definition.name)
                HStack(spacing: 0) {
                    state
                    PilotDot(style: style)
                    if let terminal = space.terminalState {
                        PilotGridReading(terminal: terminal, style: style)
                    } else {
                        reading(InterfaceLanguage.text("Grid"), "--", quiet: true)
                    }
                }
                .frame(width: wing, alignment: .trailing)
                .rotationEffect(.radians(-2.75 * bow / max(1, geometry.size.width)), anchor: .trailing)
                .offset(y: -bow * 0.88)
            }
            .padding(.horizontal, 24)
            .frame(height: PilotMetrics.sessionBandHeight)
        }
        .frame(height: PilotMetrics.sessionBandHeight)
        .task(id: place) { await readBranch(for: place) }
    }

    private func readings(branch: String?, path: Bool) -> some View {
        HStack(spacing: 0) {
            reading(InterfaceLanguage.text("Project"), projectName, word: true)
            if let branch {
                PilotDot(style: style)
                reading(InterfaceLanguage.text("Branch"), branch)
            }
            if path && displayedPath != projectName {
                PilotDot(style: style)
                reading(reportedPath == nil ? InterfaceLanguage.text("Launch path") : InterfaceLanguage.text("Path"), displayedPath, key: InterfaceLanguage.text("Path"), help: place.current)
            }
        }
        .fixedSize()
    }

    /// A label in title case, quiet, and its lit value, read as one: "Branch, main" (study-v3: the Roadster's labels
    /// are regular and dim, its values bold and bright, at one cap height). A name takes SF Pro; code (a branch,
    /// a path) keeps the terminal's monospace.
    private func reading(_ name: String, _ value: String, key: String? = nil, help: String? = nil,
                         quiet: Bool = false, word: Bool = false) -> some View {
        HStack(spacing: 7) {
            PilotLabel(text: key ?? name, style: style)
            Text(verbatim: value)
                .font(word ? PilotType.reading(11.5) : PilotType.value(12, weight: .semibold))
                .foregroundStyle(quiet ? style.secondary : style.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .help(help ?? value)
    }

    /// The mark and status word communicate state independently of hue.
    private var state: some View {
        let status = space.terminalStatus
        let wordColor: Color = switch status {
        case .open: Color(hex: style.pilot.statusWord)
        case .starting: style.mist
        case .ready: style.secondary
        case .unavailable: style.alert
        }
        return HStack(spacing: 7) {
            Group {
                switch status {
                case .open: Circle().fill(style.ok)
                case .starting: Rectangle().fill(style.mist)
                case .ready: Rectangle().strokeBorder(style.bracket, lineWidth: 1)
                case .unavailable: Rectangle().strokeBorder(style.alert, lineWidth: 1)
                }
            }
            .frame(width: 6, height: 6)
            PilotKey(text: status.label, color: wordColor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Terminal status")
        .accessibilityValue(status.label)
    }

    private var projectName: String {
        let name = URL(fileURLWithPath: model.activeProjectPath).lastPathComponent
        return name.isEmpty ? InterfaceLanguage.text("None") : name
    }

    private var reportedPath: String? {
        guard let path = space.reportedDirectory, path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return path
    }

    private var place: BranchPlace {
        let launch = space.sessionDirectory ?? model.activeProjectPath
        return BranchPlace(current: reportedPath ?? launch, launch: launch)
    }

    /// The path as the Workstation and Silo show it: relative to the folder above the launch path when inside it,
    /// otherwise from the home folder.
    private var displayedPath: String {
        let current = URL(fileURLWithPath: place.current).pathComponents
        let root = URL(fileURLWithPath: place.launch).deletingLastPathComponent().pathComponents
        if current.count > root.count, current.starts(with: root) {
            return current.dropFirst(root.count).joined(separator: "/")
        }
        return (place.current as NSString).abbreviatingWithTildeInPath
    }

    private func readBranch(for place: BranchPlace) async {
        while !Task.isCancelled {
            let name = await Task.detached(priority: .utility) {
                TerminalBranch.head(in: place.current, launchedIn: place.launch).flatMap(TerminalBranch.read)
            }.value
            guard !Task.isCancelled else { return }
            if branchPlace != place { branchPlace = place }
            if branch != name { branch = name }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// GRID columns by rows, read off the live terminal.
private struct PilotGridReading: View {
    @ObservedObject var terminal: TerminalViewState
    let style: WorkspaceStyle

    var body: some View {
        let value = terminal.surfaceSize.map { "\($0.columns) × \($0.rows)" } ?? "--"
        HStack(spacing: 7) {
            PilotLabel(text: InterfaceLanguage.text("Grid"), style: style)
            Text(verbatim: value)
                .font(PilotType.value(12, weight: .semibold))
                .foregroundStyle(style.ink)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Terminal grid")
        .accessibilityValue(terminal.surfaceSize.map { "\($0.columns) columns by \($0.rows) rows" } ?? "Not available")
    }
}
