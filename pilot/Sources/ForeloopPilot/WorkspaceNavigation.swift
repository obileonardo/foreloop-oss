import ForeloopCore
import SwiftUI

// The way around Foreloop. One group of keys lives in the header of each layout's own screen, in the same place over
// the terminal and over a page. A lit key says where you are, and a page covers only what is under the header.

/// The four pages beside the terminal.
enum WorkspacePlace: CaseIterable, Identifiable {
    case agents, channels, work, activity

    var id: Self { self }

    var page: WorkspaceSheet {
        switch self {
        case .agents: .agents
        case .channels: .channels
        case .work: .projectWork
        case .activity: .agentActivity
        }
    }

    var name: String {
        switch self {
        case .agents: "Agents"
        case .channels: "Channels"
        case .work: "Work"
        case .activity: "Activity"
        }
    }

    var icon: WorkspaceIcon {
        switch self {
        case .agents: .agents
        case .channels: .channels
        case .work: .layers
        case .activity: .agentActivity
        }
    }

    var command: WorkspaceCommand {
        switch self {
        case .agents: .agents
        case .channels: .channels
        case .work: .work
        case .activity: .activity
        }
    }

    var identifier: String { self == .work ? "workspace.project" : "workspace." + name.lowercased() }
}

// MARK: - Where a page goes

/// The part of a layout's screen that a page covers: everything under the header.
struct PageSlotKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

extension View {
    /// Marks what a page covers. It keeps its size while covered, so the terminal under it keeps its rows and columns.
    /// `leading` holds the page to the header's own edge where a scale or a ruler stands outside it.
    func pageSlot(covered: Bool, leading: CGFloat = 0) -> some View {
        opacity(covered ? 0 : 1).allowsHitTesting(!covered).behindWorkspaceModal(covered)
            .background {
                Color.clear.anchorPreference(key: PageSlotKey.self, value: .bounds) { $0 }.padding(.leading, leading)
            }
    }
}

// MARK: - The header's row

/// Three parts in a header: where you are, the keys, and what the session reports. The keys stand on the screen's own
/// axis and keep their words while both sides leave room. Past that they shorten to icons, and only then step aside.
struct HeaderRow: Layout {
    var gap: CGFloat = Gap.inside
    /// From the middle of this row to the middle of the screen it sits on.
    var axis: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(2 * gap) { $0 + $1.width },
                      height: proposal.height ?? sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        func width(_ index: Int, _ proposed: CGFloat?) -> CGFloat {
            subviews[index].sizeThatFits(ProposedViewSize(width: proposed, height: bounds.height)).width
        }
        func place(_ index: Int, _ x: CGFloat, _ size: CGFloat, _ anchor: UnitPoint) {
            subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.midY), anchor: anchor,
                                  proposal: ProposedViewSize(width: size + 0.5, height: bounds.height))
        }
        let left = width(0, 0), right = width(2, 0)
        let words = width(1, nil), icons = width(1, 0)
        let middle = bounds.width / 2 + axis
        let room = 2 * min(middle - left - gap, bounds.width - right - gap - middle)
        let keys: CGFloat, x: CGFloat
        if room >= icons {
            keys = room >= words ? words : width(1, room)
            x = middle - keys / 2
        } else {
            let free = bounds.width - left - right - 2 * gap
            keys = width(1, free)
            x = left + gap + max(0, (free - keys) / 2)
        }
        place(1, x, keys, .leading)
        place(0, 0, max(left, x - gap), .leading)
        place(2, bounds.width, max(right, bounds.width - x - keys - gap), .trailing)
    }
}

// MARK: - The session's state

/// What the session is doing, as a mark and a word. The mark's shape tells the states apart without its colour: full
/// while it runs, half while it starts, hollow before that, a tick when the program ended well and a sign when not.
struct SessionStatus: View {
    let status: SpaceRuntime.TerminalStatus
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        HStack(spacing: Gap.tight + Gap.hair) {
            mark.frame(width: style.glyphs.inline, height: style.glyphs.inline).accessibilityHidden(true)
            Text(verbatim: status.label).lineLimit(1)
        }
        .font(style.controlFont(.regular))
        .textCase(style.capitalKeys ? .uppercase : nil)
        .tracking(style.capitalKeys ? Tracking.caps : 0)
        .foregroundStyle(status == .failed ? style.alert : style.secondary)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Status"))
        .accessibilityValue(status.label)
    }

    @ViewBuilder private var mark: some View {
        let shape = style.chrome == .pilotHUD ? AnyInsettableShape(Circle()) : AnyInsettableShape(Rectangle())
        Group {
            switch status {
            case .open: shape.fill(style.ink)
            case .starting:
                shape.strokeBorder(style.ink, lineWidth: LineWeight.rule)
                    .overlay { shape.fill(style.ink).mask(alignment: .leading) { Rectangle().frame(width: 4) } }
            case .ready, .unavailable: shape.strokeBorder(style.secondary, lineWidth: LineWeight.rule)
            case .finished, .failed: EmptyView()
            }
        }
        .frame(width: 8, height: 8)
        .overlay {
            if status == .finished { CapsaGlyph(icon: .done, size: style.glyphs.inline).foregroundStyle(style.ink) }
            if status == .failed { CapsaGlyph(icon: .alert, size: style.glyphs.inline) }
        }
    }
}

// MARK: - The keys

