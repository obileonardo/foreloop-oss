import AppKit
import ForeloopCore
import SwiftUI

private typealias Portrait = AgentProfile.Portrait

/// The four sizes a face is drawn at. Below `row` the drawing drops its fine lines and enlarges its features.
enum PortraitSize {
    static let tag: CGFloat = 24
    static let row: CGFloat = 32
    static let card: CGFloat = 44
    static let profile: CGFloat = 176
    static let profileCompact: CGFloat = 128
}

/// The face of one agent, the same wherever it appears: on its own plate, so a selected row or a coloured card behind
/// it never changes its contrast, with the eyes on the same line and the same room around the head at every size.
struct AgentPortrait: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let size: CGFloat
    var animated = false
    /// What the agent is doing, as a sign on the corner of the plate. The sign has its own shape in every state.
    var status: WorkspaceStatus? = nil
    /// Off where the portrait already stands on a plate of its own.
    var plate = true
    var yaw: CGFloat = 0
    var pitch: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false
    @State private var glance: CGFloat = 0
    @State private var hovering = false

    /// The plate round the head. Small faces take more of it, and it is whole points so pixel heads stay sharp.
    private var margin: CGFloat {
        switch (style.roundPortraits, size <= PortraitSize.row) {
        case (true, true): 0.05
        case (true, false): 0.08
        case (false, true): 0.03
        case (false, false): 0.06
        }
    }

    private var working: Bool { status == .working }
    private var alive: Bool { !reduceMotion && portrait.blinks && (animated || working || hovering) }

    var body: some View {
        let face = plate ? size - 2 * (size * margin).rounded() : size
        PortraitArtwork(portrait: portrait, style: style, openness: alive && blink ? 0 : 1, yaw: yaw + (alive ? glance : 0), pitch: pitch)
            .frame(width: face, height: face)
            .frame(width: size, height: size)
            .background { if plate { PortraitPlate(style: style) } }
            .overlay(alignment: .bottomTrailing) {
                if let status, status != .idle { PortraitStatus(status: status, style: style, size: size) }
            }
            .onHover { hovering = $0 }
            .task(id: alive ? (working ? 2 : 1) : 0) { await live() }
            .accessibilityHidden(true)
    }

    /// A blink, and now and then a look to one side. The pauses are drawn at random, so a row of agents never blinks
    /// together.
    private func live() async {
        (blink, glance) = (false, 0)
        guard alive else { return }
        do {
            try await Task.sleep(for: .seconds(hovering && !animated && !working ? 0.12 : .random(in: 0.6...4)))
            while !Task.isCancelled {
                withAnimation(WorkspaceMotion.leave(MotionStep.press)) { blink = true }
                try await Task.sleep(for: .milliseconds(105))
                withAnimation(WorkspaceMotion.enter(MotionStep.state)) { blink = false }
                try await Task.sleep(for: .seconds(.random(in: working ? 1.4...3.2 : 2.8...6.4)))
                guard Int.random(in: 0..<3) == 0 else { continue }
                withAnimation(WorkspaceMotion.move(MotionStep.panel)) { glance = Bool.random() ? 0.16 : -0.16 }
                try await Task.sleep(for: .seconds(.random(in: 0.7...1.5)))
                withAnimation(WorkspaceMotion.move(MotionStep.panel)) { glance = 0 }
                try await Task.sleep(for: .seconds(.random(in: 0.8...2)))
            }
        } catch { return }
    }
}

extension WorkspaceStyle {
    /// Severance and Roadster set a face in a round glass, the two ruled layouts in a square plate.
    var roundPortraits: Bool { chrome == .severanceHousing || chrome == .pilotHUD }
    var portraitOutline: AnyInsettableShape {
        roundPortraits ? AnyInsettableShape(Circle()) : AnyInsettableShape(RoundedRectangle(cornerRadius: controlRadius))
    }
}

/// The ground behind a face: the layout's own screen with its own rule.
struct PortraitPlate: View {
    let style: WorkspaceStyle

    var body: some View {
        style.portraitOutline.fill(style.terminal)
            .overlay { style.portraitOutline.strokeBorder(style.frameRule, lineWidth: LineWeight.rule) }
    }
}

/// The sign of what an agent is doing, set into the plate's corner with a gap cut round it.
private struct PortraitStatus: View {
    let status: WorkspaceStatus
    let style: WorkspaceStyle
    let size: CGFloat

