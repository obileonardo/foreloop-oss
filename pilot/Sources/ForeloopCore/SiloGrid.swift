import Foundation

/// One Silo's layout grid (D-058): a three-cell ruled title strip beside the window buttons, an inset CRT glass screen
/// inside the dark console housing, a drive header block with mark tile and capacity bar, a slim session field row,
/// horizontal joined bracketed Space cells, the framed terminal beside a collapsible right Instruments column
/// (reset countdown, 20-rung quota ladders and segmented context ring), and a slim three-plate footer bar.
public enum SiloGrid {
    /// Housing margin around the inset CRT glass.
    public static let margin: Double = 8
    /// Padding inside the CRT glass aperture so square UI stays clear of the curved glass corners.
    public static let glassPadding: Double = 10
    /// Physical CRT glass corner radius inside the dark console housing.
    public static func glassCornerRadius(compact: Bool) -> Double { compact ? 10 : 12 }
    /// Height of the three-cell ruled title strip (generous breathing room for two-row brand and PACT controls, D-066).
    public static let plateHeight: Double = 48
    public static let compactPlateHeight: Double = 42
    /// Keep the terminal and Instruments rules aligned. A tab gets a 4 pt focus gutter above and below.
    public static let terminalBandHeight: Double = 29
    public static let tabHeight: Double = 28
    public static let tabStripHeight: Double = tabHeight + 8
    /// Slim three-plate filled status band at the foot of the glass.
    public static let footerHeight: Double = 30
    public static let compactFooterHeight: Double = 26
    public static let sheetKeyStripHeight: Double = 18
    public static func spaceCellHeight(compact: Bool) -> Double { compact ? 46 : 55 }
    public static func spaceCellWidth(compact: Bool) -> Double { compact ? 106 : 139 }
    public static let rowGap: Double = 6
    /// Right Instruments column width at desktop width (`196 pt` keeps >= 140 terminal cols at `1440 x 900`).
    public static let instrumentsWidth: Double = 196
    /// Compact Instruments column width (`138 pt` keeps >= 99 terminal cols at `1024 x 680`).
    public static let compactInstrumentsWidth: Double = 138
    /// Below this width, Silo tightens padding, hides the row gutter and compacts Instruments.
    public static let compactBelow: Double = 1200

    public static func isCompact(width: Double) -> Bool { width < compactBelow }

    public static func columnGap(compact: Bool) -> Double { compact ? 8 : 8 }

    /// Instruments column width scaled smoothly from `142` at `1024` to `196` at `1440`, capped at `196` so wider
    /// windows hand every extra point directly to the terminal.
    public static func instrumentsWidth(windowWidth: Double) -> Double {
        min(instrumentsWidth, max(compactInstrumentsWidth,
                                  (compactInstrumentsWidth + (windowWidth - 1024) * (instrumentsWidth - compactInstrumentsWidth) / 416).rounded()))
    }

    /// Legacy alias kept for call sites that query the side column width.
    public static func indexWidth(windowWidth: Double, theme: SiloTheme = .relicRegister) -> Double {
        _ = theme
        return instrumentsWidth(windowWidth: windowWidth)
    }

    /// Sparse 4-digit row gutter beside the terminal; hidden below `compactBelow` to preserve terminal columns.
    public static func rowGutterWidth(theme: SiloTheme = .relicRegister, compact: Bool) -> Double {
        _ = theme
        return compact ? 0 : 26
    }

    /// Width of the terminal scroll rail and vertical hairlines inside the framed terminal pane.
    public static let terminalChromeWidth: Double = 16

    /// Available width for the terminal pane (including its own internal padding) when Instruments is open.
    /// Guarantees >= 140 columns at `1440 x 900` and >= 99 columns at `1024 x 680` on an 8 pt monospace cell.
    public static func terminalPaneWidth(windowWidth: Double, theme: SiloTheme = .relicRegister) -> Double {
        _ = theme
        let compact = isCompact(width: windowWidth)
        let instruments = instrumentsWidth(windowWidth: windowWidth)
        return windowWidth
            - 2 * margin
            - 2 * glassPadding
            - instruments
            - columnGap(compact: compact)
            - terminalChromeWidth
            - rowGutterWidth(compact: compact)
    }

    /// Unified Space header register height (mark tile, Space/Branch/CLI/Status row, and Path/Inline-Meter row, D-066).
    public static func registerHeight(compact: Bool) -> Double { compact ? 60 : 70 }

    /// Where the title strip starts below the window's top edge so it centres cleanly on the traffic lights.
    public static func plateTop(lightsCentre: Double, plateHeight: Double) -> Double {
        min(8, max(2, (lightsCentre - plateHeight / 2).rounded()))
    }

    /// The title bar's total height: strip plus top housing offset, always tall enough to clear the traffic lights.
    public static func titleBarHeight(lightsCentre: Double, compact: Bool, theme: SiloTheme = .relicRegister) -> Double {
        _ = theme
        let strip = compact ? compactPlateHeight : plateHeight
        let top = plateTop(lightsCentre: lightsCentre, plateHeight: strip)
        return max(top + strip + 3, lightsCentre + 11)
    }

    /// The lit cells of a 20-rung quota ladder or segment bar: one per 5 percent, rounded to nearest rung.
    /// Any non-zero use lights at least one rung, and only 100% lights every rung.
    public static func litCells(percent: Double, cells: Int = 20) -> Int {
        guard cells > 0, percent.isFinite, percent > 0 else { return 0 }
        let lit = Int((min(100, percent) / 100 * Double(cells)).rounded())
        return min(percent >= 100 ? cells : cells - 1, max(1, lit))
    }

