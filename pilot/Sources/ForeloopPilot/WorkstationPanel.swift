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
                        LinearGradient(colors: [Color(hex: tones.glassRim).opacity(0.045), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                    }
                }
                .accessibilityHidden(true)
            }
            .overlay {
                Rectangle()
                    .strokeBorder(Color(hex: tones.panelBorder).opacity(hairlineOpacity), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if !reduceTransparency {
                    Rectangle()
                        .strokeBorder(
                            LinearGradient(colors: [Color(hex: tones.glassRim).opacity(rimOpacity), .clear],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1
                        )
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                CornerBrackets(arm: 12)
                    .stroke(increased ? style.ink : style.bracket, lineWidth: 1.25)
                    .padding(0.625)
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

/// The session state as a machined outlined badge in capitals with a live flat LED, green while running.
/// One UAS telemetry row: a 15 px Capsa glyph and tracked uppercase key on the left, crisp reading on the right.
struct TelemetryRow<Value: View>: View {
    let icon: WorkspaceIcon
    let label: String
    let style: WorkspaceStyle
    var height: CGFloat = 44
    @ViewBuilder let value: () -> Value

    var body: some View {
        HStack(spacing: 7) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: 13)
                .foregroundStyle(style.mist)
            Text(label)
                .textCase(.uppercase)
                .font(style.uiFont(size: 10, weight: .semibold))
                .tracking(0.65)
                .foregroundStyle(style.secondary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            value()
        }
        .frame(minHeight: height)
        .overlay(alignment: .top) { Rectangle().fill(style.border).frame(height: 1) }
        .accessibilityElement(children: .combine)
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
    private var rowHeight: CGFloat { compact ? 27 : 30 }

    var body: some View {
        ScrollView {
            VStack(spacing: compact ? 9 : 13) {
                VStack(spacing: 0) {
                    titleBlock
                    session
                }
                .background(style.drawingSurface)
                .overlay { Rectangle().strokeBorder(style.bracket).allowsHitTesting(false) }

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text(InterfaceLanguage.text("Instruments"))
                            .textCase(.uppercase)
                            .tracking(1)
                            .font(style.monoFont(size: 11, weight: .semibold))
                            .foregroundStyle(style.ink)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if let quota {
                            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                                Text(readingAge(quota, at: timeline.date))
                                    .font(style.monoFont(size: 10))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                                    .foregroundStyle(model.usageRefreshFailed ? style.alert : style.secondary)
                            }
                        }
                        WorkspaceIconButton(icon: .close, label: InterfaceLanguage.text("Hide Instruments"), style: style, size: 26) {
                            model.toggleInstruments()
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 5)
                    .frame(height: compact ? 29 : 33)
                    .background(style.rail)
                    meters
                        .padding(.horizontal, compact ? 9 : 12)
                        .padding(.bottom, compact ? 6 : 9)
                }
                .background(style.drawingSurface)
                .overlay { Rectangle().strokeBorder(style.bracket).allowsHitTesting(false) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: contentHeight)
    }

    private var session: some View {
        VStack(spacing: 0) {
            if let terminal = space.terminalState, let tab = space.activeTab {
                TerminalProjection(terminal: terminal, tab: tab, style: style)
                    .frame(height: compact ? 104 : 148)
                    .padding(.horizontal, compact ? -8 : -11)
            } else {
                TelemetryRow(icon: .presets, label: InterfaceLanguage.text("Terminal grid"), style: style, height: rowHeight) {
                    telemetryValue(InterfaceLanguage.text("No session"), style: style, quiet: true)
                }
            }
            let place = SessionPlace(space: space, projectPath: model.activeProjectPath)
            TelemetryRow(icon: .folder, label: place.isReported ? InterfaceLanguage.text("Path") : InterfaceLanguage.text("Launch path"), style: style, height: rowHeight) {
                telemetryValue(place.displayedPath, style: style).help(place.current)
            }
            TelemetryRow(icon: .shield, label: InterfaceLanguage.text("Approvals"), style: style, height: rowHeight) {
                telemetryValue(model.channelPolicy.indicator, style: style)
            }
            .help(model.channelPolicy.explanation)
        }
        .padding(.horizontal, compact ? 9 : 12)
        .padding(.bottom, 4)
    }

    private var titleBlock: some View {
        let project = URL(fileURLWithPath: model.activeProjectPath).lastPathComponent
        let place = SessionPlace(space: space, projectPath: model.activeProjectPath)
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                VStack(spacing: 1) {
                    ZStack {
                        Canvas { context, size in
                            var ticks = Path()
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            for x in [CGFloat(4), size.width - 8] {
                                ticks.move(to: CGPoint(x: x, y: center.y))
                                ticks.addLine(to: CGPoint(x: x + 4, y: center.y))
                            }
                            for y in [CGFloat(3), size.height - 7] {
                                ticks.move(to: CGPoint(x: center.x, y: y))
                                ticks.addLine(to: CGPoint(x: center.x, y: y + 4))
                            }
                            context.stroke(ticks, with: .color(style.bracket), lineWidth: 1)
                        }
                        SpaceMark(spaceID: space.id, size: compact ? 26 : 33, iconStyle: style.look.icons)
                            .foregroundStyle(style.mist)
                    }
                    Text(space.definition.name)
                        .minimumScaleFactor(0.82)
                        .textCase(.uppercase)
                        .font(style.monoFont(size: 10, weight: .medium))
                        .tracking(0.25)
                        .foregroundStyle(style.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 3)
                }
                .frame(width: compact ? 64 : 76)
                .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: 1) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(InterfaceLanguage.text("Space"))
                .accessibilityValue(space.definition.name)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: project.isEmpty ? model.activeProjectPath : project)
                        .font(style.uiFont(size: compact ? 17 : 21, weight: .semibold))
                        .tracking(-0.4)
                        .foregroundStyle(style.drawingSurface)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.leading, 8)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: compact ? 31 : 37)
                        .background { DrawingIDPlate().fill(style.mist) }
                        .help(model.activeProjectPath)
                        .accessibilityLabel(InterfaceLanguage.text("Project"))
                        .accessibilityValue(project.isEmpty ? model.activeProjectPath : project)
                        .accessibilityAddTraits(.isHeader)
                    stampField(InterfaceLanguage.text("Look"), value: style.look.preset.name)
                }
            }
            BranchReading(place: place) { branch in
                stampField(InterfaceLanguage.text("Branch"), value: branch ?? InterfaceLanguage.text("Not available"), wraps: true)
            }
        }
        .padding(5)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { Rectangle().fill(style.bracket).frame(height: 1) }
    }

    private func stampField(_ name: String, value: String, wraps: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(name)
                .font(style.monoFont(size: 10))
                .textCase(.uppercase)
                .foregroundStyle(style.mist)
                .fixedSize()
            Text(verbatim: value)
                .font(style.monoFont(size: 11, weight: .medium))
                .foregroundStyle(style.ink)
                .lineLimit(wraps ? nil : 1)
                .fixedSize(horizontal: false, vertical: wraps)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .frame(minHeight: compact ? 17 : 19)
        .overlay { Rectangle().strokeBorder(style.panelHairline, lineWidth: 1) }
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
        if quota != nil { return InterfaceLanguage.text("Plan usage") }
        return InterfaceLanguage.text("Context")
    }
    private var meters: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { model.showInlineMeters.toggle() } label: {
                    HStack(spacing: 10) {
                        CapsaGlyph(icon: .activity, style: style.look.icons, size: 15)
                        Text(reading == nil ? InterfaceLanguage.text("Meters") : readingName)
                            .textCase(.uppercase)
                            .font(style.monoFont(size: 11, weight: .semibold))
                            .tracking(0.5)
                            .lineLimit(1)
                        Spacer(minLength: 3)
                        if reading == nil {
                            Text(InterfaceLanguage.text("Standby"))
                                .textCase(.uppercase)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .tracking(0.75)
                                .foregroundStyle(style.secondary)
                        }
                        if memory != nil {
                            Text(InterfaceLanguage.text("Live")).textCase(.uppercase).font(style.monoFont(size: 10))
                        }
                        CapsaGlyph(icon: .chevron, style: style.look.icons, size: 10)
                            .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.showInlineMeters)
                    }
                    .foregroundStyle(meterHovered || meterFocused ? style.ink : style.secondary)
                    .frame(minHeight: 35)
                    .contentShape(Rectangle())
                    .overlay {
                        if meterFocused {
                            RoundedRectangle(cornerRadius: style.ringRadius())
                                .strokeBorder(style.focus, lineWidth: 1.5)
                                .padding(-3)
                        }
                    }
                }
                .buttonStyle(.plain)
                .focused($meterFocused)
                .onHover { meterHovered = $0 }
                .accessibilityLabel(InterfaceLanguage.text("Meters"))
                .accessibilityValue(model.showInlineMeters ? InterfaceLanguage.text("Expanded") : InterfaceLanguage.text("Collapsed"))
                .accessibilityHint("Shows or hides the sampling and provider details")
                if model.isRefreshingUsage {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Refreshing usage")
                } else if model.activeSpaceReadsUsage {
                    WorkspaceIconButton(icon: .refresh, label: InterfaceLanguage.text("Refresh usage"), style: style, size: 26) {
                        model.refreshUsage()
                    }
                    .disabled(!model.canRefreshUsage)
                }
            }
            .overlay(alignment: .top) { Rectangle().fill(style.border).frame(height: 1) }

            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                readings(at: timeline.date)
            }
        }
    }

    @ViewBuilder
    private func readings(at date: Date) -> some View {
        if let reading {
            let sampleStatus: String? = memory != nil ? nil : model.usageRefreshFailed ? InterfaceLanguage.text("Refresh failed")
                : sampleAge(quota, context: context, at: date, missing: InterfaceLanguage.text("No sample"))
            VStack(alignment: .leading, spacing: 8) {
                if let quota {
                    HStack(alignment: .top, spacing: compact ? 9 : 14) {
                        ForEach(Array(quota.windows.enumerated()), id: \.offset) { _, window in
                            planWindow(window, date: date)
                        }
                    }
                    .id(space.id)
                } else {
                    HStack(spacing: 9) {
                        WorkstationGauge(value: reading, style: style, compact: true)
                        VStack(alignment: .trailing, spacing: 3) {
                            if let sampleStatus {
                                Text(sampleStatus)
                                    .font(style.monoFont(size: 10))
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
            .padding(.bottom, 9)

            if (memory != nil || model.showInlineMeters), model.meterAbsenceNote == nil {
                VStack(spacing: 0) {
                    if let memory {
                        detail(InterfaceLanguage.text("In use"), memory.localizedAmount)
                        detail(InterfaceLanguage.text("Pressure"), memory.pressure.map { InterfaceLanguage.text($0.name) })
                        detail(InterfaceLanguage.text("Source"), InterfaceLanguage.text("This Mac · 2 s"))
                        if model.showInlineMeters {
                            detail(InterfaceLanguage.text("Sampled"), memory.sampledAt.formatted(date: .omitted, time: .standard))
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
                .overlay(alignment: .bottom) { Rectangle().fill(style.border).frame(height: 1) }
            }
        } else {
            // Keep the LCD unlit until the platform reports a reading.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ControlStatusLED(color: style.secondary.opacity(0.65), style: style, size: 5)
                    Text(InterfaceLanguage.text("Channel"))
                        .textCase(.uppercase)
                        .font(style.uiFont(size: 10, weight: .semibold))
                        .tracking(0.85)
                        .foregroundStyle(style.secondary)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 6)
                    Text(InterfaceLanguage.text("Not available"))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(style.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)

                WorkstationLCD(percent: nil, style: style, compact: compact, physicalBytes: nil)

                Text(model.meterAbsenceNote ?? (isShell ? "No memory reading yet." : "No usage reading yet."))
                    .font(style.uiFont(size: 11.5))
                    .foregroundStyle(style.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                UsageWarningRows(model: model, style: style)
            }
            .padding(.vertical, 8)
        }
    }

    private func readingAge(_ sample: UsageSample, at date: Date) -> String {
        if model.usageRefreshFailed { return InterfaceLanguage.text("Refresh failed") }
        let age = max(0, Int(date.timeIntervalSince(sample.sampledAt) / 60))
        let time = age == 0 ? InterfaceLanguage.text("Just now") : InterfaceLanguage.format("%@ min ago", String(age))
        return sample.isStale(at: date) ? InterfaceLanguage.text("Stale") + " · " + time : time
    }

    private func planWindow(_ window: UsageSample.Window, date: Date) -> some View {
        let name = InterfaceLanguage.text(usageWindowName(window.windowMinutes))
        let value = window.quotaPercent
        let reset = window.reset.map { resetText($0, at: date) }
        return VStack(spacing: 5) {
            Text(name.uppercased())
                .font(style.monoFont(size: 11, weight: .semibold))
                .foregroundStyle(style.mist)
            WorkstationGauge(value: value, style: style, compact: compact)
            if let reset {
                Text(InterfaceLanguage.text("Resets").uppercased())
                    .font(style.monoFont(size: 9.5)).foregroundStyle(style.secondary)
                Text(reset)
                    .font(style.monoFont(size: 11.5, weight: .medium))
                    .foregroundStyle(style.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(style.mist.opacity(0.025))
        .overlay { Rectangle().strokeBorder(style.border, lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(InterfaceLanguage.format("%@ used", percent(value))
            + (reset.map { ", " + InterfaceLanguage.text("Resets") + " " + $0 } ?? ""))
    }

    private func detail(_ name: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name)
                .textCase(.uppercase)
                .font(style.uiFont(size: 10.5, weight: .semibold))
                .tracking(0.75)
                .foregroundStyle(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value ?? InterfaceLanguage.text("Not available"))
                .layoutPriority(1)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced).monospacedDigit())
                .foregroundStyle(value == nil ? style.secondary : style.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 30)
        .overlay(alignment: .top) { Rectangle().fill(style.border).frame(height: 1) }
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
                context.fill(track, with: .color(style.mist.opacity(style.isDark ? 0.20 : 0.17)))
                context.fill(segments, with: .color(style.mist))
            }
            .frame(height: compact ? 24 : 32)
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
            .background(style.rail)
            .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: 1) }

            VStack(spacing: 2) {
                Canvas { context, size in
                    var divisions = Path()
                    let divisionsCount = 16
                    for index in 0...divisionsCount {
                        let x = min(size.width - 0.5, max(0.5, size.width * CGFloat(index) / CGFloat(divisionsCount)))
                        divisions.move(to: CGPoint(x: x, y: 0))
                        divisions.addLine(to: CGPoint(x: x, y: index.isMultiple(of: 4) ? 5 : 2))
                    }
                    context.stroke(divisions, with: .color(style.bracket), lineWidth: 1)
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
                .font(style.monoFont(size: 10))
                .foregroundStyle(style.mist)
            }
            .padding(.horizontal, 5)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Space keys

/// The Expanse reference lights the upper and leading bevels against a recessed channel.
private struct DeckKeyFace: View {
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
            let base = selected ? style.mist : Color(hex: tones.chipFill)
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
            let high = light.opacity(style.isDark ? 0.35 : 0.80)
            let low = shade.opacity(style.isDark ? 0.74 : 0.24)
            facet(upperEdge, recessed ? low : high)
            facet(lowerEdge, recessed ? high : low)

            if !selected {
                let tint = style.isDark ? light : style.bracket
                context.fill(Path(inner), with: .color(tint.opacity(hovered ? 0.16 : 0.09)))
            }
            if contrast == .increased {
                context.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(style.bracket), lineWidth: 1)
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
                    .padding(.horizontal, 1.75)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.05 : 0.13), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: selected)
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
        let ink = selected ? style.drawingSurface : style.ink
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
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
                        Text(shortcut).font(style.monoFont(size: 9.5, weight: .medium))
                            .foregroundStyle(selected ? ink : style.mist)
                            .fixedSize().accessibilityHidden(true)
                    }
                }
                .padding(.trailing, space.attention == nil ? 0 : 12)
                if let meter {
                    HStack(spacing: 5) {
                        if meter.stale {
                            Text(InterfaceLanguage.text("Stale").uppercased()).fixedSize()
                        } else {
                            Canvas { context, size in
                                let count = max(1, Int(size.width / 5))
                                let pitch = size.width / CGFloat(count)
                                for index in 0..<count {
                                    let level = min(1, max(0, meter.percent * Double(count) / 100 - Double(index)))
                                    let cell = CGRect(x: pitch * CGFloat(index), y: 0, width: max(1, pitch - 1), height: size.height)
                                    context.fill(Path(cell), with: .color(ink.opacity(0.14)))
                                    context.fill(Path(CGRect(x: cell.minX, y: 0, width: cell.width * level, height: cell.height)),
                                                 with: .color(selected ? ink : style.mist))
                                }
                            }
                            .frame(height: 5)
                        }
                        if meter.stale { Spacer(minLength: 0) }
                        Text(verbatim: meter.shortText).fixedSize()
                    }
                    .font(style.monoFont(size: 10, weight: .semibold))
                    .foregroundStyle(selected ? ink : style.secondary)
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 9)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if focused { Rectangle().strokeBorder(selected ? ink : style.focus, lineWidth: 2).padding(5) } }
        }
        .buttonStyle(ControlKeyPress(style: style, hovered: hovered, selected: selected))
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel("\(space.definition.name) Space")
        .accessibilityValue(spaceStatusLabel(space, meter))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var keyLabel: some View {
        Text(space.definition.name.uppercased())
            .font(style.uiFont(size: compact ? 11.5 : 12, weight: .semibold))
            .tracking(compact ? 0.2 : 0.35).lineLimit(1)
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
            .padding(.horizontal, 10)
            .foregroundStyle(hovered || focused ? style.ink : style.mist)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if focused { Rectangle().strokeBorder(style.focus, lineWidth: 2).padding(5) } }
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
                HStack(spacing: 5) {
                    glyph
                    label
                }.fixedSize()
                label.fixedSize()
                glyph
            }
        }
    }

    private var label: some View {
        Text(title.uppercased()).font(style.uiFont(size: 11, weight: .semibold)).tracking(0.35).lineLimit(1)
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

/// A machined Siemens title-bar chip (D-035, D-036): flat 2 pt plate with subtle inner top specular highlight,
/// semantic green LED for Approvals, crisp key-vs-value ink hierarchy, and distinct active/hover/focus states.
struct ControlTitlePill: View {
    let icon: WorkspaceIcon
    let key: String?
    let value: String
    let showsChevron: Bool
    let statusDot: Bool
    let selected: Bool
    let pressed: Bool
    let focused: Bool
    let style: WorkspaceStyle

    @State private var hovered = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let tones = style.panelTones
        let chipShape = RoundedRectangle(cornerRadius: style.controlRadius)
        let strokeColor: Color = selected
            ? style.focus.opacity(style.isDark ? 0.62 : 0.55)
            : hovered
                ? style.ink.opacity(style.isDark ? 0.24 : 0.22)
                : Color(hex: tones.chipBorder).opacity(contrast == .increased ? 1.0 : tones.chipBorderOpacity)

        HStack(spacing: 6.5) {
            if statusDot {
                ControlStatusLED(color: style.ok, style: style, size: 5.5)
            } else {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 13.5)
                    .foregroundStyle(selected ? style.focus : hovered ? style.ink : style.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let key {
                    Text(key)
                        .font(style.monoFont(size: 10, weight: .medium))
                        .textCase(.uppercase)
                        .tracking(0.35)
                        .foregroundStyle(style.mist)
                        .fixedSize()
                }
                Text(value)
                    .font(style.uiFont(size: 12.5, weight: .semibold))
                    .foregroundStyle(style.ink)
                    .truncationMode(.middle)
            }
            if showsChevron {
                CapsaGlyph(icon: .chevron, style: style.look.icons, size: 10.5)
                    .foregroundStyle(style.secondary)
            }
        }
        .font(style.uiFont(size: 12, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background {
            ZStack(alignment: .top) {
                Color(hex: tones.chipFill).opacity(reduceTransparency ? 1.0 : tones.chipFillOpacity)
                if selected {
                    style.accent.opacity(style.isDark ? 0.18 : 0.08)
                } else if pressed {
                    style.ink.opacity(style.isDark ? 0.10 : 0.07)
                } else if hovered {
                    style.ink.opacity(style.isDark ? 0.05 : 0.03)
                }
                if !reduceTransparency {
                    Rectangle()
                        .fill(Color(hex: tones.chipHighlight).opacity(tones.chipHighlightOpacity))
                        .frame(height: 1)
                }
            }
            .clipShape(chipShape)
        }
        .overlay {
            chipShape.strokeBorder(strokeColor, lineWidth: 1)
        }
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: style.ringRadius())
                    .inset(by: -2.5)
                    .strokeBorder(style.focus, lineWidth: 1.5)
            }
        }
        .contentShape(chipShape)
        .onHover { hovered = $0 }
    }
}

