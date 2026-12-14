import ForeloopCore
import GhosttyTerminal
import SwiftUI

struct TerminalSlotKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// Bounds of Severance's full CRT glass tube (`CRTTube`), spanning header strip, terminal aperture and Space bar
/// so modal dimming covers the whole glass evenly without leaving bright strips above or below.
struct SeveranceTubeKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// The window under the title bar, drawn by the selected layout. Each layout is the whole window (D-034); Silo and
/// Roadster live in their own files (`SiloRegister.swift`, `PilotHUD.swift`).
struct WorkspaceLayouts: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        GeometryReader { geometry in
            if model.workspaceMode == .studio {
                switch model.workspaceLayout {
                case .workstation: WorkstationDrawing(model: model, style: style, width: geometry.size.width)
                case .silo: SiloLayout(model: model, style: style, width: geometry.size.width)
                case .severance: severance(height: geometry.size.height)
                case .roadster: PilotLayout(model: model, style: style, width: geometry.size.width)
                }
            } else {
                TerminalWell(model: model, style: style)
            }
        }
    }

    /// Severance: the glass tube, composed like Lumon's refinement terminal (`SeveranceScreen`), set in the navy
    /// housing that is the whole window (D-034, D-060). It grows with the window inside the housing's bezel.
    private func severance(height: CGFloat) -> some View {
        let roomy = WindowChrome.severanceRoomy(height: height)
        let bezel = WindowChrome.severanceBezel(roomy: roomy)
        return SeveranceScreen(model: model, style: style, switchKeys: model.spaceSwitchKeys, roomy: roomy) {
            TerminalSlot()
        }
        .padding(.horizontal, bezel.sides)
        .padding(.top, bezel.top)
        .padding(.bottom, bezel.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Where the AppKit terminal is placed, through `TerminalSlotKey`. A layout puts it where the terminal goes.
struct TerminalSlot: View {
    var body: some View {
        Color.clear
            .anchorPreference(key: TerminalSlotKey.self, value: .bounds) { $0 }
            .accessibilityHidden(true)
    }
}

/// The terminal's canvas with the terminal placed on it: the layout's terminal colour, with the workspace image or
/// Midnight Glass under it.
struct TerminalWell: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let tones = style.panelTones
        Rectangle().fill(style.terminal)
            .overlay {
                if let image = model.workspaceImage {
                    GeometryReader { geo in
                        Image(nsImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .overlay(style.terminal.opacity(0.52))
                    }
                } else if style.chrome != .siloRegister, style.look.preset == .midnightGlass,
                          style.look.showBackgroundGradient != false, !reduceTransparency {
                    // Silo's phosphor screen is its own ground in every Look (D-037), with no glass under it.
                    // In Midnight Glass, layer Sable's top-left cobalt wash over the frosted terminal well while
                    // letting bottom-right settle to `#0D0F18` so text contrast stays >= 14:1 everywhere.
                    ZStack {
                        TerminalGlass().overlay(style.terminal.opacity(0.86))
                        if style.chrome == .controlPanel, let wellGlow = tones.wellGlow, tones.wellGlowOpacity > 0 {
                            RadialGradient(
                                colors: [Color(hex: wellGlow).opacity(tones.wellGlowOpacity), .clear],
                                center: UnitPoint(x: 0.14, y: 0.04),
                                startRadius: 0,
                                endRadius: 560
                            )
                        }
                    }
                }
            }
            .accessibilityHidden(true)
            .overlay { TerminalSlot() }
    }
}

/// A pane's header: a glyph, its name as a heading, and an optional detail on the right.
struct LayoutSectionHeader<Detail: View>: View {
    let name: String
    let glyph: WorkspaceIcon
    let style: WorkspaceStyle
    @ViewBuilder var detail: Detail

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                CapsaGlyph(icon: glyph, style: style.look.icons, size: 14)
                    .foregroundStyle(style.secondary)
                instrumentLabel(name, style: style)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                detail
            }
            .padding(.horizontal, 14)
            .frame(height: 33)
            .background(style.consoleReadout)
            Rectangle().fill(style.border).frame(height: 1)
        }
    }
}

extension LayoutSectionHeader where Detail == EmptyView {
    init(name: String, glyph: WorkspaceIcon, style: WorkspaceStyle) {
        self.init(name: name, glyph: glyph, style: style) { EmptyView() }
    }
}

