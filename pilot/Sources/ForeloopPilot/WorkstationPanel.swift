import ForeloopCore
import GhosttyTerminal
import SwiftUI

// The Workstation as a control panel (D-035), from Elvis's Siemens Control, UAS Mission and Sable Loves:
// corner-framed panels on a lit backdrop with a delicate top/left glass rim, uppercase tracked titles over
// monospace mist sub-lines, machined flat chips, UAS telemetry rows and a bracketed Space bank.
// Every surface strictly follows CornerLanguage.flat (D-036): 2 pt controls/chips/fields/modals, 1 pt instrument
// elements, 0 pt panels, and crisp vector typography with zero rasterized text effects.

extension WorkspaceStyle {
    var panelTones: ControlPanelTones { ControlPanelTones.tones(for: look.preset) }
    /// Monospace sub-lines and quiet readings; in Roadster, the car's red (D-043).
    var mist: Color { Color(hex: chrome == .pilotHUD ? pilot.mist : panelTones.mist) }
    /// Corner brackets around panels and keys; in Roadster, the car's separator red.
    var bracket: Color { Color(hex: chrome == .pilotHUD ? pilot.bracket : panelTones.bracket) }
    /// Crisp 1 px hairline border connecting into corner brackets.
    var panelHairline: Color { Color(hex: panelTones.panelBorder).opacity(panelTones.panelBorderOpacity) }
    /// Luminous 1 px top/left rim on Midnight Glass panels (and crisp top edge on Paper Studio / Mono Grid).
    var panelGlassRim: Color { Color(hex: panelTones.glassRim).opacity(panelTones.glassRimOpacity) }
    var panelFill: Color { Color(hex: panelTones.panel).opacity(panelTones.panelOpacity) }
}

