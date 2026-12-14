import AppKit
import ForeloopCore
import SwiftUI

// One Silo layout coordinator and shared surface dress (D-037, D-058):
// Inset CRT glass inside a dark green console housing, drive header block, session field row, Citadel bracketed Space
// cells, framed terminal beside a collapsible right Instruments column, and a slim three-plate footer bar.
// Zero rasterization on text containers: all typography renders natively as crisp vector CoreText.

struct SiloLayout: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let width: CGFloat

    var body: some View {
        SiloWindowHost(model: model, space: model.activeSpace, style: style, width: width)
            // A new Space reads its own branch from the start. Switching is instant: nothing here animates.
            .id(model.activeSpaceID)
    }
}

private struct SiloWindowHost: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let width: CGFloat

    @State private var branch: String?
    @State private var branchPlace: SiloSessionPlace?

    var body: some View {
        let theme = style.siloTheme
        let colors = SiloColors(theme)
        let compact = SiloGrid.isCompact(width: width)
        let glassRadius = CGFloat(SiloGrid.glassCornerRadius(compact: compact))
        let place = SiloSessionPlace(space: space, projectPath: model.activeProjectPath)
        let reading = branchPlace == place ? branch : nil

        SiloOneWindow(model: model, space: space, style: style, width: width, branch: reading, place: place)
            .foregroundStyle(colors.ink)
            .environment(\.siloTheme, theme)
            .padding(SiloGrid.glassPadding)
            .background { SiloCRTGlass(theme: theme, cornerRadius: glassRadius) }
            .clipShape(RoundedRectangle(cornerRadius: glassRadius, style: .continuous))
            .anchorPreference(key: SiloGlassKey.self, value: .bounds) { $0 }
            .padding(.horizontal, SiloGrid.margin)
            .padding(.top, 4)
            .padding(.bottom, SiloGrid.margin)
            .task(id: place) { await readBranch(at: place) }
    }

    private func readBranch(at place: SiloSessionPlace) async {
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

/// One Silo screen composition inside the inset CRT glass (D-058).
private struct SiloOneWindow: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let width: CGFloat
    let branch: String?
    let place: SiloSessionPlace

    private var showsInstruments: Bool { model.showSidebar }

    var body: some View {
        let compact = SiloGrid.isCompact(width: width)
        let gap = SiloGrid.columnGap(compact: compact)
        let instrumentsWidth = SiloGrid.instrumentsWidth(windowWidth: width)

        VStack(spacing: SiloGrid.rowGap) {
            SiloHeaderBlock(model: model, space: space, branch: branch, place: place, compact: compact)
                .frame(height: SiloGrid.registerHeight(compact: compact))

            SiloSpaceBar(model: model, compact: compact)

            HStack(alignment: .top, spacing: gap) {
                SiloTerminalPane(model: model, space: space, style: style, compact: compact)
                if showsInstruments {
                    SiloInstruments(model: model, space: space, compact: compact)
                        .frame(width: instrumentsWidth)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SiloFooters(model: model, space: space, branch: branch, place: place,
                        instrumentsWidth: instrumentsWidth, gap: gap, compact: compact,
                        showsInstruments: showsInstruments)
        }
    }
}

/// Silo's sizes the window asks for.
enum SiloMetrics {
    static func titleBarHeight(compact: Bool, theme: SiloTheme = .relicRegister) -> CGFloat {
        SiloGrid.titleBarHeight(lightsCentre: WindowLights.centre(compact: compact), compact: compact, theme: theme)
    }

    static func panelInsets(_ edge: Edge, height: CGFloat) -> EdgeInsets {
        EdgeInsets(top: 4, leading: SiloGrid.margin, bottom: SiloGrid.margin, trailing: SiloGrid.margin)
    }
}

// MARK: - The dress (mint and sage phosphor across every Silo surface)

struct SiloBackdrop: View {
    let style: WorkspaceStyle
    var body: some View {
        let colors = SiloColors(style.siloTheme)
        LinearGradient(colors: [colors.housingTop, colors.housingBottom], startPoint: .top, endPoint: .bottom)
            .accessibilityHidden(true)
    }
}

struct SiloSurfaceDress: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        let colors = SiloColors(style.siloTheme)
        content
            .font(SiloType.mono(12))
            .tint(colors.plate)
            .buttonStyle(SiloSurfaceButtonStyle(theme: style.siloTheme))
            .environment(\.siloTheme, style.siloTheme)
            .environment(\.colorScheme, .dark)
    }
}