/// The places, then Settings and Tools. Words first; icons alone when the header is narrow.
struct HeaderKeys: View {
    @ObservedObject var model: PilotModel
    var places = WorkspacePlace.allCases
    var tools = true
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(words: true)
            row(words: false)
        }
    }

    private func row(words: Bool) -> some View {
        HStack(spacing: style.chrome == .siloRegister ? 0 : Gap.hair) {
            ForEach(places) { place in
                HeaderKey(icon: place.icon, name: place.name, word: words, shortcut: model.shortcut(place.command).label,
                          selected: model.workspaceSheet == place.page, identifier: place.identifier) {
                    model.showWorkspacePage(place.page)
                }
                if style.chrome == .siloRegister, place != places.last || tools { cellRule }
            }
            if tools {
                if !places.isEmpty, style.chrome != .siloRegister {
                    WorkspaceRule(.quiet, vertical: true).frame(height: Height.mark).padding(.horizontal, Gap.tight)
                }
                HeaderKey(icon: .settings, name: "Settings", word: false, shortcut: model.shortcut(.settings).label,
                          selected: model.openWindows.contains(.settings), identifier: "workspace.settings") { model.toggleSettings() }
                if style.chrome == .siloRegister { cellRule }
                // Everything that has no key of its own, in one searchable list.
                HeaderKey(icon: .command, name: "Tools", word: words, shortcut: model.shortcut(.commandPalette).label,
                          selected: model.workspaceSheet == .commandPalette, identifier: "workspace.tools", action: model.openTools)
            }
        }
        .overlay {
            if style.chrome == .siloRegister { Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
        }
        .fixedSize(horizontal: true, vertical: style.chrome != .siloRegister)
    }

    private var cellRule: some View {
        WorkspaceRule(.frame, vertical: true)
    }
}

/// One key of the header. Its icon never stands alone without a name: the tooltip and VoiceOver carry it.
struct HeaderKey: View {
    let icon: WorkspaceIcon
    let name: String
    var word = true
    var shortcut: String? = nil
    var selected = false
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { HeaderKeyLabel(icon: icon, name: word ? name : nil) }
            .buttonStyle(HeaderKeyStyle(selected: selected, wide: word))
            .workspaceHelp(name, shortcut: shortcut)
            .accessibilityLabel(InterfaceLanguage.text(name))
            .accessibilityIdentifier(identifier)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The way back to the terminal, where the Space's name stands when there is no page.
struct TerminalKey: View {
    @ObservedObject var model: PilotModel
    /// Says whose terminal it goes back to, where the header has no other place for the Space's name.
    var showsSpace = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Button { model.workspaceSheet = nil } label: {
            HStack(spacing: Gap.close) {
                HeaderKeyLabel(icon: .chevronRight, name: "Terminal", mirrored: true)
                if showsSpace {
                    WorkspaceRule(.quiet, vertical: true).frame(height: Height.mark)
                    Text(verbatim: model.activeSpace.definition.name).lineLimit(1)
                }
            }
        }
            .buttonStyle(HeaderKeyStyle(selected: false, wide: true))
            .workspaceHelp("Back to the terminal", shortcut: "esc")
            .accessibilityLabel(InterfaceLanguage.text("Terminal"))
            .accessibilityValue(showsSpace ? model.activeSpace.definition.name : "")
            .accessibilityIdentifier("workspace.terminal")
    }
}

private struct HeaderKeyLabel: View {
    let icon: WorkspaceIcon
    let name: String?
    var mirrored = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        if style.chrome == .siloRegister, name != nil, !mirrored {
            VStack(spacing: Gap.tight) { glyph; word }
        } else {
            HStack(spacing: Gap.tight + Gap.hair) { glyph; word }
        }
    }

    private var glyph: some View {
        CapsaGlyph(icon: icon, size: style.glyphs.control).scaleEffect(x: mirrored ? -1 : 1)
    }

    @ViewBuilder private var word: some View {
        if let name { Text(verbatim: InterfaceLanguage.text(name)).lineLimit(1).fixedSize() }
    }
}

/// A header key in each layout's own material. It is quieter than the terminal until the pointer arrives or it marks
/// the place.
struct HeaderKeyStyle: ButtonStyle {
    let selected: Bool
    let wide: Bool

    func makeBody(configuration: Configuration) -> some View { KeyBody(configuration: configuration, selected: selected, wide: wide) }

    private struct KeyBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let wide: Bool
        @Environment(\.workspaceStyle) private var style
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false

        var body: some View {
            let state = ControlState(enabled: enabled, hovered: hovered && enabled, pressed: configuration.isPressed,
                                     focused: focused, selected: selected)
            let cell = style.chrome == .siloRegister
            // The least width stands behind the label. A minimum on the frame would tell a narrow header that the key can
            // shrink below its own words.
            ZStack {
                Color.clear.frame(width: cell ? (wide ? (style.compact ? 72 : 84) : 40) : Height.control, height: 0)
                configuration.label
                    .font(style.controlFont(cell && style.compact ? .small : .regular))
                    .textCase(style.capitalKeys ? .uppercase : nil)
                    .tracking(style.capitalKeys ? Tracking.caps : 0)
                    .foregroundStyle(style.controlInk(.quiet, state))
                    .padding(.horizontal, cell || wide ? Gap.close : 0)
            }
                .frame(minHeight: Height.control, maxHeight: cell ? .infinity : Height.control)
                .background { ControlFace(role: .quiet, state: state, joined: cell) }
                .contentShape(Rectangle())
                .controlFocusRing(state.focused)
                // The lit key changes with the page, at once. Only the pointer's light eases.
                .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.state), value: state.hovered)
                .onHover { hovered = $0 }
                .focusEffectDisabled()
        }
    }
}