    /// A usage window's name in Instruments and the header block.
    public static func windowName(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Quota" }
        if minutes == 10_080 { return "Weekly" }
        if minutes.isMultiple(of: 1_440) { return "\(minutes / 1_440)-day" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)-hour" }
        return "\(minutes)-min"
    }

    /// The same window in short form: 5H, WK, 1D.
    public static func windowShortName(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Q" }
        if minutes == 10_080 { return "WK" }
        if minutes.isMultiple(of: 1_440) { return "\(minutes / 1_440)D" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)H" }
        return "\(minutes)M"
    }

    /// Two-digit register numbers: `01`, `02`, `12`.
    public static func twoDigits(_ value: Int) -> String {
        value < 0 ? "00" : value < 10 ? "0\(value)" : String(value)
    }
}

/// Reset countdown decomposed into Silo's three boxes (D-058): one primary lit box flanked by two smaller outlined boxes.
/// Shows `DAYS / HRS / MNS` when 24 hours or more remain, and `HRS / MNS / SEC` under 24 hours.
public struct SiloCountdown: Equatable, Sendable {
    public let primaryLabel: String
    public let primaryValue: String
    public let secondaryLabel: String
    public let secondaryValue: String
    public let tertiaryLabel: String
    public let tertiaryValue: String

    public static func remaining(until reset: Date, from now: Date) -> SiloCountdown {
        let total = max(0, Int(reset.timeIntervalSince(now).rounded(.down)))
        if total >= 86_400 {
            let days = total / 86_400
            let hours = (total % 86_400) / 3_600
            let mins = (total % 3_600) / 60
            return SiloCountdown(
                primaryLabel: "DAYS", primaryValue: SiloGrid.twoDigits(days),
                secondaryLabel: "HRS", secondaryValue: SiloGrid.twoDigits(hours),
                tertiaryLabel: "MNS", tertiaryValue: SiloGrid.twoDigits(mins)
            )
        } else {
            let hours = total / 3_600
            let mins = (total % 3_600) / 60
            let secs = total % 60
            return SiloCountdown(
                primaryLabel: "HRS", primaryValue: SiloGrid.twoDigits(hours),
                secondaryLabel: "MNS", secondaryValue: SiloGrid.twoDigits(mins),
                tertiaryLabel: "SEC", tertiaryValue: SiloGrid.twoDigits(secs)
            )
        }
    }
}

/// What a Space's cell says about it, read by its form first and its colour second, so Increase Contrast and
/// colour-blind people lose nothing: waiting is dashed with a clock, a failure has the alert triangle, a Space whose
/// CLI is missing is dotted with the download glyph.
public enum SiloTileState: Equatable, Sendable {
    case running(tabs: Int)
    case starting
    case idle
    case ended(PaneOutcome)
    case installing
    case unavailable
    case waiting(String)
    case failed(String)

    public enum Outline: Sendable { case solid, dashed, dotted }

    /// Which of the app's Capsa glyphs leads the state line.
    public enum Glyph: String, Sendable { case clock, alert = "triangle-alert", download }

    /// The state from what Foreloop knows about the Space. Something waiting on the person comes first, then a
    /// failure, then an install in progress, then the session itself.
    public static func resolve(installed: Bool, installing: Bool, tabs: Int, open: Bool, waiting: String?,
                               failure: String?, ended: PaneOutcome? = nil) -> SiloTileState {
        if let waiting { return .waiting(waiting) }
        if let failure { return .failed(failure) }
        if installing { return .installing }
        if let ended { return .ended(ended) }
        if tabs > 0 { return open ? .running(tabs: tabs) : .starting }
        return installed ? .idle : .unavailable
    }

    public var outline: Outline {
        switch self {
        case .waiting: .dashed
        case .unavailable, .installing: .dotted
        case .running, .starting, .idle, .ended, .failed: .solid
        }
    }

    public var glyph: Glyph? {
        switch self {
        case .waiting: .clock
        case .failed: .alert
        case .unavailable, .installing: .download
        case .running, .starting, .idle, .ended: nil
        }
    }

    public var isRunning: Bool {
        if case .running = self { true } else { false }
    }

    /// The state line under the Space's name.
    public var line: String {
        switch self {
        case .running(let tabs): "Running · \(tabs) \(tabs == 1 ? "tab" : "tabs")"
        case .starting: "Starting"
        case .idle: "Not started"
        case .ended(let outcome): outcome.word
        case .installing: "Installing"
        case .unavailable: "Not installed"
        case .waiting(let reason): "Waiting · \(reason)"
        case .failed(let reason): reason
        }
    }

    /// The short word for the header and session state tab.
    public var word: String {
        switch self {
        case .running: "Running"
        case .starting: "Starting"
        case .idle: "Not started"
        case .ended(let outcome): outcome.word
        case .installing: "Installing"
        case .unavailable: "Not installed"
        case .waiting: "Waiting"
        case .failed: "Failed"
        }
    }

    /// Whether the Space belongs in the Attention list.
    public var needsAttention: Bool {
        switch self {
        case .waiting, .failed: true
        default: false
        }
    }

    public var isFailure: Bool { if case .failed = self { true } else { false } }
    public var isWaiting: Bool { if case .waiting = self { true } else { false } }
}
