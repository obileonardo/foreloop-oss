import AppKit
import ForeloopCore
import SwiftUI

private typealias Portrait = AgentProfile.Portrait

struct AgentPortrait: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let size: CGFloat
    var animated = false
    var working = false
    var yaw: CGFloat = 0
    var pitch: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false
    @State private var hovering = false

    var body: some View {
        let canMove = !reduceMotion && portrait.blinks && (animated || working || hovering)
        PortraitArtwork(portrait: portrait, style: style, openness: canMove && blink ? 0 : 1, yaw: yaw, pitch: pitch)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(hovering && !reduceMotion && !portrait.treatment(for: style.layout).rotates ? -4 : 0))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
            .onHover { hovering = $0 }
            .task(id: canMove ? (working ? 2 : 1) : 0) {
                blink = false
                guard canMove else { return }
                do {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(working ? 1.65 : 3.8))
                        withAnimation(.easeIn(duration: 0.07)) { blink = true }
                        try await Task.sleep(for: .milliseconds(105))
                        withAnimation(.easeOut(duration: 0.11)) { blink = false }
                    }
                } catch { return }
            }
            .accessibilityHidden(true)
    }
}

struct PortraitEditor: View {
    @Binding var agent: AgentProfile
    let style: WorkspaceStyle
    let compact: Bool
    let animated: Bool
    @State private var lastPerson: Portrait.Person?
    private var people: Bool { current.person != nil }
    private var current: Portrait { agent.displayedPortrait }
    // Curated portrait backdrop swatches for generated agent avatars.
    private let colors = ["#76D790", "#5DCAA1", "#63B9F2", "#5C8DDA", "#615FF1", "#8351E6", "#BF4AA3", "#D26FA5", "#9B9B9B"]

    private var gap: CGFloat { compact ? 5 : 9 }