struct SiloSubtitle: ViewModifier {
    let style: WorkspaceStyle
    func body(content: Content) -> some View {
        content.font(SiloType.mono(11.5)).foregroundStyle(SiloColors(style.siloTheme).dim)
    }
}

struct SiloQuietButton: ViewModifier {
    let style: WorkspaceStyle
    func body(content: Content) -> some View {
        content.buttonStyle(SiloSurfaceButtonStyle(quiet: true, theme: style.siloTheme))
    }
}

struct SiloFocusRing: ViewModifier {
    let style: WorkspaceStyle
    let cornerRadius: CGFloat
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .focusEffectDisabled()
            .siloFocusRing(focused, outset: 2, theme: style.siloTheme)
    }
}

struct SiloPanelDress: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        content
            .modifier(SiloSurfaceDress(style: style))
            .padding(6)
            .siloDoubleOutline(filled: true, theme: style.siloTheme)
    }
}

struct SiloField: ViewModifier {
    let style: WorkspaceStyle
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        let colors = SiloColors(style.siloTheme)
        content
            .textFieldStyle(SiloFieldStyle(theme: style.siloTheme))
            .focused($focused)
            .focusEffectDisabled()
            .siloOutline(focused ? colors.select : colors.rule, width: focused ? 2 : 1)
    }
}

struct SiloFieldStyle: TextFieldStyle {
    var theme: SiloTheme = .relicRegister

    func _body(configuration: TextField<Self._Label>) -> some View {
        let colors = SiloColors(theme)
        configuration
            .textFieldStyle(.plain)
            .font(SiloType.mono(12.5))
            .foregroundStyle(colors.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .background(colors.ground)
    }
}

struct SiloSurfaceTitle: View {
    let text: String
    let style: WorkspaceStyle
    let size: CGFloat

    var body: some View {
        let colors = SiloColors(style.siloTheme)
        HStack(spacing: 8) {
            Text(verbatim: "+/--")
                .font(SiloType.mono(max(11, size - 3), .semibold))
                .foregroundStyle(colors.dim)
                .accessibilityHidden(true)
            Text(verbatim: text.uppercased())
                .font(SiloType.display(max(12, size - 2), .bold))
                .tracking(1.6)
                .lineLimit(1)
                .accessibilityLabel(text)
            Spacer(minLength: 4)
        }
        .foregroundStyle(colors.ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: max(28, size + 12), maxHeight: max(28, size + 12), alignment: .leading)
        .background { SiloHeaderBandFill(theme: style.siloTheme) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct SiloRule: View {
    let style: WorkspaceStyle
    var body: some View { SiloDoubleRule(color: SiloColors(style.siloTheme).rule) }
}

@MainActor
enum SiloMenu {
    static func dress(_ menu: NSMenu, style: WorkspaceStyle) {
        menu.appearance = NSAppearance(named: .darkAqua)
        menu.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
    }
}

struct SiloDrawsOwnFrame: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct SiloModalFrame: ViewModifier {
    let style: WorkspaceStyle
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let colors = SiloColors(style.siloTheme)
        content
            .background {
                Rectangle()
                    .fill(colors.ground)
                    .shadow(color: contrast == .increased ? .clear : colors.halo.opacity(0.24), radius: 14)
                    .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
            }
            .overlayPreferenceValue(SiloDrawsOwnFrame.self) { own in
                if !own {
                    Color.clear.siloDoubleOutline(theme: style.siloTheme)
                }
            }
    }
}

struct SiloActionButtonStyle: ButtonStyle {
    let button: ActionButtonLook
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        SiloKey(title: button.title, icon: button.icon, kind: SiloKey.Kind(button.kind), hovered: button.hovered,
                pressed: configuration.isPressed, focused: button.focused, enabled: button.enabled, theme: style.siloTheme)
    }
}

struct SiloKey: View {
    enum Kind {
        case primary, secondary, quiet, destructive

