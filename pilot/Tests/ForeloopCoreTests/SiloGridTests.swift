import ForeloopCore
import Foundation
import Testing

/// Instruments narrows from 196 at 1440 to 138 at 1024, and never grows past 196, so wider windows give every extra
/// point to the terminal.
@Test func siloInstrumentsWidthScalesCleanly() {
    #expect(SiloGrid.instrumentsWidth(windowWidth: 1440) == 196)
    #expect(SiloGrid.instrumentsWidth(windowWidth: 1024) == 138)
    #expect(SiloGrid.instrumentsWidth(windowWidth: 2560) == 196)
    #expect(SiloGrid.instrumentsWidth(windowWidth: 800) == 138)
    #expect(SiloGrid.isCompact(width: 1024) && !SiloGrid.isCompact(width: 1440))
}

/// One Silo leaves the terminal >= 140 columns at 1440 x 900 and >= 99 columns at 1024 x 680 even with Instruments open
/// (on an 8 pt monospace cell after standard 32 pt horizontal terminal padding).
@Test func siloLeavesTheTerminalItsColumns() {
    let horizontalPadding = 32.0
    for theme in SiloTheme.allCases {
        let desktopWidth = SiloGrid.terminalPaneWidth(windowWidth: 1440, theme: theme) - horizontalPadding
        let minimumWidth = SiloGrid.terminalPaneWidth(windowWidth: 1024, theme: theme) - horizontalPadding
        #expect(desktopWidth / 8.0 >= 140, "\(theme.rawValue) desktop columns: \(desktopWidth / 8.0)")
        #expect(minimumWidth / 8.0 >= 99, "\(theme.rawValue) minimum columns: \(minimumWidth / 8.0)")
    }
}

/// The title strip clears the traffic lights on the housing across every standard and compact light position.
@Test func siloTitleStripClearsTheLights() {
    for theme in SiloTheme.allCases {
        for centre in [12.0, 14.0, 16.0, 19.0, 20.0, 26.0] {
            for compact in [false, true] {
                let total = SiloGrid.titleBarHeight(lightsCentre: centre, compact: compact, theme: theme)
                let strip = compact ? SiloGrid.compactPlateHeight : SiloGrid.plateHeight
                let top = SiloGrid.plateTop(lightsCentre: centre, plateHeight: strip)
                #expect(top >= 2)
                #expect(total >= centre + 9, "\(theme.rawValue) title bar tall enough for traffic lights at \(centre)")
            }
        }
    }
}

@Test func siloSegmentBarsLightOneCellPerFivePercent() {
    #expect(SiloGrid.litCells(percent: 42) == 8)
    #expect(SiloGrid.litCells(percent: 18) == 4)
    #expect(SiloGrid.litCells(percent: 0) == 0)
    #expect(SiloGrid.litCells(percent: 0.4) == 1, "any use lights a cell")
    #expect(SiloGrid.litCells(percent: 99) == 19, "only a full window lights every cell")
    #expect(SiloGrid.litCells(percent: 100) == 20)
    #expect(SiloGrid.litCells(percent: 140) == 20)
    #expect(SiloGrid.litCells(percent: .nan) == 0)
}

@Test func siloNamesUsageWindowsAsTheStudyDoes() {
    #expect(SiloGrid.windowName(minutes: 300) == "5-hour")
    #expect(SiloGrid.windowName(minutes: 10_080) == "Weekly")
    #expect(SiloGrid.windowName(minutes: 1_440) == "1-day")
    #expect(SiloGrid.windowName(minutes: nil) == "Quota")
    #expect(SiloGrid.windowShortName(minutes: 300) == "5H")
    #expect(SiloGrid.windowShortName(minutes: 10_080) == "WK")
    #expect(SiloGrid.twoDigits(2) == "02" && SiloGrid.twoDigits(12) == "12")
}

/// Reset countdown switches cleanly between DAYS/HRS/MNS (>= 1 day left) and HRS/MNS/SEC (< 1 day left), clamping past
/// timestamps to zero.
@Test func siloCountdownSplitsDaysAndHours() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    let multiDay = SiloCountdown.remaining(until: now.addingTimeInterval(3 * 86_400 + 5 * 3_600 + 19 * 60 + 42), from: now)
    #expect(multiDay.primaryLabel == "DAYS" && multiDay.primaryValue == "03")
    #expect(multiDay.secondaryLabel == "HRS" && multiDay.secondaryValue == "05")
    #expect(multiDay.tertiaryLabel == "MNS" && multiDay.tertiaryValue == "19")

    let subDay = SiloCountdown.remaining(until: now.addingTimeInterval(4 * 3_600 + 8 * 60 + 7), from: now)
    #expect(subDay.primaryLabel == "HRS" && subDay.primaryValue == "04")
    #expect(subDay.secondaryLabel == "MNS" && subDay.secondaryValue == "08")
    #expect(subDay.tertiaryLabel == "SEC" && subDay.tertiaryValue == "07")

    let past = SiloCountdown.remaining(until: now.addingTimeInterval(-120), from: now)
    #expect(past.primaryLabel == "HRS" && past.primaryValue == "00")
    #expect(past.secondaryLabel == "MNS" && past.secondaryValue == "00")
    #expect(past.tertiaryLabel == "SEC" && past.tertiaryValue == "00")
}

/// Every state reads by its form before its colour.
@Test func siloTileStatesReadByForm() {
    let waiting = SiloTileState.resolve(installed: true, installing: false, tabs: 1, open: true,
                                        waiting: "Paste approval", failure: nil)
    #expect(waiting.outline == .dashed && waiting.glyph == .clock && waiting.needsAttention)
    #expect(waiting.line == "Waiting · Paste approval")

    let failed = SiloTileState.resolve(installed: false, installing: false, tabs: 0, open: false, waiting: nil,
                                       failure: "Install failed")
    #expect(failed.outline == .solid && failed.glyph == .alert && failed.needsAttention && failed.isFailure)

    let missing = SiloTileState.resolve(installed: false, installing: false, tabs: 0, open: false, waiting: nil, failure: nil)
    #expect(missing == .unavailable && missing.outline == .dotted && missing.glyph == .download && !missing.needsAttention)

    let running = SiloTileState.resolve(installed: true, installing: false, tabs: 2, open: true, waiting: nil, failure: nil)
    #expect(running == .running(tabs: 2) && running.isRunning && running.line == "Running · 2 tabs" && running.glyph == nil)
    #expect(SiloTileState.running(tabs: 1).line == "Running · 1 tab")

    #expect(SiloTileState.resolve(installed: true, installing: false, tabs: 1, open: false, waiting: nil, failure: nil) == .starting)
    #expect(SiloTileState.resolve(installed: false, installing: true, tabs: 1, open: true, waiting: nil, failure: nil) == .installing)
}