/// The meters folded under the terminal while Instruments are hidden: a Meters toggle that opens them inline.
struct CompactMeters: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @FocusState private var meterFocused: Bool

    var body: some View {
        if style.chrome == .pilotHUD {
            pilotBar
        } else {
            standardBar
        }
    }

    private var pilotBar: some View {
        let windows = PilotQuota(sample: model.activeUsage)
        let limit = model.usageWarningPercent.map(Double.init)
        let contextLeft = model.activeContext?.usedPercent.map { max(0, min(100, 100 - $0)) }
        return VStack(spacing: 0) {
            Rectangle().fill(style.rim).frame(height: 1).accessibilityHidden(true)
            if model.showInlineMeters {
                InlineMeters(model: model, style: style)
                Rectangle().fill(style.rim).frame(height: 1).accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                Button { model.showInlineMeters.toggle() } label: {
                    HStack(spacing: 6) {
                        CapsaGlyph(icon: .activity, style: style.look.icons, size: 13)
                            .foregroundStyle(style.mist)
                        PilotKey(text: "Meters", color: style.mist)
                        CapsaGlyph(icon: .chevron, style: style.look.icons, size: 11)
                            .foregroundStyle(style.secondary)
                            .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(meterFocused ? style.elevated : .clear)
                    .overlay {
                        Rectangle().strokeBorder(meterFocused ? style.focus : style.bracket, lineWidth: meterFocused ? 2 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($meterFocused)
                .focusEffectDisabled()
                .accessibilityLabel("Meters")
                .accessibilityValue(model.showInlineMeters ? "Expanded" : "Collapsed")

                if let memory = model.activeMemory {
                    PilotDot(style: style, spacing: 10)
                    pilotInlineReading("RAM", memory.percentText, warns: memory.pressure == .critical)
                        .accessibilityLabel("Memory")
                        .accessibilityValue(memory.spoken)
                }
                if let short = windows.short {
                    let warns = limit.map { short.quotaPercent >= $0 } ?? false
                    PilotDot(style: style, spacing: 10)
                    pilotInlineReading(PilotQuota.label(short.windowMinutes), "\(Int(short.quotaPercent.rounded(.toNearestOrEven)))%", warns: warns)
                }
                if let long = windows.long {
                    let warns = limit.map { long.quotaPercent >= $0 } ?? false
                    PilotDot(style: style, spacing: 10)
                    pilotInlineReading(PilotQuota.label(long.windowMinutes), "\(Int(long.quotaPercent.rounded(.toNearestOrEven)))%", warns: warns)
                }
                if let left = contextLeft {
                    PilotDot(style: style, spacing: 10)
                    pilotInlineReading("Context left", "\(Int(left.rounded()))%", warns: left <= 10)
                }
                Spacer(minLength: 8)
                if model.canRefreshUsage {
                    WorkspaceIconButton(icon: .refresh, label: "Refresh usage", style: style, size: 22) {
                        model.refreshUsage()
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(style.rail)
        }
    }

    /// A reading in the folded meters; past its warning an inverse plate with the alert glyph, since red is Roadster's
    /// ink (D-043).
    private func pilotInlineReading(_ key: String, _ value: String, warns: Bool) -> some View {
        let ink = warns ? Color(hex: style.pilot.alertInk) : style.ink
        return HStack(spacing: 5) {
            if warns { CapsaGlyph(icon: .alert, style: style.look.icons, size: 9) }
            PilotKey(text: key, color: warns ? ink : style.mist, size: 10)
            Text(verbatim: value)
                .font(PilotType.value(11, weight: warns ? .semibold : .medium))
                .lineLimit(1)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, warns ? 5 : 0)
        .frame(height: 18)
        .background(warns ? style.alert : .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key)
        .accessibilityValue(value)
    }

    private var standardBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(style.border).frame(height: 1)
            if model.showInlineMeters {
                InlineMeters(model: model, style: style)
                Rectangle().fill(style.border).frame(height: 1)
            }
            HStack {
                Button { model.showInlineMeters.toggle() } label: {
                    let controlPanel = style.chrome == .controlPanel
                    HStack(spacing: 6) {
                        CapsaGlyph(icon: .activity, style: style.look.icons, size: 14)
                        Text("Meters")
                            .textCase(controlPanel ? .uppercase : nil)
                            .font(controlPanel ? style.uiFont(size: 10.5, weight: .semibold) : .system(size: 11.5, weight: .medium))
                            .tracking(controlPanel ? 0.85 : 0)
                        CapsaGlyph(icon: .chevron, style: style.look.icons, size: 12)
                            .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(meterFocused ? style.elevated : .clear,
                                in: .rect(cornerRadius: style.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: style.ringRadius())
                            .strokeBorder(meterFocused ? style.focus : .clear, lineWidth: 1.5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($meterFocused)
                .focusEffectDisabled()
                .accessibilityValue(model.showInlineMeters ? "Expanded" : "Collapsed")
                if model.activeSpaceReadsUsage {
                    WorkspaceIconButton(icon: .refresh, label: "Refresh usage", style: style, size: 24) {
                        model.refreshUsage()
                    }
                    .disabled(!model.canRefreshUsage)
                }
                Spacer(minLength: 0)
            }
            .font(style.uiFont(size: 11.5, weight: .medium))
            .foregroundStyle(style.secondary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(style.chrome == .controlPanel ? style.panelFill : style.sidebar)
        }
    }
}

extension PilotModel {
    /// The bar's Space keys as one range when they share modifiers and run from 1, else the command palette's key (#66).
    var spaceSwitchKeys: String {
        let count = min(barSpaceIDs.count, WorkspaceCommand.spaceCommands.count)
        let keys = WorkspaceCommand.spaceCommands.prefix(count).map(shortcut)
        guard count > 1, let first = keys.first,
              keys.enumerated().allSatisfy({ Set($1.modifiers) == Set(first.modifiers) && $1.key == String($0 + 1) })
        else { return shortcut(.commandPalette).label }
        return String(first.label.dropLast()) + "1–\(count)"
    }

    /// The program the active Space runs, by its binary's name.
    var activeProgramName: String {
        let space = activeSpace
        guard let binary = space.resolution.binaryPath else { return "Not installed" }
        return space.id == "shell" ? "Shell" : URL(fileURLWithPath: binary).lastPathComponent
    }
}