        init(_ kind: AgentActionButton.Kind) {
            switch kind {
            case .primary: self = .primary
            case .secondary: self = .secondary
            case .quiet: self = .quiet
            }
        }
    }

    let title: String
    var icon: WorkspaceIcon? = nil
    let kind: Kind
    let hovered: Bool
    let pressed: Bool
    let focused: Bool
    var enabled = true
    var returnKey = false
    var theme: SiloTheme? = nil
    @Environment(\.siloTheme) private var envTheme

    private var activeTheme: SiloTheme { theme ?? envTheme }
    private var colors: SiloColors { SiloColors(activeTheme) }

    var body: some View {
        HStack(spacing: 7) {
            if let icon { CapsaGlyph(icon: icon, size: 12) }
            Text(verbatim: title.uppercased())
                .font(SiloType.mono(11, .semibold))
                .tracking(1.1)
                .lineLimit(1)
            if returnKey {
                Text(verbatim: "↩")
                    .font(SiloType.mono(10, .semibold))
                    .frame(width: 15, height: 13)
                    .overlay { Rectangle().strokeBorder(foreground, lineWidth: 1) }
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, kind == .quiet ? 8 : 14)
        .frame(height: 28)
        .background(background)
        .siloOutline(outline, width: 1.5)
        .siloFocusRing(focused, theme: activeTheme)
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.45)
    }

    private var foreground: Color {
        if pressed { return colors.ground }
        switch kind {
        case .primary: return colors.ground
        case .secondary: return colors.ink
        case .destructive: return colors.alert
        case .quiet: return hovered || focused ? colors.ink : colors.dim
        }
    }

    private var background: Color {
        if pressed { return kind == .destructive ? colors.alert : colors.ink }
        switch kind {
        case .primary: return hovered ? colors.plateHover : colors.plate
        case .secondary, .destructive: return hovered ? colors.selectFill : .clear
        case .quiet: return .clear
        }
    }

    private var outline: Color {
        if pressed { return .clear }
        switch kind {
        case .primary: return .clear
        case .secondary: return hovered ? colors.ink : colors.rule
        case .destructive: return colors.alert
        case .quiet: return .clear
        }
    }
}

struct SiloSurfaceButtonStyle: ButtonStyle {
    var quiet = false
    var theme: SiloTheme = .relicRegister

    func makeBody(configuration: Configuration) -> some View {
        SiloSurfaceButton(configuration: configuration, quiet: quiet, theme: theme)
    }
}

private struct SiloSurfaceButton: View {
    let configuration: ButtonStyleConfiguration
    let quiet: Bool
    let theme: SiloTheme
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    var body: some View {
        let colors = SiloColors(theme)
        let pressed = configuration.isPressed
        let ink = configuration.role == .destructive ? colors.alert : colors.ink
        configuration.label
            .font(SiloType.mono(11.5, .semibold))
            .lineLimit(1)
            .foregroundStyle(pressed ? colors.ground : quiet && !hovered && !focused ? colors.dim : ink)
            .padding(.horizontal, quiet ? 6 : 12)
            .frame(minHeight: quiet ? 22 : 26)
            .background(pressed ? ink : hovered && !quiet ? colors.selectFill : .clear)
            .siloOutline(pressed ? .clear : quiet ? .clear : configuration.role == .destructive ? colors.alert
                         : hovered ? colors.ink : colors.rule)
            .siloFocusRing(focused, outset: 2, theme: theme)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}