    var body: some View {
        let side = min(18, max(12, (size * 0.36).rounded()))
        let alert = status == .failed
        let shape = style.chrome == .pilotHUD || style.chrome == .severanceHousing ? AnyInsettableShape(Circle()) : AnyInsettableShape(Rectangle())
        CapsaGlyph(icon: status.icon, size: side * 0.7)
            .foregroundStyle(alert ? style.terminal : status == .waiting ? style.terminal : style.ink)
            .frame(width: side, height: side)
            .background { shape.fill(alert ? style.alert : status == .waiting ? style.ink : style.terminal) }
            .overlay { shape.strokeBorder(alert ? style.alert : style.ink, lineWidth: LineWeight.rule) }
            .padding(Gap.hair / 2)
            .background { shape.fill(style.terminal) }
            .offset(x: side * 0.28, y: side * 0.28)
    }
}

/// Choosing a face: its style over the top, the heads on one side, what they do and their colour on the other, and the
/// face itself between them.
struct PortraitEditor: View {
    @Binding var agent: AgentProfile
    let style: WorkspaceStyle
    let compact: Bool
    let animated: Bool
    private var people: Bool { !current.treatment(for: style.layout).isAnimal }
    private var current: Portrait { agent.displayedPortrait }
    // Curated portrait backdrop swatches for generated agent avatars.
    private static let colours = ["#76D790", "#5DCAA1", "#63B9F2", "#5C8DDA", "#615FF1", "#8351E6", "#BF4AA3", "#D26FA5", "#9B9B9B"]
    /// A tile and the room its ring stands in. The ring hangs outside the group, so the faces line up with their label.
    private static let tile = PortraitSize.card + 2 * Gap.tight
    /// Four faces and their gaps: the width of the group on each side, so the chosen face stands in the middle.
    private static let side = 4 * PortraitSize.card + 3 * Gap.inside

