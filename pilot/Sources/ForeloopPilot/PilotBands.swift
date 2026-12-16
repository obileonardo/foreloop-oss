import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

// Two aligned status bands. Keep the controls centred on the window lights in both window modes.

/// Roadster's drawn Layout popover (study B, Tesla frame 04 SELECT / ACTIVE tiles): pure 0 pt square frame in the
/// Look's panel tone, full keyboard arrow/Return/Escape navigation, VoiceOver labels, and background-only shadow so
/// all tile typography stays crisp vector CoreText.
struct PilotLayoutPopover: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    @FocusState private var focusedLayout: WorkspaceLayout?

    var body: some View {
        let layouts = WorkspaceLayout.allCases
        VStack(alignment: .leading, spacing: Gap.close) {
            HStack {
                Text(verbatim: InterfaceLanguage.text("Layout"))
                    .font(PilotType.reading(.label))
                    .foregroundStyle(style.ink)
                Spacer(minLength: 0)
                PilotLabel(text: "\(layouts.count) modes", size: 10.5, style: style)
            }
            .padding(.bottom, Gap.hair)
            .overlay(alignment: .bottom) {
                WorkspaceRule(.quiet)
            }
            .accessibilityHidden(true)

            VStack(spacing: Gap.close) {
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
        .padding(Gap.inside)
        .frame(width: 224, alignment: .leading)
        .background {
            Rectangle()
                .fill(Color(hex: style.pilot.panel))
                .castShadow(.menu, style)
        }
        .overlay(alignment: .top) {
            WorkspaceRule(.frame).allowsHitTesting(false)
        }
        .overlay {
            Rectangle().strokeBorder(style.bracket, lineWidth: LineWeight.rule).allowsHitTesting(false)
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
            Button(InterfaceLanguage.text("Close Layout Menu")) { model.showLayoutPopover = false }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .focusable(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text("Layout picker"))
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
            HStack(alignment: .bottom, spacing: Gap.close) {
                VStack(alignment: .leading, spacing: Gap.hair) {
                    PilotKey(text: active ? InterfaceLanguage.text("Active") : InterfaceLanguage.text("Select"), color: active ? style.ink : style.secondary,
                             size: 10)
                    Text(verbatim: layout.name)
                        .font(PilotType.tab(.text, weight: active ? .semibold : .medium))
                        .foregroundStyle(active || hovered ? style.ink : style.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Gap.close)
                HStack(spacing: Gap.close) {
                    Text(verbatim: code)
                        .font(PilotType.value(.label, weight: .regular))
                        .foregroundStyle(style.secondary)
                    if active {
                        PilotDiamondMark()
                            .fill(style.signal)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.bottom, Gap.hair)
            }
            .padding(.horizontal, Gap.inside)
            .padding(.vertical, Gap.close)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tileBackground)
            .overlay(alignment: .top) {
                if !active {
                    Rectangle().fill(hovered ? style.mist : style.bracket).frame(height: 1)
                }
            }
            .overlay {
                if active {
                    Rectangle().strokeBorder(style.ink, lineWidth: increased ? LineWeight.strong : LineWeight.frame)
                } else if increased {
                    Rectangle().strokeBorder(style.bracket, lineWidth: LineWeight.rule)
                }
            }
            .shadow(color: active && style.isDark && !increased ? .black.opacity(Light.mid) : .clear, radius: 8)
            .overlay {
                if focused {
                    Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: LineWeight.strong)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityIdentifier("layout.option." + layout.rawValue)
        .accessibilityLabel(InterfaceLanguage.text("Layout") + ": " + layout.name)
        .accessibilityValue(active ? InterfaceLanguage.text("Active") : InterfaceLanguage.text("Select"))
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    /// Solid, so the pairs measured in `PilotTonesTests` are the pairs drawn.
    private var tileBackground: Color {
        if active { return Color(hex: increased ? style.pilot.sheet : style.pilot.activeTile) }
        return hovered ? style.elevated : Color(hex: style.pilot.sheet)
    }
}

/// Seats a group on the display's upper edge: as high as the curve runs there, and turned to lie along it.
struct PilotArcSeat: ViewModifier {
    nonisolated static let space = "pilot.band"
    let bow: CGFloat

    func body(content: Content) -> some View {
        content.visualEffect { [bow] content, proxy in
            let width = proxy.bounds(of: .named(Self.space))?.width ?? 0
            // The glass reaches 31 pt past the band at each end, less the 4 pt of its corners.
            let half = width / 2 + 31
            let u = width > 0 ? (proxy.frame(in: .named(Self.space)).midX - width / 2) / half : 0
            return content
                .rotationEffect(.radians(atan(-2 * bow * u / half)))
                .offset(y: -bow * u * u)
        }
    }
}

/// The band along the top of the display. The Space stands on the axis between the two instrument banks, with the pages
/// on either side of it: Agents and Channels, then Work and Activity. The session's readings keep the outer left and
/// Settings and Tools the outer right, so both wings follow the arc.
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

    private var browsing: Bool { model.page != nil }

    var body: some View {
        let current = branchPlace == place ? branch : nil
        GeometryReader { geometry in
            let width = min(300, geometry.size.width * 0.24)
            let wing = max(0, (geometry.size.width - width) / 2)
            HStack(spacing: 0) {
                HStack(spacing: Gap.inside) {
                    ViewThatFits(in: .horizontal) {
                        readings(branch: current, grid: true)
                        readings(branch: current, grid: false)
                        readings(branch: nil, grid: false)
                    }
                    .modifier(PilotArcSeat(bow: bow))
                    Spacer(minLength: 0)
                    HeaderKeys(model: model, places: [.agents, .channels], tools: false).modifier(PilotArcSeat(bow: bow)).layoutPriority(1)
                }
                .frame(width: wing)
                centre
                    .frame(width: width, height: PilotMetrics.sessionBandHeight)
                HStack(spacing: Gap.inside) {
                    HeaderKeys(model: model, places: [.work, .activity], tools: false).modifier(PilotArcSeat(bow: bow)).layoutPriority(1)
                    Spacer(minLength: 0)
                    HeaderKeys(model: model, places: []).modifier(PilotArcSeat(bow: bow))
                }
                .frame(width: wing)
            }
            .frame(height: PilotMetrics.sessionBandHeight)
            .coordinateSpace(.named(PilotArcSeat.space))
        }
        .padding(.horizontal, style.gaps.section)
        .frame(height: PilotMetrics.sessionBandHeight)
        .task(id: place) { await readBranch(for: place) }
    }

    /// The Space, or the way back to it.
    @ViewBuilder private var centre: some View {
        if browsing {
            TerminalKey(model: model)
        } else {
            HStack(spacing: Gap.close) {
                SpaceMark(spaceID: space.id, size: style.glyphs.control, iconStyle: style.look.icons)
                Text(verbatim: space.definition.name)
                    .font(PilotType.title(.title, weight: .bold))
                    .minimumScaleFactor(0.85).lineLimit(1).truncationMode(.middle)
            }
            .foregroundStyle(style.ink)
            .padding(.horizontal, Gap.close)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                Rectangle().fill(style.signal).frame(width: 42, height: LineWeight.strong)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(space.definition.name)
            .accessibilityAddTraits(.isHeader)
            .help(space.definition.name)
        }
    }

    private func readings(branch: String?, grid: Bool) -> some View {
        HStack(spacing: 0) {
            SessionStatus(status: space.terminalStatus)
            if let branch {
                PilotDot(style: style)
                reading(InterfaceLanguage.text("Branch"), branch, help: place.current)
            }
            if grid, let terminal = space.terminalState {
                PilotDot(style: style)
                PilotGridReading(terminal: terminal, style: style)
            }
        }
        .fixedSize()
    }

    /// A label in title case, quiet, and its lit value, read as one: "Branch, main" (study-v3: the Roadster's labels
    /// are regular and dim, its values bold and bright, at one cap height). A name takes SF Pro; code (a branch,
    /// a path) keeps the terminal's monospace.
    private func reading(_ name: String, _ value: String, key: String? = nil, help: String? = nil,
                         quiet: Bool = false, word: Bool = false) -> some View {
        HStack(spacing: Gap.close) {
            PilotLabel(text: key ?? name, style: style)
            Text(verbatim: value)
                .font(word ? PilotType.reading(.label) : PilotType.value(.label, weight: .semibold))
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

    private var reportedPath: String? {
        guard let path = space.reportedDirectory, path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return path
    }

    private var place: BranchPlace {
        let launch = space.sessionDirectory ?? model.activeProjectPath
        return BranchPlace(current: reportedPath ?? launch, launch: launch)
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
        HStack(spacing: Gap.close) {
            PilotLabel(text: InterfaceLanguage.text("Grid"), style: style)
            Text(verbatim: value)
                .font(PilotType.value(.label, weight: .semibold))
                .foregroundStyle(style.ink)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Terminal grid"))
        .accessibilityValue(terminal.surfaceSize.map { "\($0.columns) columns by \($0.rows) rows" } ?? "Not available")
    }
}
