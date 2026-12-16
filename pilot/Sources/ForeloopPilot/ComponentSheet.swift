import AppKit
import ForeloopCore
import SwiftUI

/// Every parent component in one layout: each role, size and state, with the scales under them. Test builds only.
/// `--probe-component-sheet` saves one page per layout, which together are `docs/design-system/controls.png`.
struct ComponentSheet: View {
    let style: WorkspaceStyle
    static let width: CGFloat = 840
    /// Half the page less the gutter: everything on the sheet starts on one of two columns.
    private var column: CGFloat { (Self.width - 2 * Gap.close * 4 - style.gaps.section) / 2 }

    private static let states: [(String, ControlState)] = [
        ("Rest", ControlState()), ("Hover", ControlState(hovered: true)), ("Press", ControlState(hovered: true, pressed: true)),
        ("Focus", ControlState(focused: true)), ("Off", ControlState(enabled: false)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: style.gaps.section) {
            header
            group("Buttons") { buttons }
            pair {
                group("Sizes") { sizes }
            } _: {
                group("Icon only") { icons }
            }
            pair {
                group("Fields") { fields }
            } _: {
                group("On and off") { switches }
            }
            pair {
                group("One of a few") { choices }
            } _: {
                group("Tabs") { tabs }
            }
            pair {
                group("Rows") { rows }
            } _: {
                group("Cards") { cards }
            }
            pair {
                group("Nothing yet, working, tags") { feedback }
            } _: {
                group("Type and text colours") { type }
            }
            pair {
                group("Dialogs") { dialog }
            } _: {
                group("Notices") { notices }
            }
            group("Spacing") { spacing }
        }
        .padding(Gap.close * 4)
        .frame(width: Self.width, alignment: .topLeading)
        .background { SheetGround(style: style) }
        .environment(\.workspaceStyle, style)
        .environment(\.workspaceLayout, style.layout)
        .environment(\.workspaceIconStyle, style.look.icons)
        .environment(\.siloTheme, style.siloTheme)
        .environment(\.colorScheme, style.isDark ? .dark : .light)
        .foregroundStyle(style.ink)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: style.layout.name).font(style.titleFont(.hero)).textCase(style.capitalKeys ? .uppercase : nil)
            Spacer()
            Text(verbatim: "24 / 28 / 32").font(style.monoFont(.label)).foregroundStyle(style.tertiary)
        }
    }

    private func group<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            SectionHeader(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func pair<A: View, B: View>(@ViewBuilder _ first: () -> A, @ViewBuilder _ second: () -> B) -> some View {
        HStack(alignment: .top, spacing: style.gaps.section) {
            first().frame(width: column, alignment: .topLeading)
            second().frame(width: column, alignment: .topLeading)
        }
    }

    private var buttons: some View {
        Grid(alignment: .leading, horizontalSpacing: Gap.inside, verticalSpacing: Gap.inside) {
            GridRow {
                Text(verbatim: "").frame(width: 84)
                ForEach(Self.states, id: \.0) { note($0.0) }
            }
            ForEach(ControlRole.allCases, id: \.self) { role in
                GridRow {
                    note(role.rawValue.capitalized)
                    ForEach(Self.states, id: \.0) { state in
                        WorkspaceButton(role == .primary ? "Save agent" : role == .destructive ? "Delete" : role == .quiet ? "Cancel" : "Duplicate", icon: role == .destructive ? .trash : nil, role: role) {}
                            .environment(\.controlPreview, state.1)
                    }
                }
            }
        }
    }

    private var sizes: some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            ForEach(ControlSize.allCases, id: \.self) { size in
                HStack(spacing: Gap.close) {
                    WorkspaceButton("Open", icon: .folder, size: size) {}
                    WorkspaceButton("Save", role: .primary, size: size) {}
                    WorkspaceIconButton(icon: .refresh, label: "Refresh", role: .secondary, size: size) {}
                }
                .environment(\.controlPreview, ControlState())
            }
        }
    }

    private var icons: some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            HStack(spacing: Gap.close) {
                ForEach([("Rest", ControlState()), ("Hover", ControlState(hovered: true)), ("Press", ControlState(hovered: true, pressed: true)),
                         ("Here", ControlState(selected: true)), ("Focus", ControlState(focused: true)), ("Off", ControlState(enabled: false))], id: \.0) { state in
                    VStack(spacing: Gap.tight) {
                        WorkspaceIconButton(icon: .settings, label: state.0, size: .large) {}.environment(\.controlPreview, state.1)
                        note(state.0)
                    }
                }
            }
            HStack(spacing: Gap.close) {
                ForEach([WorkspaceIcon.agents, .channels, .workflow, .agentActivity, .settings, .command], id: \.self) { icon in
                    WorkspaceIconButton(icon: icon, label: icon.rawValue, role: .secondary, size: .large) {}
                }
            }
            .environment(\.controlPreview, ControlState())
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            WorkspaceField("Name this agent", text: .constant("")).environment(\.controlPreview, ControlState())
            WorkspaceField("Name this agent", text: .constant("Iris")).environment(\.controlPreview, ControlState(focused: true))
            WorkspaceSearchField("Search agents", text: .constant("rev")).environment(\.controlPreview, ControlState(hovered: true))
            WorkspaceField("Instructions", text: .constant("Check focus order, then read the diff twice before replying."), lines: 2...3).environment(\.controlPreview, ControlState())
            WorkspacePicker(label: "Model", selection: .constant(0), options: [.init(value: 0, title: "Opus 5.5, high")], fills: true).environment(\.controlPreview, ControlState())
            WorkspaceField("Offline", text: .constant("")).environment(\.controlPreview, ControlState(enabled: false))
        }
    }

    private var switches: some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            Toggle("Blinking eyes", isOn: .constant(true)).environment(\.controlPreview, ControlState(selected: true))
            Toggle("Interface sounds", isOn: .constant(false)).environment(\.controlPreview, ControlState())
            Toggle("Copy on selection", isOn: .constant(true)).environment(\.controlPreview, ControlState(focused: true, selected: true))
            Toggle("Not available", isOn: .constant(true)).environment(\.controlPreview, ControlState(enabled: false, selected: true))
            HStack(spacing: style.gaps.group) {
                Toggle("Iris", isOn: .constant(true))
                Toggle("Kit", isOn: .constant(false))
            }
            .toggleStyle(WorkspaceToggleStyle(kind: .check))
            .environment(\.controlPreview, ControlState())
        }
        .toggleStyle(WorkspaceToggleStyle())
    }

    private var choices: some View {
        WorkspaceSegmentedPicker(label: "Approvals", selection: .constant(1), options: [.init(value: 0, title: "Ask first"), .init(value: 1, title: "Balanced"), .init(value: 2, title: "Autonomous")])
            .environment(\.controlPreview, ControlState())
    }

    private var tabs: some View {
        WorkspaceTabs(label: "Agent", selection: .constant(0), options: [.init(value: 0, title: "Profile", icon: .agents), .init(value: 1, title: "Context", icon: .file), .init(value: 2, title: "Usage", icon: .activity)], counts: [1: 4])
            .environment(\.controlPreview, ControlState())
    }

    private var rows: some View {
        VStack(spacing: 0) {
            row("Iris", "Review, Claude Code", .done, ControlState(selected: true))
            WorkspaceRule()
            row("Kit", "Research, Antigravity", .clock, ControlState(hovered: true))
            WorkspaceRule()
            row("Rio", "Release, Codex", .stop, ControlState())
            WorkspaceRule()
            row("Aster", "Product design, Codex", .stop, ControlState(focused: true))
        }
        .background { CardFace(list: true) }
    }

    private func row(_ name: String, _ role: String, _ icon: WorkspaceIcon, _ state: ControlState) -> some View {
        Button {} label: {
            HStack(spacing: Gap.inside) {
                VStack(alignment: .leading, spacing: Gap.hair) {
                    Text(verbatim: name).font(style.uiFont(.text, weight: .medium)).foregroundStyle(style.ink)
                    Text(verbatim: role).font(style.uiFont(.label)).foregroundStyle(style.secondary)
                }
                Spacer(minLength: Gap.close)
                CapsaGlyph(icon: icon, size: style.glyphs.inline).foregroundStyle(style.secondary)
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: state.selected, tall: true))
        .environment(\.controlPreview, state)
    }

    private var cards: some View {
        WorkspaceCard(title: "Codex", icon: .terminal, detail: "14:02") {
            Text(verbatim: "Review the compact layout and check that no control clips.")
                .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } actions: {
            Spacer(minLength: 0)
            WorkspaceButton("Dismiss", role: .quiet) {}
            WorkspaceButton("Open", role: .primary) {}
        }
        .frame(height: 176)
        .environment(\.controlPreview, ControlState())
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: style.gaps.group) {
            WorkspaceEmpty(icon: .channel, title: "No channels yet", message: "A channel is one place for a project's agents to plan and hand off.") {
                WorkspaceButton("New channel", icon: .plus, role: .primary) {}.environment(\.controlPreview, ControlState())
            }
            .frame(maxWidth: .infinity)
            WorkspaceProgress(label: "Reading the project").environment(\.controlPreview, ControlState())
            HStack(spacing: Gap.close) {
                WorkspaceTag(text: "Draft")
                WorkspaceTag(text: "Live", icon: .play, lit: true)
                WorkspaceTag(text: "Failed", icon: .alert, alert: true)
            }
        }
    }

    private var dialog: some View {
        WorkspaceDialog(title: "Quit Foreloop?", icon: .approval, width: column, onClose: {}) {
            Text(verbatim: "Two agents are working. They stop when Foreloop quits, and their panes come back next time.")
                .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } answers: {
            WorkspaceButton("Cancel", size: .large) {}
            WorkspaceButton("Quit", role: .destructive, size: .large) {}
        }
        .dialogFace()
        .environment(\.controlPreview, ControlState())
    }

    private var notices: some View {
        VStack(alignment: .leading, spacing: Gap.inside) {
            WorkspaceNotice(text: "Copied 4 lines", onClose: {}) { EmptyView() }
            WorkspaceNotice(text: "Couldn't save a checkpoint before your last request. Check Versions before restoring.", icon: .alert, alert: true) {
                WorkspaceButton("Open Versions", size: .small) {}
            }
        }
        .environment(\.controlPreview, ControlState())
    }

    private var type: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            ForEach(DesignScale.TypeStep.allCases.reversed(), id: \.self) { step in
                HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
                    Text(verbatim: "\(Int(style.scale.size(step)))").font(style.monoFont(.label)).foregroundStyle(style.tertiary).frame(width: 20, alignment: .trailing)
                    Text(verbatim: step.rawValue.capitalized)
                        .font(step == .label || step == .text ? style.uiFont(step) : style.titleFont(step))
                }
            }
            HStack(spacing: Gap.inside) {
                Text(verbatim: "Ink").foregroundStyle(style.ink)
                Text(verbatim: "Secondary").foregroundStyle(style.secondary)
                Text(verbatim: "Tertiary").foregroundStyle(style.tertiary)
                Text(verbatim: "Off").foregroundStyle(style.disabledInk)
                Text(verbatim: "Alert").foregroundStyle(style.alert)
            }
            .font(style.uiFont(.text))
        }
    }

    private var spacing: some View {
        HStack(alignment: .bottom, spacing: style.gaps.group) {
            ForEach(Array(style.gaps.steps.enumerated()), id: \.offset) { index, step in
                VStack(spacing: Gap.tight) {
                    Rectangle().fill(style.tertiary).frame(width: step, height: Height.mark)
                    Text(verbatim: ["hair", "tight", "close", "inside", "group", "section", "page"][index] + " \(Int(step))")
                        .font(style.monoFont(.label)).foregroundStyle(style.secondary)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(style.uiFont(.label)).foregroundStyle(style.tertiary).lineLimit(1)
    }
}

/// The ground a page stands on in each layout.
private struct SheetGround: View {
    let style: WorkspaceStyle
    var body: some View {
        switch style.chrome {
        case .severanceHousing: LinearGradient(colors: [Color(hex: "#02294A"), Color(hex: SeverancePalette.glassEdge)], startPoint: .top, endPoint: .bottom)
        case .siloRegister: Color(hex: SiloPalette.tokens(for: style.siloTheme).ground)
        case .pilotHUD: Color(hex: style.pilot.ground)
        case .controlPanel: WindowBackdrop(style: style)
        }
    }
}

@MainActor
enum ComponentSheetProbe {
    static func run(capture: (NSWindow, String) throws -> Void) async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: ComponentSheet.width, height: 1600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for layout in WorkspaceLayout.allCases {
            for preset in layout == .workstation ? LookPreset.allCases : [.midnightGlass] {
                var look = WorkspaceLook(preset)
                look.layout = layout
                let style = WorkspaceStyle(look: look)
                window.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
                let sheet = NSHostingView(rootView: ComponentSheet(style: style))
                window.setContentSize(sheet.fittingSize)
                window.contentView = sheet
                window.orderFrontRegardless()
                try await Task.sleep(for: .milliseconds(500))
                window.displayIfNeeded()
                let name = "\(layout.rawValue)" + (layout == .workstation ? "-\(preset.rawValue)" : "")
                try capture(window, "components-" + name)
                guard preset == .paperStudio || layout != .workstation else { continue }
                let faces = NSHostingView(rootView: PortraitSheet(style: style))
                window.setContentSize(faces.fittingSize)
                window.contentView = faces
                try await Task.sleep(for: .milliseconds(900))
                window.displayIfNeeded()
                try capture(window, "portraits-" + name)
            }
        }
    }
}

/// Every head in one layout: eight subjects in each style, four expressions, the four sizes, every colour and state.
struct PortraitSheet: View {
    let style: WorkspaceStyle
    private typealias Portrait = AgentProfile.Portrait
    private let tints: [String?] = [nil, "#76D790", "#63B9F2", "#615FF1", "#BF4AA3", "#FFFFFF", "#888888", "#000000", "#10204A"]

    private func face(_ treatment: Portrait.Treatment, _ index: Int, _ eyes: Portrait.Eyes = .dots, tint: String? = nil) -> Portrait {
        var portrait = Portrait(shape: Portrait.Shape.allCases[index], eyes: eyes, tint: tint, blinks: false)
        if !treatment.isAnimal { portrait.person = Portrait.Person.allCases[index] }
        portrait.select(treatment, for: style.layout)
        return portrait
    }

    var body: some View {
        VStack(alignment: .leading, spacing: style.gaps.section) {
            ForEach(Portrait.Treatment.choices(for: style.layout), id: \.self) { treatment in
                HStack(alignment: .top, spacing: style.gaps.section) {
                    VStack(alignment: .leading, spacing: Gap.close) {
                        Text(InterfaceLanguage.text(treatment.title)).font(style.uiFont(.text, weight: .semibold))
                        HStack(spacing: Gap.close) {
                            ForEach(0..<8, id: \.self) { AgentPortrait(portrait: face(treatment, $0), style: style, size: 88) }
                        }
                        HStack(spacing: Gap.close) {
                            ForEach(tints, id: \.self) { AgentPortrait(portrait: face(treatment, 0, tint: $0), style: style, size: PortraitSize.card) }
                            ForEach(WorkspaceStatus.allCases, id: \.self) {
                                AgentPortrait(portrait: face(treatment, 5), style: style, size: PortraitSize.row, status: $0)
                            }
                        }
                    }
                    Grid(horizontalSpacing: Gap.close, verticalSpacing: Gap.tight) {
                        ForEach(Portrait.Eyes.allCases, id: \.self) { eyes in
                            GridRow {
                                Text(InterfaceLanguage.text(eyes.title)).font(style.uiFont(.label)).gridColumnAlignment(.leading)
                                ForEach([0, 4, 7], id: \.self) { index in
                                    AgentPortrait(portrait: face(treatment, index, eyes), style: style, size: PortraitSize.card)
                                    AgentPortrait(portrait: face(treatment, index, eyes), style: style, size: PortraitSize.row)
                                    AgentPortrait(portrait: face(treatment, index, eyes), style: style, size: PortraitSize.tag)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(style.gaps.section)
        .foregroundStyle(style.ink)
        .background { SheetGround(style: style) }
        .environment(\.workspaceStyle, style)
        .environment(\.workspaceLayout, style.layout)
        .environment(\.workspaceIconStyle, style.look.icons)
        .environment(\.colorScheme, style.isDark ? .dark : .light)
    }
}