    var body: some View {
        VStack(spacing: compact ? 9 : 16) {
            WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Portrait style"),
                                     selection: Binding(get: { current.treatment(for: style.layout) }, set: selectStyle),
                                     options: Portrait.Treatment.choices(for: style.layout).map {
                                         .init(value: $0, title: InterfaceLanguage.text($0.title))
                                     }, style: style)
            controls
        }
        .onChange(of: agent.id) { _, _ in lastPerson = nil }
    }

    private func selectStyle(_ treatment: Portrait.Treatment) {
        var next = current
        if let person = next.person { lastPerson = person }
        next.select(treatment, for: style.layout, preferredPerson: lastPerson ?? .wave)
        apply(next, cue: .shape)
    }

    private var controls: some View {
        HStack(spacing: compact ? 10 : 22) {
            heads.frame(maxWidth: .infinity, alignment: .leading)
            PortraitIdentity(agent: agent, style: style, compact: compact, animated: animated)
            VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                HStack(spacing: 7) {
                    instrumentLabel(InterfaceLanguage.text("Expression"), style: style)
                    Spacer(minLength: 0)
                    Toggle(InterfaceLanguage.text("Blink"), isOn: Binding(get: { current.blinks }, set: { value in
                        var next = current
                        next.blinks = value
                        InterfaceSounds.shared.play(.blink)
                        agent.portrait = next
                    }))
                    .font(style.uiFont(size: 12))
                }
                HStack(spacing: gap) {
                    ForEach(Portrait.Eyes.allCases, id: \.self) { eyes in
                        var sample: Portrait { var copy = current; copy.eyes = eyes; return copy }
                        choice(sample, title: eyes.rawValue.capitalized, selected: eyes == current.eyes, cue: .eyes)
                    }
                }
                instrumentLabel(InterfaceLanguage.text("Colour"), style: style)
                Grid(horizontalSpacing: compact ? 8 : 16, verticalSpacing: gap) {
                    GridRow {
                        swatch(nil)
                        ForEach(colors.prefix(5), id: \.self) { swatch($0) }
                    }
                    GridRow {
                        customColour
                        ForEach(colors.suffix(4), id: \.self) { swatch($0) }
                    }
                }
            }
            .frame(width: compact ? 199 : 275)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var heads: some View {
        VStack(alignment: .leading, spacing: gap) {
            instrumentLabel(InterfaceLanguage.text(people ? "People" : "Animals"), style: style)
            Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        if people {
                            ForEach(Portrait.Person.allCases.dropFirst(4 * row).prefix(4), id: \.self) { person in
                                var sample: Portrait { var copy = current; copy.person = person; return copy }
                                choice(sample, title: person.rawValue.capitalized, selected: person == current.person, cue: .shape)
                            }
                        } else {
                            ForEach(Portrait.Shape.allCases.dropFirst(4 * row).prefix(4), id: \.self) { shape in
                                var sample: Portrait {
                                    var copy = current
                                    copy.person = nil
                                    copy.shape = shape
                                    return copy
                                }
                                choice(sample, title: shape.rawValue.capitalized,
                                       selected: current.person == nil && shape == current.shape, cue: .shape)
                            }
                        }
                    }
                }
            }
        }
        .fixedSize()
    }

    private func swatch(_ tint: String?) -> some View {
        Button {
            var next = current
            next.tint = tint
            apply(next, cue: .tint)
        } label: {
            Circle().fill(tint.map(Color.init(hex:)) ?? style.collaborationFill)
                .frame(width: compact ? 17 : 22, height: compact ? 17 : 22).padding(3)
                .overlay { Circle().strokeBorder(tint == current.tint ? style.ink : .clear, lineWidth: 1.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityIdentifier("portrait.tint." + (tint ?? "theme"))
        .accessibilityLabel(tint ?? InterfaceLanguage.text("Theme colour"))
        .accessibilityAddTraits(tint == current.tint ? .isSelected : [])
        .help(tint ?? InterfaceLanguage.text("Theme colour"))
    }

    private var customColour: some View {
        ColorPicker(InterfaceLanguage.text("Custom colour"), selection: Binding(get: {
            current.tint.map(Color.init(hex:)) ?? style.collaborationFill
        }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            var next = current
            let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int((min(1, max(0, $0)) * 255).rounded()) }
            next.tint = String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
            apply(next, cue: .tint)
        }), supportsOpacity: false)
        .labelsHidden()
        .scaleEffect(1.45)
        .frame(width: 23, height: 23)
        .clipShape(Circle())
        .overlay {
            let dark = current.tint.map { (ContrastChecker.contrastRatio(foregroundHex: "#FFFFFF", backgroundHex: $0) ?? 0) < 4.5 }
            CapsaGlyph(icon: .pencil, style: style.look.icons, size: 12)
                .foregroundStyle(dark.map { $0 ? Color.black : .white } ?? style.collaborationInk)
                .allowsHitTesting(false)
        }
        .overlay {
            if let tint = current.tint, !colors.contains(tint) {
                Circle().stroke(style.ink, lineWidth: 1.5).padding(-1).allowsHitTesting(false)
            }
        }
        .help(InterfaceLanguage.text("Custom colour"))
        .accessibilityLabel(InterfaceLanguage.text("Custom colour"))
    }

    private func choice(_ value: Portrait, title: String, selected: Bool, cue: RetroCue) -> some View {
        let label = InterfaceLanguage.text(cue == .shape ? (value.person?.subject ?? value.shape.subject) : title)
        let side: CGFloat = compact ? 38 : 52
        return Button { apply(value, cue: cue) } label: {
            VStack(spacing: 2) {
                AgentPortrait(portrait: value, style: style, size: side)
                if cue == .eyes {
                    Text(label)
                        .font(style.uiFont(size: compact ? 10.5 : 11.5, weight: .medium))
                        .foregroundStyle(selected ? style.ink : style.secondary)
                        .lineLimit(1).minimumScaleFactor(0.78).frame(width: side)
                }
            }
                .padding(compact ? 3 : 5)
                .background(style.collaborationFill.opacity(selected ? 0.18 : 0.04), in: .rect(cornerRadius: style.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: style.controlRadius)
                        .strokeBorder(selected ? style.collaborationFill : style.rim, lineWidth: selected ? 2 : 0.6)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style).accessibilityLabel(label).help(label)
        .accessibilityIdentifier("portrait." + title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func apply(_ value: Portrait, cue: RetroCue) {
        guard value != current else { return }
        agent.portrait = value
        InterfaceSounds.shared.play(cue)
    }
}

struct PortraitIdentity: View {
    let agent: AgentProfile
    let style: WorkspaceStyle
    let compact: Bool
    let animated: Bool

    var body: some View {
        VStack(spacing: compact ? 5 : 10) {
            let treatment = agent.displayedPortrait.treatment(for: style.layout)
            if treatment.rotates {
                TurnablePortrait(agent: agent, style: style, animated: animated, side: compact ? 115 : 176)
                    .id(agent.id)
            } else {
                VStack(spacing: 3) {
                    PortraitDial(agent: agent, style: style, animated: animated, side: compact ? 115 : 176)
                    let head = agent.displayedPortrait
                    Text(InterfaceLanguage.text(head.person?.subject ?? head.shape.subject))
                        .font(style.uiFont(size: 11, weight: .medium)).foregroundStyle(style.secondary)
                }
            }
            Text(verbatim: agent.name.isEmpty ? InterfaceLanguage.text("New Agent") : agent.name)
                .font(style.uiFont(size: compact ? 17 : 23, weight: .semibold))
                .lineLimit(1).truncationMode(.middle)
            if !agent.role.isEmpty {
                Text(verbatim: agent.role)
                    .font(style.uiFont(size: compact ? 12 : 14)).foregroundStyle(style.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: compact ? 148 : 204)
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
        VStack(spacing: 3) {
            PortraitDial(agent: agent, style: style, animated: animated, side: side, yaw: x, pitch: y)
            Text(verbatim: x == 0 && y == 0 ? InterfaceLanguage.text("Drag to turn") : angle)
                .font(style.uiFont(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(style.secondary)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in (yaw, pitch) = turn(value.translation) })
        .onTapGesture(count: 2) { (yaw, pitch) = (0, 0) }
        .focusable()
        .surfaceFocusRing(style)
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