/// The window behind the Workstation's panels: deep obsidian bathed in a subtle Sable + Siemens cobalt wash on
/// Midnight Glass, crisp editorial mist on Paper Studio, pure OLED void on Mono Grid.
struct ControlPanelBackdrop: View {
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let tones = style.panelTones
        LinearGradient(colors: [Color(hex: tones.backdropTop), Color(hex: tones.backdropBottom)],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                if !reduceTransparency, let wash = tones.wash {
                    RadialGradient(colors: [Color(hex: wash).opacity(tones.washOpacity), .clear],
                                   center: UnitPoint(x: 0.24, y: 0), startRadius: 0, endRadius: 880)
                }
            }
            .overlay {
                if !reduceTransparency, let secondaryWash = tones.secondaryWash, tones.secondaryWashOpacity > 0 {
                    RadialGradient(colors: [Color(hex: secondaryWash).opacity(tones.secondaryWashOpacity), .clear],
                                   center: UnitPoint(x: 0.78, y: 0.06), startRadius: 0, endRadius: 700)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Four crisp L-shaped marks at the corners of a rectangle, as on the UAS Mission telemetry card.
struct CornerBrackets: Shape {
    var arm: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let arm = min(arm, rect.width / 2, rect.height / 2)
        var path = Path()
        for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0),
                                 (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                 (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0),
                                 (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
        }
        return path
    }
}

/// A square 0 pt control panel frame: translucent panel ground, delicate top/left Sable glass rim, crisp 1 px
/// hairline seam and taut 12 px UAS corner brackets. Never applies shadows or compositing groups over text.
private struct ControlPanelFrame: ViewModifier {
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let tones = style.panelTones
        let increased = contrast == .increased
        let panelOpacity = reduceTransparency ? 1.0 : tones.panelOpacity
        let hairlineOpacity = increased ? min(1.0, tones.panelBorderOpacity * 1.9) : tones.panelBorderOpacity
        let rimOpacity = increased ? min(1.0, tones.glassRimOpacity * 1.4) : tones.glassRimOpacity
        content
            .background {
                ZStack(alignment: .top) {
                    Color(hex: tones.panel).opacity(panelOpacity)
                    if !reduceTransparency && style.look.preset == .midnightGlass {
                        LinearGradient(colors: [Color(hex: tones.glassRim).opacity(Light.trace), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                    }
                }
                .accessibilityHidden(true)
            }
            .overlay {
                Rectangle()
                    .strokeBorder(Color(hex: tones.panelBorder).opacity(hairlineOpacity), lineWidth: LineWeight.rule)
                    .allowsHitTesting(false)
            }
            .overlay {
                if !reduceTransparency {
                    Rectangle()
                        .strokeBorder(
                            LinearGradient(colors: [Color(hex: tones.glassRim).opacity(rimOpacity), .clear],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: LineWeight.rule
                        )
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                CornerBrackets(arm: 12)
                    .stroke(increased ? style.ink : style.bracket, lineWidth: LineWeight.rule)
                    .padding(LineWeight.rule)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// A control panel surface: square 0 pt panel fill, luminous glass rim, hairline seam and corner brackets.
    func controlPanel(_ style: WorkspaceStyle) -> some View {
        modifier(ControlPanelFrame(style: style))
    }
}

/// A flat 1 pt status LED used inside Siemens title-bar chips, status badges and Space keys.
struct ControlStatusLED: View {
    let color: Color
    let style: WorkspaceStyle
    var size: CGFloat = 5.5

    var body: some View {
        RoundedRectangle(cornerRadius: style.instrumentRadius)
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A reading in a telemetry row: uniform crisp tabular monospace, truncating cleanly in the middle without squishing.
func telemetryValue(_ text: String, style: WorkspaceStyle, quiet: Bool = false, size: CGFloat = 11.5) -> some View {
    Text(text)
        .font(.system(size: size, weight: .medium, design: .monospaced).monospacedDigit())
        .foregroundStyle(quiet ? style.secondary : style.ink)
        .lineLimit(1)
        .truncationMode(.middle)
}

/// Where a Space's session works: the directory its shell reports, else where it launched; shown relative to the
/// project's parent, as the session header shows it.
struct SessionPlace: Equatable {
    let current: String
    let launch: String
    let isReported: Bool

    @MainActor init(space: SpaceRuntime, projectPath: String) {
        let launch = space.sessionDirectory ?? projectPath
        if let path = space.reportedDirectory, path.hasPrefix("/"),
           !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            current = path
            isReported = true
        } else {
            current = launch
            isReported = false
        }
        self.launch = launch
    }

    var displayedPath: String {
        let current = URL(fileURLWithPath: current).pathComponents
        let root = URL(fileURLWithPath: launch).deletingLastPathComponent().pathComponents
        if current.count > root.count, current.starts(with: root) {
            return current.dropFirst(root.count).joined(separator: "/")
        }
        return (self.current as NSString).abbreviatingWithTildeInPath
    }
}

/// The git branch at a place, read off the main thread once a second, as the session header reads it.
struct BranchReading<Content: View>: View {
    let place: SessionPlace
    @ViewBuilder let content: (String?) -> Content

    @State private var branch: String?
    @State private var readAt: SessionPlace?

    var body: some View {
        content(readAt == place ? branch : nil)
            .task(id: place) {
                while !Task.isCancelled {
                    let name = await Task.detached(priority: .utility) { [place] in
                        TerminalBranch.head(in: place.current, launchedIn: place.launch).flatMap(TerminalBranch.read)
                    }.value
                    guard !Task.isCancelled else { return }
                    if readAt != place { readAt = place }
                    if branch != name { branch = name }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}

/// The drawing's identification block and instruments share one ruled column.
struct WorkstationTelemetry: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let compact: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var meterFocused: Bool
    @State private var meterHovered = false
    @State private var contentHeight: CGFloat?

    private var isShell: Bool { space.id == SpaceBar.permanentID }

    var body: some View {
        // The drawing takes whatever height the readings leave, so the column ends where the terminal does. When the
        // readings alone are taller than that, the column scrolls.
        ViewThatFits(in: .vertical) {
            column
            ScrollView { column }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var column: some View {
        VStack(spacing: compact ? Gap.close : Gap.inside) {
            VStack(spacing: 0) {
                titleBlock
                drawing
            }
            .background(style.drawingSurface)
            .overlay { Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
            instruments
                .background(style.drawingSurface)
                .overlay { Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var drawing: some View {
        if let terminal = space.terminalState, let tab = space.activeTab {
            TerminalProjection(terminal: terminal, tab: tab, style: style)
                .frame(minHeight: 104, idealHeight: 104, maxHeight: .infinity)
        } else {
            WorkspaceEmpty(icon: .terminal, title: "No session", message: "Its grid is drawn here while it runs.") { EmptyView() }
                .padding(style.gaps.group)
                .frame(minHeight: 104, maxHeight: .infinity)
        }
    }

    private var titleBlock: some View {
        let project = URL(fileURLWithPath: model.activeProjectPath).lastPathComponent
        let place = SessionPlace(space: space, projectPath: model.activeProjectPath)
        return VStack(spacing: Gap.hair) {
            HStack(spacing: Gap.tight) {
                ZStack {
                    Canvas { context, size in
                        var ticks = Path()
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                        for x in [Gap.tight, size.width - Gap.close] {
                            ticks.addLines([CGPoint(x: x, y: center.y), CGPoint(x: x + Gap.tight, y: center.y)])
                        }
                        for y in [Gap.tight, size.height - Gap.close] {
                            ticks.addLines([CGPoint(x: center.x, y: y), CGPoint(x: center.x, y: y + Gap.tight)])
                        }
                        context.stroke(ticks, with: .color(style.frameRule), lineWidth: LineWeight.rule)
                    }
                    SpaceMark(spaceID: space.id, size: compact ? style.glyphs.feature * 0.8 : style.glyphs.feature, iconStyle: style.look.icons)
                        .foregroundStyle(style.mist)
                }
                .frame(width: compact ? Height.header + Gap.inside : Height.header + style.gaps.group)
                .overlay { Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(InterfaceLanguage.text("Space"))
                .accessibilityValue(space.definition.name)
                VStack(alignment: .leading, spacing: Gap.hair) {
                    Text(verbatim: project.isEmpty ? model.activeProjectPath : project)
                        .font(style.uiFont(compact ? .heading : .display, weight: .semibold))
                        .tracking(Tracking.heading)
                        .foregroundStyle(style.selectInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.leading, Gap.close)
                        .padding(.trailing, Gap.inside)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: compact ? 31 : 37)
                        .background { DrawingIDPlate().fill(style.selectFill) }
                        .help(model.activeProjectPath)
                        .accessibilityLabel(InterfaceLanguage.text("Project"))
                        .accessibilityValue(project.isEmpty ? model.activeProjectPath : project)
                        .accessibilityAddTraits(.isHeader)
                    BranchReading(place: place) { branch in
                        stampField(InterfaceLanguage.text("Branch"), value: branch ?? InterfaceLanguage.text("No branch"))
                    }
                }
            }
        }
        .padding(Gap.tight)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { WorkspaceRule(.frame) }
    }

    private func stampField(_ name: String, value: String, wraps: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.tight) {
            Text(name)
                .font(style.monoFont(.label))
                .textCase(.uppercase)
                .foregroundStyle(style.mist)
                .fixedSize()
            Text(verbatim: value)
                .font(style.monoFont(.label, weight: .medium))
                .foregroundStyle(style.ink)
                .lineLimit(wraps ? nil : 1)
                .fixedSize(horizontal: false, vertical: wraps)
        }
        .padding(.horizontal, Gap.close)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Gap.hair)
        .frame(minHeight: compact ? 17 : 19)
        .overlay { Rectangle().strokeBorder(style.panelHairline, lineWidth: LineWeight.rule) }
        .help(value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wraps ? "\(name), \(value)" : name)
        .accessibilityValue(wraps ? "" : value)
    }

    // MARK: Meters

    private var quota: UsageSample? { model.activeUsage }
    private var context: ContextSample? { model.activeContext }
    private var memory: SystemMemory? { model.activeMemory }
    /// A quota sample supplies its own paired readouts. Shell and context use a single scale.
    private var reading: Double? { memory?.usedPercent ?? quota?.headline.quotaPercent ?? context?.usedPercent }
    private var readingName: String {
        if memory != nil { return InterfaceLanguage.text("Memory") }
        if let plan = model.activePlan { return plan.rawValue }
        if quota != nil { return InterfaceLanguage.text("Plan usage") }
        return InterfaceLanguage.text("Context")
    }
    /// One header for the whole block: what is being read, when it was read, and the three things to do with it.
    private var instruments: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Gap.tight) {
                Button { model.showInlineMeters.toggle() } label: {
                    HStack(spacing: Gap.close) {
                        Text(verbatim: reading == nil ? InterfaceLanguage.text("Meters") : readingName).lineLimit(1).fixedSize()
                        CapsaGlyph(icon: .chevron, size: style.glyphs.inline)
                            .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                            .animation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state), value: model.showInlineMeters)
                    }
                }
                .buttonStyle(WorkspaceButtonStyle(role: .quiet))
                .accessibilityLabel(InterfaceLanguage.text("Meters"))
                .accessibilityValue(InterfaceLanguage.text(model.showInlineMeters ? "Expanded" : "Collapsed"))
                .accessibilityHint(InterfaceLanguage.text("Shows or hides the sampling and provider details"))
                .layoutPriority(1)
                Spacer(minLength: 0)
                // The name wins: the age stands here only where all of it fits.
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    ViewThatFits(in: .horizontal) {
                        Group {
                            if memory != nil {
                                Text(InterfaceLanguage.text("Live"))
                            } else if let quota {
                                Text(readingAge(quota, at: timeline.date)).foregroundStyle(model.usageRefreshFailed ? style.alert : style.secondary)
                            }
                        }
                        .fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
                .font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                if model.isRefreshingUsage {
                    WorkspaceProgress().accessibilityLabel(InterfaceLanguage.text("Refreshing usage")).frame(width: Height.control)
                } else if model.activeSpaceReadsUsage {
                    WorkspaceIconButton(icon: .refresh, label: "Refresh usage") { model.refreshUsage() }
                        .disabled(!model.canRefreshUsage)
                }
                WorkspaceIconButton(icon: .close, label: "Hide Instruments", shortcut: model.shortcut(.instruments).label) { model.toggleInstruments() }
            }
            .padding(.horizontal, Gap.tight)
            .frame(height: compact ? Height.row : Height.bar)
            .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                readings(at: timeline.date)
            }
            .padding(.horizontal, Gap.inside)
            .padding(.top, Gap.inside)
            .padding(.bottom, Gap.tight)
        }
    }

    @ViewBuilder
    private func readings(at date: Date) -> some View {
        if let reading {
            let sampleStatus: String? = memory != nil ? nil : model.usageRefreshFailed ? InterfaceLanguage.text("Refresh failed")
                : sampleAge(quota, context: context, at: date, missing: InterfaceLanguage.text("No sample"))
            VStack(alignment: .leading, spacing: Gap.close) {
                if let quota {
                    HStack(alignment: .top, spacing: compact ? Gap.close : style.gaps.group) {
                        ForEach(Array(quota.windows.enumerated()), id: \.offset) { _, window in
                            planWindow(window, date: date)
                        }
                    }
                    .id(space.id)
                } else {
                    HStack(spacing: Gap.close) {
                        WorkstationGauge(value: reading, style: style, compact: true)
                        VStack(alignment: .trailing, spacing: Gap.hair) {
                            if let sampleStatus {
                                Text(sampleStatus)
                                    .font(style.monoFont(.label))
                                    .foregroundStyle(model.usageRefreshFailed ? style.alert : style.secondary)
                            }
                            WorkstationLCD(percent: reading, style: style, compact: compact,
                                           physicalBytes: memory?.physicalBytes)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(readingName)
                    .accessibilityValue([percent(reading), sampleStatus].compactMap { $0 }.joined(separator: ", "))
                }
                UsageWarningRows(model: model, style: style)
            }
            .padding(.bottom, Gap.close)

            if (memory != nil || model.showInlineMeters), model.meterAbsenceNote == nil {
                VStack(spacing: 0) {
                    if let memory {
                        detail(InterfaceLanguage.text("In use"), memory.localizedAmount)
                        detail(InterfaceLanguage.text("Pressure"), memory.pressure.map { InterfaceLanguage.text($0.name) })
                        detail(InterfaceLanguage.text("Source"), InterfaceLanguage.text("This Mac · 1 s"))
                        if model.showInlineMeters {
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                detail(InterfaceLanguage.text("Sampled"),
                                       (model.lastMemorySample ?? memory.sampledAt).formatted(date: .omitted, time: .standard))
                            }
                        }
                    } else {
                        if quota == nil { detail(InterfaceLanguage.text("Plan usage"), nil) }
                        if quota != nil || context?.usedPercent == nil {
                            detail(InterfaceLanguage.text("Context"), context?.usedPercent.map(percent))
                        }
                        if let source = model.activeMeterSource {
                            detail(InterfaceLanguage.text("Source"), source)
                        }
                    }
                }
                .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
            }
        } else {
            // Keep the LCD unlit until the platform reports a reading.
            VStack(alignment: .leading, spacing: Gap.inside) {
                HStack(spacing: Gap.close) {
                    ControlStatusLED(color: style.secondary.opacity(Light.strong), style: style, size: 5)
                    Text(InterfaceLanguage.text(model.activeSpaceID == "shell" ? "Memory" : "Plan usage"))
                        .textCase(.uppercase)
                        .font(style.uiFont(.label, weight: .semibold))
                        .tracking(Tracking.caps)
                        .foregroundStyle(style.secondary)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: Gap.close)
                    Text(InterfaceLanguage.text("Not available"))
                        .font(style.monoFont(.label, weight: .medium))
                        .foregroundStyle(style.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)

                WorkstationLCD(percent: nil, style: style, compact: compact, physicalBytes: nil)

                Text(model.meterAbsenceNote ?? InterfaceLanguage.text(isShell ? "No memory reading yet." : "No usage reading yet."))
                    .font(style.uiFont(.label))
                    .foregroundStyle(style.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                UsageWarningRows(model: model, style: style)
            }
            .padding(.vertical, Gap.close)
        }
    }

    private func readingAge(_ sample: UsageSample, at date: Date) -> String {
        if model.usageRefreshFailed { return InterfaceLanguage.text("Refresh failed") }
        let age = max(0, Int(date.timeIntervalSince(sample.sampledAt) / 60))
        let time = age == 0 ? InterfaceLanguage.text("Just now") : InterfaceLanguage.format("%@ min ago", String(age))
        return sample.isStale(at: date) ? InterfaceLanguage.text("Stale") + " · " + time : time
    }

    private func planWindow(_ window: UsageSample.Window, date: Date) -> some View {
        let name = usageWindowName(window.windowMinutes)
        let value = window.quotaPercent
        let reset = window.reset.map { resetText($0, at: date) }
        return VStack(spacing: Gap.tight) {
            Text(name.uppercased())
                .font(style.monoFont(.label, weight: .semibold))
                .foregroundStyle(style.mist)
            WorkstationGauge(value: value, style: style, compact: compact)
            if let reset {
                Text(InterfaceLanguage.text("Resets").uppercased())
                    .font(style.monoFont(.label)).foregroundStyle(style.secondary)
                Text(reset)
                    .font(style.monoFont(.label, weight: .medium))
                    .foregroundStyle(style.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Gap.close)
        .background(style.mist.opacity(Light.trace))
        .overlay { Rectangle().strokeBorder(style.border, lineWidth: LineWeight.rule) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(InterfaceLanguage.format("%@ used", percent(value))
            + (reset.map { ", " + InterfaceLanguage.text("Resets") + " " + $0 } ?? ""))
    }

    private func detail(_ name: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
            Text(name)
                .textCase(.uppercase)
                .font(style.uiFont(.label, weight: .semibold))
                .tracking(Tracking.caps)
                .foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Gap.close)
            Text(value ?? InterfaceLanguage.text("Not available"))
                .layoutPriority(1)
                .font(style.monoFont(.label, weight: .medium))
                .foregroundStyle(value == nil ? style.secondary : style.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Gap.tight)
        .frame(minHeight: 30)
        .overlay(alignment: .top) { WorkspaceRule(.quiet) }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1))))%"
    }
}

/// The project's identification strip has one clipped corner, leaving the metadata strips independently ruled.
private struct DrawingIDPlate: Shape {
    func path(in rect: CGRect) -> Path {
        let cut = min(8, rect.height / 3)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Each of 16 banks represents 1/16 of capacity. Eight stacked LCD elements resolve the fraction
/// within each bank. These are divisions of one reported reading, so no stored history is needed.
private struct WorkstationLCD: View {
    let percent: Double?
    let style: WorkspaceStyle
    let compact: Bool
    let physicalBytes: UInt64?

    var body: some View {
        let maxValue = physicalBytes.map { Double($0) / 1_073_741_824 } ?? 100
        let unit = physicalBytes == nil ? "%" : " GB"
        VStack(spacing: 0) {
            Canvas { context, size in
                let columns = 16, rows = 8
                let columnGap: CGFloat = 2, rowGap: CGFloat = 1
                let width = max(0, (size.width - CGFloat(columns - 1) * columnGap) / CGFloat(columns))
                let height = max(0, (size.height - CGFloat(rows - 1) * rowGap) / CGFloat(rows))
                let lit = min(100, max(0, percent ?? 0)) * Double(columns * rows) / 100
                var track = Path(), segments = Path()
                for column in 0..<columns {
                    for row in 0..<rows {
                        let x = CGFloat(column) * (width + columnGap)
                        let y = CGFloat(rows - row - 1) * (height + rowGap)
                        let rect = CGRect(x: x, y: y, width: width, height: height)
                        track.addRect(rect)
                        let fraction = min(1, max(0, lit - Double(column * rows + row)))
                        if fraction > 0 {
                            let fillHeight = height * CGFloat(fraction)
                            segments.addRect(CGRect(x: x, y: rect.maxY - fillHeight, width: width, height: fillHeight))
                        }
                    }
                }
                context.fill(track, with: .color(style.mist.opacity(style.isDark ? Light.low : Light.soft)))
                context.fill(segments, with: .color(style.mist))
            }
            .frame(height: compact ? 24 : 32)
            .padding(.horizontal, Gap.tight)
            .padding(.vertical, Gap.tight)
            .background(style.rail)
            .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: LineWeight.rule) }

            VStack(spacing: Gap.hair) {
                Canvas { context, size in
                    var divisions = Path()
                    let divisionsCount = 16
                    for index in 0...divisionsCount {
                        let x = min(size.width - 0.5, max(0.5, size.width * CGFloat(index) / CGFloat(divisionsCount)))
                        divisions.move(to: CGPoint(x: x, y: 0))
                        divisions.addLine(to: CGPoint(x: x, y: index.isMultiple(of: 4) ? 5 : 2))
                    }
                    context.stroke(divisions, with: .color(style.bracket), lineWidth: LineWeight.rule)
                }
                .frame(height: 5)
                ZStack {
                    HStack {
                        Text("0")
                        Spacer()
                        Text(maxValue.formatted(.number.precision(.fractionLength(0...1))) + unit)
                    }
                    Text((maxValue / 2).formatted(.number.precision(.fractionLength(0...1))))
                }
                .font(style.monoFont(.label))
                .foregroundStyle(style.mist)
            }
            .padding(.horizontal, Gap.tight)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Space keys

/// The Expanse reference lights the upper and leading bevels against a recessed channel.
private struct DeckKeyFace: View {
    var surface = SurfaceLight()
    let style: WorkspaceStyle
    let selected: Bool
    let hovered: Bool
    let pressed: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let recessed = selected || pressed
            let bevel = recessed ? 2 : min(2.5, size.height * 0.055)
            let lowerLip = recessed ? 1.5 : min(3.5, size.height * 0.075)
            let inner = CGRect(x: bevel, y: bevel, width: size.width - 2 * bevel,
                               height: size.height - bevel - lowerLip)
            guard inner.width > 0, inner.height > 0 else { return }
            let tones = style.panelTones
            let base = selected ? style.selectFill : Color(hex: tones.chipFill)
            let light = Color(hex: tones.chipHighlight)
            let shade = style.isDark ? Color(hex: tones.backdropBottom) : style.ink

            // Each facet sits on the opaque base, including when Reduce Transparency is on.
            context.fill(Path(rect), with: .color(base))
            let upperEdge: [CGPoint] = [
                .init(x: 0, y: 0), .init(x: size.width, y: 0),
                .init(x: inner.maxX, y: inner.minY), .init(x: inner.minX, y: inner.minY),
                .init(x: inner.minX, y: inner.maxY), .init(x: 0, y: size.height)
            ]
            let lowerEdge: [CGPoint] = [
                .init(x: size.width, y: 0), .init(x: size.width, y: size.height), .init(x: 0, y: size.height),
                .init(x: inner.minX, y: inner.maxY), .init(x: inner.maxX, y: inner.maxY),
                .init(x: inner.maxX, y: inner.minY)
            ]
            func facet(_ vertices: [CGPoint], _ color: Color) {
                var path = Path()
                path.addLines(vertices)
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            let high = light.opacity(style.isDark ? Light.mid : Light.full)
            let low = shade.opacity(style.isDark ? Light.strong : Light.low)
            facet(upperEdge, recessed ? low : high)
            facet(lowerEdge, recessed ? high : low)

            if surface.applies(to: style) {
                let top = light.opacity(selected || hovered ? Light.soft : Light.faint)
                context.fill(Path(inner), with: .linearGradient(Gradient(colors: [top, .clear, shade.opacity(Light.soft)]),
                             startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            } else if !selected {
                let tint = style.isDark ? light : style.bracket
                context.fill(Path(inner), with: .color(tint.opacity(hovered ? Light.soft : Light.faint)))
            }
            if contrast == .increased {
                context.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(style.bracket), lineWidth: LineWeight.rule)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ControlKeyPress: ButtonStyle {
    let style: WorkspaceStyle
    let hovered: Bool
    var selected = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: !reduceMotion && configuration.isPressed ? 1.5 : 0)
            .background {
                DeckKeyFace(style: style, selected: selected, hovered: hovered, pressed: configuration.isPressed)
                    .padding(.horizontal, Gap.hair)
            }
            .animation(reduceMotion ? nil : WorkspaceMotion.enter(configuration.isPressed ? MotionStep.press : MotionStep.state), value: configuration.isPressed)
            .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.state), value: selected)
            .contentShape(Rectangle())
    }
}

/// A Space on the drawing index. Changing selection reverses the entire keycap.
struct ControlSpaceKey: View {
    @ObservedObject var space: SpaceRuntime
    let selected: Bool
    let compact: Bool
    let style: WorkspaceStyle
    let meter: SpaceMeterReading?
    let shortcut: String?
    let action: () -> Void

    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let ink = selected ? style.selectInk : style.ink
        Button(action: action) {
            VStack(spacing: Gap.tight) {
                HStack(spacing: Gap.tight) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Gap.tight) {
                            SpaceMark(spaceID: space.id, size: compact ? 14 : 15, iconStyle: style.look.icons)
                                .overlay(alignment: .bottom) {
                                    if space.isRunning {
                                        Rectangle().fill(ink).frame(width: 3, height: 3).offset(y: 3)
                                    }
                                }
                            keyLabel
                        }
                        .fixedSize()
                        keyLabel.minimumScaleFactor(0.9)
                    }
                    Spacer(minLength: 0)
                    if let shortcut, space.attention == nil {
                        Text(shortcut).font(style.monoFont(.label, weight: .medium))
                            .foregroundStyle(selected ? ink : style.mist)
                            .fixedSize().accessibilityHidden(true)
                    }
                }
                .padding(.trailing, space.attention == nil ? 0 : Gap.inside)
                if let meter {
                    HStack(spacing: Gap.tight) {
                        if meter.stale {
                            Text(InterfaceLanguage.text("Stale").uppercased()).fixedSize()
                        } else {
                            Canvas { context, size in
                                let count = max(1, Int(size.width / 5))
                                let pitch = size.width / CGFloat(count)
                                for index in 0..<count {
                                    let level = min(1, max(0, meter.percent * Double(count) / 100 - Double(index)))
                                    let cell = CGRect(x: pitch * CGFloat(index), y: 0, width: max(1, pitch - 1), height: size.height)
                                    context.fill(Path(cell), with: .color(ink.opacity(Light.soft)))
                                    context.fill(Path(CGRect(x: cell.minX, y: 0, width: cell.width * level, height: cell.height)),
                                                 with: .color(selected ? ink : style.mist))
                                }
                            }
                            .frame(height: 5)
                        }
                        if meter.stale { Spacer(minLength: 0) }
                        Text(verbatim: meter.shortText).fixedSize()
                    }
                    .font(style.monoFont(.label, weight: .semibold))
                    .foregroundStyle(selected ? ink : style.secondary)
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Gap.close)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if focused { Rectangle().strokeBorder(selected ? ink : style.focus, lineWidth: LineWeight.strong).padding(Gap.tight) } }
        }
        .buttonStyle(ControlKeyPress(style: style, hovered: hovered, selected: selected))
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel(InterfaceLanguage.format("%@ Space", space.definition.name))
        .accessibilityValue(spaceStatusLabel(space, meter))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var keyLabel: some View {
        Text(space.definition.name.uppercased())
            .font(style.uiFont(.label, weight: .semibold))
            .tracking(compact ? Tracking.caps : Tracking.caps).lineLimit(1)
    }
}

struct ControlKey: View {
    let icon: WorkspaceIcon
    let title: String
    let style: WorkspaceStyle
    let compact: Bool
    let action: () -> Void

    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            keyContent
            .padding(.horizontal, Gap.inside)
            .foregroundStyle(hovered || focused ? style.ink : style.mist)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if focused { Rectangle().strokeBorder(style.focus, lineWidth: LineWeight.strong).padding(Gap.tight) } }
        }
        .buttonStyle(ControlKeyPress(style: style, hovered: hovered))
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
    }

    @ViewBuilder private var keyContent: some View {
        if compact {
            glyph
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Gap.tight) {
                    glyph
                    label
                }.fixedSize()
                label.fixedSize()
                glyph
            }
        }
    }

    private var label: some View {
        Text(title.uppercased()).font(style.uiFont(.label, weight: .semibold)).tracking(Tracking.caps).lineLimit(1)
    }

    private var glyph: some View {
        CapsaGlyph(icon: icon, style: style.look.icons, size: 14)
    }
}

/// Where the control panel's panels sit on the backdrop, after study C (D-035): 6 points under the title bar, 16 from
/// the window's sides, 14 above its foot and 10 between panels.
enum ControlPanelInsets {
    static let top: CGFloat = 6
    static let sides: CGFloat = 16
    static let bottom: CGFloat = 14
    static let gap: CGFloat = 10
}