    var body: some View {
        VStack(spacing: compact ? Gap.close : style.gaps.group) {
            WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Portrait style"), selection: Binding(get: { current.treatment(for: style.layout) }, set: selectStyle), options: Portrait.Treatment.choices(for: style.layout).map {
                                         .init(value: $0, title: InterfaceLanguage.text($0.title))
                                     })
            HStack(alignment: .top, spacing: 0) {
                heads.frame(width: Self.side)
                Spacer(minLength: Gap.inside)
                PortraitIdentity(agent: agent, style: style, compact: compact, animated: animated, named: false)
                Spacer(minLength: Gap.inside)
                manner.frame(width: Self.side)
            }
        }
        .onChange(of: agent.id) { ColourPanel.shared.close() }
        .onDisappear { ColourPanel.shared.close() }
    }

    private func selectStyle(_ treatment: Portrait.Treatment) {
        var next = current
        next.select(treatment, for: style.layout)
        apply(next, cue: .shape)
    }

    private func heading(_ text: String) -> some View {
        FieldLabel(text).frame(maxWidth: .infinity, minHeight: Height.tag, alignment: .leading)
    }

    private var heads: some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            heading(people ? "People" : "Animals")
            Grid(horizontalSpacing: Gap.tight, verticalSpacing: Gap.tight) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        if people {
                            ForEach(Portrait.Person.allCases.dropFirst(4 * row).prefix(4), id: \.self) { person in
                                var sample: Portrait { var copy = current; copy.person = person; return copy }
                                choice(sample, title: person.rawValue.capitalized, selected: person == current.person, cue: .shape)
                            }
                        } else {
                            ForEach(Portrait.Shape.allCases.dropFirst(4 * row).prefix(4), id: \.self) { shape in
                                var sample: Portrait { var copy = current; copy.shape = shape; return copy }
                                choice(sample, title: shape.rawValue.capitalized, selected: shape == current.shape, cue: .shape)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, -Gap.tight)
            Toggle(InterfaceLanguage.text("Blink"), isOn: Binding(get: { current.blinks }, set: { value in
                var next = current
                next.blinks = value
                InterfaceSounds.shared.play(.blink)
                agent.portrait = next
            }))
            .toggleStyle(WorkspaceToggleStyle(kind: .check))
            .padding(.top, compact ? Gap.tight : Gap.close)
        }
    }

    private var manner: some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            heading("Expression")
            HStack(spacing: Gap.tight) {
                ForEach(Portrait.Eyes.allCases, id: \.self) { eyes in
                    var sample: Portrait { var copy = current; copy.eyes = eyes; return copy }
                    choice(sample, title: eyes.rawValue.capitalized, name: eyes.title, selected: eyes == current.eyes, cue: .eyes)
                }
            }
            .padding(.horizontal, -Gap.tight)
            heading("Colour")
            let tints: [String?] = [nil] + Self.colours
            VStack(alignment: .leading, spacing: Gap.tight) {
                HStack(spacing: Self.swatchGap) { ForEach(tints.prefix(6), id: \.self) { swatch($0) } }
                HStack(spacing: Self.swatchGap) {
                    ForEach(tints.dropFirst(6), id: \.self) { swatch($0) }
                    customColour
                }
            }
            .padding(.horizontal, -Gap.tight)
        }
    }

    /// Six colours reach from one edge of the group to the other.
    private static let swatchGap = (side + 2 * Gap.tight - 6 * Height.control) / 5

    private func swatch(_ tint: String?) -> some View {
        let name = tint == nil ? InterfaceLanguage.text("Theme colour") : tint ?? ""
        return Button {
            var next = current
            next.tint = tint
            apply(next, cue: .tint)
        } label: {
            SwatchFace(colour: tint.map(Color.init(hex:)) ?? style.collaborationFill, selected: tint == current.tint)
        }
        .buttonStyle(WorkspaceBareStyle())
        .accessibilityIdentifier("portrait.tint." + (tint ?? "theme"))
        .accessibilityLabel(name)
        .accessibilityAddTraits(tint == current.tint ? .isSelected : [])
        .help(name)
    }

    /// Your own colour: an open outline with a pencil until there is one, then that colour with the pencil on it.
    private var customColour: some View {
        let own = current.tint.flatMap { Self.colours.contains($0) ? nil : $0 }
        return Button {
            ColourPanel.shared.open(own.map(Color.init(hex:)) ?? style.collaborationFill) { hex in
                var next = current
                next.tint = hex
                apply(next, cue: .tint)
            }
        } label: {
            SwatchFace(colour: own.map(Color.init(hex:)), selected: own != nil)
                .overlay {
                    let light = own.map { (ContrastChecker.contrastRatio(foregroundHex: "#FFFFFF", backgroundHex: $0) ?? 0) < 4.5 }
                    CapsaGlyph(icon: .pencil, size: style.glyphs.inline)
                        .foregroundStyle(light.map { $0 ? Color.black : .white } ?? style.ink)
                }
        }
        .buttonStyle(WorkspaceBareStyle())
        .accessibilityIdentifier("portrait.tint.custom")
        .accessibilityLabel(InterfaceLanguage.text("Custom colour"))
        .accessibilityValue(own ?? "")
        .accessibilityAddTraits(own != nil ? .isSelected : [])
        .workspaceHelp("Custom colour")
    }

    private func choice(_ value: Portrait, title: String, name: String? = nil, selected: Bool, cue: RetroCue) -> some View {
        let label = InterfaceLanguage.text(name ?? value.shown(in: style.layout).person?.subject ?? value.shape.subject)
        return Button { apply(value, cue: cue) } label: {
            VStack(spacing: 0) {
                AgentPortrait(portrait: value, style: style, size: PortraitSize.card)
                    .padding(Gap.tight)
                    .overlay {
                        if selected { style.portraitOutline.strokeBorder(style.selectMark, lineWidth: LineWeight.strong) }
                    }
                if name != nil {
                    Text(label).font(style.uiFont(.label, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? style.ink : style.secondary)
                        .lineLimit(1).fixedSize().frame(width: Self.tile)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceBareStyle()).accessibilityLabel(label).help(label)
        .accessibilityIdentifier("portrait." + title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func apply(_ value: Portrait, cue: RetroCue) {
        guard value != current else { return }
        agent.portrait = value
        InterfaceSounds.shared.play(cue)
    }
}

/// One colour to choose, in the layout's own shape. Chosen, a ring stands clear of it.
private struct SwatchFace: View {
    /// Nothing is an open outline.
    let colour: Color?
    let selected: Bool
    @Environment(\.workspaceStyle) private var style
    @State private var hovered = false

    var body: some View {
        let shape = style.portraitOutline
        ZStack {
            if let colour {
                shape.fill(colour).padding(Gap.tight)
                shape.strokeBorder(style.fieldEdge, lineWidth: LineWeight.rule).padding(Gap.tight)
            } else {
                shape.strokeBorder(hovered ? style.ink : style.frameRule, style: StrokeStyle(lineWidth: LineWeight.rule, dash: [3, 2])).padding(Gap.tight)
            }
            if selected { shape.strokeBorder(style.ink, lineWidth: LineWeight.strong) } else if hovered { shape.strokeBorder(style.frameRule, lineWidth: LineWeight.rule) }
        }
        .frame(width: Height.control, height: Height.control)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

/// The system's colour panel, for a colour of your own. It belongs to the agent that opened it and closes with it.
@MainActor
final class ColourPanel: NSObject {
    static let shared = ColourPanel()
    private var change: ((String) -> Void)?

    func open(_ colour: Color, change: @escaping (String) -> Void) {
        self.change = nil
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.setTarget(self)
        panel.setAction(#selector(changed))
        panel.color = NSColor(colour).usingColorSpace(.sRGB) ?? .white
        self.change = change
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard change != nil else { return }
        change = nil
        NSColorPanel.shared.close()
    }

    @objc private func changed(_ panel: NSColorPanel) {
        guard let rgb = panel.color.usingColorSpace(.sRGB) else { return }
        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        change?(String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2]))
    }
}

struct PortraitIdentity: View {
    let agent: AgentProfile
    let style: WorkspaceStyle
    let compact: Bool
    let animated: Bool
    /// Its name and role under the face, where no field beside it says them.
    var named = true

    var body: some View {
        let side = compact ? PortraitSize.profileCompact : PortraitSize.profile
        VStack(spacing: Gap.close) {
            let treatment = agent.displayedPortrait.treatment(for: style.layout)
            if treatment.rotates {
                TurnablePortrait(agent: agent, style: style, animated: animated, side: side)
                    .id(agent.id)
            } else {
                VStack(spacing: Gap.tight) {
                    PortraitDial(agent: agent, style: style, animated: animated, side: side)
                    let head = agent.displayedPortrait.shown(in: style.layout)
                    Text(InterfaceLanguage.text(head.person?.subject ?? head.shape.subject))
                        .font(style.uiFont(.label, weight: .medium)).foregroundStyle(style.secondary)
                }
            }
            if named {
                VStack(spacing: Gap.hair) {
                    Text(verbatim: agent.name.isEmpty ? InterfaceLanguage.text("New Agent") : agent.name)
                        .font(style.titleFont(.title)).lineLimit(1).truncationMode(.middle)
                    if !agent.role.isEmpty {
                        Text(verbatim: agent.role).font(style.uiFont(.text)).foregroundStyle(style.secondary).lineLimit(1)
                    }
                }
            }
        }
        .frame(width: side)
    }
}

private struct TurnablePortrait: View {
    let agent: AgentProfile
    let style: WorkspaceStyle
    let animated: Bool
    let side: CGFloat
    @State private var yaw: CGFloat = 0
    @State private var pitch: CGFloat = 0
    @GestureState private var drag = CGSize.zero

    private func turn(_ offset: CGSize) -> (CGFloat, CGFloat) {
        (min(0.95, max(-0.95, yaw + offset.width * 2 / side)),
         min(0.45, max(-0.45, pitch + offset.height * 1.5 / side)))
    }

    var body: some View {
        let (x, y) = turn(drag)
        let angle = "\(Int((x * 180 / .pi).rounded()))° / \(Int((y * 180 / .pi).rounded()))°"
        let hint = InterfaceLanguage.text("Drag to turn. Double-click to centre.")
        VStack(spacing: Gap.tight) {
            PortraitDial(agent: agent, style: style, animated: animated, side: side, yaw: x, pitch: y)
            Text(verbatim: x == 0 && y == 0 ? InterfaceLanguage.text("Drag to turn") : angle)
                .font(style.uiFont(.label, weight: .medium)).monospacedDigit().foregroundStyle(style.secondary)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in (yaw, pitch) = turn(value.translation) })
        .onTapGesture(count: 2) { (yaw, pitch) = (0, 0) }
        .focusable()
        .keyboardRing()
        .onKeyPress(.leftArrow) { yaw = max(-0.95, yaw - 0.15); return .handled }
        .onKeyPress(.rightArrow) { yaw = min(0.95, yaw + 0.15); return .handled }
        .onKeyPress(.upArrow) { pitch = max(-0.45, pitch - 0.15); return .handled }
        .onKeyPress(.downArrow) { pitch = min(0.45, pitch + 0.15); return .handled }
        .onKeyPress(.return) { (yaw, pitch) = (0, 0); return .handled }
        .help(hint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Rotate portrait"))
        .accessibilityIdentifier("portrait.turn")
        .accessibilityValue(angle)
        .accessibilityHint(hint)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: yaw = min(0.95, yaw + 0.15)
            case .decrement: yaw = max(-0.95, yaw - 0.15)
            @unknown default: break
            }
        }
        .accessibilityAction(named: InterfaceLanguage.text("Centre portrait")) { (yaw, pitch) = (0, 0) }
    }
}

/// A few faces, overlapped, for a group: the first ones drawn and the rest counted.
struct PortraitStack: View {
    let agents: [AgentProfile]
    var shown = 3
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        HStack(spacing: Gap.close) {
            HStack(spacing: -Gap.close) {
                ForEach(Array(agents.prefix(shown).enumerated()), id: \.element.id) { index, agent in
                    AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.tag, animated: false)
                        .zIndex(Double(shown - index))
                }
            }
            if agents.count > shown { Text(verbatim: "+\(agents.count - shown)").monospacedDigit() }
        }
        .accessibilityHidden(true)
    }
}