/// A sheet or panel button on the control panel (D-035, D-036): flat 2 pt machined chip in the Look's type.
/// Destructive buttons keep the alert colour; quiet buttons have no plate until hovered.
struct ControlSurfaceButtonStyle: ButtonStyle {
    let style: WorkspaceStyle
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        ControlSurfaceButton(configuration: configuration, style: style, quiet: quiet)
    }
}

private struct ControlSurfaceButton: View {
    let configuration: ButtonStyleConfiguration
    let style: WorkspaceStyle
    let quiet: Bool
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    var body: some View {
        let tones = style.panelTones
        let pressed = configuration.isPressed
        let ink = configuration.role == .destructive ? style.alert : style.ink
        let plate = !quiet || hovered || pressed
        let shape = RoundedRectangle(cornerRadius: style.controlRadius)
        configuration.label
            .font(style.uiFont(size: 12, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(quiet && !hovered ? style.secondary : ink)
            .padding(.horizontal, quiet ? 9 : 12)
            .frame(minHeight: quiet ? 24 : 28)
            .background {
                if plate {
                    ZStack(alignment: .top) {
                        Color(hex: tones.chipFill).opacity(style.isDark ? 0.85 : 0.95)
                        ink.opacity(pressed ? 0.12 : hovered ? 0.06 : 0.02)
                        Rectangle()
                            .fill(Color(hex: tones.chipHighlight).opacity(tones.chipHighlightOpacity))
                            .frame(height: 1)
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                if plate {
                    shape.strokeBorder(
                        configuration.role == .destructive
                            ? style.alert.opacity(hovered ? 0.72 : 0.45)
                            : (hovered ? style.ink.opacity(0.28) : Color(hex: tones.chipBorder).opacity(tones.chipBorderOpacity)),
                        lineWidth: 1
                    )
                }
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: style.ringRadius())
                        .inset(by: -2.5)
                        .strokeBorder(style.focus, lineWidth: 1.5)
                }
            }
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}
